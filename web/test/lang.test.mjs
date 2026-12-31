import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { applyRecipe } from "../patch.js";

test("messages follow <html lang> and default to English", async (t) => {
  t.after(() => { delete globalThis.document; });
  await assert.rejects(applyRecipe(new Uint8Array(1), { version: 2 }), /Unsupported recipe version/);
  globalThis.document = { documentElement: { lang: "ja" } };
  await assert.rejects(applyRecipe(new Uint8Array(1), { version: 2 }), /未対応のレシピのバージョンです/);
});

test("every translated element of the page has both languages", () => {
  const html = readFileSync(new URL("../index.html", import.meta.url), "utf8");
  assert.equal(html.match(/<span lang="en">/g).length, html.match(/<\/span><span lang="ja">/g).length);
});
