import { canvasIsBehind, registerCanvas, webgl2Imports } from "./webgl2_backend.mjs";
import { exportsSink, sinkCalls, sinkCallsEndingInATimeStamp } from "./input_recorder.mjs";
import { importedMemoryLimits, startThreads } from "./shared_module.mjs";
import { parentPort } from "./worker_port.mjs";

const parent = await parentPort();
const yieldedToEventLoop = Symbol("yielded to the event loop");
const scheduleKinds = { animationFrame: 0, timer: 1, input: 2, ended: 3 };
const textDecoder = new TextDecoder();

const canvases = new Map();
const presentsKept = 1024;
const progress = { turns: 0, animationFrames: 0, lastAnimationFrameAt: null, framesDrawn: 0, presents: [], contextsLost: 0, contextsRestored: 0, measured: null, settings: {}, pageShown: true, textInput: null, canvases, module: null, memory: null, onSchedule: null };
globalThis.zuiHost = progress;

let wasm = null;
let memory = null;
let sink = null;
let pageToWorkerClock = 0;
let scheduled = null;
let failed = false;

// Shared memory cannot be decoded in place.
function stringAt(start, length) {
  return textDecoder.decode(new Uint8Array(memory.buffer, start >>> 0, length >>> 0).slice());
}

function errorName() {
  const bytes = new Uint8Array(memory.buffer);
  const start = wasm.zuiWebErrorName() >>> 0;
  return stringAt(start, bytes.indexOf(0, start) - start);
}

function fail(error) {
  if (failed) return;
  failed = true;
  cancelScheduled();
  parent.post({ type: "failed", error: error.message ?? String(error) });
}

function cancelScheduled() {
  if (scheduled?.animationFrame !== undefined) cancelAnimationFrame(scheduled.animationFrame);
  if (scheduled?.timer !== undefined) clearTimeout(scheduled.timer);
  scheduled = null;
}

function schedule(kind, atMilliseconds) {
  progress.onSchedule?.({ now: performance.now(), kind: Object.keys(scheduleKinds).find((name) => scheduleKinds[name] === kind), atMilliseconds });
  cancelScheduled();
  if (failed) return;
  if (kind === scheduleKinds.animationFrame) scheduled = { animationFrame: requestAnimationFrame(takeTurnAtAnimationFrame) };
  else if (kind === scheduleKinds.timer) waitUntil(atMilliseconds);
}

function waitUntil(atMilliseconds) {
  scheduled = { timer: setTimeout(() => timerFired(atMilliseconds), Math.max(0, atMilliseconds - performance.now())) };
}

const behindGpuPollMilliseconds = 2;

// Timers can fire early. A turn waits for the GPU: a slow software GPU would
// otherwise queue frames until the browser's animation frames stop.
function timerFired(atMilliseconds) {
  if (performance.now() < atMilliseconds) waitUntil(atMilliseconds);
  else if ([...canvases.keys()].some(canvasIsBehind)) scheduled = { timer: setTimeout(() => timerFired(atMilliseconds), behindGpuPollMilliseconds) };
  else takeTurn();
}

function reportAnimationFrame(timestamp) {
  if (timestamp !== progress.lastAnimationFrameAt) progress.animationFrames += 1;
  progress.lastAnimationFrameAt = timestamp;
  try {
    return wasm.zuiWebHostAnimationFrame(timestamp);
  } catch (error) {
    fail(error);
    return false;
  }
}

function takeTurnAtAnimationFrame(timestamp) {
  reportAnimationFrame(timestamp);
  takeTurn();
}

let watchingAnimationFrame = false;

// The next animation frame shows a frame even when its turn asked for none,
// so it is watched for, without a turn.
function watchAnimationFrame() {
  if (watchingAnimationFrame || failed) return;
  watchingAnimationFrame = true;
  requestAnimationFrame((timestamp) => {
    watchingAnimationFrame = false;
    if (!failed && reportAnimationFrame(timestamp)) watchAnimationFrame();
  });
}

function takeTurn() {
  scheduled = null;
  progress.turns += 1;
  try {
    if (!wasm.zuiWebHostTurn()) fail(new Error(`the application failed: ${errorName()}`));
  } catch (error) {
    fail(error);
  }
}

function answerWake() {
  if (failed) return;
  try {
    wasm.zuiWebHostAnswerWake();
  } catch (error) {
    fail(error);
  }
}

function hostImports() {
  return {
    zuiWebHostNow: () => performance.now(),
    zuiWebHostSchedule: schedule,
    // Answered once the running code, which may be a turn, returns.
    zuiWebHostWake: () => queueMicrotask(answerWake),
    zuiWebHostShowCursor: (name, length) => parent.post({ type: "cursor", cursor: stringAt(name, length) }),
    zuiWebHostYield: () => {
      // Unwinds `zuiWebRun` to the event loop.
      throw yieldedToEventLoop;
    },
    zuiWebHostShowTextInput: (json, length) => {
      progress.textInput = length === 0 ? null : stringAt(json, length);
      parent.post({ type: "textInput", session: progress.textInput });
    },
    zuiWebHostWriteClipboard: (text, length) => parent.post({ type: "clipboardWrite", text: stringAt(text, length) }),
    zuiWebHostReadClipboard: (id) => parent.post({ type: "clipboardRead", id }),
    zuiWebHostReadTimeZone: (id, name, length) => parent.post({ type: "timeZoneRead", id, name: stringAt(name, length) }),
    zuiWebHostOpenUrl: (url, length) => parent.post({ type: "openUrl", url: stringAt(url, length) }),
    zuiWebHostWatchAnimationFrame: watchAnimationFrame,
  };
}

function drawingImports() {
  const imports = webgl2Imports(() => memory);
  const present = imports.zui_webgl2.zuiWebgl2Present;
  imports.zui_webgl2.zuiWebgl2Present = (context) => {
    progress.framesDrawn += 1;
    progress.presents.push({ at: performance.now(), animationFrameAt: progress.lastAnimationFrameAt });
    if (progress.presents.length > presentsKept) progress.presents.shift();
    return present(context);
  };
  return imports;
}

function followContext(canvas) {
  canvas.addEventListener("webglcontextlost", (event) => {
    // Lets the browser restore the context.
    event.preventDefault();
    progress.contextsLost += 1;
    wasm.zuiWebHostLoseContext();
  });
  canvas.addEventListener("webglcontextrestored", () => {
    progress.contextsRestored += 1;
    wasm.zuiWebHostRestoreContext();
  });
}

async function start({ moduleUrl, canvas, canvasId, cssSize, devicePixelRatio, environmentEvents, pageTimeOrigin }) {
  canvases.set(canvasId, canvas);
  registerCanvas(canvasId, canvas);
  const bytes = new Uint8Array(await (await fetch(moduleUrl)).arrayBuffer());
  const module = await WebAssembly.compile(bytes);
  memory = new WebAssembly.Memory(importedMemoryLimits(bytes));
  progress.memory = memory;
  const instance = await WebAssembly.instantiate(module, { env: { memory }, zui_web_host: hostImports(), ...drawingImports() });
  wasm = instance.exports;
  progress.module = wasm;
  sink = exportsSink(wasm, () => memory);
  pageToWorkerClock = pageTimeOrigin - performance.timeOrigin;

  let yielded = false;
  try {
    wasm.zuiWebRun();
  } catch (error) {
    if (error !== yieldedToEventLoop) throw error;
    yielded = true;
  }
  if (!yielded) throw new Error(`the application did not start: ${errorName()}`);

  await startThreads(module, memory, {
    count: wasm.zuiWebThreadCount(),
    stackTop: (index) => wasm.zuiWebThreadStackTop(index) >>> 0,
    threadLocalStorage: (index) => wasm.zuiWebThreadLocalStorage(index) >>> 0,
    entry: "zuiWebRunThread",
    forwarded: ["zuiWebHostWake"],
    onCall: answerWake,
    onFailure: fail,
  });

  // Before the canvas, so the first record carries them.
  deliver(environmentEvents);
  followContext(canvas);
  wasm.zuiWebHostAttachCanvas(canvasId, cssSize[0], cssSize[1], devicePixelRatio);
  progress.measured = { cssSize, devicePixelRatio };
}

function resize({ cssSize, devicePixelRatio }) {
  progress.measured = { cssSize, devicePixelRatio };
  wasm.zuiWebHostResize(cssSize[0], cssSize[1], devicePixelRatio);
}

function deliver(events) {
  for (const [name, ...call] of events) {
    if (!sinkCalls.includes(name)) throw new Error(`the page sent an event "${name}", which no sink takes`);
    // The page's clock and the worker's have different origins.
    if (sinkCallsEndingInATimeStamp.includes(name)) call[call.length - 1] += pageToWorkerClock;
    if (name === "setting") progress.settings[call[0]] = call[1];
    if (name === "pageShown") progress.pageShown = call[0];
    sink[name](...call);
  }
}

let started = null;
parent.listen(async (message) => {
  try {
    if (message.type === "start") {
      started = start(message);
      await started;
      parent.post({ type: "started" });
      return;
    }
    await started;
    if (failed) return;
    if (message.type === "events") deliver(message.events);
    else if (message.type === "resize") resize(message);
  } catch (error) {
    fail(error);
  }
});