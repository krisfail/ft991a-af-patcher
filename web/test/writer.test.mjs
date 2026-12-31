import test from "node:test";
import assert from "node:assert/strict";
import { parseMainSfl, tftData, tftEncode, mainBlock } from "../writer.js";

const hex = (b) => [...b].map((x) => x.toString(16).padStart(2, "0")).join("").toUpperCase();

test("frame codecs", () => {
  assert.equal(hex(tftEncode(0x11)), "021105031B");
  const frame = tftData(0x12345678, Uint8Array.of(1, 2, 3));
  assert.equal(frame[2], 12);
  assert.equal(hex(frame.subarray(3, 7)), "12345678");
  const block = mainBlock(0x80, new Uint8Array(128).fill(1));
  assert.equal(block.reduce((s, b) => s + b, 0) & 0xff, 0);
});

test("MAIN rejects a corrupted SFL", () => {
  assert.throws(() => parseMainSfl(new Uint8Array(100)), /Invalid MAIN SFL/);
});
