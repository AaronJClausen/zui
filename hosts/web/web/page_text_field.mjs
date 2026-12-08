import { isShortcut, modifiersOf } from "./input_recorder.mjs";
import { byteOffset, changeBetween, composedRange, insertedOver, utf16Offset } from "./text_changes.mjs";

const keysTheApplicationActsOn = new Set(["Tab", "Enter", "Escape", "Backspace", "Delete", "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "PageUp", "PageDown"]);

function browserMustNotActOn(event) {
  if (keysTheApplicationActsOn.has(event.key)) return true;
  // Ctrl+V pastes through the field.
  return isShortcut(event) && event.key.toLowerCase() !== "v";
}

// Holds the text around the caret of the frame's text-input session, so the
// browser's input method and on-screen keyboard can change it. Text comes
// only from what changed in the field, never from its keys, so it arrives
// once; a change that no key made, and that is not text typed at the caret,
// is an edit.
//
//   textField.show(sessionJson); // a `zui_web.PageTextInput`
//   textField.show(null);
export class HiddenTextField {
  constructor(canvas, sink, onEventHeard = () => {}) {
    this.canvas = canvas;
    this.sink = sink;
    this.onEventHeard = onEventHeard;
    this.session = null;
    // The session whose text the field was last given, which edits name.
    this.taken = null;
    this.sentSinceTaken = false;
    this.known = { text: "", start: 0, end: 0 };
    this.composition = null;
    this.abandoningComposition = false;
    this.field = document.createElement("textarea");
    this.field.setAttribute("aria-hidden", "true");
    this.field.wrap = "off";
    // A suggestion shown inside the field would not be seen.
    this.field.setAttribute("writingsuggestions", "false");
    Object.assign(this.field.style, {
      position: "fixed",
      left: "-10000px",
      top: "0",
      opacity: "0",
      pointerEvents: "none",
      resize: "none",
      border: "0",
      padding: "0",
      margin: "0",
      overflow: "hidden",
      caretColor: "transparent",
      background: "transparent",
      color: "transparent",
    });
    document.body.append(this.field);
    this.listeners = [];
    this.listen(this.field, "keydown", (event) => this.key(event, true));
    this.listen(this.field, "keyup", (event) => this.key(event, false));
    this.listen(this.field, "beforeinput", (event) => this.beforeInput(event));
    this.listen(this.field, "input", (event) => this.input(event));
    this.listen(this.field, "compositionstart", () => (this.composition = { text: "", caret: 0, shown: false }));
    this.listen(this.field, "compositionend", (event) => this.compositionEnded(event));
    // The browser moves a composition's caret after its `input`.
    this.listen(document, "selectionchange", (event) => this.compositionCaretMoved(event));
    // A press on the canvas takes the focus from the field.
    this.listen(canvas, "pointerup", () => this.focusWhilePlaced());
  }

  listen(target, type, handle) {
    const handleAndTell = (event) => {
      handle(event);
      this.onEventHeard();
    };
    target.addEventListener(type, handleAndTell);
    this.listeners.push([target, type, handleAndTell]);
  }

  detach() {
    for (const [target, type, handle] of this.listeners) target.removeEventListener(type, handle);
    this.listeners = [];
    this.field.remove();
  }

  show(sessionJson) {
    const session = sessionJson === null ? null : JSON.parse(sessionJson);
    const hadFocus = document.activeElement === this.field;
    if (session?.field !== this.session?.field) {
      this.abandonComposition();
      this.taken = null;
    }
    this.session = session;
    if (session === null) {
      this.hold("", 0, 0);
      this.field.style.left = "-10000px";
      if (hadFocus) this.canvas.focus({ preventScroll: true });
      return;
    }
    for (const [name, value] of Object.entries(session.attributes)) {
      if (value === "") this.field.removeAttribute(name);
      else if (this.field.getAttribute(name) !== value) this.field.setAttribute(name, value);
    }
    this.placeAt(session.caret);
    if (this.composition === null) this.takeSession();
    this.focusWhilePlaced();
  }

  placeAt([x, y, width, height]) {
    const bounds = this.canvas.getBoundingClientRect();
    Object.assign(this.field.style, {
      left: `${bounds.left + x}px`,
      top: `${bounds.top + y}px`,
      width: `${Math.max(1, width)}px`,
      height: `${Math.max(1, height)}px`,
      fontSize: `${Math.max(1, height)}px`,
    });
  }

  takeSession() {
    const { session, taken } = this;
    // A text area turns a carriage return into a line feed, or drops it.
    const text = session.text.replaceAll("\r", " ");
    const mayPrecedeWhatWasSent = this.sentSinceTaken && taken?.revision === session.revision;
    if (mayPrecedeWhatWasSent && text !== this.known.text) return;
    this.taken = session;
    this.sentSinceTaken = false;
    const [anchor, active] = session.selection.map((offset) => utf16Offset(text, offset - session.text_start));
    this.hold(text, Math.min(anchor, active), Math.max(anchor, active));
  }

  // Writes only what differs: a write makes an on-screen keyboard start over.
  hold(text, start, end) {
    if (this.field.value !== text) this.field.value = text;
    if (this.field.selectionStart !== start || this.field.selectionEnd !== end) this.field.setSelectionRange(start, end);
    this.known = { text, start, end };
  }

  abandonComposition() {
    if (this.composition === null) return;
    this.composition = null;
    this.abandoningComposition = true;
    this.field.blur();
    this.abandoningComposition = false;
  }

  focusWhilePlaced() {
    if (this.session !== null && document.activeElement !== this.field) this.field.focus({ preventScroll: true });
  }

  key(event, down) {
    if (event.isComposing || event.keyCode === 229) return;
    if (browserMustNotActOn(event)) event.preventDefault();
    this.sink.key(down, event.key, event.code, modifiersOf(event), event.repeat, event.timeStamp);
  }

  pressKey(key, timeStamp) {
    for (const down of [true, false]) this.sink.key(down, key, "", 0, false, timeStamp);
  }

  beforeInput(event) {
    if (this.composition !== null || this.abandoningComposition) return;
    const { selectionStart, selectionEnd, value } = this.field;
    if (event.inputType === "insertLineBreak" || event.inputType === "insertParagraph") {
      event.preventDefault();
      this.pressKey("Enter", event.timeStamp);
    } else if (event.inputType.startsWith("delete") && selectionStart === selectionEnd) {
      // The application may hold text here that the field does not.
      if (event.inputType.endsWith("Backward") && selectionStart === 0) this.pressKey("Backspace", event.timeStamp);
      if (event.inputType.endsWith("Forward") && selectionStart === value.length) this.pressKey("Delete", event.timeStamp);
    }
  }

  input(event) {
    if (this.abandoningComposition) return;
    if (this.composition === null) this.reportChange(event.timeStamp);
    else if (event.inputType !== "deleteCompositionText") this.reportComposition(event.data ?? "", event.timeStamp);
  }

  compositionCaretMoved(event) {
    if (this.composition?.shown && this.field.selectionStart !== this.composition.caret) this.reportComposition(this.composition.text, event.timeStamp);
  }

  reportComposition(text, timeStamp) {
    const caret = this.field.selectionStart;
    this.composition = { text, caret, shown: text !== "" };
    const range = composedRange(this.known.text, this.field.value, text, caret);
    const caretInText = range === null ? text.length : caret - range.start;
    const replaced = text === "" || range === null || range.start === range.end ? null : [this.fieldOffset(this.known.text, range.start), this.fieldOffset(this.known.text, range.end)];
    this.sink.compose(this.fieldId(), text, byteOffset(text, caretInText), replaced, timeStamp);
  }

  compositionEnded(event) {
    if (this.composition === null) return;
    const { shown } = this.composition;
    this.composition = null;
    this.reportChange(event.timeStamp, shown);
    if (this.session !== this.taken) this.takeSession();
  }

  // Typed text ends a shown composition by itself.
  reportChange(timeStamp, compositionShown = false) {
    const { value, selectionStart, selectionEnd } = this.field;
    const { known } = this;
    const typed = this.session.concealed ? value : insertedOver(known, value, selectionEnd);
    const change = changeBetween(known.text, value);
    if (typed) this.sink.typed(typed);
    else if (compositionShown) this.sink.compose(this.fieldId(), "", 0, null, timeStamp);
    if (!typed && change !== null) {
      const replaced = [this.fieldOffset(known.text, change.start), this.fieldOffset(known.text, change.end)];
      const selection = [this.fieldOffset(value, selectionStart), this.fieldOffset(value, selectionEnd)];
      this.sink.editText(this.fieldId(), this.taken.revision, change.inserted, replaced, selection, timeStamp);
    }
    if (typed || change !== null) this.sentSinceTaken = true;
    if (this.session.concealed) this.hold("", 0, 0);
    else this.known = { text: value, start: selectionStart, end: selectionEnd };
  }

  fieldId() {
    return BigInt(this.session.field);
  }

  fieldOffset(text, offset) {
    return this.taken.text_start + byteOffset(text, offset);
  }
}
