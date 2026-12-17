"""Validate and recover FT-991A MAIN V02.07 SFL images for offline analysis."""

import argparse
from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
from itertools import groupby
import json
from pathlib import Path
import re
from zipfile import ZipFile

IMAGE_SIZE = 0x60000
KEY_PERIOD = 43
MAIN_MEMBER = "AH067_V0207.SFL"
ADDRESS_WIDTH = {b"0": 2, b"1": 2, b"2": 3, b"3": 4, b"7": 4, b"8": 3, b"9": 2}


@dataclass(frozen=True)
class Image:
    data: bytes
    entry: int
    checksum: int
    counts: dict
    mapping: list


def recover_key(sfl):
    """The per-byte shift table of an SFL, taken from the file itself (nothing of it is stored in this source).

    Every record after the first begins with 'S' and the phase runs on across lines, so the first byte of each line
    gives the table entry at that phase."""
    _, _, encoded = sfl.partition(b"\r\n\r\n")
    lines = encoded[:-2].split(b"\r\n")
    key = [None] * KEY_PERIOD
    phase = len(lines[0]) - 2
    for line in lines[1:]:
        if not line:
            raise ValueError("empty SFL record line")
        value, slot = (line[0] - ord("S")) & 0xFF, phase % KEY_PERIOD
        if key[slot] not in (None, value):
            raise ValueError("SFL key is inconsistent")
        key[slot] = value
        phase += len(line)
    if None in key:
        raise ValueError("SFL too short to recover its key")
    return bytes(key)


def shift(line, phase, direction, key):
    return bytes((byte + direction * key[(phase + index) % len(key)]) & 0xFF
                 for index, byte in enumerate(line))


def decode(sfl, key=None):
    header, separator, encoded = sfl.partition(b"\r\n\r\n")
    key = key or recover_key(sfl)
    checksum_field = re.search(rb"\[CHECK SUM\]\s+([0-9A-F]{8})\(00000-5FFFF\)", header)
    if not separator or not checksum_field or not encoded.endswith(b"\r\n"):
        raise ValueError("invalid SFL header or line endings")
    checksum = int(checksum_field[1], 16)
    layout = bytearray(IMAGE_SIZE)
    data = bytearray(b"\xff" * IMAGE_SIZE)
    counts = Counter()
    mapping = []
    entry = None
    phase = 0
    offset = len(header) + len(separator)
    for index, line in enumerate(encoded[:-2].split(b"\r\n")):
        record_offset = offset
        offset += len(line) + 2
        if index == 0 and not line.startswith(b"VS"):
            raise ValueError("missing VS header record")
        if entry is not None:
            raise ValueError("record after end")
        prefix = b"S0" if index == 0 else b""
        tail = line[len(prefix):]
        decoded = shift(tail, phase, -1, key)
        if shift(decoded, phase, 1, key) != tail:
            raise ValueError("SFL round trip differs")
        phase += len(tail)
        record = prefix + decoded
        kind = record[1:2]
        width = ADDRESS_WIDTH.get(kind)
        if (not width or not re.fullmatch(rb"S[0-9][0-9A-F]+", record)
                or (len(record) - 2) % 2 or (kind == b"0") != (index == 0)):
            raise ValueError(f"invalid S-record at {record_offset:#x}")
        fields = bytes.fromhex(record[2:].decode("ascii"))
        if len(fields) < width + 2 or fields[0] != len(fields) - 1:
            raise ValueError(f"invalid S-record length at {record_offset:#x}")
        if sum(fields) & 0xFF != 0xFF:
            raise ValueError(f"S-record checksum mismatch at {record_offset:#x}")
        address = int.from_bytes(fields[1:1 + width], "big")
        payload = fields[1 + width:-1]
        counts["S" + kind.decode("ascii")] += 1
        if kind in (b"1", b"2", b"3"):
            end = address + len(payload)
            if not payload or end > IMAGE_SIZE:
                raise ValueError(f"invalid data range at {record_offset:#x}")
            if any(layout[address:end]):
                raise ValueError(f"overlapping data record at {record_offset:#x}")
            layout[address:end] = b"\x01" * len(payload)
            data[address:end] = payload
            mapping.append((record_offset + 4 + 2 * width, address, len(payload)))
        elif kind != b"0":
            if payload or address >= IMAGE_SIZE:
                raise ValueError(f"invalid entry record at {record_offset:#x}")
            entry = address
    if not mapping or entry is None or not layout[entry]:
        raise ValueError("missing data or unmapped entry")
    if sum(data) != checksum:
        raise ValueError("SFL image checksum mismatch")
    return Image(bytes(data), entry, checksum, dict(counts), mapping)


def runs(offsets):
    grouped = groupby(enumerate(offsets), key=lambda item: item[1] - item[0])
    ranges = []
    for _, group in grouped:
        _, start = next(group)
        ranges.append([start, start + sum(1 for _ in group)])
    return ranges


def differences(before, after):
    if len(before) != len(after):
        raise ValueError("input lengths differ")
    offsets = [i for i, (lhs, rhs) in enumerate(zip(before, after)) if lhs != rhs]
    return {"bytes": len(offsets), "ranges_inclusive": runs(offsets)}


def select(archive, name, folder=None):
    suffix = f"/{folder}/{name}" if folder else f"/{name}"
    matches = [item for item in archive.infolist() if item.filename.endswith(suffix)]
    if len(matches) != 1:
        raise ValueError(f"expected exactly one ZIP member ending with {suffix}")
    return archive.read(matches[0])


def compare(stock_path, custom_path):
    with ZipFile(stock_path) as archive:
        stock = select(archive, MAIN_MEMBER)
        updater = select(archive, "YFSW024.exe")
    with ZipFile(custom_path) as archive:
        custom = select(archive, MAIN_MEMBER, "CUSTOM")
        rollback = select(archive, MAIN_MEMBER, "STOCK_ROLLBACK")
    original = decode(stock)
    modified = decode(custom)
    decode(rollback)
    ranges = sorted((address, length) for _, address, length in original.mapping)
    occupied = (offset for address, length in ranges for offset in range(address, address + length))
    reset_vector = int.from_bytes(original.data[:4], "big")
    summary = {
        "stock_rollback_byte_identical": stock == rollback,
        "updater_shift_table_offset": updater.find(recover_key(stock)),
        "stock_image_sha256": sha256(original.data).hexdigest(),
        "custom_image_sha256": sha256(modified.data).hexdigest(),
        "stock_image_checksum": original.checksum,
        "custom_image_checksum": modified.checksum,
        "stock_record_counts": original.counts,
        "custom_record_counts": modified.counts,
        "stock_bytes_in_records": sum(length for _, length in ranges),
        "stock_record_address_ranges_inclusive": runs(occupied),
        "same_record_layout": original.mapping == modified.mapping,
        "srecord_entry": original.entry,
        "reset_vector_big_endian": reset_vector,
        "sfl_diff": differences(stock, custom),
        "image_diff": differences(original.data, modified.data),
    }
    return original, summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stock", type=Path, default=Path("FT-991A_MAIN_V0207.zip"))
    parser.add_argument("--custom", type=Path, default=Path("YaesuFT991ACUSTOM.zip"))
    parser.add_argument("--output", type=Path, required=True,
                        help="new directory for stock analysis image, map and comparison")
    args = parser.parse_args()
    original, summary = compare(args.stock, args.custom)
    args.output.mkdir(parents=True)
    (args.output / "stock.bin").write_bytes(original.data)
    lines = ["sfl_payload_ascii_offset,load_address,length"]
    lines.extend(f"0x{offset:X},0x{address:X},{length}"
                 for offset, address, length in original.mapping)
    (args.output / "stock-map.csv").write_text("\n".join(lines) + "\n", encoding="ascii")
    (args.output / "comparison.json").write_text(json.dumps(summary, indent=2) + "\n",
                                                encoding="ascii")


if __name__ == "__main__":
    main()
