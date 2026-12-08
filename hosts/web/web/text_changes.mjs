const textEncoder = new TextEncoder();

//   byteOffset("né!", 2) === 3
export function byteOffset(text, utf16Offset) {
  return textEncoder.encode(text.slice(0, utf16Offset)).length;
}

//   utf16Offset("né!", 3) === 2
export function utf16Offset(text, wantedBytes) {
  let bytes = 0;
  let offset = 0;
  for (const character of text) {
    bytes += textEncoder.encode(character).length;
    if (bytes > wantedBytes) break;
    offset += character.length;
  }
  return offset;
}

const isInsideSurrogatePair = (text, offset) => offset > 0 && text.codePointAt(offset - 1) > 0xffff;

// The text that replaced [start, end), with the caret left after it, or null
// when anything else changed.
//
//   insertedOver({ text: "aa", start: 1, end: 1 }, "aaa", 2) === "a"
export function insertedOver({ text, start, end }, changed, caret) {
  const insertedEnd = changed.length - (text.length - end);
  if (insertedEnd <= start || caret !== insertedEnd) return null;
  if (changed.slice(0, start) !== text.slice(0, start) || changed.slice(insertedEnd) !== text.slice(end)) return null;
  return changed.slice(start, insertedEnd);
}

//   changeBetween("say teh", "say the") is { start: 5, end: 7, inserted: "he" }
export function changeBetween(text, changed) {
  if (text === changed) return null;
  const shorter = Math.min(text.length, changed.length);
  let start = 0;
  while (start < shorter && text[start] === changed[start]) start += 1;
  if (isInsideSurrogatePair(text, start) || isInsideSurrogatePair(changed, start)) start -= 1;
  let kept = 0;
  while (kept < shorter - start && text[text.length - 1 - kept] === changed[changed.length - 1 - kept]) kept += 1;
  if (isInsideSurrogatePair(text, text.length - kept) || isInsideSurrogatePair(changed, changed.length - kept)) kept -= 1;
  return { start, end: text.length - kept, inserted: changed.slice(start, changed.length - kept) };
}

// The range of `text` that `composed` is shown in place of in `changed`, or
// null when `composed` does not explain the change.
//
//   composedRange("say hello", "say hellos", "hellos", 10) is { start: 4, end: 9 }
export function composedRange(text, changed, composed, caret) {
  const replaced = text.length - (changed.length - composed.length);
  if (replaced < 0) return null;
  for (let start = Math.max(0, caret - composed.length); start <= caret; start += 1) {
    const explains = changed.startsWith(composed, start) && changed.slice(0, start) === text.slice(0, start) && changed.slice(start + composed.length) === text.slice(start + replaced);
    if (explains) return { start, end: start + replaced };
  }
  return null;
}
