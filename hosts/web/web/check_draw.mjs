// [ZUI_WEB_DRAW_FAILURES=<directory>] node check_draw.mjs <chromium> <client wasm> <WebGL 2 backend>
//     <its layout> <stream> <reference with text> <reference without text> <reference of the image frame>
//     <TrueType font>...
// Each frame that fails is written there as PPM, drawn and reference;
// without it, to a new temporary directory.
//
// Each frame is drawn twice, by the client's renderer through WebGL 2:
// with text, and without; and a frame of images the client declares
// itself, once. Each is compared with the CPU reference's
// drawing of it, pixel by pixel: where the reference drew, each channel
// may differ by the renderer suite's tolerance for the kinds of primitive
// that drew the pixel, which the reference names. Each kind's largest
// difference is reported, and a pixel beyond its tolerance fails the
// frame.

import { mkdir, mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { openHeadlessPage } from "./headless_page.mjs";

const notDrawn = 255;
const watchdogMilliseconds = 300_000;

const [chromiumPath, wasmPath, backendPath, layoutPath, streamPath, referenceWithTextPath, referenceWithoutTextPath, referenceOfImageFramePath, ...trueTypeFontPaths] = process.argv.slice(2);
const webDirectory = dirname(fileURLToPath(import.meta.url));

const served = {
  "/": { path: join(webDirectory, "check_draw.html"), type: "text/html" },
  "/client.mjs": { path: join(webDirectory, "client.mjs"), type: "text/javascript" },
  "/webgl2_backend.mjs": { path: backendPath, type: "text/javascript" },
  "/webgl2_layout.mjs": { path: layoutPath, type: "text/javascript" },
  "/zui-web.wasm": { path: wasmPath, type: "application/wasm" },
  "/tour.zuiw": { path: streamPath, type: "application/octet-stream" },
};
const trueTypeFontUrls = trueTypeFontPaths.map((path, index) => {
  const url = `/truetype-${index}.ttf`;
  served[url] = { path, type: "font/ttf" };
  return url;
});
served["/truetype-fonts.json"] = { body: JSON.stringify(trueTypeFontUrls), type: "application/json" };

let page = null;

async function cleanUp() {
  await page?.close();
}

async function fail(message) {
  console.error(`check_draw: ${message}`);
  await cleanUp();
  process.exit(1);
}

const watchdog = setTimeout(() => fail(`not done after ${watchdogMilliseconds / 1000} s`), watchdogMilliseconds);

function readReference(bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const kinds = [];
  let at = 1;
  for (let kind = 0; kind < bytes[0]; kind += 1) {
    const tolerance = bytes[at];
    const nameLength = bytes[at + 1];
    kinds.push({ name: Buffer.from(bytes.subarray(at + 2, at + 2 + nameLength)).toString("utf8"), tolerance });
    at += 2 + nameLength;
  }
  const frames = [];
  while (at < bytes.length) {
    const number = Number(view.getBigUint64(at, true));
    const width = view.getUint32(at + 8, true);
    const height = view.getUint32(at + 12, true);
    at += 16;
    const pixels = bytes.subarray(at, at + width * height * 4);
    at += width * height * 4;
    const drawnBy = bytes.subarray(at, at + width * height * 2);
    at += width * height * 2;
    frames.push({ number, width, height, pixels, drawnBy });
  }
  return { kinds, frames };
}

function compare(drawn, expected, kinds) {
  const { width, height, pixels, drawnBy } = expected;
  const byKind = kinds.map(() => ({ pixels: 0, largestDifference: 0, beyondTolerance: 0 }));
  let beyondTolerance = 0;
  let first = null;
  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const index = y * width + x;
      const tolerance = drawnBy[index * 2];
      if (tolerance === notDrawn) continue;
      const kind = drawnBy[index * 2 + 1];
      let difference = 0;
      for (let channel = 0; channel < 3; channel += 1) difference = Math.max(difference, Math.abs(drawn[index * 4 + channel] - pixels[index * 4 + channel]));
      const measured = byKind[kind];
      measured.pixels += 1;
      measured.largestDifference = Math.max(measured.largestDifference, difference);
      if (difference <= tolerance) continue;
      measured.beyondTolerance += 1;
      beyondTolerance += 1;
      // Rows are bottom first, as WebGL reads them.
      first ??= { x, y: height - 1 - y, kind: kinds[kind].name, tolerance, drawn: Array.from(drawn.subarray(index * 4, index * 4 + 3)), reference: Array.from(pixels.subarray(index * 4, index * 4 + 3)) };
    }
  }
  return { byKind, beyondTolerance, first };
}

function describeKinds(byKind, kinds) {
  return byKind
    .map((measured, kind) => (measured.pixels === 0 ? null : `${kinds[kind].name} ${measured.largestDifference}/${kinds[kind].tolerance}${measured.beyondTolerance ? ` (${measured.beyondTolerance} beyond)` : ""}`))
    .filter((line) => line !== null)
    .join(", ");
}

async function writePortablePixmap(path, pixels, width, height) {
  const header = Buffer.from(`P6\n${width} ${height}\n255\n`);
  const body = Buffer.alloc(width * height * 3);
  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const from = ((height - 1 - y) * width + x) * 4;
      body.set(pixels.subarray(from, from + 3), (y * width + x) * 3);
    }
  }
  await writeFile(path, Buffer.concat([header, body]));
}

try {
  page = await openHeadlessPage(chromiumPath, served);
} catch (error) {
  await fail(error.message);
}
const { evaluate } = page;

async function directoryForFailedImages() {
  const named = process.env.ZUI_WEB_DRAW_FAILURES;
  if (!named) return mkdtemp(join(tmpdir(), "zui-web-draw-"));
  await mkdir(named, { recursive: true });
  return named;
}

const drawings = [
  { name: "withText", description: "with text", referencePath: referenceWithTextPath },
  { name: "withoutText", description: "without text", referencePath: referenceWithoutTextPath },
  { name: "imageFrame", description: "of images", referencePath: referenceOfImageFramePath },
];
// A step that succeeds has its output dropped by `zig build`, and one that
// fails shows only its stderr.
const failedFrameLines = [];
let failedImages = null;
let framesCompared = 0;
for (const drawing of drawings) {
  const { kinds, frames } = readReference(await readFile(drawing.referencePath));
  const overall = kinds.map(() => ({ pixels: 0, largestDifference: 0, beyondTolerance: 0 }));
  const handed = { uploadedBytes: 0, mostUploadedBytes: 0, drawCalls: 0, mostDrawCalls: 0, frames: 0 };
  for (const expected of frames) {
    const frame = `frame ${expected.number} ${drawing.description}`;
    const drawn = await evaluate(`drawFrame("${drawing.name}", ${expected.number})`).catch((error) => fail(`${frame}: ${error.message}`));
    if (drawn.width !== expected.width || drawn.height !== expected.height) {
      await fail(`${frame}: drawn ${drawn.width}×${drawn.height}, the reference is ${expected.width}×${expected.height}`);
    }
    const overflows = [drawn.overflows ? `the scene was full ${drawn.overflows} times` : null, drawn.glyphOverflows ? `glyphs were left out ${drawn.glyphOverflows} times` : null].filter((overflow) => overflow !== null);
    if (overflows.length > 0) failedFrameLines.push(`check_draw: ${frame}: ${overflows.join(", ")}`);
    const pixels = Buffer.from(drawn.pixels, "base64");
    handed.frames += 1;
    handed.uploadedBytes += drawn.drawn.uploadedBytes;
    handed.mostUploadedBytes = Math.max(handed.mostUploadedBytes, drawn.drawn.uploadedBytes);
    handed.drawCalls += drawn.drawn.drawCalls;
    handed.mostDrawCalls = Math.max(handed.mostDrawCalls, drawn.drawn.drawCalls);
    const result = compare(pixels, expected, kinds);
    result.byKind.forEach((measured, kind) => {
      overall[kind].pixels += measured.pixels;
      overall[kind].largestDifference = Math.max(overall[kind].largestDifference, measured.largestDifference);
      overall[kind].beyondTolerance += measured.beyondTolerance;
    });
    const firstBeyond = result.first ? `; first at (${result.first.x}, ${result.first.y}), the reference's ${result.first.kind} [${result.first.reference}] drawn [${result.first.drawn}], beyond ${result.first.tolerance}` : "";
    const line = `check_draw: ${frame}: ${result.beyondTolerance} pixels beyond their kind's tolerance; largest difference by kind, over its tolerance: ${describeKinds(result.byKind, kinds)}${firstBeyond}`;
    console.log(line);
    framesCompared += 1;
    if (result.beyondTolerance > 0) {
      failedFrameLines.push(line);
      failedImages ??= await directoryForFailedImages();
      const imageName = `${expected.number}-${drawing.name}`;
      await writePortablePixmap(join(failedImages, `${imageName}-drawn.ppm`), pixels, expected.width, expected.height);
      await writePortablePixmap(join(failedImages, `${imageName}-reference.ppm`), expected.pixels, expected.width, expected.height);
    }
  }
  console.error(`check_draw: every frame ${drawing.description}: ${Math.round(handed.uploadedBytes / handed.frames)} bytes uploaded a frame on average, ${handed.mostUploadedBytes} at most, the glyph atlas's when it changed among them; ${(handed.drawCalls / handed.frames).toFixed(1)} draw calls a frame on average, ${handed.mostDrawCalls} at most`);
  console.error(`check_draw: every frame ${drawing.description}, largest difference by kind over its tolerance, and the pixels beyond it: ${describeKinds(overall, kinds)}`);
}

clearTimeout(watchdog);
await cleanUp();
if (failedFrameLines.length > 0) {
  for (const line of failedFrameLines) console.error(line);
  console.error(`check_draw: ${failedFrameLines.length} of ${framesCompared} frames overflow or differ from the CPU reference's beyond a kind's tolerance; each frame that differs, drawn and its reference, is in ${failedImages ?? 'no directory'}`);
  process.exit(1);
}
console.log(`check_draw: ${framesCompared} frames drawn in Chromium match the CPU reference's within each kind's tolerance`);