"""Stock-free patch recipes: (offset, deleted length, inserted bytes) hunks plus SHA-256 of input and output.

A recipe holds only bytes this project wrote.  Applying it needs the user's own official file.
"""

import base64
import difflib
import hashlib
import json

VERSION = 1


def _sha(data):
    return hashlib.sha256(data).hexdigest()


def _hunks_equal_length(stock, built):
    """Same-length images (TFT): hunks are the maximal differing runs (never merged across equal bytes,
    so no stock byte is copied into a recipe)."""
    hunks, i, n = [], 0, len(stock)
    while i < n:
        if stock[i] == built[i]:
            i += 1
            continue
        start = i
        while i < n:
            if stock[i] != built[i]:
                i += 1
                continue
            gap = i
            while gap < n and stock[gap] == built[gap] == 0 and gap - i < 16:
                gap += 1
            if gap < n and stock[gap] != built[gap] and gap > i:  # equal zero bytes only (padding)
                i = gap
            else:
                break
        hunks.append((start, i - start, built[start:i]))
    return hunks


def _hunks_lines(stock, built):
    """Text images (SFL): line-level diff; offsets are byte offsets into the stock file."""
    a, b = stock.splitlines(keepends=True), built.splitlines(keepends=True)
    starts, pos = [], 0
    for line in a:
        starts.append(pos)
        pos += len(line)
    starts.append(pos)
    hunks = []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if tag != "equal":
            hunks.append((starts[i1], starts[i2] - starts[i1], b"".join(b[j1:j2])))
    return hunks


def _hunks_words(stock, built):
    """Binary images whose length changes (DAT): 4-byte-word diff, offsets in bytes."""
    if len(stock) % 4 or len(built) % 4:
        raise ValueError("word diff needs 4-byte multiples")
    a = [stock[i:i + 4] for i in range(0, len(stock), 4)]
    b = [built[i:i + 4] for i in range(0, len(built), 4)]
    hunks = []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if tag != "equal":
            hunks.append((i1 * 4, (i2 - i1) * 4, b"".join(b[j1:j2])))
    return hunks


def _refine(stock, hunks):
    """A same-length replacement still carries the unchanged stock bytes around the edit; keep only the
    bytes that differ."""
    out = []
    for at, n, data in hunks:
        if n == len(data):
            out += [(at + s, m, d) for s, m, d in _hunks_equal_length(stock[at:at + n], data)]
        else:
            out.append((at, n, data))
    return out


def make(stock, built, kind, member, output_name):
    hunks = _refine(stock, {"equal": _hunks_equal_length, "lines": _hunks_lines,
                            "words": _hunks_words}[kind](stock, built))
    recipe = {"version": VERSION, "member": member, "output_name": output_name,
              "input_sha256": _sha(stock), "input_size": len(stock),
              "output_sha256": _sha(built), "output_size": len(built),
              "hunks": [{"at": at, "delete": n, "insert": base64.b64encode(data).decode()}
                        for at, n, data in hunks]}
    if apply(stock, recipe) != built:
        raise ValueError("recipe does not reproduce the built image")
    return recipe


def apply(stock, recipe):
    if recipe["version"] != VERSION:
        raise ValueError("unsupported recipe version")
    if len(stock) != recipe["input_size"] or _sha(stock) != recipe["input_sha256"]:
        raise ValueError("input is not the expected official file (SHA-256 mismatch)")
    out, pos = bytearray(), 0
    for hunk in recipe["hunks"]:
        if hunk["at"] < pos:
            raise ValueError("overlapping hunks")
        out += stock[pos:hunk["at"]] + base64.b64decode(hunk["insert"])
        pos = hunk["at"] + hunk["delete"]
    out += stock[pos:]
    if _sha(bytes(out)) != recipe["output_sha256"]:
        raise ValueError("patched output SHA-256 mismatch")
    return bytes(out)


def dumps(recipe):
    return json.dumps(recipe, indent=1) + "\n"
