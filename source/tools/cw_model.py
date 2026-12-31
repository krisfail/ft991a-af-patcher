"""Reference model of the CW decoder: key detection (EDSP, tools/dsp_af_code.s) and timing (TFT, tools/tft_cw.s)."""

MORSE = {
    ".-": "A", "-...": "B", "-.-.": "C", "-..": "D", ".": "E", "..-.": "F", "--.": "G", "....": "H", "..": "I",
    ".---": "J", "-.-": "K", ".-..": "L", "--": "M", "-.": "N", "---": "O", ".--.": "P", "--.-": "Q", ".-.": "R",
    "...": "S", "-": "T", "..-": "U", "...-": "V", ".--": "W", "-..-": "X", "-.--": "Y", "--..": "Z",
    "-----": "0", ".----": "1", "..---": "2", "...--": "3", "....-": "4", ".....": "5", "-....": "6", "--...": "7",
    "---..": "8", "----.": "9", ".-.-.-": ".", "--..--": ",", "..--..": "?", "-..-.": "/", "-...-": "=", ".-.-.": "+",
    "-....-": "-", ".--.-.": "@", "...-.-": "#",  # '#' = SK
}
MAGIC = 0xC5A3      # frame header in the PCM low bits: magic, block counter (16 bits), 224 key bits, oldest first
BLOCK = 48          # samples per key bit: 4 ms at 12 kHz
UNIT = 16           # dot length resolution: 1/16 block


def table():
    """128 characters indexed by the elements after a leading 1 bit (dot 0, dash 1); '*' where undefined."""
    cells = ["*"] * 128
    for code, char in MORSE.items():
        cells[int("1" + "".join("1" if e == "-" else "0" for e in code), 2)] = char
    return "".join(cells)


TABLE = table()


class Detector:
    """One key bit per 48 samples from the block power."""

    def __init__(self):
        self.previous, self.peak, self.noise = [0.0, 0.0], 0.0, 0.0
        self.key = 0

    def block(self, samples):
        power = sum(x * x for x in samples)
        level = power + sum(self.previous)
        self.previous = [self.previous[-1], power]
        self.noise = self.noise or level
        if level > self.peak:
            self.peak += (level - self.peak) * 0.25
        else:
            self.peak -= self.peak / 512
        if level < self.noise:
            self.noise += (level - self.noise) / 8
        else:
            self.noise += (level - self.noise) / (2048 if self.key else 256)
        threshold = max(self.peak * (0.2 if self.key else 0.35), self.noise * (3 if self.key else 10))
        self.key = int(level > threshold)
        return self.key


class Decoder:
    def __init__(self):
        self.dot, self.last_mark, self.run, self.key, self.code, self.pending, self.space = 15 * UNIT, 0, 0, 0, 1, 0, True
        self.text = ""

    def bit(self, bit):
        """A level change counts once it has lasted a third of a dot (two bits at least)."""
        if bit != self.key:
            self.pending += 1
            if self.pending < max(2, self.dot // (3 * UNIT)):
                return
            run, self.run, self.key, self.pending = self.run, self.pending, bit, 0
            if not bit:
                self.mark(run * UNIT)
            return
        self.run = min(self.run + 1 + self.pending, 2000)
        self.pending = 0
        if self.key:
            return
        gap = self.run * UNIT
        if self.code != 1 and gap >= 2 * self.dot:
            self.text += TABLE[self.code] if self.code < 128 else "*"
            self.code, self.space = 1, False
        if not self.space and gap >= 5 * self.dot:
            self.text += " "
            self.space = True

    def mark(self, length):
        short, long = sorted((length, self.last_mark))
        self.last_mark = length
        if 2 * short <= long <= 5 * short:          # a dot and a dash side by side
            self.dot += ((short + long) // 4 - self.dot) // 2
        elif 2 * length < self.dot:                 # much faster than believed
            self.dot = length
        elif length > 5 * self.dot:                 # much slower
            self.dot = length // 3
        dash = length >= 2 * self.dot
        self.dot = max(4 * UNIT, min(self.dot, 75 * UNIT))
        self.code = min(self.code * 2 + dash, 255) if self.code < 128 else 255

    def flush(self):
        """Transmitting: finish the character and the word."""
        if self.code != 1:
            self.text += TABLE[self.code] if self.code < 128 else "*"
            self.space = False
        if not self.space:
            self.text += " "
        self.run, self.key, self.code, self.pending, self.space = 0, 0, 1, 0, True

    @property
    def wpm(self):
        return 300 * UNIT // self.dot
