// WebSerialTransport against a fake SerialPort: open/close/reopen, signals, read loop, write.
import test from "node:test";
import assert from "node:assert/strict";
import { WebSerialTransport, SERIAL, flashDsp, TimeoutError } from "../writer.js";

class FakePort {
  constructor(reply) { this.reply = reply; this.opens = []; this.signals = []; this.written = []; this.isOpen = false; }
  async open(o) { assert.ok(!this.isOpen, "already open"); this.opens.push(o); this.isOpen = true; this.#streams(); }
  async setSignals(s) { this.signals.push(s); }
  async close() { assert.ok(!this.readable.locked && !this.writable.locked, "locks released"); this.isOpen = false; }
  #streams() {
    this.readable = new ReadableStream({ start: (c) => { this.ctl = c; } });
    this.writable = new WritableStream({ write: (chunk) => { this.written.push(Uint8Array.from(chunk)); this.reply(this, chunk); } });
  }
}

test("transport opens with the component's settings and DSP flashes through it", async () => {
  const port = new FakePort((p, chunk) => p.ctl.enqueue(Uint8Array.of(chunk[0] === 0x07 ? 0x06 : 0x00)));
  const t = new WebSerialTransport(port, SERIAL.DSP);
  await t.open();
  assert.deepEqual(port.opens[0], { baudRate: 38400, dataBits: 8, stopBits: 2, parity: "none", flowControl: "none", bufferSize: 65536 });
  assert.deepEqual(port.signals[0], { dataTerminalReady: true, requestToSend: true });
  // minimal valid DAT: one section at 0x11800000, entry inside it
  const dat = new Uint8Array(12 + 8 + 4 + 4);
  const v = new DataView(dat.buffer);
  v.setUint32(0, dat.length, true); v.setUint32(8, 0x11800000, true);
  v.setUint32(12, 4, true); v.setUint32(16, 0x11800000, true); dat[20] = 1;
  let sum = 0; for (let i = 8; i < dat.length; i++) sum += dat[i];
  v.setUint32(4, sum, true);
  await flashDsp(t, dat);
  assert.equal(port.written[0][0], 0x07);
  assert.equal(port.written.length, 2, "sync + one block (28 bytes -> floor(28/1024)+1)");
  await t.close();
  assert.ok(!port.isOpen);
});

test("setBaud reopens at the new rate and keeps the signals", async () => {
  const port = new FakePort(() => {});
  const t = new WebSerialTransport(port, SERIAL.MAIN);
  await t.open();
  await t.setBaud(9600); // no-op
  await t.setBaud(38400);
  assert.deepEqual(port.opens.map((o) => o.baudRate), [9600, 38400]);
  assert.equal(port.signals.length, 2);
  await assert.rejects(t.readByte(20), TimeoutError);
  await t.close();
});

test("failed signal setup closes the port and permits a retry", async () => {
  const port = new FakePort(() => {});
  const setSignals = port.setSignals.bind(port);
  const failure = new Error("signal setup failed");
  port.setSignals = async (signals) => {
    if (signals.dataTerminalReady) throw failure;
    await setSignals(signals);
  };
  const transport = new WebSerialTransport(port, SERIAL.MAIN);
  await assert.rejects(transport.open(), (error) => error === failure);
  assert.equal(port.isOpen, false);
  await transport.close();
  port.setSignals = setSignals;
  await transport.open();
  await transport.close();
  assert.equal(port.isOpen, false);
});

test("failed reader acquisition releases the writer and closes the port", async () => {
  const port = new FakePort(() => {});
  const open = port.open.bind(port);
  port.open = async (options) => {
    await open(options);
    port.readable.getReader = () => { throw new Error("reader unavailable"); };
  };
  const transport = new WebSerialTransport(port, SERIAL.MAIN);
  await assert.rejects(transport.open(), /reader unavailable/);
  assert.equal(port.writable.locked, false);
  assert.equal(port.isOpen, false);
});
