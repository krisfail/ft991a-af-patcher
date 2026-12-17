"""Link the AF scope into a stock TFT 02.00 image for offline checks."""

import argparse
import struct
import subprocess
import tempfile
from hashlib import sha256
from pathlib import Path

from .tft_resources import IMAGE_BASE, TFT_SHA256

CODE = 0x1180
CODE_LIMIT = 0x2000
# Unused LMA for the initial all-zero 299x59 waterfall bitmap (VMA 0x0C374888..0x0C37D259).
# _INITSCT copies it once at boot and never reads the LMA again; tft_af_link zeroes the VMA once.
EXT_CODE = 0x261000
EXT_CODE_LIMIT = 0x268000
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
    # Remove stock RX/TX/VFO frequency marker badges from the AF-FFT plot header.
    (0x15828, 0x0C025A00, "tft_af_rf_marker"),
    # Stock 0x0C01A568 records the received command in active-screen cell 0x0C37D30C before
    # 0x0C01A00A runs; intercept it so private AF 0x72 frames never switch the screen to 0x72.
    (0x1AD9C, 0x0C01A568, "tft_af_set_cmd"),
    (0x1ADA4, 0x0C01A00A, "tft_af_receive"),
)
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
        symbols = {}
        for line in subprocess.check_output([binutils / "nm-new.exe", "-n", obj], text=True).splitlines():
            if len(fields := line.split()) == 3 and fields[1] == "T":
                symbols[fields[2]] = int(fields[0], 16)
        return raw.read_bytes(), symbols


def assemble(toolchain):
    core, symbols = _assemble_one(toolchain, "tft_af_link.s")
    ext, ext_symbols = _assemble_one(toolchain, "tft_af_scope.s")
    entries = {"tft_af_render": 0, "tft_af_meters": 4, "tft_af_menu": 8, "tft_af_menu_touch": 12}
    if any(ext_symbols.get(name) != offset for name, offset in entries.items()):
        raise ValueError(f"unexpected ext entry offsets: {ext_symbols}")
    return (core, ext), symbols


def patches(stock, code, symbols):
    core, ext = code
    if sha256(stock).hexdigest() != TFT_SHA256:
        raise ValueError("expected stock TFT 02.00 SHA-256")
    if not core or CODE + len(core) > CODE_LIMIT or any(stock[CODE:CODE_LIMIT]):
        raise ValueError("TFT AF core code does not fit the zero-filled section")
    if not EXT_CODE < HISTORY_BASE <= EXT_CODE_LIMIT - HISTORY_SIZE or any(stock[HISTORY_BASE:EXT_CODE_LIMIT]):
        raise ValueError("TFT AF waterfall history does not fit the zero-filled section")
    if not ext or EXT_CODE + len(ext) > HISTORY_BASE or any(stock[EXT_CODE:HISTORY_BASE]):
        raise ValueError("TFT AF renderer code does not fit before the waterfall history")
    yield CODE, core
    for address, expected, name in HOOKS:
        entry = symbols.get(name, -1)
        if entry % 2 or not 0 <= entry < len(core):
            raise ValueError(f"invalid code entry {name}")
        if stock[address:address + 4] != struct.pack(">I", expected):
            raise ValueError(f"unexpected stock callback at {address:#x}")
        yield address, struct.pack(">I", IMAGE_BASE + CODE + entry)
    yield EXT_CODE, ext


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
        print(f"TFT AF patch core={len(code[0])}B ext={len(code[1])}B, image SHA-256 {sha256(candidate).hexdigest()}")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(2, f"ERROR: {error}\n")
