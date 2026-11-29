// node check_worker.mjs <client wasm> <tour worker wasm> <tour-frames>
//
// Runs the tour in a worker, as the page will: on each tick, the
// page's clock, a made-up time for drawing the frame before, and the
// records the client wrote of the mouse crossing each of thirteen of the
// tour's screens, each shown by its title through the command palette. Then `tour-frames`
// runs the tour natively on the same ticks, and the worker's frames must be
// its bytes, the tour's tasks must have run alike, and the client must
// decode every frame. Both time the tour's frames on a steady stopwatch,
// since frames that show real timings differ from run to run; the page's
// check, `check_site.mjs`, sees the real ones. Exits with 1 on the first
// difference.

import { spawn } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Inbox, startWorker } from "./worker_port.mjs";

const watchdogMilliseconds = 300_000;
// Found by title, wherever the rail lists them. Manifests' tree is not
// among them: its rows' ids differ between wasm32 and a 64-bit native build.
const walked = ["Overview", "Dashboard", "Vessels", "Inspections", "Cargo flow", "Log Tail", "Schedule", "Settings Form", "Field Guide", "Quiet Machine", "Time Machine", "Break It", "Harbour", "Request a berth"];
const screens = walked.length;
const framesPerScreen = 24;
const canvas = [1440, 900];
const mouse = { id: 1, kind: 0 };
const control = 2;

// Node has no canvas, and the check draws nothing.
const nothingDrawn = { zui_webgl: { zuiWebglBlursBackdrops: () => false, zuiWebglDraw: () => {} } };
const [clientPath, tourPath, tourFramesPath] = process.argv.slice(2);
let worker = null;
let workDirectory = null;

async function fail(message) {
  console.error(`check_worker: ${message}`);
  await worker?.terminate();
  if (workDirectory) await rm(workDirectory, { recursive: true, force: true });
  process.exit(1);
}

const watchdog = setTimeout(() => fail(`not done after ${watchdogMilliseconds / 1000} s`), watchdogMilliseconds);

const { instance } = await WebAssembly.instantiate(await readFile(clientPath), nothingDrawn);
const client = instance.exports;
const textDecoder = new TextDecoder();
const textEncoder = new TextEncoder();

function clientError() {
  const memory = new Uint8Array(client.memory.buffer);
  const start = client.zuiWebErrorName() >>> 0;
  return textDecoder.decode(memory.subarray(start, memory.indexOf(0, start)));
}

if (!client.zuiWebInit()) await fail(`the client could not reserve its memory: ${clientError()}`);

function key(down, name, now, code = name, held = control) {
  const names = client.zuiWebKeyNames() >>> 0;
  const most = client.zuiWebKeyNameBytesMost() >>> 0;
  const memory = new Uint8Array(client.memory.buffer);
  const written = textEncoder.encodeInto(name, memory.subarray(names, names + most)).written;
  const codeWritten = textEncoder.encodeInto(code, memory.subarray(names + most, names + 2 * most)).written;
  client.zuiWebKey(down, written, codeWritten, down || name !== "Control" ? held : 0, false, now);
}

function type(text) {
  const at = client.zuiWebTypedText() >>> 0;
  const written = textEncoder.encodeInto(text, new Uint8Array(client.memory.buffer, at, client.zuiWebTypedTextBytesMost() >>> 0)).written;
  client.zuiWebTyped(written);
}

// Over a screen's first three ticks: Ctrl+K opens the command palette, its
// title is typed into the palette's query, and Enter shows it.
function showScreen(index, step, now) {
  if (step === 0) {
    key(true, "Control", now);
    key(true, "k", now, "KeyK");
    key(false, "k", now, "KeyK");
    key(false, "Control", now);
  } else if (step === 1) {
    type(walked[index]);
  } else if (step === 2) {
    key(true, "Enter", now, "Enter", 0);
    key(false, "Enter", now, "Enter", 0);
  }
}

function takeRecord(now) {
  client.zuiWebMeasure(canvas[0], canvas[1], 1);
  const count = client.zuiWebTakeRecord(now);
  if (count < 0) throw new Error(`a record was too large to send: ${clientError()}`);
  return new Uint8Array(client.memory.buffer, client.zuiWebRecordBytes() >>> 0, count).slice();
}

// Decodes `bytes`, the next of the worker's stream, and returns how many
// frames they completed.
function decodeInClient(bytes) {
  const room = client.zuiWebRoomFor(bytes.length) >>> 0;
  if (room === 0) throw new Error(`the client had no room for ${bytes.length} bytes: ${clientError()}`);
  new Uint8Array(client.memory.buffer, room, bytes.length).set(bytes);
  client.zuiWebReceived(bytes.length);
  let decoded = 0;
  for (let status = client.zuiWebNextFrame(); status !== 0; status = client.zuiWebNextFrame()) {
    if (status < 0) throw new Error(`the client could not decode a frame: ${clientError()}`);
    decoded += 1;
  }
  return decoded;
}

worker = await startWorker(new URL("./tour_worker.mjs", import.meta.url));
const inbox = new Inbox(worker);
const ticks = [];
const frames = [];
let decodedFrames = 0;
let tasks = null;
let frameMicroseconds = 0;
const startedAt = performance.now();
try {
  worker.post({ type: "start", wasm: await readFile(tourPath), steadyTimings: true });
  await inbox.expect("ready");
  for (let tick = 1; tick <= screens * framesPerScreen; tick += 1) {
    const now = (tick * 1000) / 60;
    const step = (tick - 1) % framesPerScreen;
    showScreen(Math.floor((tick - 1) / framesPerScreen), step, now);
    const across = step / framesPerScreen;
    client.zuiWebPointerMove(mouse.id, mouse.kind, across * canvas[0], across * canvas[1], 0, 0, 0, now);
    const records = takeRecord(now);
    const previousDraw = (tick % 7) / 4;
    ticks.push({ now, previousDraw, records });
    worker.post({ type: "frame", now, previousDraw, records });
    const answer = await inbox.expect("frame");
    frames.push(answer.bytes);
    tasks = answer.tasks;
    frameMicroseconds = answer.frameMicroseconds;
    decodedFrames += decodeInClient(answer.bytes);
  }
} catch (error) {
  await fail(error.message);
}
const workerMilliseconds = performance.now() - startedAt;
await worker.terminate();
worker = null;

const expectedFrames = screens * framesPerScreen;
if (decodedFrames !== expectedFrames) await fail(`the client decoded ${decodedFrames} frames of the ${expectedFrames} the worker drew`);
if (tasks.finished === 0) await fail(`the tour started ${tasks.started} tasks in the worker and finished none`);
if (!(frameMicroseconds > 0)) await fail(`the tour's strip timed its last frame at ${frameMicroseconds} µs`);

workDirectory = await mkdtemp(join(tmpdir(), "zui-web-worker-"));
const ticksPath = join(workDirectory, "tour.ticks");
const nativePath = join(workDirectory, "tour.zuiw");
const tickBytes = Buffer.concat(
  ticks.flatMap(({ now, previousDraw, records }) => {
    const head = Buffer.alloc(20);
    head.writeDoubleLE(now, 0);
    head.writeDoubleLE(previousDraw, 8);
    head.writeUInt32LE(records.length, 16);
    return [head, Buffer.from(records)];
  }),
);
await writeFile(ticksPath, tickBytes);

const native = spawn(tourFramesPath, [ticksPath, nativePath], { stdio: ["ignore", "inherit", "pipe"] });
let nativeOutput = "";
native.stderr.on("data", (chunk) => (nativeOutput += chunk));
const nativeExit = await new Promise((resolve) => native.on("exit", resolve));
if (nativeExit !== 0) await fail(`tour-frames failed:\n${nativeOutput}`);
const [nativeStarted, nativeFinished, nativeRefused] = nativeOutput.trim().split(/\s+/).map(Number);
const nativeStream = await readFile(nativePath);

let offset = 0;
for (const [index, bytes] of frames.entries()) {
  const nativeBytes = nativeStream.subarray(offset, offset + bytes.length);
  if (Buffer.compare(nativeBytes, Buffer.from(bytes)) !== 0) await fail(`frame ${index + 1} differs from the one the tour drew natively on the same tick`);
  offset += bytes.length;
}
if (offset !== nativeStream.length) await fail(`the tour wrote ${nativeStream.length} bytes natively, the worker ${offset}`);
const nativeTasks = { started: nativeStarted, finished: nativeFinished, refused: nativeRefused };
if (JSON.stringify(nativeTasks) !== JSON.stringify(tasks)) await fail(`the worker's tasks ${JSON.stringify(tasks)} are not the native tour's ${JSON.stringify(nativeTasks)}`);

clearTimeout(watchdog);
await rm(workDirectory, { recursive: true, force: true });
console.log(
  `check_worker: ${expectedFrames} frames, ${offset} bytes, drawn in a worker in ${(workerMilliseconds / 1000).toFixed(1)} s as natively, ` +
    `${tasks.started} tasks started, ${tasks.finished} finished, ${tasks.refused} refused`,
);
