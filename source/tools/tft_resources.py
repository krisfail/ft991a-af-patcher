"""List or extract the TFT image's indexed resource payloads."""

from __future__ import annotations

import argparse
import csv
import hashlib
import struct
import sys
from collections import Counter
from dataclasses import dataclass
from pathlib import Path


IMAGE_BASE = 0x0C000000
RESOURCE_TABLE = 0x0C0F34F8
RESOURCE_COUNT = 0x368
TFT_SHA256 = "7df2119ce0d9b9074b1a0720bc20bf6f0189696884b2a8cc069fdf5104582fd4"
HEADER = struct.Struct(">HHHHHHII")


@dataclass(frozen=True)
class Resource:
    resource_id: int
    descriptor_address: int
    word0: int
    width: int
    height: int
    word6: int
    word8: int
    word10: int
    payload_length: int
    payload_address: int

    @property
    def has_payload(self) -> bool:
        return self.payload_length > 0


def parse_resources(
    image: bytes,
    *,
    base_address: int = IMAGE_BASE,
    table_address: int = RESOURCE_TABLE,
    count: int = RESOURCE_COUNT,
) -> list[Resource]:
    """Parse the observed big-endian index and 20-byte resource descriptors.

    The word meanings other than width/height, length, and payload pointer are
    intentionally left unlabeled. A zero index entry is skipped. A descriptor
    with both a zero length and zero payload pointer is retained as empty.
    """
    if count < 0:
        raise ValueError("resource count must not be negative")

    def file_offset(address: int, length: int, what: str) -> int:
        offset = address - base_address
        if offset < 0 or length < 0 or offset + length > len(image):
            raise ValueError(f"{what} is outside image: address=0x{address:08x}, length={length}")
        return offset

    table_offset = file_offset(table_address, count * 4, "resource index")
    resources: list[Resource] = []
    for resource_id in range(count):
        descriptor_address = struct.unpack_from(">I", image, table_offset + resource_id * 4)[0]
        if descriptor_address == 0:
            continue
        descriptor_offset = file_offset(descriptor_address, HEADER.size, f"descriptor {resource_id:#x}")
        word0, width, height, word6, word8, word10, payload_length, payload_address = HEADER.unpack_from(
            image, descriptor_offset
        )
        if payload_length == 0 and payload_address == 0:
            pass
        else:
            file_offset(payload_address, payload_length, f"payload {resource_id:#x}")
        resources.append(
            Resource(
                resource_id,
                descriptor_address,
                word0,
                width,
                height,
                word6,
                word8,
                word10,
                payload_length,
                payload_address,
            )
        )
    return resources


def payload_bytes(image: bytes, resource: Resource, *, base_address: int = IMAGE_BASE) -> bytes:
    if not resource.has_payload:
        return b""
    offset = resource.payload_address - base_address
    end = offset + resource.payload_length
    if offset < 0 or end > len(image):
        raise ValueError(f"payload {resource.resource_id:#x} is outside image")
    return image[offset:end]


def decode_pixels(resource: Resource, payload: bytes) -> bytes:
    """Return the stored 16-bit color words in row order, big endian."""
    width, height = resource.width, resource.height
    size = width * height * 2
    if width < 1 or height < 1 or len(payload) != resource.payload_length:
        raise ValueError("invalid resource dimensions or payload length")
    if resource.word0 in (3, 12) and size == len(payload):
        return payload
    if resource.word0 not in (1, 10, 26) or 2 * height >= len(payload):
        raise ValueError("unsupported resource encoding or truncated row table")

    row_starts = struct.unpack_from(f">{height}H", payload)
    row_ends = (*row_starts[1:], len(payload))
    if row_starts[0] != 2 * height or any(a >= b for a, b in zip(row_starts, row_ends)):
        raise ValueError("invalid resource row offsets")

    pixels = bytearray()
    for row, (start, end) in enumerate(zip(row_starts, row_ends)):
        count = 0
        while start < end and payload[start]:
            tag = payload[start]
            run = tag & 0x7F
            repeated = bool(tag & 0x80)
            stop = start + 1 + 2 * (1 if repeated else run)
            if not run or stop >= end or count + run > width:
                raise ValueError(f"invalid resource packet in row {row}")
            words = payload[start + 1:stop]
            pixels.extend(words * run if repeated else words)
            count += run
            start = stop
        if count != width or start + 1 != end or payload[start] != 0:
            raise ValueError(f"invalid resource terminator or width in row {row}")
    return bytes(pixels)


def verify_image(path: Path, expected_sha256: str = TFT_SHA256) -> bytes:
    image = path.read_bytes()
    actual = hashlib.sha256(image).hexdigest()
    if actual.lower() != expected_sha256.lower():
        raise ValueError(f"firmware SHA-256 mismatch: {actual}")
    return image


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("--sha256", default=TFT_SHA256, help="expected firmware SHA-256")
    parser.add_argument("--table", type=lambda value: int(value, 0), default=RESOURCE_TABLE)
    parser.add_argument("--count", type=lambda value: int(value, 0), default=RESOURCE_COUNT)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--list", action="store_true", help="list resource descriptors (default)")
    action.add_argument("--verify-pixels", action="store_true", help="validate all nonempty pixel payloads")
    action.add_argument("--extract", type=lambda value: int(value, 0), metavar="ID")
    action.add_argument("--decode", type=lambda value: int(value, 0), metavar="ID",
                        help="decode to big-endian 16-bit color words")
    parser.add_argument("--output", type=Path, help="new destination path for extraction or decoding")
    args = parser.parse_args()
    resource_id = args.extract if args.extract is not None else args.decode

    try:
        if (resource_id is None) != (args.output is None):
            parser.error("--output is required with --extract or --decode only")
        image = verify_image(args.image, args.sha256)
        resources = parse_resources(image, table_address=args.table, count=args.count)
        if resource_id is not None:
            resource = next((item for item in resources if item.resource_id == resource_id), None)
            if resource is None:
                raise ValueError(f"resource ID not present: {resource_id:#x}")
            payload = payload_bytes(image, resource)
            if args.decode is not None:
                payload = decode_pixels(resource, payload)
            with args.output.open("xb") as sink:
                sink.write(payload)
            print(f"id=0x{resource_id:03x} bytes={len(payload)} sha256={hashlib.sha256(payload).hexdigest()} {args.output}")
            return 0
        if args.verify_pixels:
            counts = Counter()
            for resource in resources:
                if resource.has_payload:
                    try:
                        decode_pixels(resource, payload_bytes(image, resource))
                    except ValueError as error:
                        raise ValueError(f"resource {resource.resource_id:#x}: {error}") from error
                    counts[resource.word0] += 1
            print(f"Validated {sum(counts.values())} pixel payloads: {dict(sorted(counts.items()))}")
            return 0

        writer = csv.writer(sys.stdout, lineterminator="\n")
        writer.writerow(("id", "descriptor", "word0", "width", "height", "word6", "word8", "word10", "payload_length", "payload_address"))
        for resource in resources:
            writer.writerow(
                (
                    f"0x{resource.resource_id:03x}",
                    f"0x{resource.descriptor_address:08x}",
                    f"0x{resource.word0:04x}",
                    resource.width,
                    resource.height,
                    f"0x{resource.word6:04x}",
                    f"0x{resource.word8:04x}",
                    f"0x{resource.word10:04x}",
                    resource.payload_length,
                    f"0x{resource.payload_address:08x}",
                )
            )
        return 0
    except (OSError, ValueError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
