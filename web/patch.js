// Applies the recipes in ../recipes to the user's own official files, entirely in the browser (no upload).
// Same rules as apply_patch.py: the input is checked by size and SHA-256, the output by SHA-256.

import { tr } from "./lang.js";

export async function sha256Hex(bytes) {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  return [...digest].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// Minimal ZIP reader: stored and deflate entries, found through the central directory.
export async function unzipEntry(zip, name) {
  const view = new DataView(zip.buffer, zip.byteOffset, zip.byteLength);
  let end = zip.length - 22;
  while (end >= 0 && view.getUint32(end, true) !== 0x06054b50) end--;
  if (end < 0) throw new Error(tr("Not a ZIP file", "ZIP ファイルではありません"));
  let pos = view.getUint32(end + 16, true);
  for (let n = view.getUint16(end + 10, true); n > 0; n--) {
    if (view.getUint32(pos, true) !== 0x02014b50) throw new Error(tr("The ZIP directory is damaged", "ZIP のディレクトリが壊れています"));
    const method = view.getUint16(pos + 10, true);
    const size = view.getUint32(pos + 20, true);
    const nameLength = view.getUint16(pos + 28, true);
    const extra = view.getUint16(pos + 30, true);
    const comment = view.getUint16(pos + 32, true);
    const local = view.getUint32(pos + 42, true);
    const entry = new TextDecoder().decode(zip.subarray(pos + 46, pos + 46 + nameLength));
    if (entry === name) {
      const start = local + 30 + view.getUint16(local + 26, true) + view.getUint16(local + 28, true);
      const data = zip.subarray(start, start + size);
      if (method === 0) return data.slice();
      if (method !== 8) throw new Error(tr(`Unsupported ZIP compression method (${method})`, `この ZIP の圧縮方式（${method}）には対応していません`));
      const stream = new Blob([data]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
      return new Uint8Array(await new Response(stream).arrayBuffer());
    }
    pos += 46 + nameLength + extra + comment;
  }
  throw new Error(tr(`${name} is not in the ZIP file`, `ZIP に ${name} がありません`));
}

export async function loadInput(bytes, member) {
  const isZip = bytes[0] === 0x50 && bytes[1] === 0x4b;
  return isZip ? unzipEntry(bytes, member.split(":")[1]) : bytes;
}

export async function applyRecipe(stock, recipe) {
  if (recipe.version !== 1) throw new Error(tr("Unsupported recipe version", "未対応のレシピのバージョンです"));
  if (stock.length !== recipe.input_size || (await sha256Hex(stock)) !== recipe.input_sha256)
    throw new Error(tr("File size or SHA-256 differs from the supported official firmware", "対応する純正ファイルとサイズまたは SHA-256 が一致しません"));
  const parts = [];
  let pos = 0;
  for (const hunk of recipe.hunks) {
    if (hunk.at < pos) throw new Error(tr("The recipe contains overlapping edits", "レシピ内の変更範囲が重なっています"));
    parts.push(stock.subarray(pos, hunk.at), Uint8Array.from(atob(hunk.insert), (c) => c.charCodeAt(0)));
    pos = hunk.at + hunk.delete;
  }
  parts.push(stock.subarray(pos));
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  if ((await sha256Hex(out)) !== recipe.output_sha256) throw new Error(tr("The output SHA-256 differs from the value in the recipe", "出力ファイルの SHA-256 がレシピの記録値と一致しません"));
  return out;
}

export const TARGETS = { MAIN: "main", TFT: "tft", DSP: "dsp" };

export function recipeName(name, { dnr = false, rfGain = false } = {}) {
  if (name === "DSP") return dnr ? "dsp-dnr" : "dsp";
  return TARGETS[name] + (rfGain ? "-rfgain" : "");
}
