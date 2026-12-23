const pointerKinds = { mouse: 0, touch: 1, pen: 2, eraser: 3 };
const eraserButton = 5;
const modifierStatesFromLowestBit = ["Shift", "Control", "Alt", "Meta", "AltGraph", "CapsLock", "NumLock"];
const dragPhases = { entered: 0, moved: 1, left: 2 };
// Files are not taken: a browser gives them no path.
const droppedFormats = [
  { type: "text/uri-list", isUriList: true, kindBit: 1 << 3 },
  { type: "text/plain", isUriList: false, kindBit: 1 << 2 },
];
const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();

export const serviceFailures = { unavailable: 0, denied: 1 };

export const sinkCalls = ["pointerDown", "pointerUp", "pointerMove", "pointerCancel", "pointerLeave", "wheel", "key", "typed", "compose", "editText", "dragOver", "dropData", "setting", "pageShown", "clipboardText", "clipboardFailed", "timeZone", "timeZoneFailed"];
export const sinkCallsEndingInATimeStamp = ["pointerDown", "pointerUp", "pointerMove", "wheel", "key", "compose", "editText", "dragOver", "dropData"];

export function exportsSink(wasm, memoryOf = () => wasm.memory) {
  const encodeInto = (text, at, most) => {
    // `TextEncoder.encodeInto` refuses shared memory.
    const encoded = new Uint8Array(most);
    const { written } = textEncoder.encodeInto(text, encoded);
    new Uint8Array(memoryOf().buffer, at, most).set(encoded.subarray(0, written));
    return written;
  };
  const encodeTyped = (text) => encodeInto(text, wasm.zuiWebTypedText() >>> 0, wasm.zuiWebTypedTextBytesMost() >>> 0);
  return {
    pointerDown: (...call) => wasm.zuiWebPointerDown(...call),
    pointerUp: (...call) => wasm.zuiWebPointerUp(...call),
    pointerMove: (...call) => wasm.zuiWebPointerMove(...call),
    pointerCancel: (...call) => wasm.zuiWebPointerCancel(...call),
    pointerLeave: (...call) => wasm.zuiWebPointerLeave(...call),
    wheel: (...call) => wasm.zuiWebWheel(...call),
    key(down, key, code, modifiers, repeat, timeStamp) {
      const names = wasm.zuiWebKeyNames() >>> 0;
      const most = wasm.zuiWebKeyNameBytesMost() >>> 0;
      wasm.zuiWebKey(down, encodeInto(key, names, most), encodeInto(code, names + most, most), modifiers, repeat, timeStamp);
    },
    typed: (text) => wasm.zuiWebTyped(encodeTyped(text)),
    compose(field, text, caret, replaced, timeStamp) {
      wasm.zuiWebCompose(field, encodeTyped(text), caret, replaced !== null, ...(replaced ?? [0, 0]), timeStamp);
    },
    editText(field, revision, text, replaced, selection, timeStamp) {
      wasm.zuiWebEditText(field, revision, encodeTyped(text), ...replaced, ...selection, timeStamp);
    },
    dragOver: (...call) => wasm.zuiWebDragOver(...call),
    dropData(isUriList, data, x, y, timeStamp) {
      const wholeBytes = textEncoder.encode(data).length;
      const most = Math.min(wasm.zuiWebDroppedDataBytesMost() >>> 0, wholeBytes);
      wasm.zuiWebDropData(isUriList, encodeInto(data, wasm.zuiWebDroppedData() >>> 0, most), wholeBytes, x, y, timeStamp);
    },
    setting(name, value) {
      const words = wasm.zuiWebSettingWords() >>> 0;
      const most = wasm.zuiWebSettingWordBytesMost() >>> 0;
      wasm.zuiWebSetting(encodeInto(name, words, most), encodeInto(value, words + most, most));
    },
    pageShown: (shown) => wasm.zuiWebPageShown(shown),
    clipboardText(id, text) {
      const most = wasm.zuiWebClipboardTextBytesMost() >>> 0;
      const wholeBytes = textEncoder.encode(text).length;
      wasm.zuiWebClipboardText(id, encodeInto(text, wasm.zuiWebClipboardTextBuffer() >>> 0, Math.min(most, wholeBytes)), wholeBytes);
    },
    clipboardFailed: (id, failure) => wasm.zuiWebClipboardFailed(id, failure),
    timeZone(id, name, file) {
      const at = wasm.zuiWebTimeZoneBuffer() >>> 0;
      const nameMost = wasm.zuiWebTimeZoneNameBytesMost() >>> 0;
      if (textEncoder.encode(name).length > nameMost || file.length > wasm.zuiWebTimeZoneFileBytesMost() >>> 0) return wasm.zuiWebTimeZoneFailed(id, serviceFailures.unavailable);
      new Uint8Array(memoryOf().buffer, at + nameMost, file.length).set(file);
      wasm.zuiWebTimeZone(id, encodeInto(name, at, nameMost), file.length);
    },
    timeZoneFailed: (id, failure) => wasm.zuiWebTimeZoneFailed(id, failure),
  };
}

export function messageSink(send) {
  let kept = [];
  const sink = Object.fromEntries(sinkCalls.map((name) => [name, (...call) => kept.push([name, ...call])]));
  sink.take = () => {
    const events = kept;
    kept = [];
    return events;
  };
  sink.flush = () => {
    if (kept.length > 0) send(sink.take());
  };
  return sink;
}

export function modifiersOf(event) {
  return modifierStatesFromLowestBit.reduce((bits, state, bit) => (event.getModifierState(state) ? bits | (1 << bit) : bits), 0);
}

// A Windows layout may report AltGr, which types characters, with Control.
export function isShortcut(event) {
  return (event.ctrlKey || event.metaKey) && !event.getModifierState("AltGraph");
}

function typedCharacter(event) {
  if (isShortcut(event) || event.isComposing) return null;
  return [...event.key].length === 1 ? event.key : null;
}

export class InputRecorder {
  constructor(canvas, wasm, onEventHeard = () => {}, { sink = exportsSink(wasm) } = {}) {
    this.canvas = canvas;
    this.wasm = wasm;
    this.sink = sink;
    this.onEventHeard = onEventHeard;
    this.listeners = [];
    if (canvas.tabIndex < 0) canvas.tabIndex = 0;
    canvas.style.touchAction = "none";
    this.listen("pointerdown", (event) => this.pointerButton(event, true));
    this.listen("pointerup", (event) => this.pointerButton(event, false));
    this.listen("pointermove", (event) => this.pointerMoved(event));
    this.listen("pointercancel", (event) => this.sink.pointerCancel(event.pointerId, this.kindOf(event)));
    this.listen("pointerleave", (event) => {
      if (event.pointerType !== "touch") this.sink.pointerLeave(event.pointerId, this.kindOf(event));
    });
    this.listen("wheel", (event) => {
      event.preventDefault();
      const [x, y] = this.positionOf(event);
      this.sink.wheel(x, y, event.deltaX, event.deltaY, event.deltaMode, modifiersOf(event), event.timeStamp);
    });
    this.listen("keydown", (event) => {
      event.preventDefault();
      this.key(event, true);
      const character = typedCharacter(event);
      if (character !== null) this.sink.typed(character);
    });
    this.listen("keyup", (event) => {
      event.preventDefault();
      this.key(event, false);
    });
    this.drag = null;
    this.listen("dragenter", (event) => this.dragged(event));
    this.listen("dragover", (event) => this.dragged(event));
    this.listen("dragleave", (event) => this.dragLeft(event));
    this.listen("drop", (event) => {
      event.preventDefault();
      this.dragLeft(event);
      const format = droppedFormatOf(event);
      if (format) this.sink.dropData(format.isUriList, event.dataTransfer.getData(format.type), ...this.positionOf(event), event.timeStamp);
    });
    this.listen("contextmenu", (event) => event.preventDefault());
  }

  listen(type, handle) {
    const handleAndTell = (event) => {
      handle(event);
      this.onEventHeard();
    };
    this.canvas.addEventListener(type, handleAndTell, { passive: false });
    this.listeners.push([type, handleAndTell]);
  }

  detach() {
    for (const [type, handle] of this.listeners) this.canvas.removeEventListener(type, handle);
    this.listeners = [];
  }

  takeRecord(now = performance.now()) {
    const bounds = this.canvas.getBoundingClientRect();
    this.wasm.zuiWebMeasure(bounds.width, bounds.height, globalThis.devicePixelRatio ?? 1);
    const count = this.wasm.zuiWebTakeRecord(now);
    if (count < 0) throw new Error(`a record was too large to send: ${this.errorName()}`);
    if (count === 0) return null;
    // Copied, since the client writes the next record in its place.
    return new Uint8Array(this.wasm.memory.buffer, this.wasm.zuiWebRecordBytes() >>> 0, count).slice();
  }

  applyHostRequests(textField = null) {
    const cursor = this.cString(this.wasm.zuiWebCursorName());
    if (this.canvas.style.cursor !== cursor) this.canvas.style.cursor = cursor;
    textField?.show(this.textInput());
  }

  textInput() {
    const count = this.wasm.zuiWebTextInput();
    if (count === 0) return null;
    return textDecoder.decode(new Uint8Array(this.wasm.memory.buffer, this.wasm.zuiWebTextInputJson() >>> 0, count));
  }

  pointerButton(event, down) {
    if (down) {
      this.canvas.focus({ preventScroll: true });
      this.canvas.setPointerCapture(event.pointerId);
    }
    const report = down ? this.sink.pointerDown : this.sink.pointerUp;
    report(event.pointerId, this.kindOf(event), event.button, ...this.pointerState(event));
  }

  // A second mouse button, while one is held, arrives as a move.
  pointerMoved(event) {
    if (event.button >= 0) {
      const pressed = (event.buttons & buttonsBit(event.button)) !== 0;
      this.pointerButton(event, pressed);
      return;
    }
    const coalesced = event.getCoalescedEvents?.() ?? [];
    for (const moved of coalesced.length > 0 ? coalesced : [event]) {
      this.sink.pointerMove(moved.pointerId, this.kindOf(moved), ...this.pointerState(moved));
    }
  }

  pointerState(event) {
    return [...this.positionOf(event), event.buttons, modifiersOf(event), event.pressure, event.tiltX, event.tiltY, event.twist, event.width, event.height, event.timeStamp];
  }

  // Without `preventDefault`, a file dropped would replace the page.
  dragged(event) {
    event.preventDefault();
    const format = droppedFormatOf(event);
    if (!format) event.dataTransfer.dropEffect = "none";
    else if (/copy|all|uninitialized/i.test(event.dataTransfer.effectAllowed)) event.dataTransfer.dropEffect = "copy";
    const drag = [format?.kindBit ?? 0, ...this.positionOf(event), modifiersOf(event)];
    if (this.drag?.every((value, index) => value === drag[index])) return;
    this.sink.dragOver(this.drag ? dragPhases.moved : dragPhases.entered, ...drag, event.timeStamp);
    this.drag = drag;
  }

  dragLeft(event) {
    if (this.drag) this.sink.dragOver(dragPhases.left, ...this.drag, event.timeStamp);
    this.drag = null;
  }

  key(event, down) {
    this.sink.key(down, event.key, event.code, modifiersOf(event), event.repeat, event.timeStamp);
  }

  kindOf(event) {
    const erases = event.pointerType === "pen" && (event.button === eraserButton || (event.buttons & buttonsBit(eraserButton)) !== 0);
    return erases ? pointerKinds.eraser : (pointerKinds[event.pointerType] ?? pointerKinds.mouse);
  }

  positionOf(event) {
    const bounds = this.canvas.getBoundingClientRect();
    return [event.clientX - bounds.left, event.clientY - bounds.top];
  }

  cString(start) {
    const memory = new Uint8Array(this.wasm.memory.buffer);
    const at = start >>> 0;
    return textDecoder.decode(memory.subarray(at, memory.indexOf(0, at)));
  }

  errorName() {
    return this.cString(this.wasm.zuiWebErrorName());
  }
}

function droppedFormatOf(event) {
  return droppedFormats.find(({ type }) => event.dataTransfer.types.includes(type));
}

// `MouseEvent.buttons` holds the secondary button in bit 1 and the middle
// in bit 2, the other way round from `MouseEvent.button`.
function buttonsBit(button) {
  return [1, 4, 2, 8, 16, 32][button] ?? 0;
}
