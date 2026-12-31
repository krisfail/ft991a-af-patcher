import test from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { applyRecipe, loadInput, sha256Hex, recipeName } from "../patch.js";

const root = new URL("../../../", import.meta.url);
const recipes = new URL("../../recipes/", import.meta.url);
const read = (u) => new Uint8Array(readFileSync(u));

for (const name of ["main", "main-rfgain", "tft", "tft-rfgain", "dsp", "dsp-dnr"]) {
  const recipe = JSON.parse(readFileSync(new URL(`${name}.json`, recipes), "utf8"));
  const zip = new URL(recipe.member.split(":")[0], root);
  test(`recipe ${name}`, { skip: !existsSync(zip) && "official ZIP not present" }, async () => {
    const stock = await loadInput(read(zip), recipe.member);
    const out = await applyRecipe(stock, recipe);
    assert.equal(out.length, recipe.output_size);
    assert.equal(await sha256Hex(out), recipe.output_sha256);
  });
}

test("wrong input is rejected", async () => {
  const recipe = JSON.parse(readFileSync(new URL("dsp.json", recipes), "utf8"));
  await assert.rejects(applyRecipe(new Uint8Array(10), recipe), /official/);
});

test("recipe names", () => {
  assert.equal(recipeName("DSP", { dnr: true }), "dsp-dnr");
  assert.equal(recipeName("TFT", { rfGain: true }), "tft-rfgain");
  assert.equal(recipeName("MAIN"), "main");
});
