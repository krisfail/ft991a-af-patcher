"""Build and verify EDSP AF test images using the stock 01.12 DAT layout."""

import struct
from hashlib import sha256

from .af_version import HIGH
from .dsp import parse_image


STOCK_SHA256 = "56e9440031339a0d05711ce19a93df6eacc479592734be6da40e925d503dc2c5"
HOOK_TARGETS = {0x118092B8: 0x11810D38, 0x1180EC70: 0x1180F2E0, 0x1180EC90: 0x1180F2E0, 0x11815040: 0x1180EB20}
# WG5EEK unofficial DNR coefficient patch (9 IEEE-754 float32 words: dsp_address -> (stock_u32, custom_u32)).
DNR_PATCH_WORDS = {
    0x1181E8AC: (0x3F7F41F2, 0x3F7FEF9E),  # Bank A[1]: 0.99710 -> 0.99975
    0x1181E8B4: (0x3F7F41F2, 0x3F7FE910),  # Bank A[3]: 0.99710 -> 0.99965
    0x1181E8B8: (0x3F7EB852, 0x3F7FE5C9),  # Bank A[4]: 0.99500 -> 0.99960
    0x1181E8BC: (0x3F7EF9DB, 0x3F7FE282),  # Bank A[5]: 0.99600 -> 0.99955
    0x1181E8C4: (0x3F7F3B64, 0x3F7FDBF5),  # Bank A[7]: 0.99700 -> 0.99945
    0x1181E8C8: (0x3F7F5C29, 0x3F7FD8AE),  # Bank A[8]: 0.99750 -> 0.99940
    0x1181E8F4: (0x3F51EB85, 0x3F6B851F),  # Bank B[1]: 0.82 -> 0.92
    0x1181E8FC: (0x3F28F5C2, 0x3F51EB85),  # Bank B[3]: 0.66 -> 0.82
    0x1181E900: (0x3F1EB851, 0x3F451EB8),  # Bank B[4]: 0.62 -> 0.77
}
L2_START = 0x11800000
L2_END = 0x11840000
NOP = bytes(4)
# Version response, 12 then 1.  The first number is replaced by af_version (hook at 0x1180EC90).  The second is
# `mvk .L1 1,a4` (compact 16-bit, 0x2626): signed cst5 = bits 11..12 (high) and 13..15 (low), so 15 at most.
VERSION_ADDRESS = 0x1180EC96
VERSION_STOCK_WORD = 0x2626
VERSION_WORD = (VERSION_STOCK_WORD & 0x07FF) | ((HIGH >> 3) << 11) | ((HIGH & 7) << 13)


def _version_offset(info):
    section = next(row for row in info["sections"] if row["address"] <= VERSION_ADDRESS < row["address_end"])
    return section["file_offset"] + VERSION_ADDRESS - section["address"]


def _call_to(word, location, target):
    # C674x CALLP uses a signed word displacement from the 32-byte fetch packet.
    displacement = target - (location & ~31)
    if displacement % 4 or not -(1 << 22) <= displacement < 1 << 22:
        raise ValueError("DSP AF CALLP target is unaligned or unreachable")
    mask = 0x1FFFFF << 7
    return (word & ~mask) | ((displacement // 4 & 0x1FFFFF) << 7)


def _call_target(word, location):
    field = (word >> 7) & 0x1FFFFF
    displacement = (field ^ 0x100000) - 0x100000
    return (location & ~31) + 4 * displacement


def build(stock, code_address, code, entries, state_address, state_size, dnr_patch=False):
    """Add one executable section and zeroed state, then redirect the CALLP sites."""
    if sha256(stock).hexdigest() != STOCK_SHA256:
        raise ValueError("expected stock EDSP 01.12 SHA-256")
    stock_info = parse_image(stock)
    if set(entries) != set(HOOK_TARGETS):
        raise ValueError("expected the capture, stock reply, version and UART service entry points")
    if code_address % 32 or not code or len(code) % 4 or state_address % 4 or state_size <= 0:
        raise ValueError("unaligned or empty DSP AF section")
    state_limit = state_address + state_size
    code_limit = code_address + len(code)
    intervals = [(code_address, code_limit), (state_address, state_limit)]
    for start, end in intervals:
        if not L2_START <= start < end <= L2_END:
            raise ValueError("DSP AF section is outside L2 SRAM")
        if any(start < row["address_end"] and row["address"] < end for row in stock_info["sections"]):
            raise ValueError("DSP AF section intersects stock loaded data")
    if code_address < state_limit and state_address < code_limit:
        raise ValueError("DSP AF code and state intersect")

    result = bytearray(stock[:-4])
    for address, original in HOOK_TARGETS.items():
        target = entries[address]
        if not code_address <= target <= code_limit - 4:
            raise ValueError("DSP AF entry point is outside injected code")
        section = next(row for row in stock_info["sections"] if row["address"] <= address < row["address_end"])
        offset = section["file_offset"] + address - section["address"]
        word = struct.unpack_from("<I", stock, offset)[0]
        if _call_target(word, address) != original:
            raise ValueError(f"stock CALLP does not match at {address:#x}")
        struct.pack_into("<I", result, offset, _call_to(word, address, target))

    offset = _version_offset(stock_info)
    if struct.unpack_from("<H", stock, offset)[0] != VERSION_STOCK_WORD:
        raise ValueError("stock EDSP version immediate does not match")
    struct.pack_into("<H", result, offset, VERSION_WORD)

    if dnr_patch:
        for address, (expected, patched_word) in DNR_PATCH_WORDS.items():
            section = next(row for row in stock_info["sections"] if row["address"] <= address < row["address_end"])
            off = section["file_offset"] + address - section["address"]
            if struct.unpack_from("<I", stock, off)[0] != expected:
                raise ValueError(f"stock DNR coefficient does not match at {address:#x}")
            struct.pack_into("<I", result, off, patched_word)

    result.extend(struct.pack("<II", len(code), code_address))
    result.extend(code)
    result.extend(struct.pack("<II", state_size, state_address))
    result.extend(bytes(state_size + (-state_size % 4)))
    result.extend(NOP)
    struct.pack_into("<II", result, 0, len(result), sum(result[8:]))
    parse_image(result)
    return bytes(result)


def verify(stock, candidate, code_address, code, entries, state_address, state_size, dnr_patch=False):
    """Check the new image against the map, section contents, and original code."""
    source = parse_image(stock)
    patched = parse_image(candidate)
    section_count = len(source["sections"])
    if (patched["entrypoint"] != source["entrypoint"] or
            len(patched["sections"]) != section_count + 2 or
            patched["sections"][:section_count] != source["sections"]):
        raise ValueError("unexpected DAT image structure")

    for section, address, expected in zip(patched["sections"][section_count:],
                                          (code_address, state_address), (code, bytes(state_size))):
        offset = section["file_offset"]
        end = offset + section["size"]
        if section["address"] != address or candidate[offset:end] != expected or any(candidate[end:end + (-end % 4)]):
            raise ValueError("DSP AF section address, contents, or padding do not match")

    restored = bytearray(candidate[8:len(stock) - 4])
    for address, original in HOOK_TARGETS.items():
        section = next(row for row in source["sections"] if row["address"] <= address < row["address_end"])
        offset = section["file_offset"] + address - section["address"]
        old_word = struct.unpack_from("<I", stock, offset)[0]
        new_word = struct.unpack_from("<I", candidate, offset)[0]
        opcode_mask = 0xF000007F
        if (old_word & opcode_mask != new_word & opcode_mask or
                _call_target(old_word, address) != original or
                _call_target(new_word, address) != entries[address]):
            raise ValueError(f"DSP AF CALLP does not match at {address:#x}")
        struct.pack_into("<I", restored, offset - 8, old_word)
    version = _version_offset(source)
    if struct.unpack_from("<H", candidate, version)[0] != VERSION_WORD:
        raise ValueError("EDSP version immediate was not changed as expected")
    struct.pack_into("<H", restored, version - 8, VERSION_STOCK_WORD)
    if dnr_patch:
        for address, (expected, patched_word) in DNR_PATCH_WORDS.items():
            section = next(row for row in source["sections"] if row["address"] <= address < row["address_end"])
            off = section["file_offset"] + address - section["address"]
            if struct.unpack_from("<I", candidate, off)[0] != patched_word:
                raise ValueError(f"DNR coefficient was not patched at {address:#x}")
            struct.pack_into("<I", restored, off - 8, expected)
    if restored != stock[8:-4]:
        raise ValueError("unexpected difference in stock DAT sections")
