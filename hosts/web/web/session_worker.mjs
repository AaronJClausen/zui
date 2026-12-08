import { importedMemoryLimits, startThreads } from "./shared_module.mjs";
import { parentPort } from "./worker_port.mjs";

const parent = await parentPort();
let session = null;
let memory = null;

function textAt(address) {
  const bytes = new Uint8Array(memory.buffer);
  const start = address >>> 0;
  return new TextDecoder().decode(bytes.slice(start, bytes.indexOf(0, start)));
}

const errorName = () => textAt(session.zuiSessionErrorName());

async function start(wasm, steadyTimings) {
  const module = await WebAssembly.compile(wasm);
  memory = new WebAssembly.Memory(importedMemoryLimits(wasm));
  session = (await WebAssembly.instantiate(module, { env: { memory, performanceNow: () => performance.now() } })).exports;
  if (!session.zuiSessionInit()) throw new Error(`the application could not reserve its memory: ${errorName()}`);
  if (!steadyTimings) session.zuiTourTimeFramesOnClock?.();
  await startThreads(module, memory, {
    count: session.zuiSessionThreadCount(),
    stackTop: (index) => session.zuiSessionThreadStackTop(index) >>> 0,
    threadLocalStorage: (index) => session.zuiSessionThreadLocalStorage(index) >>> 0,
    entry: "zuiSessionRunThread",
  });
}

function frame(now, previousDraw, records) {
  if (records.length > 0) {
    const room = session.zuiSessionRoomForRecords(records.length) >>> 0;
    if (room === 0) throw new Error(`no room for ${records.length} bytes of records: ${errorName()}`);
    new Uint8Array(memory.buffer, room, records.length).set(records);
    session.zuiSessionReceivedRecords(records.length);
  }
  const count = session.zuiSessionFrame(now, previousDraw);
  if (count < 0) throw new Error(`the application could not write its frame: ${errorName()}`);
  const bytes = new Uint8Array(memory.buffer, session.zuiSessionFrameBytes() >>> 0, count).slice();
  const tasks = { started: session.zuiSessionTasksStarted(), finished: session.zuiSessionTasksFinished(), refused: session.zuiSessionTasksRefused() };
  const sceneName = session.zuiTestCardNewestSceneName ? textAt(session.zuiTestCardNewestSceneName()) : null;
  return { bytes, tasks, sceneName, frameMicroseconds: session.zuiTourNewestFrameMicroseconds?.() ?? null, wakeAt: session.zuiSessionNextWakeMilliseconds() };
}

parent.listen(async (message) => {
  try {
    if (message.type === "start") {
      await start(message.wasm, message.steadyTimings ?? false);
      parent.post({ type: "ready", sceneCount: session.zuiTestCardSceneCount?.() ?? null });
    } else if (message.type === "frame") {
      const answer = frame(message.now, message.previousDraw, message.records);
      parent.post({ type: "frame", ...answer }, [answer.bytes.buffer]);
    }
  } catch (error) {
    parent.post({ type: "failed", error: error.message });
  }
});
