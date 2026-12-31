"""Build or verify the offline MAIN V02.07 AF receiver/sender SFL candidate.

The candidate adds the code in `main_af_metrics.asm` (stored assembled and
linked in `main_af_code.py`) to the unused SFL tail and redirects two stock
sites to it: the SCI2 RX ISR at 0x69FE and the 0x20 scheduler entry at 0x2C676.
"""

from __future__ import annotations

import argparse
import re
import subprocess
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import BadZipFile, ZipFile

from .main import MAIN_MEMBER, decode, recover_key, select
from . import af_version
from .main_af_code import PATCH, SYMBOLS

STOCK_SFL_SHA256 = "17e24a1a96403c9e8a2075db0ccd6586a1591404fa62239178c491d7ef4622cd"
STOCK_IMAGE_SHA256 = "303c3b1681dd8067d89543df4923e26675f767118c303079a88388276c64b736"
STOCK_CHECKSUM = 0x036D3CAE
# 0x3D802..0x3D81B are copied to the version screen (0x2FA00: 13 bytes, or 6 from 0x3D80F), so the
# added code starts after them.
CODE_ADDRESS = 0x3D820
VERSION_PATCH = (0x3D802, b"V02-07", af_version.screen(af_version.CODE).encode("ascii"))
# Let MENU 116 and CAT EX116 select the 5/10/20 kHz scope spans MAIN already implements (lower limit index 3 -> 0).
# Patch by fregster/FT991-A, patches/scope-spans (MIT, see THIRD_PARTY.md).
SPAN_PATCHES = (
    (0x17F80, bytes.fromhex("a8034402f803"), bytes.fromhex("a8104502f800")),
    (0x1DD2C, bytes.fromhex("79230003"), bytes.fromhex("79230000")),
)
CHUNK = 16  # the stock image uses 16-byte S3 records
IMAGE_END = 0x60000

ROOT = Path(__file__).resolve().parents[1]
ASM = ROOT / "tools/main_af_metrics.asm"
AS = ROOT / "work/toolchain/build-af-h8/gas/as-new.exe"
OBJCOPY = ROOT / "work/toolchain/build-af-h8/binutils/objcopy.exe"
OBJDUMP = ROOT / "work/toolchain/build-mingw/binutils/objdump.exe"

NOP = bytes(2)
# (address, stock bytes, replacement builder).  A JMP @aa:24 is 5A 00 hh hh.
HOOKS = (
    # RX ISR: `btst #7,@0xff2026:32` right after the RDR2 read (8 bytes).
    (0x69FE, bytes.fromhex("6a3000ff20267370"), "hook", NOP + NOP),
    # 0x20 scheduler entry: `jsr @0x2cb9c:24`.
    (0x2C676, bytes.fromhex("5e02cb9c"), "wrapper", b""),
)
# Tune carrier and SWR sweep (main_tune.asm): the last call of the main loop, and the long-press table
# entries of the unused keys 53 and 54 (touch codes 5 and 6, stock entry: a bare RTS).
TUNE_CALL = (0x2793C, bytes.fromhex("5e00511c"), "tune_stage")
TUNE_KEYS = ((0x15E16, "tune_key"), (0x15E1A, "sweep_key"))


def _jmp(address: int) -> bytes:
    return bytes((0x5A,)) + address.to_bytes(3, "big")


RX_ONLY = False  # diagnostic: bank AF frames but never send 0x72 (no 0x2C676 hook)


def use_rx_only() -> None:
    global RX_ONLY, VERSION_PATCH
    RX_ONLY = True
    VERSION_PATCH = (VERSION_PATCH[0], VERSION_PATCH[1], af_version.screen(af_version.variant("R")).encode("ascii"))


def hook_replacements() -> list[tuple[int, bytes, bytes]]:
    return [(address, expected, _jmp(CODE_ADDRESS + SYMBOLS[symbol]) + pad)
            for address, expected, symbol, pad in (HOOKS[:1] if RX_ONLY else HOOKS)]


def edits() -> list[tuple[int, bytes, bytes]]:
    """Same-length stock byte replacements besides the two hooks."""
    def entry(symbol):
        return (CODE_ADDRESS + SYMBOLS[symbol]).to_bytes(3, "big")

    address, expected, symbol = TUNE_CALL
    return [VERSION_PATCH, *SPAN_PATCHES, (address, expected, expected[:1] + entry(symbol)),
            *((slot, bytes.fromhex("00015442"), b"\0" + entry(symbol)) for slot, symbol in TUNE_KEYS)]


def assemble() -> tuple[bytes, dict[str, int]]:
    """Assemble and statically link the .asm (no linker is installed)."""
    for tool in (AS, OBJCOPY, OBJDUMP):
        if not tool.is_file():
            raise FileNotFoundError(f"toolchain binary missing: {tool}")
    with TemporaryDirectory(prefix="main_af_") as temp_dir:
        temp = Path(temp_dir)
        obj, flat = temp / "af.o", temp / "af.bin"
        subprocess.run([str(AS), "-mach=h8300sx", "-I", str(ASM.parent), "-o", str(obj), str(ASM)], check=True)
        subprocess.run([str(OBJCOPY), "-O", "binary", "-j", ".text", str(obj), str(flat)], check=True)
        relocations = subprocess.run([str(OBJDUMP), "-r", str(obj)], check=True,
                                     capture_output=True, text=True).stdout
        table = subprocess.run([str(OBJDUMP), "-t", str(obj)], check=True,
                               capture_output=True, text=True).stdout
        blob = bytearray(flat.read_bytes())
    symbols = {name: int(offset, 16) for offset, name in
               re.findall(r"^([0-9a-f]{8})\s+\S+\s+\S*\s*\.text\s+[0-9a-f]{8}\s+(\S+)$", table, re.M)}
    for offset, kind, target, addend in re.findall(
            r"^([0-9a-f]{8}) (R_H8_\w+)\s+([^\s+]+)(?:\+0x([0-9a-f]+))?$", relocations, re.M):
        at = int(offset, 16)
        value = int(addend or "0", 16)
        if kind == "R_H8_PCREL8" or kind == "R_H8_PCREL16":
            size = 1 if kind == "R_H8_PCREL8" else 2
            displacement = symbols[target] + value - (at + size)
            if not -(1 << 8 * size - 1) <= displacement < 1 << 8 * size - 1:
                raise ValueError(f"{kind} branch to {target} out of range at {at:#x}")
            blob[at:at + size] = displacement.to_bytes(size, "big", signed=True)
        elif kind == "R_H8_DIR24R8":
            blob[at:at + 3] = value.to_bytes(3, "big")
        elif kind in ("R_H8_DIR24A8", "R_H8_DIR32A16", "R_H8_DISP32A16"):
            if int.from_bytes(blob[at:at + 4], "big") != value:
                raise ValueError(f"unexpected in-place addend at {at:#x}")
        else:
            raise ValueError(f"unsupported relocation {kind}")
    return bytes(blob), {name: offset for name, offset in symbols.items() if name in {"hook", "wrapper", "tune_stage", "tune_key", "sweep_key"}}


def _decoded_records(sfl: bytes) -> tuple[bytes, bytes, list[bytes]]:
    from .main import recover_key, shift

    key = recover_key(sfl)
    header, separator, encoded = sfl.partition(b"\r\n\r\n")
    if not separator or not encoded.endswith(b"\r\n"):
        raise ValueError("invalid MAIN SFL envelope")
    records: list[bytes] = []
    phase = 0
    for index, line in enumerate(encoded[:-2].split(b"\r\n")):
        prefix = b"S0" if index == 0 else b""
        raw = prefix + shift(line[len(prefix):], phase, -1, key)
        phase += len(line) - len(prefix)
        records.append(raw)
    return header, separator, records


def _encode_records(header: bytes, records: list[bytes], key: bytes) -> bytes:
    from .main import shift

    lines = []
    phase = 0
    for index, record in enumerate(records):
        prefix = b"VS" if index == 0 else b""
        tail = record[2:] if index == 0 else record
        lines.append(prefix + shift(tail, phase, 1, key))
        phase += len(tail)
    return header + b"\r\n\r\n" + b"\r\n".join(lines) + b"\r\n"


def _s3_record(address: int, payload: bytes) -> bytes:
    if not payload or len(payload) > 250:
        raise ValueError("S3 payload length is outside 1..250")
    count = len(payload) + 5
    fields = bytes((count,)) + address.to_bytes(4, "big") + payload
    return b"S3" + fields.hex().upper().encode("ascii") + f"{~sum(fields) & 0xff:02X}".encode()


def _patch_bytes(records: list[bytes], address: int, expected: bytes, replacement: bytes) -> None:
    """Replace stock bytes that may span several data records."""
    widths = {b"1": 2, b"2": 3, b"3": 4}
    end = address + len(expected)
    covered = 0
    for index, record in enumerate(records):
        width = widths.get(record[1:2])
        if width is None:
            continue
        fields = bytes.fromhex(record[2:].decode("ascii"))
        start = int.from_bytes(fields[1:1 + width], "big")
        payload = bytearray(fields[1 + width:-1])
        low, high = max(address, start), min(end, start + len(payload))
        if low >= high:
            continue
        if bytes(payload[low - start:high - start]) != expected[low - address:high - address]:
            raise ValueError(f"unexpected stock bytes at {low:#x}")
        payload[low - start:high - start] = replacement[low - address:high - address]
        new_fields = fields[:1 + width] + bytes(payload)
        new_fields += bytes((~sum(new_fields) & 0xFF,))
        records[index] = record[:2] + new_fields.hex().upper().encode("ascii")
        covered += high - low
    if covered != len(expected):
        raise ValueError(f"patch at {address:#x} is not entirely inside stock S-records")


def _stock(sfl: bytes):
    if sha256(sfl).hexdigest() != STOCK_SFL_SHA256:
        raise ValueError("expected supplied stock MAIN V02.07 SFL")
    image = decode(sfl)
    if sha256(image.data).hexdigest() != STOCK_IMAGE_SHA256 or image.checksum != STOCK_CHECKSUM:
        raise ValueError("stock MAIN image identity mismatch")
    return image


def _added_ranges() -> list[tuple[int, int]]:
    return [(CODE_ADDRESS + at, min(CHUNK, len(PATCH) - at)) for at in range(0, len(PATCH), CHUNK)]


def _checksum_delta(hooks) -> int:
    delta = sum(PATCH) - 0xFF * len(PATCH)
    return delta + sum(sum(new) - sum(old) for _, old, new in [*hooks, *edits()])


def _validate_hooks(hooks) -> None:
    for address, expected, replacement in hooks:
        if len(expected) != len(replacement):
            raise ValueError(f"hook at {address:#x} changes the instruction length")
        if not CODE_ADDRESS <= int.from_bytes(replacement[1:4], "big") < CODE_ADDRESS + len(PATCH):
            raise ValueError(f"hook at {address:#x} does not jump into the added code")
    spans = sorted((address, address + len(old)) for address, old, _ in hooks)
    if any(a_end > b_start for (_, a_end), (b_start, _) in zip(spans, spans[1:])):
        raise ValueError("overlapping stock hooks")


def build(sfl: bytes) -> bytes:
    image = _stock(sfl)
    end = CODE_ADDRESS + len(PATCH)
    hooks = hook_replacements()
    _validate_hooks(hooks)
    if end > IMAGE_END:
        raise ValueError("added code exceeds the SFL checksum range")
    if any(CODE_ADDRESS < start + size and start < end for _, start, size in image.mapping):
        raise ValueError("added code overlaps a mapped stock S-record")
    if image.data[CODE_ADDRESS:end] != b"\xff" * len(PATCH):
        raise ValueError("added-code destination is not erased in the stock image")

    header, _, records = _decoded_records(sfl)
    if records[-1][:2] not in (b"S7", b"S8", b"S9"):
        raise ValueError("missing S-record entry record")
    entry = records[-1]
    for address, expected, replacement in [*hooks, *edits()]:
        _patch_bytes(records, address, expected, replacement)
    added = [_s3_record(address, PATCH[address - CODE_ADDRESS:address - CODE_ADDRESS + size])
             for address, size in _added_ranges()]
    records = records[:-1] + added + [entry]
    header, count = re.subn(
        rb"(\[CHECK SUM\]\s+)[0-9A-F]{8}",
        lambda match: match.group(1) + f"{image.checksum + _checksum_delta(hooks):08X}".encode("ascii"),
        header,
    )
    if count != 1:
        raise ValueError("could not update the SFL image checksum field")
    candidate = _encode_records(header, records, recover_key(sfl))
    verify(sfl, candidate)
    return candidate


def verify(stock_sfl: bytes, candidate_sfl: bytes) -> None:
    """Independently rebuild the expected flat image and compare everything."""
    original = _stock(stock_sfl)
    candidate = decode(candidate_sfl)
    hooks = hook_replacements()
    _validate_hooks(hooks)
    expected = bytearray(original.data)
    expected[CODE_ADDRESS:CODE_ADDRESS + len(PATCH)] = PATCH
    for address, old, new in [*hooks, *edits()]:
        if bytes(expected[address:address + len(old)]) != old:
            raise ValueError(f"stock bytes at {address:#x} differ from the hook's expectation")
        expected[address:address + len(new)] = new
    if (candidate.data != bytes(expected)
            or candidate.entry != original.entry
            or candidate.checksum != original.checksum + _checksum_delta(hooks)
            or sorted((a, s) for _, a, s in candidate.mapping)
            != sorted([(a, s) for _, a, s in original.mapping] + _added_ranges())):
        raise ValueError("candidate differs outside the MAIN AF hooks and added S-records")
    changed = {i for i, (a, b) in enumerate(zip(original.data, candidate.data)) if a != b}
    allowed = {CODE_ADDRESS + i for i, v in enumerate(PATCH) if v != 0xFF}
    for address, old, new in [*hooks, *edits()]:
        allowed.update(address + i for i, (a, b) in enumerate(zip(old, new)) if a != b)
    if changed != allowed:
        raise ValueError("unexpected changed byte set")


def disassemble() -> str:
    if not OBJDUMP.is_file():
        raise FileNotFoundError(f"GNU objdump not found: {OBJDUMP}")
    with TemporaryDirectory(prefix="main_af_") as temp_dir:
        temp = Path(temp_dir) / "af.bin"
        temp.write_bytes(PATCH)
        result = subprocess.run(
            [str(OBJDUMP), "-D", "-b", "binary", "-m", "h8300sx",
             f"--adjust-vma=0x{CODE_ADDRESS:x}", str(temp)],
            check=True, capture_output=True, text=True,
        )
    return result.stdout


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock_zip", type=Path, nargs="?")
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--build", type=Path, metavar="NEW_SFL")
    action.add_argument("--verify", type=Path, metavar="CANDIDATE_SFL")
    action.add_argument("--disassemble", action="store_true")
    parser.add_argument("--rx-only", action="store_true", help="diagnostic image: receive and bank AF frames, never send 0x72")
    action.add_argument("--assemble", action="store_true", help="regenerate tools/main_af_code.py")
    args = parser.parse_args()
    if args.rx_only:
        use_rx_only()
    try:
        if args.assemble:
            code, symbols = assemble()
            (ROOT / "tools/main_af_code.py").write_text(
                '"""Assembled and linked tools/main_af_metrics.asm (regenerate with --assemble)."""\n\n'
                f"PATCH = bytes.fromhex(\n    \"{code.hex()}\"\n)\nSYMBOLS = {symbols!r}\n", encoding="utf-8")
            print(f"{len(code)} bytes; SHA-256 {sha256(code).hexdigest()}; symbols {symbols}")
            return 0
        if args.disassemble:
            print(disassemble(), end="")
            return 0
        if args.stock_zip is None:
            parser.error("stock_zip is required")
        with ZipFile(args.stock_zip) as archive:
            sfl = select(archive, MAIN_MEMBER)
        if args.build:
            candidate = build(sfl)
            with args.build.open("xb") as output:
                output.write(candidate)
        else:
            candidate = args.verify.read_bytes()
            verify(sfl, candidate)
        print(f"SFL SHA-256 {sha256(candidate).hexdigest()}")
        print(f"added code {len(PATCH)} bytes at 0x{CODE_ADDRESS:05X}")
        print(f"version string {VERSION_PATCH[2].decode()} at 0x{VERSION_PATCH[0]:05X}")
        print("verified: image differs only by the two hooks, the version string, the scope span limits, the tune call and keys, and the added S3 records")
    except (OSError, ValueError, BadZipFile, subprocess.CalledProcessError) as error:
        parser.exit(2, f"ERROR: {error}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
