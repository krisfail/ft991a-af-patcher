// Update sessions for the FT-991A MAIN / DSP / TFT, over a byte transport.

import { tr } from "./lang.js";

export class ProtocolError extends Error {}
export class TimeoutError extends Error {}

const hex = (bytes) => [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("").toUpperCase();
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// ---- transports -------------------------------------------------------------------------

// Receive queue shared by the Web Serial transport and the test peers.
export class QueueTransport {
  #queue = [];
  #waiter = null;

  push(bytes) {
    this.#queue.push(...bytes);
    this.#waiter?.();
  }

  readByte(timeoutMs, signal) {
    if (signal?.aborted) return Promise.reject(new DOMException(tr("Aborted", "中止しました"), "AbortError"));
    if (this.#queue.length) return Promise.resolve(this.#queue.shift());
    return new Promise((resolve, reject) => {
      const done = () => { clearTimeout(timer); signal?.removeEventListener("abort", onAbort); this.#waiter = null; };
      const onAbort = () => { done(); reject(new DOMException(tr("Aborted", "中止しました"), "AbortError")); };
      const timer = setTimeout(() => { done(); reject(new TimeoutError(tr("No response", "応答がありません"))); }, timeoutMs);
      this.#waiter = () => { if (this.#queue.length) { done(); resolve(this.#queue.shift()); } };
      signal?.addEventListener("abort", onAbort);
    });
  }

  clear() { this.#queue.length = 0; }
}

// Web Serial. `settings` = {baudRate, stopBits, signals:{dataTerminalReady, requestToSend}}.
export class WebSerialTransport extends QueueTransport {
  #port; #settings; #writer; #reader; #loop; #open = false;

  constructor(port, settings) { super(); this.#port = port; this.#settings = { ...settings }; }

  get baudRate() { return this.#settings.baudRate; }

  async open() {
    const { baudRate, stopBits, signals } = this.#settings;
    await this.#port.open({ baudRate, dataBits: 8, stopBits, parity: "none", flowControl: "none", bufferSize: 65536 });
    this.#open = true;
    try {
      if (signals) await this.#port.setSignals({ dataTerminalReady: !!signals.dataTerminalReady, requestToSend: !!signals.requestToSend });
      this.#writer = this.#port.writable.getWriter();
      this.#reader = this.#port.readable.getReader();
      this.#loop = (async () => {
        try {
          for (;;) {
            const { value, done } = await this.#reader.read();
            if (done) break;
            if (value) this.push(value);
          }
        } catch { /* closed */ }
      })();
    } catch (error) {
      await this.close();
      throw error;
    }
  }

  async write(bytes) { await this.#writer.write(bytes); }

  async drain() { /* the awaited write has handed the bytes to the OS driver */ }

  async setBaud(baudRate) {
    if (baudRate === this.#settings.baudRate && this.#open) return;
    await this.close(true);
    this.#settings.baudRate = baudRate;
    this.clear();
    await this.open();
  }

  async close(keepSignals = false) {
    if (!this.#open) return;
    this.#open = false;
    if (!keepSignals) { try { await this.#port.setSignals({ requestToSend: false }); await this.#port.setSignals({ dataTerminalReady: false }); } catch { /* ignore */ } }
    try { await this.#reader?.cancel(); } catch { /* ignore */ }
    await this.#loop;
    this.#reader?.releaseLock();
    this.#writer?.releaseLock();
    this.#reader = this.#writer = this.#loop = undefined;
    await this.#port.close();
  }
}

export const SERIAL = {
  TFT: { baudRate: 115200, stopBits: 2, signals: null },
  MAIN: { baudRate: 9600, stopBits: 1, signals: { dataTerminalReady: true, requestToSend: true } },
  DSP: { baudRate: 38400, stopBits: 2, signals: { dataTerminalReady: true, requestToSend: true } },
};

// ---- helpers ----------------------------------------------------------------------------

function context(transport, log, signal) {
  const send = async (bytes, phase) => {
    if (signal?.aborted) throw new DOMException(tr("Aborted", "中止しました"), "AbortError");
    log("tx_bytes", { phase, hex: hex(bytes) });
    await transport.write(Uint8Array.from(bytes));
  };
  const read = async (count, phase, timeoutMs = 3000) => {
    const out = [];
    for (let i = 0; i < count; i++) {
      out.push(await transport.readByte(timeoutMs, signal));
      log("rx_bytes", { phase, index: i, hex: hex([out[i]]) });
    }
    return out;
  };
  return { send, read };
}

// ---- TFT --------------------------------------------------------------------------------

export const TFT = { size: 2752528, maxData: 246, resetVector: 0x0c000800, stackPointer: 0xfff80400 };

export function tftChecksum(bytes) { return bytes.reduce((s, b) => (s + b) & 0xff, 0); }

export function tftEncode(command, payload = []) {
  const length = payload.length + 5;
  if (length > 255) throw new RangeError(tr("TFT frame exceeds 255 bytes", "TFT フレームが 255 バイトを超えます"));
  const frame = new Uint8Array(length);
  frame[0] = 0x02; frame[1] = command; frame[2] = length;
  frame.set(payload, 3);
  frame[length - 2] = 0x03;
  frame[length - 1] = tftChecksum(frame.subarray(0, length - 1));
  return frame;
}

export function tftData(offset, data) {
  if (data.length < 1 || data.length > TFT.maxData) throw new RangeError(tr("Each TFT data frame must carry 1 to 246 bytes of data", "TFT の 1 フレームに格納できるデータは 1〜246 バイトです"));
  const payload = new Uint8Array(4 + data.length);
  new DataView(payload.buffer).setUint32(0, offset, false);
  payload.set(data, 4);
  return tftEncode(0x12, payload);
}

export function validateTft(bytes) {
  if (bytes.length !== TFT.size) throw new ProtocolError(tr(`The TFT image is not ${TFT.size} bytes long`, `TFT イメージのサイズが ${TFT.size} バイトではありません`));
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (view.getUint32(0, false) !== TFT.resetVector || view.getUint32(4, false) !== TFT.stackPointer)
    throw new ProtocolError(tr("Unexpected reset vector or initial stack pointer in the TFT image", "TFT イメージのリセットベクタまたは初期スタックポインタが想定値と異なります"));
}

async function tftReadFrame(transport, timeoutMs, signal, log) {
  const deadline = Date.now() + timeoutMs;
  const next = () => transport.readByte(Math.max(1, deadline - Date.now()), signal);
  const bytes = [];
  try {
    let b;
    do { b = await next(); } while (b !== 0x02);
    bytes.push(b, await next(), await next());
    const length = bytes[2];
    if (length < 5) throw new ProtocolError(tr(`Invalid TFT frame length (${length} bytes)`, `TFT が返したフレーム長が不正です（${length} バイト）`));
    while (bytes.length < length) bytes.push(await next());
    if (bytes[length - 2] !== 0x03) throw new ProtocolError(tr("The TFT frame has no ETX", "TFT フレームに ETX がありません"));
    if (tftChecksum(bytes.slice(0, -1)) !== bytes[length - 1]) throw new ProtocolError(tr("TFT frame checksum mismatch", "TFT フレームのチェックサムが一致しません"));
    log("rx_frame", { hex: hex(bytes), command: bytes[1], length });
    return { command: bytes[1], payload: bytes.slice(3, length - 2) };
  } catch (error) {
    log("rx_error", { hex: hex(bytes), error: error.message });
    throw error;
  }
}

export async function flashTft(transport, image, { log = () => {}, signal } = {}) {
  validateTft(image);
  const reader = async (timeoutMs) => {
    try { return await tftReadFrame(transport, timeoutMs, signal, log); }
    catch (error) {
      if (error instanceof TimeoutError)
        throw new ProtocolError(tr(`No valid response from the TFT within ${timeoutMs / 1000} seconds. The transfer was aborted.`, `${timeoutMs / 1000} 秒以内に TFT から有効な応答がありません．転送を中止しました．`));
      throw error;
    }
  };
  const send = async (frame) => {
    if (signal?.aborted) throw new DOMException(tr("Aborted", "中止しました"), "AbortError");
    log("tx_frame", { hex: hex(frame), command: frame[1], length: frame.length });
    await transport.write(frame);
  };
  const counter = (frame) => {
    if (frame.payload.length < 4) throw new ProtocolError(tr("The TFT progress response (0x14) is shorter than 4 bytes", "TFT の進捗応答（0x14）が 4 バイトに満たません"));
    log("device_progress", { value: new DataView(Uint8Array.from(frame.payload).buffer).getUint32(0, false) });
  };

  await send(tftEncode(0x11));
  for (const deadline = Date.now() + 5000; ;) {
    const r = await reader(Math.max(1, deadline - Date.now()));
    if (r.command === 0x81) break;
    if (r.command === 0x14) { counter(r); continue; }
    if (r.command === 0xff) throw new ProtocolError(tr("The TFT returned an error (0xFF) while entering update mode", "更新モードへの移行中に TFT がエラー（0xFF）を返しました"));
    throw new ProtocolError(tr(`Unexpected response 0x${r.command.toString(16)} while entering update mode`, `更新モードへの移行中に想定外の応答 0x${r.command.toString(16)} を受信しました`));
  }

  for (let offset = 0; offset < image.length;) {
    const count = Math.min(TFT.maxData, image.length - offset);
    await send(tftData(offset, image.subarray(offset, offset + count)));
    offset += count;
    for (const deadline = Date.now() + 5000; ;) {
      const r = await reader(Math.max(1, deadline - Date.now()));
      if (r.command === 0x82) break;
      if (r.command === 0x14) { counter(r); continue; }
      if (r.command === 0x15) throw new ProtocolError(tr(`The TFT reported completion after ${offset} of ${image.length} data bytes`, `全 ${image.length} バイトのうち ${offset} バイトを送信した時点で，TFT が完了を通知しました`));
      if (r.command === 0xff) throw new ProtocolError(tr("The TFT returned an error (0xFF) during the data transfer", "データ転送中に TFT がエラー（0xFF）を返しました"));
      throw new ProtocolError(tr(`Unexpected response 0x${r.command.toString(16)} during the data transfer`, `データ転送中に想定外の応答 0x${r.command.toString(16)} を受信しました`));
    }
    log("progress", { sent: offset, total: image.length });
  }

  await send(tftEncode(0x13));
  let acknowledged = false;
  for (;;) {
    const r = await reader(300_000);
    if (r.command === 0x83) { acknowledged = true; log("device_write_started"); }
    else if (r.command === 0x14) counter(r);
    else if (r.command === 0x15) {
      if (!acknowledged) throw new ProtocolError(tr("The TFT reported completion before acknowledging the write command with 0x83", "書き込みコマンドへの応答（0x83）を受信する前に，TFT が完了を通知しました"));
      break;
    } else if (r.command === 0xff) throw new ProtocolError(tr("The TFT returned an error (0xFF) while writing flash", "フラッシュ書き込み中に TFT がエラー（0xFF）を返しました"));
    else throw new ProtocolError(tr(`Unexpected response 0x${r.command.toString(16)} while writing flash`, `フラッシュ書き込み中に想定外の応答 0x${r.command.toString(16)} を受信しました`));
  }
  log("state", { component: "TFT", state: "complete" });
}

// ---- DSP -------------------------------------------------------------------------------

export const DSP = { block: 1024, limit: 256 * 1024 };

export function dspBlocks(dat) {
  if (dat.length <= 0 || dat.length >= DSP.limit) throw new ProtocolError(tr("The DSP DAT does not fit in the transfer buffer", "DSP の DAT が転送バッファに収まりません"));
  const blocks = [];
  for (let offset = 0; offset <= dat.length; offset += DSP.block) {
    const block = new Uint8Array(DSP.block);
    block.set(dat.subarray(offset, Math.min(offset + DSP.block, dat.length)));
    blocks.push(block);
  }
  return blocks;
}

export function validateDsp(dat) {
  if (dat.length < 16 || dat.length > 1024 * 1024) throw new ProtocolError(tr("The DSP DAT file must be between 16 bytes and 1 MiB", "DSP の DAT ファイルのサイズが許容範囲（16 バイト〜1 MiB）を外れています"));
  const v = new DataView(dat.buffer, dat.byteOffset, dat.byteLength);
  if (v.getUint32(0, true) !== dat.length) throw new ProtocolError(tr("The size in the DSP DAT header differs from the actual file size", "DSP の DAT ヘッダーに記録されたサイズが実際のファイルサイズと一致しません"));
  let sum = 0;
  for (let i = 8; i < dat.length; i++) sum += dat[i];
  if (sum !== v.getUint32(4, true)) throw new ProtocolError(tr("DSP DAT checksum mismatch", "DSP の DAT のチェックサムが一致しません"));
  const entry = v.getUint32(8, true);
  const sections = [];
  let offset = 12, terminated = false;
  while (offset + 4 <= dat.length) {
    const size = v.getUint32(offset, true);
    if (size === 0) { offset += 4; terminated = offset === dat.length; break; }
    if (sections.length === 16 || offset + 8 > dat.length) throw new ProtocolError(tr("The DSP DAT has an invalid section", "DSP の DAT のセクションが不正です"));
    const address = v.getUint32(offset + 4, true);
    const next = offset + 8 + ((size + 3) & ~3);
    if (next > dat.length || address < 0x11800000 || address + size > 0x11840000)
      throw new ProtocolError(tr("A section of the DSP DAT is out of range", "DSP の DAT のセクションが範囲外です"));
    if (sections.some((s) => address < s.address + s.size && s.address < address + size))
      throw new ProtocolError(tr("Sections of the DSP DAT overlap", "DSP の DAT のセクションが重なっています"));
    sections.push({ address, size });
    offset = next;
  }
  if (!terminated || !sections.length) throw new ProtocolError(tr("The DSP DAT file has no sections or lacks a valid final terminator", "DSP の DAT にセクションがないか，ファイル末尾の終端が不正です"));
  if (!sections.some((s) => entry >= s.address && entry < s.address + s.size))
    throw new ProtocolError(tr("The entry point of the DSP DAT is outside its sections", "DSP の DAT のエントリポイントがセクション外です"));
}

export async function flashDsp(transport, dat, { log = () => {}, signal } = {}) {
  validateDsp(dat);
  const blocks = dspBlocks(dat);
  const { send, read } = context(transport, log, signal);
  log("state", { component: "DSP", state: "synchronizing" });
  let ready = false;
  for (let attempt = 1; attempt <= 3 && !ready; attempt++) {
    await send([0x07], "synchronize");
    await sleep(2);
    try { ready = (await read(1, "synchronize"))[0] === 0x06; }
    catch (error) { if (!(error instanceof TimeoutError)) throw error; log("response_timeout", { phase: "synchronize", attempt }); }
  }
  if (!ready) throw new ProtocolError(tr("The DSP does not respond to the synchronization request", "DSP が同期要求に応答しません"));

  log("state", { component: "DSP", state: "sending_data" });
  let sent = 0;
  for (const block of blocks) {
    await send(block, "data");
    await transport.drain();
    try {
      if ((await read(1, "data"))[0] === 0x15) throw new ProtocolError(tr(`The DSP returned 0x15 after block ${sent + 1}`, `ブロック ${sent + 1} の送信後に DSP が 0x15 を返しました`));
    } catch (error) { if (!(error instanceof TimeoutError)) throw error; log("response_timeout", { phase: "data", block: sent + 1 }); }
    log("progress", { blocksSent: ++sent, totalBlocks: blocks.length });
  }
  log("state", { component: "DSP", state: "transfer_sent", blocksSent: sent, deviceCommitVerified: false });
}

// ---- MAIN -------------------------------------------------------------------------------

const KEY_PERIOD = 43;
const ADDRESS_WIDTH = [2, 2, 3, 4, 0, 0, 0, 4, 3, 2];
const IMAGE = 0x60000;

export function mainBlock(address, data) {
  if (address >= 0x80000 || address % 128 || data.length !== 128) throw new RangeError(tr("Invalid MAIN block", "MAIN のブロックが不正です"));
  const frame = new Uint8Array(134);
  frame[0] = 0x50;
  new DataView(frame.buffer).setUint32(1, address, false);
  frame.set(data, 5);
  frame[133] = -frame.subarray(0, 133).reduce((s, b) => s + b, 0) & 0xff;
  return frame;
}

const END_OF_DATA = [0x50, 0xff, 0xff, 0xff, 0xff, 0xb4];

export function parseMainSfl(source) {
  const fail = (m) => { throw new ProtocolError(tr(`Invalid MAIN SFL: ${m}`, `MAIN の SFL が不正です：${m}`)); };
  if (source.length < 64 || source.length > 4 * 1024 * 1024) fail(tr("file size must be between 64 bytes and 4 MiB", "ファイルサイズが許容範囲（64 バイト〜4 MiB）を外れています"));
  let sep = -1;
  for (let i = 0; i + 3 < source.length; i++)
    if (source[i] === 13 && source[i + 1] === 10 && source[i + 2] === 13 && source[i + 3] === 10) { sep = i; break; }
  if (sep < 0) fail(tr("header separator missing", "ヘッダの区切りがありません"));
  const header = new TextDecoder("ascii").decode(source.subarray(0, sep));
  const products = [...header.matchAll(/\[PRODUCT NAME\][ \t]+([^*\r\n]+)/g)];
  if (products.length !== 1 || products[0][1].trim() !== "FT-991A") fail(tr("not for the FT-991A", "対象が FT-991A ではありません"));
  const sumMatch = /\[CHECK SUM\]\s+([0-9A-Fa-f]{8})\(00000-5FFFF\)/.exec(header);
  if (!sumMatch) fail(tr("checksum header missing", "チェックサムのヘッダがありません"));
  const checksum = parseInt(sumMatch[1], 16);

  const body = source.subarray(sep + 4);
  if (body.length < 4 || body[body.length - 2] !== 13 || body[body.length - 1] !== 10) fail(tr("records do not end with CRLF", "レコードが CRLF で終わっていません"));
  const text0 = body.subarray(0, body.length - 2), lines = [];
  let from = 0;
  for (let i = 0; i + 1 < text0.length; i++)
    if (text0[i] === 13 && text0[i + 1] === 10) { lines.push(text0.subarray(from, i)); from = i + 2; i++; }
  if (from !== text0.length) lines.push(text0.subarray(from));
  if (!lines.length || lines.some((l) => !l.length) || lines[0].length < 2) fail(tr("empty record line", "空のレコード行があります"));
  // The key is not stored here: every record after the first begins with "S" and the phase runs on across lines.
  const SHIFT = new Int16Array(KEY_PERIOD).fill(-1);
  for (let i = 1, p = lines[0].length - 2; i < lines.length; p += lines[i].length, i++) {
    const k = (lines[i][0] - 0x53) & 0xff, slot = p % KEY_PERIOD;
    if (SHIFT[slot] >= 0 && SHIFT[slot] !== k) fail(tr("cannot decode the file", "SFL を読み取れません"));
    SHIFT[slot] = k;
  }
  if (SHIFT.includes(-1)) fail(tr("cannot decode the file", "SFL を読み取れません"));

  const data = new Uint8Array(IMAGE).fill(0xff);
  const occupied = new Uint8Array(IMAGE);
  let entry = null, phase = 0, records = 0, lastKind = -1, lastEnd = 0, maxEnd = 0;
  for (const line of lines) {
    if (entry !== null) fail(tr("record after the termination record", "終端レコードの後にレコードがあります"));
    const first = records === 0;
    if (first && !(line[0] === 0x56 && line[1] === 0x53)) fail(tr("first line is not a VS header", "先頭行が VS ヘッダではありません"));
    const tail = first ? line.subarray(2) : line;
    const decoded = new Uint8Array(tail.length + (first ? 2 : 0));
    if (first) { decoded[0] = 0x53; decoded[1] = 0x30; }
    for (let i = 0; i < tail.length; i++) decoded[i + (first ? 2 : 0)] = (tail[i] - SHIFT[(phase + i) % SHIFT.length]) & 0xff;
    phase += tail.length;
    if (decoded.length < 4 || decoded[0] !== 0x53 || decoded[1] < 0x30 || decoded[1] > 0x39) fail(tr("invalid S-record", "S レコードが不正です"));
    const kind = decoded[1] - 0x30, width = ADDRESS_WIDTH[kind];
    if (!width || (kind === 0) !== first || decoded.length % 2) fail(tr("unsupported S-record", "未対応の S レコードです"));
    const text = new TextDecoder("ascii").decode(decoded.subarray(2));
    if (!/^[0-9A-F]*$/.test(text)) fail(tr("non-hexadecimal data in an S-record", "S レコードに 16 進数で使えない文字が含まれています"));
    const fields = Uint8Array.from(text.match(/../g), (h) => parseInt(h, 16));
    if (fields.length < width + 2 || fields.length !== fields[0] + 1) fail(tr("invalid S-record byte count", "S レコードのバイト数が不正です"));
    if (fields.reduce((s, b) => (s + b) & 0xff, 0) !== 0xff) fail(tr("S-record checksum mismatch", "S レコードのチェックサムが一致しません"));
    let address = 0;
    for (let i = 0; i < width; i++) address = address * 256 + fields[i + 1];
    const start = width + 1, length = fields.length - start - 1;
    if (kind >= 1 && kind <= 3) {
      const end = address + length;
      if (!length || end > IMAGE) fail(tr("empty data record or address outside 0x00000–0x5FFFF", "データが空か，アドレスが 0x00000〜0x5FFFF の範囲を外れています"));
      for (let i = address; i < end; i++) { if (occupied[i]) fail(tr("overlapping data", "データが重なっています")); occupied[i] = 1; }
      lastEnd = end; maxEnd = Math.max(maxEnd, end);
      data.set(fields.subarray(start, start + length), address);
    } else if (kind >= 7) {
      if (length || address >= IMAGE) fail(tr("invalid termination record", "終端レコードが不正です"));
      entry = address;
    }
    lastKind = kind; records++;
  }
  if (records < 3 || entry === null || lastKind < 7) fail(tr("data or S7/S8/S9 termination record missing", "データまたは S7/S8/S9 終端レコードがありません"));
  if (!occupied[entry]) fail(tr("entry point is not in the data", "エントリポイントがデータの範囲外です"));
  let sum = 0;
  for (const b of data) sum += b;
  if ((sum >>> 0) !== checksum) fail(tr("checksum mismatch", "チェックサムが一致しません"));
  let wireLength = Math.floor((lastEnd + 127) / 128) * 128;
  if (maxEnd > wireLength) wireLength = 0;
  return { data, checksum, entry, records, wireLength };
}

export async function flashMain(transport, image, { log = () => {}, signal } = {}) {
  if (!image.wireLength) throw new ProtocolError(tr("Cannot write MAIN because the SFL records are out of order", "MAIN の SFL でレコードの順序が想定と異なるため，書き込めません"));
  const { send, read } = context(transport, log, signal);
  const command = async (packet, phase, timeoutMs = 5000) => {
    await send(packet, phase);
    const [b] = await read(1, phase, timeoutMs);
    if (b !== 0x06) throw new ProtocolError(tr(`MAIN ${phase}: expected 0x06 but received 0x${b.toString(16).toUpperCase().padStart(2, "0")}`, `MAIN ${phase}：応答が一致しません（期待値 0x06，受信値 0x${b.toString(16).toUpperCase().padStart(2, "0")}）`));
  };
  const setRate = async (baud) => { if (signal?.aborted) throw new DOMException(tr("Aborted", "中止しました"), "AbortError"); await transport.setBaud(baud); log("baud_rate", { baud }); };
  const status = async (phase) => {
    await send([0x4f], phase);
    const s = await read(5, phase, 5000);
    if (s[2] !== 0x3f || s[3] !== 0) throw new ProtocolError(tr(`MAIN ${phase}: unexpected status ${hex(s)}`, `MAIN ${phase} の状態が想定外です：${hex(s)}`));
  };

  let synchronized = false;
  for (const rate of [9600, 4800, 2400]) {
    await setRate(rate);
    for (let attempt = 1; attempt <= 20 && !synchronized; attempt++) {
      await sleep(10);
      await send([0x00], "probe");
      try { if ((await read(1, "probe", 500))[0] === 0x00) synchronized = true; }
      catch (error) { if (!(error instanceof TimeoutError)) throw error; log("probe_timeout", { rate, attempt }); }
    }
    if (synchronized) break;
  }
  if (!synchronized) throw new ProtocolError(tr("The MAIN bootloader does not respond to the baud rate probe", "MAIN のブートローダが通信速度の確認に応答しません"));

  await send([0x55], "sync");
  if ((await read(1, "sync"))[0] !== 0xe6) throw new ProtocolError(tr("The MAIN synchronization response is not E6", "MAIN の同期応答が E6 ではありません"));
  await send([0x27], "identify");
  if ((await read(5, "identify"))[3] !== 0x80) throw new ProtocolError(tr("The MAIN identification response is not as expected", "MAIN の識別応答が想定と一致しません"));

  await command([0x10, 0x04, 0x35, 0x4e, 0x30, 0x31, 0x08], "configure_1");
  await command([0x11, 0x01, 0x00, 0xee], "configure_2");
  await command([0x3f, 0x07, 0x01, 0x80, 0x04, 0x56, 0x02, 0x04, 0x02, 0xd7], "configure_3");
  await setRate(38400);
  await command([0x06], "rate_sync");
  await send([0x40], "prepare");
  const reply = (await read(1, "prepare", 55_000))[0];
  if (reply === 0x15 || (reply !== 0x06 && (await read(1, "prepare_status", 5000))[0] !== 0))
    throw new ProtocolError(tr(`MAIN preparation failed (response ${hex([reply])})`, `MAIN の準備に失敗しました（応答 ${hex([reply])}）`));
  await status("status_before_data");
  await command([0x4d], "prepare_memory");
  await command([0x43], "prepare_transfer");

  for (let offset = 0; offset < image.wireLength; offset += 128) {
    await send(mainBlock(offset, image.data.subarray(offset, offset + 128)), "data");
    try {
      if ((await read(1, "data", 5000))[0] === 0x15) throw new ProtocolError(tr(`MAIN rejected the data frame at 0x${offset.toString(16).toUpperCase()} (response 0x15)`, `MAIN が 0x${offset.toString(16).toUpperCase()} のデータフレームを拒否しました（応答 0x15）`));
    } catch (error) { if (!(error instanceof TimeoutError)) throw error; log("response_timeout", { phase: "data", offset }); }
    log("progress", { sent: offset + 128, total: image.wireLength });
  }
  await command(END_OF_DATA, "end");
  await status("status_after_data");
  await send([0x4b], "checksum_request");
  const response = await read(7, "checksum_reply", 5000);
  const received = new DataView(Uint8Array.from(response).buffer).getUint32(2, false);
  const expected = (image.checksum + (0x80000 - IMAGE) * 0xff) >>> 0;
  log("checksum_received", { received: received.toString(16).toUpperCase().padStart(8, "0"), expected: expected.toString(16).toUpperCase().padStart(8, "0") });
  if (received !== expected) throw new ProtocolError(tr(`MAIN checksum mismatch (radio 0x${received.toString(16).toUpperCase()}, computer 0x${expected.toString(16).toUpperCase()})`, `MAIN のチェックサムが一致しません（無線機側 0x${received.toString(16).toUpperCase()}，PC 側 0x${expected.toString(16).toUpperCase()}）`));
  log("state", { component: "MAIN", state: "complete" });
}
