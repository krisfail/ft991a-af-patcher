"""Link the AF scope into a stock TFT 02.00 image for offline checks."""

import argparse
import struct
import subprocess
import tempfile
from hashlib import sha256
from pathlib import Path

from . import af_version
from .tft_resources import IMAGE_BASE, TFT_SHA256

CODE = 0x1180
CODE_LIMIT = 0x2000
# Unused LMA for the initial all-zero 299x59 waterfall bitmap (VMA 0x0C374888..0x0C37D259).
# _INITSCT copies it once at boot and never reads the LMA again; tft_af_link zeroes the VMA once.
EXT_CODE = 0x261000
EXT_CODE_LIMIT = 0x268000
SWR_BASE = 0x268000  # SWR plot points (448 bytes) and the MAIN sweep block
# 0x268200..0x268508: RF gain stubs (tools/sp9_rf_gain.py)
CW_CODE = 0x268520
CW_RAM = 0x2692E0  # decoder state and 3 x 38 characters
CW_END = 0x269372
HISTORY_BASE = 0x267A00
HISTORY_SIZE = 16 + 28 * 48
HOOKS = (
    # The ADC-driven RF-scope column writer (0x0C00348C -> 0x0C0159E0) paints into the SCP frame
    # on its own timer and overwrote the AF plot between UI redraws.
    (0x34E4, 0x0C0159E0, "tft_af_column"),
    # CMT0 timer ISR touch-panel state machine (0x0C0039C0 -> 0x0C01CF70): detect rising-edge
    # taps inside the unassigned SCP area (x=2..317, y=137..197) on Layout 0 to cycle modes.
    (0x3A08, 0x0C01CF70, "tft_af_touch"),
    (0x8BF0, 0x0C00AA28, "tft_af_softkeys"),
    (0x8BF4, 0x0C00AC28, "tft_af_draw_scope"),
    (0x8C10, 0x0C00B300, "tft_af_draw_menu"),
    # Meter call of the normal-screen scope callback: SWR/PO dual meter while transmitting.
    (0xAF2C, 0x0C014EBE, "tft_af_draw_meter"),
    # Remove stock RX/TX/VFO frequency marker badges from the AF-FFT plot header.
    (0x15828, 0x0C025A00, "tft_af_rf_marker"),
    # abs() in the RF waterfall writer, used to index the 29-color palette: blend neighbouring colors.
    (0x16228, 0x0C01DEF0, "tft_af_rf_shade"),
    # Stock 0x0C01A568 records the received command in active-screen cell 0x0C37D30C before
    # 0x0C01A00A runs; intercept it so private AF 0x72 frames never switch the screen to 0x72.
    (0x1AD9C, 0x0C01A568, "tft_af_set_cmd"),
    (0x1ADA4, 0x0C01A00A, "tft_af_receive"),
)
# Function returning the version word sent to MAIN at power-on (BCD, stock 0x0200): `mov.l; mov.w; rtv/n r2`.
VERSION_CODE = (0x1C1FC, bytes.fromhex("d30e6231027b"),
                bytes.fromhex("0200") + bytes.fromhex(af_version.CODE) + bytes.fromhex("027b"))  # movi20 #word,r2; rtv/n r2
ROOT = Path(__file__).resolve().parents[1]


def _assemble_one(toolchain, source_name):
    with tempfile.TemporaryDirectory(dir=ROOT / "work") as directory:
        obj = Path(directory) / "panel.o"
        raw = obj.with_suffix(".bin")
        src = ROOT / "tools"
        subprocess.run([toolchain / "gas/as-new.exe", "--isa=sh2a", "--big",
                        "-I", src, "-o", obj, src / source_name], check=True)
        binutils = toolchain / "binutils"
        relocations = subprocess.check_output([binutils / "objdump.exe", "-r", obj], text=True)
        if "RELOCATION RECORDS" in relocations:
            raise ValueError(f"TFT code {source_name} contains unresolved relocations")
        subprocess.run([binutils / "objcopy.exe", "-O", "binary", "-j", ".text", obj, raw], check=True)
        # The assembler accepts 32-bit instructions in delay slots; the CPU raises a slot-illegal exception.
        delayed = None
        for line in subprocess.check_output([binutils / "objdump.exe", "-d", obj], text=True).splitlines():
            fields = line.split("\t")
            if len(fields) < 3:
                continue
            if delayed and len(fields[1].split()) == 4:
                raise ValueError(f"32-bit instruction in the delay slot of {delayed.strip()}")
            name, *operand = " ".join(fields[2:]).split()
            if name in {"bra", "bsr"} and int(operand[0], 16) >= 1 << 16:
                continue  # literal pool, not code
            delayed = line if name in {"bra", "bsr", "jmp", "jsr", "rts", "rte", "bt/s", "bf/s", "bt.s", "bf.s", "braf", "bsrf"} else None
        symbols = {}
        for line in subprocess.check_output([binutils / "nm-new.exe", "-n", obj], text=True).splitlines():
            if len(fields := line.split()) == 3 and fields[1] == "T":
                symbols[fields[2]] = int(fields[0], 16)
        return raw.read_bytes(), symbols


def assemble(toolchain):
    core, symbols = _assemble_one(toolchain, "tft_af_link.s")
    ext, ext_symbols = _assemble_one(toolchain, "tft_af_scope.s")
    entries = {"tft_af_render": 0, "tft_af_meters": 4, "tft_af_menu": 8, "tft_af_menu_touch": 12,
               "tft_af_meter": 16, "tft_af_shade": 20, "tft_af_span": 24, "tft_af_swr": 28}
    cw, cw_symbols = _assemble_one(toolchain, "tft_cw.s")
    cw_entries = ("tft_cw_frame", "tft_cw_touch", "tft_cw_release", "tft_cw_sweep", "tft_cw_buttons", "tft_cw_screen")
    if any(cw_symbols.get(name) != 4 * i for i, name in enumerate(cw_entries)):
        raise ValueError(f"unexpected CW entry offsets: {cw_symbols}")
    if any(ext_symbols.get(name) != offset for name, offset in entries.items()):
        raise ValueError(f"unexpected ext entry offsets: {ext_symbols}")
    return (core, ext, cw), symbols


def patches(stock, code, symbols):
    core, ext, cw = code
    if sha256(stock).hexdigest() != TFT_SHA256:
        raise ValueError("expected stock TFT 02.00 SHA-256")
    if not core or CODE + len(core) > CODE_LIMIT or any(stock[CODE:CODE_LIMIT]):
        raise ValueError("TFT AF core code does not fit the zero-filled section")
    if not EXT_CODE < HISTORY_BASE <= EXT_CODE_LIMIT - HISTORY_SIZE or any(stock[HISTORY_BASE:SWR_BASE + 512]):
        raise ValueError("TFT AF SWR points and waterfall history do not fit the zero-filled section")
    if not ext or EXT_CODE + len(ext) > HISTORY_BASE or any(stock[EXT_CODE:HISTORY_BASE]):
        raise ValueError("TFT AF renderer code does not fit before the SWR points")
    if not cw or CW_CODE + len(cw) > CW_RAM or any(stock[CW_CODE:CW_END]):
        raise ValueError("TFT CW and sweep code does not fit the zero-filled section")
    yield CODE, core
    for address, expected, name in HOOKS:
        entry = symbols.get(name, -1)
        if entry % 2 or not 0 <= entry < len(core):
            raise ValueError(f"invalid code entry {name}")
        if stock[address:address + 4] != struct.pack(">I", expected):
            raise ValueError(f"unexpected stock callback at {address:#x}")
        yield address, struct.pack(">I", IMAGE_BASE + CODE + entry)
    address, expected, replacement = VERSION_CODE
    if stock[address:address + len(expected)] != expected:
        raise ValueError("unexpected stock TFT version function")
    yield address, replacement
    yield EXT_CODE, ext
    yield CW_CODE, cw


def verify(stock, candidate, code, symbols):
    previous = 0
    for address, data in patches(stock, code, symbols):
        if candidate[previous:address] != stock[previous:address]:
            raise ValueError("unexpected difference outside AF scope patch")
        previous = address + len(data)
        if candidate[address:previous] != data:
            raise ValueError(f"incorrect AF scope code or pointer at {address:#x}")
    if len(candidate) != len(stock) or candidate[previous:] != stock[previous:]:
        raise ValueError("unexpected image length or tail difference")


def build(stock, code, symbols):
    candidate = bytearray(stock)
    for address, data in patches(stock, code, symbols):
        candidate[address:address + len(data)] = data
    verify(stock, candidate, code, symbols)
    return bytes(candidate)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock", type=Path)
    parser.add_argument("--toolchain", type=Path, default=ROOT / "work/toolchain/build-sh")
    actions = parser.add_mutually_exclusive_group(required=True)
    actions.add_argument("--build", type=Path)
    actions.add_argument("--verify", type=Path)
    args = parser.parse_args()
    try:
        code, symbols = assemble(args.toolchain)
        stock = args.stock.read_bytes()
        if args.build:
            candidate = build(stock, code, symbols)
            with args.build.open("xb") as output:
                output.write(candidate)
        else:
            candidate = args.verify.read_bytes()
            verify(stock, candidate, code, symbols)
        print(f"TFT AF patch core={len(code[0])}B ext={len(code[1])}B cw={len(code[2])}B, image SHA-256 {sha256(candidate).hexdigest()}")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(2, f"ERROR: {error}\n")
