import test from "node:test";
import assert from "node:assert/strict";
import { sha256Hex } from "../patch.js";
import { TFT } from "../writer.js";

// The app only needs these DOM operations for its controls and generated cards.
class Element {
  children = [];
  nodes = new Map();
  disabled = false;
  checked = false;
  value = "";

  replaceChildren(...children) { this.children = children; }
  append(...children) { this.children.push(...children); }
  querySelector(selector) {
    if (!this.nodes.has(selector)) this.nodes.set(selector, new Element());
    return this.nodes.get(selector);
  }
}

test("input changes invalidate outputs and an active flash keeps exclusive control", async (t) => {
  const root = new Element();
  const element = (id) => root.querySelector(id);
  t.mock.method(globalThis, "fetch", async (path) => ({ ok: true, json: async () => recipes[path.split("/").at(-1)] }));
  globalThis.document = {
    getElementById: element,
    createElement: () => new Element(),
  };
  t.after(() => { delete globalThis.document; delete navigator.serial; });
  let rejectPort;
  let requests = 0;
  navigator.serial = { requestPort() {
    requests++;
    return new Promise((resolve, reject) => { rejectPort = reject; });
  } };

  const dsp = new Uint8Array(28);
  const dspView = new DataView(dsp.buffer);
  dspView.setUint32(0, dsp.length, true);
  dspView.setUint32(8, 0x11800000, true);
  dspView.setUint32(12, 4, true);
  dspView.setUint32(16, 0x11800000, true);
  dspView.setUint32(4, dsp.subarray(8).reduce((sum, b) => sum + b, 0), true);
  const tft = new Uint8Array(TFT.size);
  const tftView = new DataView(tft.buffer);
  tftView.setUint32(0, TFT.resetVector);
  tftView.setUint32(4, TFT.stackPointer);
  const recipes = {};
  for (const [name, bytes] of [["dsp", dsp], ["tft", tft], ["main", new Uint8Array(1)]]) {
    const hash = await sha256Hex(bytes);
    recipes[`${name}.json`] = {
      version: 1, input_size: bytes.length, input_sha256: hash,
      output_sha256: hash, output_name: `${name}.bin`, hunks: [],
    };
  }
  recipes["dsp-dnr.json"] = recipes["dsp.json"];
  const files = [dsp, tft].map((bytes, i) => ({ name: `input-${i}.bin`, arrayBuffer: async () => bytes.buffer }));
  const select = (files) => element("files").onchange({ target: { files } });
  await import("../app.js");
  await select(files);
  await element("build").onclick();
  assert.equal(element("built").children.length, 2);
  assert.equal(element("flash").children.length, 2);

  element("dnr").checked = true;
  element("dnr").onchange();
  assert.equal(element("built").children.length, 0);
  assert.equal(element("flash").children.length, 0);
  await element("build").onclick();

  const cards = [...element("flash").children];
  for (const card of cards) {
    const input = card.querySelector(".confirm");
    input.value = "FT-991A";
    input.oninput();
  }
  const flashing = cards[0].querySelector(".go").onclick();
  for (const id of ["files", "dnr", "rfgain", "build"]) assert.equal(element(id).disabled, true);
  assert.equal(cards[1].querySelector(".go").disabled, true);
  assert.equal(cards[0].querySelector(".stop").disabled, false);
  await cards[1].querySelector(".go").onclick();
  await element("build").onclick();
  await select([]);
  element("rfgain").onchange();
  assert.equal(requests, 1);
  assert.deepEqual(element("flash").children, cards);
  rejectPort(new DOMException("cancelled", "NotFoundError"));
  await flashing;
  assert.equal(element("files").disabled, false);
  assert.equal(element("build").disabled, false);
  assert.equal(cards[1].querySelector(".go").disabled, false);

  let finishClose;
  let closeStarted;
  const closing = new Promise((resolve) => { closeStarted = resolve; });
  navigator.serial.requestPort = async () => ({
    async open() {},
    async setSignals() { throw new Error("signal setup failed"); },
    async close() {
      closeStarted();
      await new Promise((resolve) => { finishClose = resolve; });
    },
  });
  const failedOpen = cards[0].querySelector(".go").onclick();
  await closing;
  assert.equal(element("build").disabled, true);
  assert.equal(cards[1].querySelector(".go").disabled, true);
  await element("build").onclick();
  assert.deepEqual(element("flash").children, cards);
  finishClose();
  await failedOpen;
  assert.equal(element("build").disabled, false);

  await select([]);
  assert.equal(element("built").children.length, 0);
  assert.equal(element("flash").children.length, 0);
  assert.equal(element("build").disabled, true);

  let finishRead;
  const reading = select([{ name: "pending.bin", arrayBuffer: () => new Promise((resolve) => { finishRead = resolve; }) }]);
  await element("build").onclick();
  assert.equal(element("build").disabled, true);
  finishRead(dsp.buffer);
  await reading;
  assert.equal(element("build").disabled, false);
});
