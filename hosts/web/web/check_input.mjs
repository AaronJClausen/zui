import { spawn } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { deepStrictEqual } from "node:assert";
import { openHeadlessPage } from "./headless_page.mjs";
import { byteOffset, changeBetween, composedRange, insertedOver, utf16Offset } from "./text_changes.mjs";

const watchdogMilliseconds = 120_000;
const [chromiumPath, wasmPath, replayPath] = process.argv.slice(2);
const webDirectory = dirname(fileURLToPath(import.meta.url));

let page = null;
let workDirectory = null;

async function cleanUp() {
  await page?.close();
  if (workDirectory) await rm(workDirectory, { recursive: true, force: true });
}

async function fail(message) {
  console.error(`check_input: ${message}`);
  await cleanUp();
  process.exit(1);
}

const watchdog = setTimeout(() => fail(`not done after ${watchdogMilliseconds / 1000} s`), watchdogMilliseconds);

try {
  const text = "aé日😀z";
  for (const [offset, bytes] of [[0, 0], [1, 1], [2, 3], [3, 6], [5, 10], [6, 11]]) {
    deepStrictEqual(byteOffset(text, offset), bytes);
    deepStrictEqual(utf16Offset(text, bytes), offset);
  }
  deepStrictEqual(utf16Offset(text, 8), 3);
  deepStrictEqual(utf16Offset(text, 99), 6);
  deepStrictEqual(utf16Offset(text, -1), 0);
  deepStrictEqual(insertedOver({ text: "aa", start: 1, end: 1 }, "aaa", 2), "a");
  deepStrictEqual(insertedOver({ text: "abc", start: 1, end: 2 }, "axyc", 3), "xy");
  deepStrictEqual(insertedOver({ text: "abc", start: 1, end: 2 }, "ac", 1), null);
  deepStrictEqual(insertedOver({ text: "abc", start: 3, end: 3 }, "xabc", 1), null);
  deepStrictEqual(changeBetween("same", "same"), null);
  deepStrictEqual(changeBetween("say teh", "say the"), { start: 5, end: 7, inserted: "he" });
  deepStrictEqual(changeBetween("a😀b", "a😁b"), { start: 1, end: 3, inserted: "😁" });
  deepStrictEqual(changeBetween("aaa", "aa"), { start: 2, end: 3, inserted: "" });
  deepStrictEqual(composedRange("say hello", "say hellos", "hellos", 10), { start: 4, end: 9 });
  deepStrictEqual(composedRange("ab", "axb", "x", 2), { start: 1, end: 1 });
  deepStrictEqual(composedRange("ab", "axyb", "xy", 2), { start: 1, end: 1 });
  deepStrictEqual(composedRange("ab", "cd", "x", 1), null);
} catch (error) {
  await fail(`the text's changes: ${error.message}`);
}

try {
  page = await openHeadlessPage(chromiumPath, {
    "/": { path: join(webDirectory, "check_input.html"), type: "text/html" },
    "/input_recorder.mjs": { path: join(webDirectory, "input_recorder.mjs"), type: "text/javascript" },
    "/page_text_field.mjs": { path: join(webDirectory, "page_text_field.mjs"), type: "text/javascript" },
    "/page_environment.mjs": { path: join(webDirectory, "page_environment.mjs"), type: "text/javascript" },
    "/text_changes.mjs": { path: join(webDirectory, "text_changes.mjs"), type: "text/javascript" },
    "/imports_drawing_nothing.mjs": { path: join(webDirectory, "imports_drawing_nothing.mjs"), type: "text/javascript" },
    "/zui-web.wasm": { path: wasmPath, type: "application/wasm" },
  });
} catch (error) {
  await fail(error.message);
}
const { evaluate, send } = page;

const records = [];
async function takeRecord(what) {
  const record = await evaluate("takeRecord()");
  if (page.pageErrors.length > 0) await fail(`the page failed: ${page.pageErrors.join("\n")}`);
  if (record === null) await fail(`no record was sent after ${what}`);
  records.push(Buffer.from(record, "base64"));
}

async function expectNoRecord(what) {
  if ((await evaluate("takeRecord()")) !== null) await fail(`a record was sent after ${what}`);
}

const pause = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));
const control = 2;
const keys = {
  Backspace: { code: "Backspace", windowsVirtualKeyCode: 8 },
  Control: { code: "ControlLeft", windowsVirtualKeyCode: 17 },
  3: { code: "Digit3", windowsVirtualKeyCode: 51 },
  PageDown: { code: "PageDown", windowsVirtualKeyCode: 34 },
  k: { code: "KeyK", windowsVirtualKeyCode: 75 },
  a: { code: "KeyA", windowsVirtualKeyCode: 65, text: "a" },
  b: { code: "KeyB", windowsVirtualKeyCode: 66, text: "b" },
  // A French layout's 2 key
  é: { code: "Digit2", windowsVirtualKeyCode: 50, text: "é" },
};

async function key(name, type, modifiers = 0) {
  const { text, ...place } = keys[name];
  await send("Input.dispatchKeyEvent", { type, key: name, modifiers, ...place, ...(type === "keyDown" && text ? { text } : {}) });
}

async function chord(name) {
  await key("Control", "keyDown", control);
  await key(name, "keyDown", control);
  await key(name, "keyUp", control);
  await key("Control", "keyUp");
}

async function waitForVisibility(state) {
  for (let waited = 0; (await evaluate("document.visibilityState")) !== state; waited += 50) {
    if (waited >= 10_000) await fail(`the page did not become ${state} within 10 s`);
    await pause(50);
  }
}

async function mouse(type, x, y, extra = {}) {
  await send("Input.dispatchMouseEvent", { type, x, y, ...extra });
}

await send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 800, deviceScaleFactor: 1.25, mobile: false });
await send("Emulation.setTouchEmulationEnabled", { enabled: true });
await takeRecord("the page opened");
await expectNoRecord("nothing happened");

await mouse("mouseMoved", 50, 284);
await takeRecord("the mouse moved onto the rail");
await mouse("mousePressed", 50, 284, { button: "left", buttons: 1, clickCount: 1 });
await mouse("mouseReleased", 50, 284, { button: "left", buttons: 0, clickCount: 1 });
await takeRecord("a click on the rail");
await expectNoRecord("the click was sent");

await chord("3");
await takeRecord("Ctrl+3");
await chord("PageDown");
await takeRecord("Ctrl+PageDown");

await key("a", "keyDown");
await key("a", "keyUp");
await key("é", "keyDown");
await key("é", "keyUp");
await takeRecord("typing");

const session = { field: "12345678901234567890", revision: 7, caret: [100, 100, 2, 16], text: "say héllo", text_start: 10, selection: [20, 20], concealed: false, attributes: { inputmode: "email", enterkeyhint: "send", autocapitalize: "none", autocorrect: "off", spellcheck: "false", autocomplete: "off" } };
const showSession = (changes) => evaluate(`(textField.show(${JSON.stringify(changes && JSON.stringify({ ...session, ...changes }))}), true)`);
const field = () => evaluate("({ value: textField.field.value, selection: [textField.field.selectionStart, textField.field.selectionEnd] })");
async function expectField(value, start, end, when) {
  const held = await field();
  if (held.value !== value || held.selection[0] !== start || held.selection[1] !== end) await fail(`${when}, the hidden text field holds ${JSON.stringify(held)}, not ${JSON.stringify(value)} selected from ${start} to ${end}`);
}

await showSession({});
if ((await evaluate("document.activeElement?.tagName")) !== "TEXTAREA") await fail("the page did not focus its hidden text field at the caret");
await expectField("say héllo", 9, 9, "given a session");
const attributes = await evaluate("[textField.field.inputMode, textField.field.enterKeyHint, textField.field.getAttribute('autocapitalize'), textField.field.getAttribute('autocorrect'), textField.field.spellcheck]");
if (JSON.stringify(attributes) !== JSON.stringify(["email", "send", "none", "off", false])) await fail(`the hidden text field's attributes are ${JSON.stringify(attributes)}`);
await expectNoRecord("the text field was given a session");

await key("b", "keyDown");
await key("b", "keyUp");
await takeRecord("typing into the text field");
await key("Backspace", "rawKeyDown");
await key("Backspace", "keyUp");
await takeRecord("Backspace in the text field");
await expectField("say héllob", 10, 10, "after a Backspace the application has not answered");

await showSession({ revision: 8 });
await send("Input.imeSetComposition", { text: "日本", selectionStart: 1, selectionEnd: 1 });
await pause(100);
await showSession({ revision: 8, caret: [110, 100, 2, 16] });
await expectField("say héllo日本", 10, 10, "during a composition the application drew");
await takeRecord("an IME's composition in the text field");
await send("Input.insertText", { text: "日本語" });
await takeRecord("the composition was committed");
await expectNoRecord("the composition's text was sent");

await showSession({ revision: 9 });
await evaluate("document.execCommand('delete')");
await takeRecord("a deletion no key made");
await showSession({ revision: 9, caret: [90, 100, 2, 16] });
await expectField("say héll", 8, 8, "given a session older than its own edit");
await evaluate("(textField.field.setSelectionRange(0, 3), document.execCommand('insertText', false, 'hey'))");
await takeRecord("a replacement no key made");

await showSession({ revision: 10 });
await send("Input.imeSetComposition", { text: "hello", selectionStart: 5, selectionEnd: 5, replacementStart: 4, replacementEnd: 9 });
await pause(100);
await takeRecord("a composition over a word");
await send("Input.imeSetComposition", { text: "", selectionStart: 0, selectionEnd: 0 });
await pause(100);
await takeRecord("the composition was cancelled");

await showSession({ revision: 11, concealed: true, text: "", text_start: 0 });
await key("b", "keyDown");
await key("b", "keyUp");
await expectField("", 0, 0, "after typing into a concealed field");
await evaluate("['deleteContentBackward', 'insertLineBreak'].forEach((inputType) => textField.field.dispatchEvent(new InputEvent('beforeinput', { inputType, cancelable: true })))");
await takeRecord("typing, deleting and Enter in a concealed field, the last two without keys");

await showSession(null);
if ((await evaluate("document.activeElement?.id")) !== "frame") await fail("the canvas did not take the focus back from the text field");
await expectNoRecord("the text field was taken away");

// The protocol's deltas are in device pixels, the page's in CSS pixels.
await mouse("mouseWheel", 640, 400, { deltaX: 0, deltaY: 120 * 1.25 });
await takeRecord("the wheel turned");
await mouse("mouseWheel", 640, 400, { deltaX: 0, deltaY: -5 * 1.25, modifiers: control });
await takeRecord("the wheel turned with Control held");

await send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: 300, y: 300 }] });
await send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
await takeRecord("a tap");

const linkDragged = { items: [{ mimeType: "text/uri-list", data: "https://ziglang.org/" }], dragOperationsMask: 1 };
const textDragged = { items: [{ mimeType: "text/plain", data: "héllo" }], dragOperationsMask: 1 };
const drag = (type, x, y, data) => send("Input.dispatchDragEvent", { type, x, y, data });
await drag("dragEnter", 200, 300, linkDragged);
await drag("dragOver", 200, 300, linkDragged);
await drag("dragOver", 210, 300, linkDragged);
await drag("drop", 210, 300, linkDragged);
await takeRecord("a link was dragged in and dropped");
await drag("dragEnter", 200, 300, textDragged);
await drag("dragOver", 200, 300, textDragged);
// The protocol's `dragCancel` sends the page no `dragleave`.
await evaluate("document.getElementById('frame').dispatchEvent(new DragEvent('dragleave'))");
await takeRecord("text was dragged in and away");
await drag("dragEnter", 200, 300, textDragged);
await drag("dragOver", 200, 300, textDragged);
await drag("drop", 200, 300, textDragged);
await takeRecord("text was dropped");

await send("Emulation.setDeviceMetricsOverride", { width: 1024, height: 768, deviceScaleFactor: 2, mobile: false });
await takeRecord("the window was resized");
await expectNoRecord("the resize was sent");

const { targetId: otherTab } = await page.sendToBrowser("Target.createTarget", { url: "about:blank" });
await waitForVisibility("hidden");
await takeRecord("the page was hidden");
await send("Page.bringToFront");
await waitForVisibility("visible");
await takeRecord("the page was shown");
await page.sendToBrowser("Target.closeTarget", { targetId: otherTab });

await chord("k");
await takeRecord("Ctrl+K");
await evaluate("(canvas => canvas.dispatchEvent(new KeyboardEvent('keydown', { key: '1', code: 'Numpad1', repeat: true, modifierAltGraph: true, modifierCapsLock: true })))(document.getElementById('frame'))");
await takeRecord("a repeated key with AltGr and Caps Lock");

workDirectory = await mkdtemp(join(tmpdir(), "zui-web-input-"));
const recordsPath = join(workDirectory, "records.zuiw");
const streamPath = join(workDirectory, "frames.zuiw");
await writeFile(recordsPath, Buffer.concat(records));

const replayOutput = [];
const replayExit = await new Promise((resolve) => {
  const replay = spawn(replayPath, [recordsPath, streamPath], { stdio: ["ignore", "pipe", "pipe"] });
  replay.stdout.on("data", (chunk) => replayOutput.push(chunk));
  replay.stderr.on("data", (chunk) => replayOutput.push(chunk));
  replay.on("error", (error) => resolve(error.message));
  replay.on("exit", (code, signal) => resolve(signal ?? code));
});
if (replayExit !== 0) await fail(`the tour did not take the records as given (${replayExit}):\n${Buffer.concat(replayOutput)}`);

const cursors = await evaluate(`receiveFrames("${(await readFile(streamPath)).toString("base64")}")`).catch((error) => fail(`the tour's frames: ${error.message}`));
if (cursors.length !== records.length) await fail(`${cursors.length} frames came back for ${records.length} records`);
const expectedCursors = { 0: "default", 1: "pointer" };
for (const [index, cursor] of Object.entries(expectedCursors)) {
  if (cursors[index] !== cursor) await fail(`after frame ${index} the canvas shows the ${cursors[index] || "unset"} cursor, not ${cursor}`);
}

if (!(await evaluate("document.activeElement === textField.field && textField.session?.concealed === false"))) await fail("the command palette's query, in the tour's last frame, was not given the hidden text field");

clearTimeout(watchdog);
await cleanUp();
console.log(`check_input: ${records.length} records, ${records.reduce((total, record) => total + record.length, 0)} bytes, taken by the tour as given; its frames' cursors shown`);
