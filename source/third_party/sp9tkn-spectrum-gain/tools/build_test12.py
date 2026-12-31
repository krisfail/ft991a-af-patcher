"""Buduje MAIN test_12 = TEST_10 MAIN (to, co jest w radiu) + menu 155 PROGRESSIVE DIAL i progresywne glowne pokretlo.

NIC NIE WGRYWA.

Glowne pokretlo: licznik TPU1 czytany co ok. 2 ms (0x13C28 -> 0x13C02 -> 0x13C44), kazdy impuls = jeden krok
(0x28C74 -> 0x28D94 / 0x28DFA), krok z 0x28F18 (SSB/CW 5 lub 10 Hz, FAST 100 Hz).
- P_SPEED (zamiast jsr 0x13C44 pod 0x13C36): S = S - S/16 + 16*|impulsy w tym odczycie|, czyli ok. 16 x liczba
  impulsow z ostatnich 32 ms (256 x impulsy na odczyt); na czas obslugi glownego pokretla bit 1 w 0xFF2049.
- P_STEP (zamiast jsr 0x28F18 pod 0x28DE2 i 0x28E4A): po fabrycznym wyborze kroku, gdy bit 1 jest ustawiony,
  krok <= 10 Hz i 155 = SLOW/MEDIUM/FAST, mnozy krok wg tabeli progow S.
  Wyrownanie do siatki (0x290E8 -> 0x28F18 pod 0x290F8) zostaje na kroku fabrycznym.
- Menu 155 GENERAL PROGRESSIVE DIAL: OFF/SLOW/MEDIUM/FAST, komorka RAM 0xFFB460 = FRAM 0x0275 (blok ustawien
  menu FRAM 0x01BB + 200 bajtow, ten sam co 154). Wartosc spoza 0..3 = OFF.
Warianty: build() = test_12 (krok <= 10 Hz); build(fm=True) = test_13 (+ FM/DATA-FM/C4FM, krok 100 Hz, tabele FM);
build(fm=True, fast=True) = test_14 (+ FAST nigdy wolniejszy niz bez FAST: max(100, 10 x m), w FM max(1000, 100 x m)).
"""
import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import build_test as b
import build_test08 as b8
import build_test10 as b10

OUT = b.ROOT / 'test_12'
RADIO_SHA = '1e9b0758247229592b108e50f821309ea99183d89bf08018e471fa7885718b10'   # test_10 MAIN (C.S 3 s)

CELL2 = 0xFFB460            # FRAM 0x0275 (RAM = FRAM + 0xFFB1EB)
SPEED = 0xFF2068            # slowo bez odwolan, zerowane przy starcie
FLAGS = 0xFF2049            # bit 0: C.S z test_08, bit 1: obsluga glownego pokretla w toku
DIAL_SITE, DIAL_OLD = 0x13C36, 0x13C44
STEP_SITES, STEP_OLD = (0x28DE2, 0x28E4A), 0x28F18
SW_SITES = {'A': 0x16A06, 'B': 0x175F8, 'C': 0x1817E, 'D': 0x18C32, 'E': 0x19640}
TEXT_SITE = 0x2E300
LIMITS = [(0x16978, b'\xa8\x9a', b'\xa8\x9b'), (0x169A4, b'\xf8\x99', b'\xf8\x9a'), (0x2E2C6, b'\x88\x9a', b'\x88\x9b'),
          (0x2E2E4, b'\xa8\x9a', b'\xa8\x9b'), (0x2E332, b'\xa8\x9a', b'\xa8\x9b')]
IS_DEFAULT = 0x183F6        # C: carry = wartosc domyslna
SHOW_TEXT = 0x19F0C         # E: r0l = indeks, er1 = tabela tekstow po 16 bajtow
TEXT155 = b'155 GENERAL     PROGRESSIVE DIAL        '
VALUES = b'OFF             SLOW            MEDIUM          FAST            '
STRIDE = 24                 # 6 par (prog S, mnoznik), koniec = prog 0
PROFILES = [                # prog S = 256 x impulsy na odczyt 2 ms (16 x impulsy na 32 ms)
    [(768, 10), (512, 5), (320, 2)],                           # SLOW
    [(640, 20), (384, 10), (224, 5), (128, 2)],                # MEDIUM
    [(512, 50), (320, 20), (192, 10), (112, 5), (64, 2)],      # FAST
]
FM_PROFILES = [             # test_13: FM/C4FM/DATA-FM, krok 100 Hz, te same progi, mniejsze mnozniki
    [(768, 5), (512, 3), (320, 2)],                            # SLOW
    [(640, 10), (384, 5), (224, 3), (128, 2)],                 # MEDIUM
    [(512, 20), (320, 10), (192, 5), (112, 3), (64, 2)],       # FAST
]
IS_FM = 0x9A5C              # Z = tryb 5/10/11 (FM, DATA-FM, C4FM); zmienia tylko r6


class Asm:
    def __init__(self, base):
        self.base, self.buf, self.labels, self.fix = base, bytearray(), {}, []

    def here(self):
        return self.base + len(self.buf)

    def label(self, n):
        self.labels[n] = self.here()

    def h(self, s):
        self.buf += bytes.fromhex(s)

    def raw(self, data):
        self.buf += data

    def a32(self, prefix, addr, suffix=''):
        self.buf += bytes.fromhex(prefix) + addr.to_bytes(4, 'big') + bytes.fromhex(suffix)

    def jsr(self, a):
        self.buf += b.j24(0x5E, a)

    def jmp(self, a):
        self.buf += b.j24(0x5A, a)

    def br(self, op, lab):
        self.fix.append((len(self.buf), lab))
        self.buf += bytes([op, 0])

    def done(self):
        for off, lab in self.fix:
            disp = self.labels[lab] - (self.base + off + 2)
            assert -128 <= disp < 128 and disp % 2 == 0
            self.buf[off + 1] = disp & 255
        return bytes(self.buf)


def base_image():
    raw = b.SFL_IN.read_bytes()
    img, top0 = b.image_from(raw)
    assert top0 == b.OLD_TOP
    assert b.rebuild(raw, img, top0) == raw
    top, h, _ = b.build_main(img)
    b8.TICKS = 300
    top2, *_ = b8.add_stubs(img, top, h)
    top3, _ = b10.add_tx(img, top2, h)
    sfl, _ = b.set_checksum(b.rebuild(raw, img, top3), img)
    assert hashlib.sha256(sfl).hexdigest() == RADIO_SHA, 'baza nie jest TEST_10 z radia'
    return raw, img, top3, h


def add_progressive(img, top, h, fm=False, fast=False):
    assert top % 2 == 0
    a = Asm(top)
    p = {}
    cell = CELL2
    norm = 'a804 4502 f800'                                  # wartosc >= 4 -> 0 (OFF)

    p['A'] = a.here()
    a.a32('7a01', cell, '6818 ' + norm + ' 0a08 a804 4502 f803 6898 5470')
    p['B'] = a.here()
    a.a32('7a01', cell, '6818 ' + norm + ' a800 4702 1a08 6898 5470')
    p['C'] = a.here()
    a.a32('6a28', cell, norm + ' a800')
    a.jmp(IS_DEFAULT)
    p['D'] = a.here()
    a.a32('f800 6aa8', cell, '5470')
    p['E'] = a.here()
    a.a32('6a28', cell, norm)
    a.label('E_tab')
    a.h('7a01 00000000')                                     # adres tabeli wpisany nizej
    a.jmp(SHOW_TEXT)

    for n in 'ABCDE':                                        # indeks 154 -> 155, reszta -> stub 154 z test_03
        p['S' + n] = a.here()
        a.h('a89a 4606 0b97')
        a.jmp(p[n])
        a.jmp(h['S' + n])

    p['T'] = a.here()                                        # tekst pozycji: stub 154, potem indeks 154
    a.jsr(h['T'])
    a.h('a89a 4606')
    a.label('T_txt')
    a.h('7a01 00000000 5470')

    p['SPEED'] = a.here()
    a.a32('6a28', 0xFF24A7)                                  # nowy odczyt licznika
    a.a32('6a20', 0xFF24A6)                                  # poprzedni
    a.h('1808 4a02 1788 1750')                               # r0 = |roznica|
    a.h('1010 1010 1010 1010')                               # r0 = 16 * |roznica|
    a.a32('6b21', SPEED)
    a.h('0d12 1112 1112 1112 1112 1921 0901')               # S - S/16 + 16|d|
    a.a32('6ba1', SPEED)
    a.a32('6a38', FLAGS, '7010')
    a.jsr(DIAL_OLD)
    a.a32('6a38', FLAGS, '7210')
    a.h('5470')

    if fast:                                                 # test_14: wyszukiwanie w tabeli jako podprogram
        assert fm
        p['LOOK'] = a.here()                                 # r0l = wiersz 0..5 -> r0 = mnoznik (1 = ponizej progow)
        a.h('01006df2 01006df3 f018 5000 1770')
        a.label('S_tab')
        a.h('7a02 00000000 0a82')
        a.a32('6b23', SPEED)
        a.label('floop')
        a.h('6d20')
        a.br(0x47, 'fnone')                                  # prog 0 = koniec tabeli
        a.h('1d03 6d20')
        a.br(0x45, 'floop')                                  # S < prog
        a.br(0x40, 'fdone')
        a.label('fnone')
        a.h('7900 0001')
        a.label('fdone')
        a.h('01006d73 01006d72 5470')

        p['STEP'] = a.here()
        a.jsr(STEP_OLD)
        a.a32('6a30', FLAGS, '7310')
        a.br(0x47, 'out')                                    # nie glowne pokretlo
        a.a32('6a28', cell, '1a08 a803')
        a.br(0x44, 'out')                                    # OFF albo smieci
        a.h('7a21 0000000a')
        a.br(0x43, 'mul')                                    # krok <= 10 Hz: wiersze SSB, mnozenie
        a.h('7a21 00000064')
        a.br(0x47, 's100')
        a.h('7a21 000003e8')
        a.br(0x46, 'out')                                    # inny krok (tabela kanalow, 100k/1M): bez zmian
        a.jsr(IS_FM)
        a.br(0x46, 'out')                                    # 1 kHz nie w FM: bez zmian
        a.h('8803')                                          # FAST w FM: wiersze FM, krok = max(1000, 100 x m)
        a.jsr(p['LOOK'])
        a.h('7920 000a')
        a.br(0x43, 'out')                                    # m <= 10: zostaje 1 kHz
        a.h('7901 0064 5201 5470')
        a.label('s100')
        a.jsr(IS_FM)
        a.br(0x46, 'fssb')                                   # 100 Hz nie w FM = FAST w SSB/CW/AM/...
        a.h('8803')                                          # 100 Hz w FM: wiersze FM, mnozenie
        a.label('mul')
        a.jsr(p['LOOK'])
        a.h('5201 5470')
        a.label('fssb')                                      # FAST poza FM: krok = max(100, 10 x m)
        a.jsr(p['LOOK'])
        a.h('7920 000a')
        a.br(0x43, 'out')                                    # m <= 10: zostaje 100 Hz
        a.h('7901 000a 5201')
        a.label('out')
        a.h('5470')
    else:
        add_step_old(a, cell, fm)
    return finish(a, img, top, h, p, fm)


def add_step_old(a, cell, fm):
    a.label('STEP')
    a.jsr(STEP_OLD)
    a.a32('6a30', FLAGS, '7310')
    a.br(0x47, 'out')                                        # nie glowne pokretlo
    if not fm:
        a.h('7a21 0000000a')
        a.br(0x42, 'out')                                    # krok > 10 Hz: bez zmian
        a.a32('6a28', cell, '1a08 a803')
        a.br(0x44, 'out')                                    # OFF albo smieci
    else:
        a.a32('6a28', cell, '1a08 a803')
        a.br(0x44, 'out')                                    # OFF albo smieci
        a.h('7a21 0000000a')
        a.br(0x43, 'go')                                     # krok <= 10 Hz: wiersze SSB
        a.h('7a21 00000064')
        a.br(0x46, 'out')                                    # krok inny niz 100 Hz: bez zmian
        a.jsr(IS_FM)
        a.br(0x46, 'out')                                    # 100 Hz, ale nie FM (np. FAST w SSB/AM)
        a.h('8803')                                          # wiersze FM
        a.label('go')
    a.h('01006df2 01006df3 f018 5000 1770')
    a.label('S_tab')
    a.h('7a02 00000000 0a82')
    a.a32('6b23', SPEED)
    a.label('loop')
    a.h('6d20')
    a.br(0x47, 'done')                                       # prog 0 = koniec tabeli
    a.h('1d03 6d20')
    a.br(0x45, 'loop')                                       # S < prog
    a.h('5201')                                              # krok *= mnoznik
    a.label('done')
    a.h('01006d73 01006d72')
    a.label('out')
    a.h('5470')


def finish(a, img, top, h, p, fm):
    if 'STEP' not in p:
        p['STEP'] = a.labels['STEP']
    code = a.done()
    tab = top + len(code)
    assert tab % 2 == 0
    t = bytearray()
    for prof in PROFILES + (FM_PROFILES if fm else []):
        row = b''.join(thr.to_bytes(2, 'big') + m.to_bytes(2, 'big') for thr, m in prof)
        assert all(x[0] > y[0] for x, y in zip(prof, prof[1:])) and len(row) < STRIDE
        t += row + bytes(STRIDE - len(row))
    vals = tab + len(t)
    txt = vals + len(VALUES)
    assert len(TEXT155) == 40 and len(VALUES) == 64
    blob = bytearray(code + t + VALUES + TEXT155)
    for lab, val in (('E_tab', vals), ('T_txt', txt), ('S_tab', tab)):
        o = a.labels[lab] - top + 2
        assert blob[o:o + 4] == b'\0\0\0\0'
        blob[o:o + 4] = val.to_bytes(4, 'big')
    end = top + len(blob)
    assert end < 0x40000
    assert bytes(img[top:end]) == b'\xff' * len(blob)
    img[top:end] = blob

    b.patch(img, DIAL_SITE, b.j24(0x5E, DIAL_OLD), b.j24(0x5E, p['SPEED']))
    for s in STEP_SITES:
        b.patch(img, s, b.j24(0x5E, STEP_OLD), b.j24(0x5E, p['STEP']))
    for n, s in SW_SITES.items():
        b.patch(img, s, b.j24(0x5E, h['S' + n]), b.j24(0x5E, p['S' + n]))
    b.patch(img, TEXT_SITE, b.j24(0x5E, h['T']) + b'\0\0', b.j24(0x5E, p['T']) + b'\0\0')
    for s, old, new in LIMITS:
        b.patch(img, s, old, new)
    p.update(TAB=tab, VALS=vals, TXT=txt)
    return end, p


def build(fm=False, out=None, fast=False):
    out = out or OUT
    raw, img, top3, h = base_image()
    end, p = add_progressive(img, top3, h, fm, fast)
    sfl, s = b.set_checksum(b.rebuild(raw, img, end), img)
    out.mkdir(exist_ok=True)
    (out / 'AH067_V0207.SFL').write_bytes(sfl)
    print('baza = test_10 MAIN (SHA zgodne), nowy kod', hex(top3), '-', hex(end))
    print({k: hex(v) for k, v in p.items()})
    print('suma %08X dolna %08X plik %d SHA %s' % (s, (s + 0x01FE0000) & 0xFFFFFFFF, len(sfl), hashlib.sha256(sfl).hexdigest()))


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    build()
