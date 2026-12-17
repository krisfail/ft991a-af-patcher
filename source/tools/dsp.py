#!/usr/bin/env python3
"""Compare FT-991A DSP DAT payloads stored in the supplied ZIP archives."""

import argparse
import hashlib
import json
from pathlib import Path
import struct
import zipfile


STOCK_MEMBER = "FT-991A_FW-DSP_V0112/AH067_V0112.dat"
CUSTOM_MEMBER = "FT991A_DSP_V0112_DNR_NEWGEN_BACKPORT/CUSTOM/AH067_V0112.dat"
HEADER_SIZE = 12
FLAT_MEMORY_START = 0x11800000
FLAT_MEMORY_END = 0x11840000


def read_member(archive, member):
    with zipfile.ZipFile(archive) as source:
        return source.read(member)


def parse_image(image):
    if len(image) < HEADER_SIZE + 4:
        raise ValueError("DSP image is shorter than its header and terminator")
    declared_size, checksum, entrypoint = struct.unpack_from("<III", image)
    if declared_size != len(image):
        raise ValueError("declared DSP image size does not match file length")
    if checksum != sum(image[8:]):
        raise ValueError("DSP payload additive checksum does not match")

    sections = []
    offset = HEADER_SIZE
    while True:
        if offset + 4 > len(image):
            raise ValueError("DSP section table has no zero-size terminator")
        size = struct.unpack_from("<I", image, offset)[0]
        if size == 0:
            if offset + 4 != len(image):
                raise ValueError("unexpected bytes after DSP section terminator")
            break
        if offset + 8 > len(image):
            raise ValueError("truncated DSP section header")
        address = struct.unpack_from("<I", image, offset + 4)[0]
        data_offset = offset + 8
        data_end = data_offset + size
        next_offset = data_end + (-size % 4)
        if next_offset > len(image):
            raise ValueError("DSP section data extends beyond file length")
        address_end = address + size
        if address_end > 0x100000000:
            raise ValueError("DSP section address overflows 32 bits")
        if any(address < s["address_end"] and s["address"] < address_end for s in sections):
            raise ValueError("DSP sections overlap in memory")
        sections.append({
            "header_offset": offset,
            "file_offset": data_offset,
            "size": size,
            "address": address,
            "address_end": address_end,
        })
        offset = next_offset

    if not any(s["address"] <= entrypoint < s["address_end"] for s in sections):
        raise ValueError("DSP entrypoint is outside all sections")
    return {"size": declared_size, "checksum": checksum, "entrypoint": entrypoint,
            "sections": sections}


def compare(stock, custom):
    if len(stock) != len(custom):
        raise ValueError("DSP images have different lengths")
    stock_image = parse_image(stock)
    custom_image = parse_image(custom)
    if (stock_image["entrypoint"] != custom_image["entrypoint"] or
            stock_image["sections"] != custom_image["sections"]):
        raise ValueError("stock and custom DSP section layouts differ")
    differences = [i for i, (left, right) in enumerate(zip(stock, custom)) if left != right]
    words = []
    for offset in sorted({i & ~3 for i in differences if i >= HEADER_SIZE}):
        before = stock[offset:offset + 4]
        after = custom[offset:offset + 4]
        section = next(s for s in stock_image["sections"]
                       if s["file_offset"] <= offset and offset < s["file_offset"] + s["size"])
        if offset + 4 > section["file_offset"] + section["size"]:
            raise ValueError("changed bytes form an incomplete 4-byte word")
        words.append({
            "file_offset": offset,
            "dsp_address": section["address"] + offset - section["file_offset"],
            "stock_hex": before.hex().upper(),
            "custom_hex": after.hex().upper(),
            "stock_float_le": struct.unpack("<f", before)[0],
            "custom_float_le": struct.unpack("<f", after)[0],
        })
    return {
        "size": len(stock),
        "header": {
            "declared_size": stock_image["size"],
            "checksum": stock_image["checksum"],
            "entrypoint": stock_image["entrypoint"],
            "sections": stock_image["sections"],
        },
        "custom_header": {
            "declared_size": custom_image["size"],
            "checksum": custom_image["checksum"],
            "entrypoint": custom_image["entrypoint"],
            "sections": custom_image["sections"],
        },
        "header_changed_offsets": [i for i in differences if i < HEADER_SIZE],
        "changed_payload_bytes": sum(i >= HEADER_SIZE for i in differences),
        "stock_sha256": hashlib.sha256(stock).hexdigest(),
        "custom_sha256": hashlib.sha256(custom).hexdigest(),
        "changed_bytes": len(differences),
        "changed_words": words,
    }


def flat_memory(image):
    parsed = parse_image(image)
    base = min(section["address"] for section in parsed["sections"])
    limit = max(section["address_end"] for section in parsed["sections"])
    if base < FLAT_MEMORY_START or limit > FLAT_MEMORY_END:
        raise ValueError("DSP image sections exceed the supported 0x11800000-0x11840000 memory window")
    memory = bytearray(b"\xff") * (limit - base)
    for section in parsed["sections"]:
        start = section["file_offset"]
        target = section["address"] - base
        memory[target:target + section["size"]] = image[start:start + section["size"]]
    return base, bytes(memory)


def write_flat_memory(image, output):
    base, memory = flat_memory(image)
    with Path(output).open("xb") as target:
        target.write(memory)
    return base, len(memory)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock_zip")
    parser.add_argument("custom_zip")
    parser.add_argument("--stock-member", default=STOCK_MEMBER)
    parser.add_argument("--custom-member", default=CUSTOM_MEMBER)
    parser.add_argument("--output", help="write stock sections as a 0xFF-padded flat memory image")
    args = parser.parse_args()
    stock = read_member(args.stock_zip, args.stock_member)
    custom = read_member(args.custom_zip, args.custom_member)
    report = compare(stock, custom)
    if args.output:
        base, size = write_flat_memory(stock, args.output)
        report["flat_memory"] = {"path": args.output, "base_address": base, "size": size}
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
