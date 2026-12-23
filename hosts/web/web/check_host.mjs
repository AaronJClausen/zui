import { readdir } from "node:fs/promises";
import { extname, join, relative, sep } from "node:path";
import { openHeadlessPage } from "./headless_page.mjs";

const watchdogMilliseconds = 120_000;
const settleMilliseconds = 10_000;
const [chromiumPath, tourDirectory] = process.argv.slice(2);

const contentTypes = {
  ".html": "text/html",
  ".js": "text/javascript",
  ".mjs": "text/javascript",
  ".wasm": "application/wasm",
  ".txt": "text/plain",
};
const isolationHeaders = {
  "Cross-Origin-Opener-Policy": "same-origin",
  "Cross-Origin-Embedder-Policy": "require-corp",
};

const served = {};
for (const entry of await readdir(tourDirectory, { recursive: true, withFileTypes: true })) {
  if (!entry.isFile()) continue;
  const path = join(entry.parentPath, entry.name);
  const url = `/${relative(tourDirectory, path).split(sep).join("/")}`;
  served[url === "/index.html" ? "/" : url] = { path, type: contentTypes[extname(path)] ?? "application/octet-stream" };
}

const screens = [
  { left: 0, scale: 1 },
  { left: 800, scale: 1.5 },
  { left: 2000, scale: 2 },
];
const screenInfo = "{0,0 800x600}{800,0 1200x900 devicePixelRatio=1.5}{2000,0 1600x1200 devicePixelRatio=2}";

let page = null;

async function fail(message) {
  console.error(`check_host: ${message}`);
  await page?.close();
  process.exit(1);
}

const watchdog = setTimeout(() => fail(`not done after ${watchdogMilliseconds / 1000} s`), watchdogMilliseconds);

try {
  page = await openHeadlessPage(chromiumPath, served, { headers: isolationHeaders, attachWorkers: true, screenInfo });
} catch (error) {
  await fail(error.message);
}
const { evaluate, send } = page;
const sendToBrowserOrFail = (method, params) => page.sendToBrowser(method, params).catch((error) => fail(`${method}: ${error.message}`));
const inWorkerOrNot = (expression) => page.evaluateInWorker("host_worker.mjs", expression);
const inWorker = (expression) => inWorkerOrNot(expression).catch((error) => fail(`the worker: ${[error.message, ...page.pageErrors].join("\n")}`));

async function failures() {
  const hostFailure = await evaluate("window.hostFailure ?? null");
  return [...page.pageErrors, ...(hostFailure ? [hostFailure] : [])];
}

async function waitUntil(condition, what) {
  const pollMilliseconds = 50;
  for (let waited = 0; !(await condition()); waited += pollMilliseconds) {
    const failed = await failures();
    if (failed.length > 0) await fail(`the page failed: ${failed.join("\n")}`);
    if (waited >= settleMilliseconds) await fail(`${what} within ${settleMilliseconds / 1000} s`);
    await new Promise((resolve) => setTimeout(resolve, pollMilliseconds));
  }
}

await waitUntil(() => inWorkerOrNot("zuiHost.framesDrawn > 0").catch(() => false), "the worker drew no frame");

const pageMeasured = await evaluate(`(async () => {
  const probe = document.createElement("span");
  probe.style.cssText = "display: none; color: AccentColor";
  document.documentElement.append(probe);
  const [red, green, blue] = getComputedStyle(probe).color.match(/\\d+/g).map((channel) => Number(channel).toString(16).padStart(2, "0"));
  probe.remove();
  const battery = await navigator.getBattery?.().catch(() => null);
  return { locale: navigator.language, window_focused: String(document.hasFocus()), accent: \`#\${red}\${green}\${blue}\`, power: battery && !battery.charging ? "battery" : "plugged" };
})()`);
if (!/^#[0-9a-f]{6}$/.test(pageMeasured.accent)) await fail(`the page's AccentColor read as ${JSON.stringify(pageMeasured.accent)}, not a color`);
const firstSettings = { theme: "light", contrast: "normal", reduced_motion: "false", reduced_transparency: "false", text_scale: "1", direction: "left_to_right", ...pageMeasured };
// The battery answers after the first settings are sent.
await waitUntil(async () => (await inWorker("zuiHost.settings.power")) === pageMeasured.power, `the worker did not hear the page's power become ${pageMeasured.power}`);
const deliveredFirst = await inWorker("zuiHost.settings");
for (const [name, value] of Object.entries(firstSettings)) {
  if (deliveredFirst[name] !== value) await fail(`the worker's first settings had ${name} ${JSON.stringify(deliveredFirst[name])}, not the page's ${JSON.stringify(value)}`);
}

await inWorker(`(() => {
  globalThis.canvasPixels = () => {
    const gl = zuiHost.canvases.get(0).getContext("webgl2");
    const pixels = new Uint32Array(gl.drawingBufferWidth * gl.drawingBufferHeight);
    gl.readPixels(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(pixels.buffer));
    return pixels;
  };
  globalThis.distinctColors = () => new Set(canvasPixels()).size;
  globalThis.kept = {};
  globalThis.keepPixels = (name) => {
    kept[name] = canvasPixels();
    return kept[name].length;
  };
  globalThis.meanLuminance = () => {
    const pixels = canvasPixels();
    let sum = 0;
    for (const pixel of pixels) sum += 0.2126 * (pixel & 0xff) + 0.7152 * ((pixel >>> 8) & 0xff) + 0.0722 * ((pixel >>> 16) & 0xff);
    return sum / pixels.length;
  };
  globalThis.differingFrom = (name) => {
    const now = canvasPixels();
    const then = kept[name];
    if (now.length !== then.length) return 1;
    let differing = 0;
    for (let index = 0; index < now.length; index += 1) if (now[index] !== then[index]) differing += 1;
    return differing / now.length;
  };
  return true;
})()`);

const redrawsReceived = () => inWorker("zuiHost.module.zuiTourRedrawsReceivedForCheck()");
async function expectRedrawAfter(what, act) {
  const before = await redrawsReceived();
  await act();
  await waitUntil(async () => (await redrawsReceived()) > before, `the tour's records carried no .redraw after ${what}`);
}

// At one CSS size, nothing but the change of scale tells the page to measure
// the canvas. `Emulation.setDeviceMetricsOverride` changes the scale without
// telling media queries, so the window moves between screens.
await evaluate(`(Object.assign(host.canvas.style, { width: "320px", height: "200px" }), true)`);
const { windowId } = await send("Browser.getWindowForTarget");
for (const { left, scale } of [...screens.slice(1), screens[0]]) {
  await send("Browser.setWindowBounds", { windowId, bounds: { left, top: 0 } });
  await waitUntil(() => evaluate(`devicePixelRatio === ${scale}`), `the window did not move to the screen of scale ${scale}`);
  await waitUntil(() => inWorker(`((canvas) => canvas.width === ${320 * scale} && canvas.height === ${200 * scale})(zuiHost.canvases.get(0))`), `the canvas was not drawn at the scale of ${scale} its window moved to`);
}
await evaluate(`(Object.assign(host.canvas.style, { width: "", height: "" }), true)`);

await expectRedrawAfter("the canvas was resized", () => send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 800, deviceScaleFactor: 1.25, mobile: false }));
await waitUntil(() => inWorker("((canvas) => canvas.width === 1600 && canvas.height === 1000)(zuiHost.canvases.get(0))"), "the canvas was not drawn at its new size");

const pause = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));
await pause(500);
const distinctColors = await inWorker("distinctColors()");
const fewestDistinctColors = 64;
if (distinctColors < fewestDistinctColors) await fail(`the canvas shows ${distinctColors} colors, not a frame of the tour`);

await evaluate(`(() => {
  window.animationFrameTimestamps = [];
  const keepTimestamp = (timestamp) => {
    animationFrameTimestamps.push(timestamp);
    requestAnimationFrame(keepTimestamp);
  };
  requestAnimationFrame(keepTimestamp);
  return true;
})()`);

const animationSettleMilliseconds = 1_000;
const idleMilliseconds = 2_000;
// A wait can span one more of the tour's once-a-second heartbeats.
const heartbeatTurnsMost = (milliseconds) => Math.floor(milliseconds / 1000) + 1;
const idleTurnsMost = heartbeatTurnsMost(idleMilliseconds);
const quietMilliseconds = 1_000;
const quietTurnsMost = heartbeatTurnsMost(quietMilliseconds);
const animationFramesFewest = 30;

// On a busy machine, the worker can take and animate the last screen change
// this late. One that never sleeps fails the measurement that follows.
async function untilWorkerQuiet() {
  for (let waited = 0; waited < settleMilliseconds; waited += quietMilliseconds) {
    const before = await inWorker("zuiHost.turns");
    await pause(quietMilliseconds);
    if ((await inWorker("zuiHost.turns")) - before <= quietTurnsMost) return;
  }
}

async function idleTurns(screen) {
  await untilWorkerQuiet();
  const counts = async () => ({ ...(await inWorker("({ turns: zuiHost.turns, drawn: zuiHost.framesDrawn })")), animation: await evaluate("animationFrameTimestamps.length") });
  const before = await counts();
  await pause(idleMilliseconds);
  const after = await counts();
  const turns = after.turns - before.turns;
  const drawn = after.drawn - before.drawn;
  const animation = after.animation - before.animation;
  const seconds = idleMilliseconds / 1000;
  if (animation < animationFramesFewest) await fail(`the page saw ${animation} animation frames in ${seconds} s, too few to tell whether the tour sleeps`);
  if (turns > idleTurnsMost) await fail(`the worker took ${turns} turns in ${seconds} s idle on ${screen}, of the display's ${animation} frames, so it never sleeps`);
  const animationFrameTimestamps = await evaluate(`animationFrameTimestamps.slice(${before.animation}, ${after.animation})`);
  return { turns, drawn, animation, animationFrameTimestamps };
}

async function expectDrawnAfter(what, act) {
  const before = await inWorker("zuiHost.framesDrawn");
  await act();
  await waitUntil(async () => (await inWorker("zuiHost.framesDrawn")) > before, `the worker drew no frame after ${what}`);
}

const control = 2;
async function chord(key, code, windowsVirtualKeyCode) {
  await send("Input.dispatchKeyEvent", { type: "rawKeyDown", key: "Control", code: "ControlLeft", windowsVirtualKeyCode: 17, modifiers: control });
  await send("Input.dispatchKeyEvent", { type: "rawKeyDown", key, code, windowsVirtualKeyCode, modifiers: control });
  await send("Input.dispatchKeyEvent", { type: "keyUp", key, code, windowsVirtualKeyCode, modifiers: control });
  await send("Input.dispatchKeyEvent", { type: "keyUp", key: "Control", code: "ControlLeft", windowsVirtualKeyCode: 17 });
}

const screenChangeFewest = 0.05;

const textFieldFocused = () => evaluate(`document.activeElement?.tagName === "TEXTAREA"`);
async function pressKey(key, code, windowsVirtualKeyCode) {
  await send("Input.dispatchKeyEvent", { type: "rawKeyDown", key, code, windowsVirtualKeyCode });
  await send("Input.dispatchKeyEvent", { type: "keyUp", key, code, windowsVirtualKeyCode });
}

async function showPage(title) {
  await chord("k", "KeyK", 75);
  await waitUntil(textFieldFocused, `Ctrl+K did not focus the command palette's query, to show ${title}`);
  const drawnBefore = await inWorker("zuiHost.framesDrawn");
  await send("Input.insertText", { text: title });
  await waitUntil(async () => (await inWorker("zuiHost.framesDrawn")) > drawnBefore, `the tour drew no frame after ${title} was typed into the command palette`);
  await pause(animationSettleMilliseconds);
  await inWorker("keepPixels('the palette')");
  await pressKey("Enter", "Enter", 13);
  await waitUntil(async () => !(await textFieldFocused()), `the command palette did not close after Enter chose ${title}`);
  await waitUntil(async () => (await inWorker("differingFrom('the palette')")) > screenChangeFewest, `the canvas did not change after the command palette chose ${title}`);
}

await showPage("Handbook");
const handbookIdle = await idleTurns("the Handbook");

const railColumn = 50;
const railStep = 16;
const cursorPatienceMilliseconds = 500;
async function moveOntoARailRow() {
  const pointerShown = () => evaluate(`host.canvas.style.cursor === "pointer"`);
  for (let y = 80; y < 800; y += railStep) {
    await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: railColumn, y });
    for (let waited = 0; waited < cursorPatienceMilliseconds; waited += 50) {
      if (await pointerShown()) return;
      await pause(50);
    }
  }
  await fail("the canvas did not show the pointer cursor over any row of the rail");
}
await expectDrawnAfter("the mouse moved over the rail", moveOntoARailRow);
await idleTurns("the Handbook, under the mouse");

await inWorker("keepPixels('handbook')");
await expectDrawnAfter("Ctrl+PageDown", () => chord("PageDown", "PageDown", 34));
await waitUntil(async () => (await inWorker("differingFrom('handbook')")) > screenChangeFewest, "the canvas still showed the Handbook after Ctrl+PageDown");
const nextScreenChange = await inWorker("differingFrom('handbook')");

await showPage("Settings");
const settingsIdle = await idleTurns("Settings");

await waitUntil(async () => (await inWorker("zuiHost.module.zuiTourRefreshNanosecondsForCheck()")) > 0, "the host measured no refresh");
const refreshMilliseconds = (await inWorker("zuiHost.module.zuiTourRefreshNanosecondsForCheck()")) / 1e6;
// A busy machine misses animation frames, which lengthens intervals but never
// shortens them, so the display's refresh is among the shortest.
function displayRefreshMilliseconds(timestamps) {
  const shortestFirst = timestamps.slice(1).map((timestamp, i) => timestamp - timestamps[i]).sort((a, b) => a - b);
  return shortestFirst[Math.floor(shortestFirst.length / 10)];
}
const displayHertz = 1000 / displayRefreshMilliseconds(handbookIdle.animationFrameTimestamps);
const refreshHertz = 1000 / refreshMilliseconds;
const refreshDisagreementMost = 0.15;
if (Math.abs(refreshHertz - displayHertz) > refreshDisagreementMost * displayHertz) {
  await fail(`the host measured a refresh of ${refreshMilliseconds.toFixed(2)} ms, ${refreshHertz.toFixed(1)} Hz, but the page's animation frames came at ${displayHertz.toFixed(1)} Hz`);
}
if ((await inWorker("zuiHost.module.zuiTourLastShownFrameNumberForCheck()")) === 0) await fail("the host's clock reported no frame shown after the tour drew");

await inWorker("keepPixels('before the loss')");
const memoryBytes = () => inWorker("zuiHost.memory.buffer.byteLength");
const memoryBeforeTheLosses = await memoryBytes();
await inWorker("(globalThis.loseContext = zuiHost.canvases.get(0).getContext('webgl2').getExtension('WEBGL_lose_context'), true)");
async function loseAndRestoreContext(loss) {
  await inWorker("(loseContext.loseContext(), true)");
  await waitUntil(() => inWorker(`zuiHost.contextsLost === ${loss}`), "the worker did not hear its context was lost");
  await pause(200);
  const drawnWhileLost = await inWorker("zuiHost.framesDrawn");
  const redrawsBeforeRestore = await redrawsReceived();
  await inWorker("(loseContext.restoreContext(), true)");
  await waitUntil(() => inWorker(`zuiHost.contextsRestored === ${loss}`), "the worker did not hear its context was restored");
  await waitUntil(async () => (await redrawsReceived()) > redrawsBeforeRestore, "the tour's records carried no .redraw after the context was restored");
  await waitUntil(async () => (await inWorker("zuiHost.framesDrawn")) > drawnWhileLost, "the worker drew no frame after its context was restored");
}
const contextLosses = 10;
for (let loss = 1; loss <= contextLosses; loss += 1) await loseAndRestoreContext(loss);
const memoryGrowth = (await memoryBytes()) - memoryBeforeTheLosses;
if (memoryGrowth !== 0) await fail(`the module's memory grew by ${memoryGrowth} bytes over ${contextLosses} lost contexts`);
await pause(500);
const restoredChange = await inWorker("differingFrom('before the loss')");
const restoredFromHandbook = await inWorker("differingFrom('handbook')");
const keptScreenChangeMost = 0.02;
if (restoredChange > keptScreenChangeMost) await fail(`after the context came back, ${(restoredChange * 100).toFixed(1)}% of the canvas differs from the screen before it was lost`);
if (restoredFromHandbook <= screenChangeFewest) await fail("after the context came back, the canvas shows the Handbook, not the screen the tour was on");
const restoredColors = await inWorker("distinctColors()");
if (restoredColors < fewestDistinctColors) await fail(`after the context came back, the canvas shows ${restoredColors} colors`);

// `Emulation.setEmulatedMedia` replaces every feature it was given before.
const emulatedMedia = { "prefers-color-scheme": "light", "prefers-contrast": "no-preference", "prefers-reduced-motion": "no-preference", "prefers-reduced-transparency": "no-preference" };
async function emulateMedia(changes) {
  Object.assign(emulatedMedia, changes);
  await send("Emulation.setEmulatedMedia", { features: Object.entries(emulatedMedia).map(([name, value]) => ({ name, value })) });
}

async function expectSetting(name, value, act) {
  const before = await inWorker("zuiHost.framesDrawn");
  await act();
  await waitUntil(async () => (await inWorker(`zuiHost.settings[${JSON.stringify(name)}]`)) === value, `the worker did not hear the page's ${name} become ${value}`);
  await waitUntil(async () => (await inWorker("zuiHost.framesDrawn")) > before, `the worker drew no frame after the page's ${name} became ${value}`);
}

const luminanceChangeFewest = 20;
await expectSetting("theme", "dark", () => emulateMedia({ "prefers-color-scheme": "dark" }));
await pause(300);
const darkLuminance = await inWorker("meanLuminance()");
await expectSetting("theme", "light", () => emulateMedia({ "prefers-color-scheme": "light" }));
await waitUntil(async () => (await inWorker("meanLuminance()")) > darkLuminance + luminanceChangeFewest, "the canvas did not lighten when the page preferred a light scheme");
const lightLuminance = await inWorker("meanLuminance()");
await expectSetting("theme", "dark", () => emulateMedia({ "prefers-color-scheme": "dark" }));
await waitUntil(async () => (await inWorker("meanLuminance()")) < lightLuminance - luminanceChangeFewest, "the canvas did not darken again when the page preferred a dark scheme");

const contrastChangeFewest = 0.005;
await pause(300);
await inWorker("keepPixels('normal contrast')");
await expectSetting("contrast", "high", () => emulateMedia({ "prefers-contrast": "more" }));
await waitUntil(async () => (await inWorker("differingFrom('normal contrast')")) > contrastChangeFewest, "the canvas did not change when the page preferred more contrast");
const contrastChange = await inWorker("differingFrom('normal contrast')");
await expectSetting("contrast", "normal", () => emulateMedia({ "prefers-contrast": "no-preference" }));
await waitUntil(async () => (await inWorker("differingFrom('normal contrast')")) < keptScreenChangeMost, "the canvas did not return to normal contrast");

await inWorker("keepPixels('left to right')");
await expectSetting("direction", "right_to_left", () => evaluate(`(document.documentElement.dir = "rtl", true)`));
const rightToLeftDocumentChange = await inWorker("differingFrom('left to right')");
if (rightToLeftDocumentChange > keptScreenChangeMost) await fail(`${(rightToLeftDocumentChange * 100).toFixed(1)}% of the canvas changed when the page's direction became right to left, though the tour shows English, which reads left to right`);
await expectSetting("direction", "left_to_right", () => evaluate(`(document.documentElement.removeAttribute("dir"), true)`));

await expectSetting("reduced_transparency", "true", () => emulateMedia({ "prefers-reduced-transparency": "reduce" }));
await expectSetting("reduced_transparency", "false", () => emulateMedia({ "prefers-reduced-transparency": "no-preference" }));
// The protocol cannot change `navigator.language` for a loaded page.
const otherLanguage = "ar-EG";
await expectSetting("locale", otherLanguage, () => evaluate(`(Object.defineProperty(navigator, "language", { value: ${JSON.stringify(otherLanguage)}, configurable: true }), dispatchEvent(new Event("languagechange")), true)`));
await waitUntil(() => inWorker(`zuiHost.settings.hour_cycle === "h12" && zuiHost.settings.first_weekday === "saturday"`), `the worker did not hear ${otherLanguage}'s hour cycle and first weekday`);
await expectSetting("locale", pageMeasured.locale, () => evaluate(`(delete navigator.language, dispatchEvent(new Event("languagechange")), true)`));
await expectSetting("text_scale", "1.25", () => evaluate(`(document.documentElement.style.fontSize = "20px", true)`));
await expectSetting("text_scale", "1", () => evaluate(`(document.documentElement.style.removeProperty("font-size"), true)`));

await pause(300);
await inWorker("keepPixels('before hidden')");
const { targetId: otherTab } = await send("Target.createTarget", { url: "about:blank" });
await waitUntil(() => inWorker(`zuiHost.pageShown === false && zuiHost.settings.window_focused === "false"`), "the worker did not hear the page was hidden and lost the focus");
await waitUntil(() => inWorker("zuiHost.module.zuiTourBackgroundsReceivedForCheck() === 1"), "the tour's records carried no .background once the page was hidden");
await pause(animationSettleMilliseconds);
const hiddenMilliseconds = 1_500;
const beforeHidden = await inWorker("({ turns: zuiHost.turns, drawn: zuiHost.framesDrawn })");
await pause(hiddenMilliseconds);
const afterHidden = await inWorker("({ turns: zuiHost.turns, drawn: zuiHost.framesDrawn })");
const drawnWhileHidden = afterHidden.drawn - beforeHidden.drawn;
const turnsWhileHidden = afterHidden.turns - beforeHidden.turns;
if (drawnWhileHidden > 0) await fail(`the worker drew ${drawnWhileHidden} frames in ${hiddenMilliseconds / 1000} s while the page was hidden`);
const redrawsWhileHidden = await redrawsReceived();
await send("Page.bringToFront");
await waitUntil(() => inWorker(`zuiHost.pageShown === true && zuiHost.settings.window_focused === "true"`), "the worker did not hear the page was shown and had the focus");
await waitUntil(async () => (await redrawsReceived()) > redrawsWhileHidden, "the tour's records carried no .redraw once the page was shown again");
if ((await inWorker("zuiHost.module.zuiTourForegroundsReceivedForCheck()")) !== 1) await fail("the tour's records carried no .foreground once the page was shown again");
await waitUntil(async () => (await inWorker("zuiHost.framesDrawn")) > afterHidden.drawn, "the worker drew no frame once the page was shown again");
await pause(500);
const shownChange = await inWorker("differingFrom('before hidden')");
if (shownChange > keptScreenChangeMost) await fail(`once the page was shown again, ${(shownChange * 100).toFixed(1)}% of the canvas differs from before it was hidden`);
await send("Target.closeTarget", { targetId: otherTab });

// Shows Sea state 9, whose wall moves unless motion is reduced.
await showPage("make waves");
// CI's software rendering draws the wall only a few times a second, so its
// turns are compared with the heartbeat's, not with the display's rate.
const movingMilliseconds = 4_000;
const movingTurnsFewest = heartbeatTurnsMost(movingMilliseconds) + 1;
const wallMovedFewest = screenChangeFewest;
const wallCounts = () => inWorker("({ turns: zuiHost.turns, drawn: zuiHost.framesDrawn, animationFrames: zuiHost.animationFrames, shown: zuiHost.module.zuiTourLastShownFrameNumberForCheck() })");
async function wallMovement() {
  await pause(animationSettleMilliseconds);
  await inWorker("keepPixels('the wall')");
  const before = await wallCounts();
  const windowStart = await inWorker("performance.now()");
  await pause(movingMilliseconds);
  const after = await wallCounts();
  const presentedAnimationFrames = await inWorker(`zuiHost.presents.filter(({ at }) => at >= ${windowStart}).map(({ animationFrameAt }) => animationFrameAt)`);
  const animationFrameIntervals = presentedAnimationFrames.slice(1).map((time, index) => time - presentedAnimationFrames[index]);
  return {
    shortestAnimationFrameInterval: Math.min(...animationFrameIntervals),
    turns: after.turns - before.turns,
    drawn: after.drawn - before.drawn,
    animationFrames: after.animationFrames - before.animationFrames,
    shownAdvanced: after.shown - before.shown,
    moved: await inWorker("differingFrom('the wall')"),
  };
}
async function expectWallMoving(when) {
  const movement = await wallMovement();
  const seconds = movingMilliseconds / 1000;
  if (movement.drawn > movement.animationFrames + 1) await fail(`the worker drew ${movement.drawn} frames in ${seconds} s on Sea state 9${when}, more than the ${movement.animationFrames} animation frames the display gave it`);
  const presentedFasterThanTheDisplay = 0.75 * refreshMilliseconds;
  if (movement.shortestAnimationFrameInterval < presentedFasterThanTheDisplay) {
    await fail(`the worker presented two frames on animation frames ${movement.shortestAnimationFrameInterval.toFixed(1)} ms apart on Sea state 9${when}, faster than the display's ${refreshMilliseconds.toFixed(1)} ms`);
  }
  if (movement.shownAdvanced <= 0) await fail(`the host's clock reported no newer frame shown in ${seconds} s on Sea state 9${when}`);
  if (movement.turns < movingTurnsFewest) await fail(`the worker took ${movement.turns} turns in ${seconds} s on Sea state 9${when}, so its wall does not move`);
  if (movement.moved < wallMovedFewest) await fail(`${(movement.moved * 100).toFixed(1)}% of the canvas changed in ${seconds} s on Sea state 9${when}, so its wall does not move`);
  return movement;
}
const moving = await expectWallMoving("");
await expectSetting("reduced_motion", "true", () => emulateMedia({ "prefers-reduced-motion": "reduce" }));
const reducedMotionIdle = await idleTurns("Sea state 9, with reduced motion");
await inWorker("keepPixels('the still wall')");
await pause(quietMilliseconds);
const stillWallChange = await inWorker("differingFrom('the still wall')");
if (stillWallChange > keptScreenChangeMost) await fail(`${(stillWallChange * 100).toFixed(1)}% of the canvas changed in ${quietMilliseconds / 1000} s on Sea state 9 with reduced motion, so its wall still moves`);
await expectSetting("reduced_motion", "false", () => emulateMedia({ "prefers-reduced-motion": "no-preference" }));
const movingAgain = await expectWallMoving(" once motion was no longer reduced");

async function click({ x, y }) {
  await send("Input.dispatchMouseEvent", { type: "mousePressed", x, y, button: "left", buttons: 1, clickCount: 1 });
  await send("Input.dispatchMouseEvent", { type: "mouseReleased", x, y, button: "left", buttons: 0, clickCount: 1 });
}
const placedTextField = () => evaluate(`(({ left, top }, bounds) => [parseFloat(left) - bounds.left, parseFloat(top) - bounds.top])(document.activeElement.style, host.canvas.getBoundingClientRect())`);
await showPage("Settings");
await pause(animationSettleMilliseconds);
const tabsToAFieldMost = 40;
for (let presses = 0; !(await textFieldFocused()); presses += 1) {
  if (presses === tabsToAFieldMost) await fail(`${tabsToAFieldMost} presses of Tab reached no text field of Settings`);
  await expectDrawnAfter("Tab", () => pressKey("Tab", "Tab", 9));
}
const [caretX, caretY] = await placedTextField();
const titleBarWordmark = { x: 40, y: 24 };
await expectDrawnAfter("a press on the title bar", () => click(titleBarWordmark));
await waitUntil(async () => !(await textFieldFocused()), "a press on the title bar did not take the focus from the text field");
const fieldPoint = { x: caretX + 2, y: caretY + 8 };
await expectDrawnAfter("a click in the field", () => click(fieldPoint));
await waitUntil(textFieldFocused, "the page did not focus its hidden text field after a click in the field");
const placedField = await placedTextField();
const fieldReach = 200;
if (Math.abs(placedField[0] - fieldPoint.x) > fieldReach || Math.abs(placedField[1] - fieldPoint.y) > 20) await fail(`the hidden text field is at ${placedField}, not at the field's caret near ${[fieldPoint.x, fieldPoint.y]}`);

const textInModule = (start, byteCount) => inWorker(`new TextDecoder().decode(new Uint8Array(zuiHost.memory.buffer, zuiHost.module.${start}() >>> 0, zuiHost.module.${byteCount}() >>> 0).slice())`);
const textReceived = () => textInModule("zuiTourTextReceivedForCheck", "zuiTourTextReceivedBytesForCheck");
const compositionShown = () => textInModule("zuiTourCompositionForCheck", "zuiTourCompositionBytesForCheck");
const textInput = async () => JSON.parse(await inWorker("zuiHost.textInput"));
const fieldTextBefore = (await textInput()).text;
const receivedBefore = await textReceived();
await send("Input.dispatchKeyEvent", { type: "keyDown", key: "7", code: "Digit7", windowsVirtualKeyCode: 55, text: "7" });
await send("Input.dispatchKeyEvent", { type: "keyUp", key: "7", code: "Digit7", windowsVirtualKeyCode: 55 });
const composed = "日本語";
await send("Input.imeSetComposition", { text: "日本", selectionStart: 2, selectionEnd: 2 });
await waitUntil(async () => (await compositionShown()) === "日本", "the focused field was not given the composition");
const receivedWhileComposing = await textReceived();
if (receivedWhileComposing !== `${receivedBefore}7`) await fail(`while composing, the tour had received the text ${JSON.stringify(receivedWhileComposing)}, not only the typed key's`);
await send("Input.insertText", { text: composed });
const expectedText = `${receivedBefore}7${composed}`;
await waitUntil(async () => (await textReceived()).length >= expectedText.length, "the tour did not receive the typed key's and the composition's text");
await pause(500);
const receivedText = await textReceived();
if (receivedText !== expectedText) await fail(`the tour received the text ${JSON.stringify(receivedText)}, not ${JSON.stringify(expectedText)}, once each`);

if ((await compositionShown()) !== "") await fail("the focused field still shows a composition after its text was committed");
const fieldHolds = async (text) => {
  const { text: sessionText } = await textInput();
  return sessionText === text && (await evaluate("document.activeElement.value")) === text;
};
const [beforeTheClick, afterTheClick] = await (async () => {
  const { text } = await textInput();
  const typedAt = text.indexOf(`7${composed}`);
  return [text.slice(0, typedAt), text.slice(typedAt + 1 + composed.length)];
})();
if (beforeTheClick + afterTheClick !== fieldTextBefore) await fail(`the field's text-input session holds ${JSON.stringify((await textInput()).text)}, not ${JSON.stringify(fieldTextBefore)} with the typed text in it`);
await waitUntil(() => fieldHolds(`${beforeTheClick}7${composed}${afterTheClick}`), "the hidden text field did not hold the text of the field's session");
await evaluate("document.execCommand('delete')");
await waitUntil(() => fieldHolds(`${beforeTheClick}7日本${afterTheClick}`), "a deletion that no key made did not change the tour's field");

await sendToBrowserOrFail("Browser.grantPermissions", { origin: new URL(page.pageUrl).origin, permissions: ["clipboardReadWrite", "clipboardSanitizedWrite"] });
const copiedByTheWorker = "zui \u2713 copied from the worker";
if (!(await inWorker("zuiHost.module.zuiTourCopyForCheck()"))) await fail("the host refused to copy to the clipboard");
await waitUntil(async () => (await evaluate("navigator.clipboard.readText()")) === copiedByTheWorker, "the page's clipboard did not hold what the worker copied");
const copiedByThePage = "zui \u2713 copied by the page";
await evaluate(`navigator.clipboard.writeText(${JSON.stringify(copiedByThePage)}).then(() => true)`);
const pasted = () => inWorker(`(() => {
  const at = zuiHost.module.zuiTourPastedForCheck() >>> 0;
  const bytes = new Uint8Array(zuiHost.memory.buffer);
  return new TextDecoder().decode(bytes.slice(at, bytes.indexOf(0, at)));
})()`);
if (!(await inWorker("zuiHost.module.zuiTourPasteForCheck()"))) await fail("the host refused to read the clipboard");
await waitUntil(async () => (await pasted()) !== "", "the host did not answer the clipboard read");
const pastedText = await pasted();
if (pastedText !== copiedByThePage) await fail(`the clipboard read answered ${JSON.stringify(pastedText)}, not what the page copied, ${JSON.stringify(copiedByThePage)}`);

const parisChanges = await evaluate(`import(new URL("./host_page.mjs", location.href)).then(({ timeZoneFile }) => {
  const view = new DataView(timeZoneFile("Europe/Paris", Date.UTC(2026, 0, 1)).file.buffer);
  const secondHeader = 44 + 7;
  const count = view.getUint32(secondHeader + 32);
  return Array.from({ length: count }, (_, index) => new Date(Number(view.getBigInt64(secondHeader + 44 + index * 8)) * 1000).toISOString());
})`);
for (const change of ["2026-03-29T01:00:00.000Z", "2026-10-25T01:00:00.000Z"]) {
  if (!parisChanges.includes(change)) await fail(`the page's file for Europe/Paris lacks the change of ${change}: ${parisChanges.join(", ")}`);
}

const failed = await failures();
if (failed.length > 0) await fail(`the page failed: ${failed.join("\n")}`);

clearTimeout(watchdog);
await page.close();
const perSecond = ({ turns, animation }) => `${(turns / (idleMilliseconds / 1000)).toFixed(1)} turns a second of the display's ${(animation / (idleMilliseconds / 1000)).toFixed(0)}`;
console.log(
  `check_host: the worker drew ${distinctColors} colors at 1600×1000; idle, ${perSecond(handbookIdle)} on the Handbook and ${perSecond(settingsIdle)} on Settings; ` +
    `the mouse over the rail showed the pointer and Ctrl+PageDown changed ${(nextScreenChange * 100).toFixed(0)}% of the canvas; ` +
    `after a lost context came back, ${(restoredChange * 100).toFixed(2)}% of Settings differs from before; ` +
    `the canvas's luminance went from ${darkLuminance.toFixed(0)} dark to ${lightLuminance.toFixed(0)} light, more contrast changed ${(contrastChange * 100).toFixed(1)}% of it ` +
    `and a right-to-left document ${(rightToLeftDocumentChange * 100).toFixed(2)}%; hidden, the worker drew no frame and took ${turnsWhileHidden} turns in ${hiddenMilliseconds / 1000} s; ` +
    `its clock measured a refresh of ${refreshMilliseconds.toFixed(2)} ms (${refreshHertz.toFixed(1)} Hz) against the ${displayHertz.toFixed(1)} Hz of the page's animation frames, ${handbookIdle.animation} in ${idleMilliseconds / 1000} s; ` +
    `on Sea state 9 it drew ${moving.drawn} frames on ${moving.animationFrames} animation frames, the nearest ${moving.shortestAnimationFrameInterval.toFixed(0)} ms apart, and took ${moving.turns} turns in ${movingMilliseconds / 1000} s, moving ${(moving.moved * 100).toFixed(0)}% of the canvas, ` +
    `${reducedMotionIdle.turns} in ${idleMilliseconds / 1000} s with reduced motion, changing ${(stillWallChange * 100).toFixed(2)}% in ${quietMilliseconds / 1000} s, and ${movingAgain.turns} after; ` +
    `Settings' hidden text field took ${JSON.stringify(receivedText.slice(receivedBefore.length))} once, its composition shown first, and a deletion no key made, and the clipboard went both ways`,
);