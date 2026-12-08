import { spawn } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { importsDrawingNothing } from "./imports_drawing_nothing.mjs";
import { Inbox, startWorker } from "./worker_port.mjs";

const watchdogMilliseconds = 300_000;
const walked = ["Handbook", "Dashboard", "Vessels", "Inspections", "Cargo flow", "Telemetry", "Schedule", "Settings", "make waves", "Incidents", "Harbour", "Request a berth", "Manifests"];
const framesPerScreen = 24;
const roundsOfScenes = 2;
const canvas = [1440, 900];
const mouse = { id: 1, kind: 0 };
const control = 2;

const [application, clientPath, workerPath, nativeFramesPath] = process.argv.slice(2);
let worker = null;
let workDirectory = null;

async function fail(message) {
  console.error(`check_worker: ${application}: ${message}`);
  await worker?.terminate();
  if (workDirectory) await rm(workDirectory, { recursive: true, force: true });
  process.exit(1);
}

const watchdog = setTimeout(() => fail(`not done after ${watchdogMilliseconds / 1000} s`), watchdogMilliseconds);

const clientModule = await WebAssembly.compile(await readFile(clientPath));
const client = (await WebAssembly.instantiate(clientModule, importsDrawingNothing(clientModule))).exports;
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

function walkScreens(tick, now) {
  const step = (tick - 1) % framesPerScreen;
  showScreen(Math.floor((tick - 1) / framesPerScreen), step, now);
  const across = step / framesPerScreen;
  client.zuiWebPointerMove(mouse.id, mouse.kind, across * canvas[0], across * canvas[1], 0, 0, 0, 0, 0, 0, 0, 0, now);
}

const applications = {
  "the tour": {
    frameCount: () => walked.length * framesPerScreen,
    giveInput: walkScreens,
    describeFrame: () => "",
    problem: ({ tasks, frameMicroseconds }) => {
      if (tasks.finished === 0) return `${tasks.started} tasks started in the worker and none finished`;
      if (!(frameMicroseconds > 0)) return `the strip timed its last frame at ${frameMicroseconds} µs`;
      return null;
    },
  },
  "the test card": {
    frameCount: ({ sceneCount }) => sceneCount * roundsOfScenes,
    // The card makes its scenes' input itself.
    giveInput: () => {},
    describeFrame: ({ sceneName }) => `, the ${sceneName} scene,`,
    problem: ({ sceneCount, sceneNames }) => (sceneNames.size === sceneCount ? null : `the worker declared only the scenes ${[...sceneNames].join(", ")}, of ${sceneCount}`),
  },
};
const { frameCount, giveInput, describeFrame, problem } = applications[application];

function takeRecord(now) {
  client.zuiWebMeasure(canvas[0], canvas[1], 1);
  const count = client.zuiWebTakeRecord(now);
  if (count < 0) throw new Error(`a record was too large to send: ${clientError()}`);
  return new Uint8Array(client.memory.buffer, client.zuiWebRecordBytes() >>> 0, count).slice();
}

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

worker = await startWorker(new URL("./session_worker.mjs", import.meta.url));
const inbox = new Inbox(worker);
const ticks = [];
const answers = [];
let decodedFrames = 0;
let expectedFrames = 0;
let sceneCount = null;
const startedAt = performance.now();
try {
  // Real timings differ from run to run.
  worker.post({ type: "start", wasm: await readFile(workerPath), steadyTimings: true });
  ({ sceneCount } = await inbox.expect("ready"));
  expectedFrames = frameCount({ sceneCount });
  for (let tick = 1; tick <= expectedFrames; tick += 1) {
    const now = (tick * 1000) / 60;
    giveInput(tick, now);
    const records = takeRecord(now);
    const previousDraw = (tick % 7) / 4;
    ticks.push({ now, previousDraw, records });
    worker.post({ type: "frame", now, previousDraw, records });
    const answer = await inbox.expect("frame");
    answers.push(answer);
    decodedFrames += decodeInClient(answer.bytes);
  }
} catch (error) {
  await fail(error.message);
}
const workerMilliseconds = performance.now() - startedAt;
await worker.terminate();
worker = null;

if (decodedFrames !== expectedFrames) await fail(`the client decoded ${decodedFrames} frames of the ${expectedFrames} the worker drew`);
const { tasks, frameMicroseconds } = answers.at(-1);
const found = problem({ tasks, frameMicroseconds, sceneCount, sceneNames: new Set(answers.map(({ sceneName }) => sceneName)) });
if (found) await fail(found);

workDirectory = await mkdtemp(join(tmpdir(), "zui-web-worker-"));
const ticksPath = join(workDirectory, "session.ticks");
const nativePath = join(workDirectory, "session.zuiw");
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

const native = spawn(nativeFramesPath, [ticksPath, nativePath], { stdio: ["ignore", "inherit", "pipe"] });
let nativeOutput = "";
native.stderr.on("data", (chunk) => (nativeOutput += chunk));
const nativeExit = await new Promise((resolve) => native.on("exit", resolve));
if (nativeExit !== 0) await fail(`${nativeFramesPath} failed:\n${nativeOutput}`);
const [nativeStarted, nativeFinished, nativeRefused] = nativeOutput.split("\n", 1)[0].split(" ").map(Number);
const nativeStream = await readFile(nativePath);

let offset = 0;
for (const [index, answer] of answers.entries()) {
  const { bytes } = answer;
  const nativeBytes = nativeStream.subarray(offset, offset + bytes.length);
  if (Buffer.compare(nativeBytes, Buffer.from(bytes)) !== 0) await fail(`frame ${index + 1}${describeFrame(answer)} differs from the one drawn natively on the same tick`);
  offset += bytes.length;
}
if (offset !== nativeStream.length) await fail(`${nativeStream.length} bytes were written natively, the worker ${offset}`);
const nativeTasks = { started: nativeStarted, finished: nativeFinished, refused: nativeRefused };
if (JSON.stringify(nativeTasks) !== JSON.stringify(tasks)) await fail(`the worker's tasks ${JSON.stringify(tasks)} are not the native ones ${JSON.stringify(nativeTasks)}`);

clearTimeout(watchdog);
await rm(workDirectory, { recursive: true, force: true });
console.log(
  `check_worker: ${application}: ${expectedFrames} frames, ${offset} bytes, drawn in a worker in ${(workerMilliseconds / 1000).toFixed(1)} s as natively, ` +
    `${tasks.started} tasks started, ${tasks.finished} finished, ${tasks.refused} refused`,
);