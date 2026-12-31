"""Overlay SP9TKN's SCOPE SPECTRUM GAIN and PROGRESSIVE DIAL (GPL-3.0, third_party/sp9tkn-spectrum-gain) on the AF-FFT MAIN/TFT images.

MAIN: the vendored builder runs on the flat image of our MAIN candidate with its code moved behind our
added code (the original base 0x3D810 collides with ours at 0x3D820..).  TFT: its two stubs go into the
zero-filled area behind our TFT code and are chained behind our RF-scope column hook (the literal
0x0C0159E0 in tft_af_link.s), because both patches hook the same call.  Nothing is written to a radio.
"""

import importlib
import re
import struct
import sys
from pathlib import Path

from . import main_af_metrics as am
from .main import decode, recover_key
from . import af_version
from .tft_af_patch import CODE, CODE_LIMIT

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "third_party" / "sp9tkn-spectrum-gain" / "tools"
TFT_BASE = 0x0C000000
VERSION_AT = am.VERSION_PATCH[0]
STOCK_COLUMN = 0x0C0159E0
# Zero-filled TFT area (unused waterfall LMA, up to 0x269399) behind the SWR points (0x268000..0x2681FF).
TFT_GAIN_STUB = 0x0C268200      # value scaling, replaces the three get(33) calls
TFT_NUMBER_STUB = 0x0C268300    # draws the gain number after the stock column writer
TFT_NUMBER_STATE = 0x0C268500   # 8 bytes of scratch (character buffer)


def _vendor():
    sys.path.insert(0, str(VENDOR))
    try:
        return [importlib.import_module(name) for name in ("build_test", "build_test08", "build_test09", "build_test10", "build_test12")]
    finally:
        sys.path.remove(str(VENDOR))


def handler_base():
    return (am.CODE_ADDRESS + len(am.PATCH) + 15) & ~15


def _runs(before, after):
    start = None
    for i, (a, c) in enumerate(zip(before, after)):
        if a != c and start is None:
            start = i
        elif a == c and start is not None:
            yield start, i
            start = None
    if start is not None:
        yield start, len(before)


def build_main(sfl):
    """sfl: our MAIN candidate (tools.main_af_metrics.build).  Returns the SFL with SP9TKN's code added."""
    b, b8, _, b10, b12 = _vendor()
    image = decode(sfl)
    flat = bytearray(image.data)
    base = handler_base()
    if flat[base:base + 0x800] != b"\xff" * 0x800:
        raise ValueError("SP9TKN code destination is not erased")
    b.HANDLER_BASE = base
    top, handlers, _ = b.build_main(flat)
    top, *_ = b8.add_stubs(flat, top, handlers)
    top, _ = b10.add_tx(flat, top, handlers)
    top, _ = b12.add_progressive(flat, top, handlers, fm=True, fast=True)  # the variant upstream uses
    if top >= 0x40000:
        raise ValueError("SP9TKN code does not fit the MAIN image")
    if flat[VERSION_AT:VERSION_AT + 6] != af_version.screen(af_version.CODE).encode("ascii"):
        raise ValueError("unexpected MAIN version string")
    flat[VERSION_AT:VERSION_AT + 6] = af_version.screen(af_version.variant("G")).encode("ascii")

    header, _, records = am._decoded_records(sfl)
    for start, end in _runs(image.data, flat):
        if start >= base:
            break
        am._patch_bytes(records, start, image.data[start:end], bytes(flat[start:end]))
    added = [am._s3_record(a, bytes(flat[a:min(a + am.CHUNK, top)])) for a in range(base, top, am.CHUNK)]
    records = records[:-1] + added + records[-1:]
    checksum = sum(flat) & 0xFFFFFFFF
    header, count = re.subn(rb"(\[CHECK SUM\]\s+)[0-9A-F]{8}",
                               lambda m: m.group(1) + f"{checksum:08X}".encode("ascii"), header)
    if count != 1:
        raise ValueError("could not update the SFL image checksum field")
    result = am._encode_records(header, records, recover_key(sfl))
    check = decode(result)
    if check.data != bytes(flat) or check.entry != image.entry or check.checksum != checksum:
        raise ValueError("SP9TKN MAIN overlay does not decode to the expected image")
    return result


def main():
    import argparse
    from zipfile import ZipFile

    from .main import MAIN_MEMBER, select

    parser = argparse.ArgumentParser(description="write the AF images with SP9TKN's RF scope gain and progressive dial added (offline files only)")
    parser.add_argument("--main-zip", type=Path, required=True, help="official FT-991A_MAIN_V0207.zip")
    parser.add_argument("--tft", type=Path, required=True, help="TFT AF image from tools.tft_af_patch (TFT_AF_V1XYZ.bin)")
    parser.add_argument("--out", type=Path, required=True, help="new directory")
    args = parser.parse_args()
    with ZipFile(args.main_zip) as archive:
        sfl = select(archive, MAIN_MEMBER)
    args.out.mkdir(parents=True)
    (args.out / f"AH067_V{af_version.variant('G')}.SFL").write_bytes(build_main(am.build(sfl)))
    tft = args.tft.read_bytes()
    (args.out / f"TFT_AF_V{af_version.variant('G')}.bin").write_bytes(build_tft(tft))
    print(*sorted(p.name for p in args.out.iterdir()))


def build_tft(tft):
    """tft: our TFT candidate (tools.tft_af_patch.build).  Returns the image with SP9TKN's two stubs chained in."""
    b, _, b9, b10, _ = _vendor()
    d = bytearray(tft)
    b.TFT_STUB, b9.STUB, b9.STATE = TFT_GAIN_STUB, TFT_NUMBER_STUB, TFT_NUMBER_STATE

    gain = b.sh_stub()
    font = bytes(x for g in b9.FONT for x in g)
    number = b10.stub(TFT_NUMBER_STUB + len(b10.stub(0))) + font
    if TFT_GAIN_STUB + len(gain) > TFT_NUMBER_STUB or TFT_NUMBER_STUB + len(number) > TFT_NUMBER_STATE:
        raise ValueError("SP9TKN TFT stubs overlap")
    for address, blob in ((TFT_GAIN_STUB, gain), (TFT_NUMBER_STUB, number), (TFT_NUMBER_STATE, bytes(8))):
        o = address - TFT_BASE
        if any(d[o:o + len(blob)]):
            raise ValueError(f"TFT area at {address:#x} is not zero-filled")
    o = TFT_GAIN_STUB - TFT_BASE
    d[o:o + len(gain)] = gain
    o = TFT_NUMBER_STUB - TFT_BASE
    d[o:o + len(number)] = number

    for literal in b.TFT_LITS:
        o = literal - TFT_BASE
        if struct.unpack(">I", d[o:o + 4])[0] != b.TFT_GET:
            raise ValueError(f"unexpected get(33) call literal at {literal:#x}")
        d[o:o + 4] = struct.pack(">I", TFT_GAIN_STUB)
    needle = struct.pack(">I", STOCK_COLUMN)
    hits = [o for o in range(CODE, CODE_LIMIT, 4) if d[o:o + 4] == needle]
    if len(hits) != 1:
        raise ValueError(f"expected one RF-scope column literal in the AF core, found {len(hits)}")
    d[hits[0]:hits[0] + 4] = struct.pack(">I", TFT_NUMBER_STUB)
    if len(d) != len(tft):
        raise ValueError("TFT image length changed")
    return bytes(d)


if __name__ == "__main__":
    main()
