"""Assemble the AF hooks and build/verify the offline EDSP 01.12 test image."""

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

from . import dsp_af_dat
from .af_version import LOW
from .dsp import STOCK_MEMBER, read_member

TOOLS = Path("work/toolchain/build-af-c6x-link")
SOURCE = Path(__file__).with_name("dsp_af_code.s")
STOCK_ZIP = Path("FT-991A_FW-DSP_V0112.zip")
CODE_ADDRESS = 0x11838400  # above the stock stack top 0x11835E04, 32-byte aligned
STATE_ADDRESS = 0x11838000
STATE_SIZE = 340
STOCK_SYMBOLS = {"STOCK_LAST": 0x11810D38, "STOCK_LOOP": 0x1180EB20, "ENQUEUE": 0x1180F2E0}
ENTRY_SYMBOLS = {0x118092B8: "af_capture", 0x1180EC70: "af_stock_reply", 0x1180EC90: "af_version", 0x11815040: "af_send"}


def _run(*command):
    done = subprocess.run([str(c) for c in command], capture_output=True, text=True)
    if done.returncode:
        raise RuntimeError(f"{Path(command[0]).name} failed: {done.stderr or done.stdout}")
    return done.stdout


def assemble(work):
    """Return (elf path, flat code bytes, {hook call site: entry address})."""
    exes = {name: TOOLS / path for name, path in
            {"as": "gas/as-new.exe", "ld": "ld/ld-new.exe", "objcopy": "binutils/objcopy.exe",
             "nm": "binutils/nm-new.exe", "objdump": "binutils/objdump.exe"}.items()}
    missing = [str(p) for p in exes.values() if not p.is_file()]
    if missing:
        raise FileNotFoundError(f"C674x GNU binutils not built: {missing}")
    obj, elf, flat = work / "af.o", work / "af.elf", work / "af.bin"
    _run(exes["as"], "-mlittle-endian", "-march=c674x", "--defsym", f"AF_LOW={LOW}", "-o", obj, SOURCE)
    defs = [f"--defsym={n}={a:#x}" for n, a in STOCK_SYMBOLS.items()]
    _run(exes["ld"], f"-Ttext={CODE_ADDRESS:#x}", "-e", "af_capture", *defs, "-o", elf, obj)
    _run(exes["objcopy"], "-O", "binary", "-j", ".text", elf, flat)
    symbols = {line.split()[2]: int(line.split()[0], 16) for line in _run(exes["nm"], elf).splitlines()
               if len(line.split()) == 3}
    entries = {site: symbols[name] for site, name in ENTRY_SYMBOLS.items()}
    if min(entries.values()) != CODE_ADDRESS:
        raise ValueError("first hook is not at the section start")
    return elf, flat.read_bytes(), entries, exes


def build_image(stock, dnr_patch=False):
    with tempfile.TemporaryDirectory() as tmp:
        _, code, entries, _ = assemble(Path(tmp))
    image = dsp_af_dat.build(stock, CODE_ADDRESS, code, entries, STATE_ADDRESS, STATE_SIZE, dnr_patch=dnr_patch)
    dsp_af_dat.verify(stock, image, CODE_ADDRESS, code, entries, STATE_ADDRESS, STATE_SIZE, dnr_patch=dnr_patch)
    return image, code, entries


def listing(elf=None):
    """objdump listing of the freshly assembled hooks."""
    with tempfile.TemporaryDirectory() as tmp:
        elf, _, _, exes = assemble(Path(tmp))
        return _run(exes["objdump"], "-d", elf)


def verify_file(stock, path, dnr_patch=False):
    candidate = Path(path).read_bytes()
    image, code, entries = build_image(stock, dnr_patch=dnr_patch)
    if candidate != image:
        raise ValueError("candidate differs from the image this source builds")
    dsp_af_dat.verify(stock, candidate, CODE_ADDRESS, code, entries, STATE_ADDRESS, STATE_SIZE, dnr_patch=dnr_patch)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stock", type=Path, default=STOCK_ZIP)
    parser.add_argument("--dnr-patch", action="store_true", help="also apply the 9-word WG5EEK DNR coefficient patch")
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--build", type=Path, metavar="OUT.dat")
    action.add_argument("--verify", type=Path, metavar="OUT.dat")
    action.add_argument("--disassemble", action="store_true")
    args = parser.parse_args()
    if args.disassemble:
        print(listing(), end="")
        return 0
    stock = read_member(args.stock, STOCK_MEMBER)
    if args.build:
        image, _, _ = build_image(stock, dnr_patch=args.dnr_patch)
        args.build.parent.mkdir(parents=True, exist_ok=True)
        args.build.write_bytes(image)
        print(f"wrote {args.build} ({len(image)} bytes)")
    else:
        verify_file(stock, args.verify, dnr_patch=args.dnr_patch)
        extra = " + 9 DNR words" if args.dnr_patch else ""
        print(f"verified: only the CALLP words, version word{extra}, and the two added sections differ")
    return 0


if __name__ == "__main__":
    sys.exit(main())
