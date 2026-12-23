import { InputRecorder, messageSink, serviceFailures } from "./input_recorder.mjs";
import { followPageEnvironment } from "./page_environment.mjs";
import { HiddenTextField } from "./page_text_field.mjs";
import { Inbox, startWorker } from "./worker_port.mjs";

const canvasId = 0;

function measure(canvas) {
  const bounds = canvas.getBoundingClientRect();
  return { cssSize: [bounds.width, bounds.height], devicePixelRatio: globalThis.devicePixelRatio ?? 1 };
}

const yearsOfOffsetsBefore = 10;
const yearsOfOffsetsAfter = 20;

// A TZif file of the zone's offsets, which `Intl` gives only one instant at a
// time: the changes from ten years before now to twenty after, each found to
// the second. An offset held for less than two weeks can be missed, and the
// last holds from then on.
//
//   const { name, file } = timeZoneFile("Europe/Paris", Date.now());
export function timeZoneFile(askedName, nowMilliseconds) {
  const format = new Intl.DateTimeFormat("en-US", {
    ...(askedName === "" ? {} : { timeZone: askedName }),
    calendar: "gregory", numberingSystem: "latn", hourCycle: "h23",
    year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric",
  });
  const offsetAt = (second) => {
    const shown = Object.fromEntries(format.formatToParts(second * 1000).map(({ type, value }) => [type, Number(value)]));
    return Date.UTC(shown.year, shown.month - 1, shown.day, shown.hour, shown.minute, shown.second) / 1000 - second;
  };
  const secondsInDay = 86400;
  const secondsInYear = 365.25 * secondsInDay;
  const now = Math.floor(nowMilliseconds / 1000);
  const last = now + yearsOfOffsetsAfter * secondsInYear;
  let sampled = now - yearsOfOffsetsBefore * secondsInYear;
  let offset = offsetAt(sampled);
  const offsets = [offset];
  const changes = [];
  while (sampled < last) {
    let after = sampled + 14 * secondsInDay;
    const next = after;
    const offsetAfter = offsetAt(after);
    if (offsetAfter !== offset) {
      let before = sampled;
      while (after - before > 1) {
        const middle = Math.floor((before + after) / 2);
        if (offsetAt(middle) === offset) before = middle;
        else after = middle;
      }
      offset = offsetAt(after);
      if (!offsets.includes(offset)) offsets.push(offset);
      changes.push({ at: after, type: offsets.indexOf(offset) });
    }
    sampled = offset === offsetAfter ? next : after;
  }
  return { name: askedName || format.resolvedOptions().timeZone, file: tzifOf(offsets, changes) };
}

function tzifOf(offsets, changes) {
  const headerLength = 44;
  const emptyBlockLength = 6 + 1;
  const designation = "-00\0";
  const blockLength = changes.length * 9 + offsets.length * 6 + designation.length;
  const footer = "\n\n";
  const file = new Uint8Array(headerLength + emptyBlockLength + headerLength + blockLength + footer.length);
  const view = new DataView(file.buffer);
  const writeAscii = (at, text) => file.set([...text].map((character) => character.charCodeAt(0)), at);
  const writeHeader = (at, changeCount, typeCount, designationLength) => {
    writeAscii(at, "TZif2");
    [0, 0, 0, changeCount, typeCount, designationLength].forEach((count, index) => view.setUint32(at + 20 + index * 4, count));
  };
  writeHeader(0, 0, 1, 1);
  const second = headerLength + emptyBlockLength;
  writeHeader(second, changes.length, offsets.length, designation.length);
  const instants = second + headerLength;
  const types = instants + changes.length * 8;
  const offsetTypes = types + changes.length;
  changes.forEach(({ at, type }, index) => {
    view.setBigInt64(instants + index * 8, BigInt(at));
    file[types + index] = type;
  });
  offsets.forEach((offset, index) => view.setInt32(offsetTypes + index * 6, offset));
  writeAscii(offsetTypes + offsets.length * 6, designation + footer);
  return file;
}

// `stopped` gets a failure after the start; an earlier one rejects.
//
//   const host = await runOnHost(canvas, new URL("zui-tour.wasm", location.href), (error) => show(error));
//   host.stop();
export async function runOnHost(canvas, moduleUrl, stopped) {
  if (!globalThis.crossOriginIsolated) throw new Error("the page is not cross-origin isolated, so its worker cannot share the module's memory");
  const worker = await startWorker(new URL("./host_worker.mjs", import.meta.url));
  const inbox = new Inbox(worker);
  const sink = messageSink((events) => worker.post({ type: "events", events }));
  const recorder = new InputRecorder(canvas, null, () => sink.flush(), { sink });
  const textField = new HiddenTextField(canvas, sink, () => sink.flush());

  let measured = measure(canvas);
  const offscreen = canvas.transferControlToOffscreen();
  const environment = followPageEnvironment(sink, () => sink.flush());
  const environmentEvents = sink.take();
  worker.post({ type: "start", moduleUrl: String(moduleUrl), canvas: offscreen, canvasId, ...measured, environmentEvents, pageTimeOrigin: performance.timeOrigin }, [offscreen]);

  function resized() {
    const now = measure(canvas);
    const changed = now.cssSize[0] !== measured.cssSize[0] || now.cssSize[1] !== measured.cssSize[1] || now.devicePixelRatio !== measured.devicePixelRatio;
    measured = now;
    if (changed) worker.post({ type: "resize", ...now });
  }
  let measuring = false;
  function measureSoon() {
    if (measuring) return;
    measuring = true;
    requestAnimationFrame(() => {
      measuring = false;
      resized();
    });
  }
  const resizes = new ResizeObserver(measureSoon);
  resizes.observe(canvas);
  let scaleQuery = null;
  function followTheScale() {
    scaleQuery = matchMedia(`(resolution: ${globalThis.devicePixelRatio ?? 1}dppx)`);
    scaleQuery.addEventListener("change", scaleChanged, { once: true });
  }
  function scaleChanged() {
    measureSoon();
    followTheScale();
  }
  followTheScale();

  async function readClipboard(id) {
    try {
      if (!navigator.clipboard) throw new Error("no clipboard");
      sink.clipboardText(id, await navigator.clipboard.readText());
    } catch (error) {
      sink.clipboardFailed(id, error?.name === "NotAllowedError" ? serviceFailures.denied : serviceFailures.unavailable);
    }
    sink.flush();
  }

  function readTimeZone(id, askedName) {
    try {
      const { name, file } = timeZoneFile(askedName, Date.now());
      sink.timeZone(id, name, file);
    } catch {
      sink.timeZoneFailed(id, serviceFailures.unavailable);
    }
    sink.flush();
  }

  let running = true;
  function stop() {
    if (!running) return;
    running = false;
    resizes.disconnect();
    scaleQuery.removeEventListener("change", scaleChanged);
    recorder.detach();
    textField.detach();
    environment.stop();
    worker.terminate();
  }

  try {
    await inbox.expect("started");
  } catch (error) {
    stop();
    throw error;
  }
  canvas.focus();
  (async () => {
    for (;;) {
      const message = await inbox.take();
      if (message.type === "cursor") canvas.style.cursor = message.cursor;
      else if (message.type === "textInput") textField.show(message.session);
      else if (message.type === "clipboardWrite") navigator.clipboard?.writeText(message.text).catch(() => {});
      else if (message.type === "clipboardRead") readClipboard(message.id);
      else if (message.type === "timeZoneRead") readTimeZone(message.id, message.name);
      else if (message.type === "openUrl") window.open(message.url, "_blank", "noopener");
    }
  })().catch((error) => {
    stop();
    stopped(error);
  });
  return { canvas, worker, stop };
}
