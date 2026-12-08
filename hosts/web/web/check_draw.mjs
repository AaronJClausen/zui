import { mkdir, mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { openHeadlessPage } from "./headless_page.mjs";

const watchdogMilliseconds = 300_000;

const [chromiumPath, wasmPath, backendPath, layoutPath, streamPath, referenceWithTextPath, referenceWithoutTextPath, referenceOfImageFramePath, referenceOfTestCardPath, ...trueTypeFontPaths] = process.argv.slice(2);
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
  let at = 0;
  const readByte = () => bytes[at++];
  const readName = () => {
    const length = readByte();
    at += length;
    return bytes.toString("utf8", at - length, at);
  };
  const readUint32 = () => view.getUint32((at += 4) - 4, true);
  const readFloat32 = () => view.getFloat32((at += 4) - 4, true);
  const readBytes = (count) => bytes.subarray(at, (at += count));

  const notDrawn = readByte();
  const kinds = Array.from({ length: readByte() }, () => ({ tolerance: readByte(), name: readName() }));
  const frames = [];
  while (at < bytes.length) {
    const number = readUint32();
    const name = readName();
    const regionsInnermostFirst = Array.from({ length: readByte() }, () => ({ name: readName(), left: readFloat32(), top: readFloat32(), right: readFloat32(), bottom: readFloat32() }));
    const width = readUint32();
    const height = readUint32();
    const pixels = readBytes(width * height * 4);
    const drawnBy = readBytes(width * height * 2);
    frames.push({ number, name, regionsInnermostFirst, width, height, pixels, drawnBy });
  }
  return { notDrawn, kinds, frames };
}

function regionHolding(regionsInnermostFirst, x, y) {
  const [centerX, centerY] = [x + 0.5, y + 0.5];
  return regionsInnermostFirst.find(({ left, top, right, bottom }) => centerX >= left && centerX < right && centerY >= top && centerY < bottom)?.name ?? "no region";
}

function compare(drawn, expected, { kinds, notDrawn }) {
  const { width, height, pixels, drawnBy, regionsInnermostFirst } = expected;
  const beyondByRegion = new Map();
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
      const rowFromTop = height - 1 - y;
      if (regionsInnermostFirst.length > 0) {
        const region = regionHolding(regionsInnermostFirst, x, rowFromTop);
        beyondByRegion.set(region, (beyondByRegion.get(region) ?? 0) + 1);
      }
      first ??= { x, y: rowFromTop, kind: kinds[kind].name, tolerance, drawn: Array.from(drawn.subarray(index * 4, index * 4 + 3)), reference: Array.from(pixels.subarray(index * 4, index * 4 + 3)) };
    }
  }
  return { byKind, beyondTolerance, first, beyondByRegion };
}

function describeRegions(beyondByRegion) {
  if (beyondByRegion.size === 0) return "";
  return `; in ${[...beyondByRegion].map(([region, count]) => `${region} (${count} pixels)`).join(", ")}`;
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
  { name: "testCard", description: "of the test card", referencePath: referenceOfTestCardPath },
];
const failedFrameLines = [];
let failedImages = null;
let framesCompared = 0;
for (const drawing of drawings) {
  const { notDrawn, kinds, frames } = readReference(await readFile(drawing.referencePath));
  const overall = kinds.map(() => ({ pixels: 0, largestDifference: 0, beyondTolerance: 0 }));
  const handed = { uploadedBytes: 0, mostUploadedBytes: 0, drawCalls: 0, mostDrawCalls: 0, frames: 0 };
  for (const expected of frames) {
    const frame = `${expected.name} ${drawing.description}`;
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
    const result = compare(pixels, expected, { kinds, notDrawn });
    result.byKind.forEach((measured, kind) => {
      overall[kind].pixels += measured.pixels;
      overall[kind].largestDifference = Math.max(overall[kind].largestDifference, measured.largestDifference);
      overall[kind].beyondTolerance += measured.beyondTolerance;
    });
    const firstBeyond = result.first ? `; first at (${result.first.x}, ${result.first.y}), the reference's ${result.first.kind} [${result.first.reference}] drawn [${result.first.drawn}], beyond ${result.first.tolerance}` : "";
    const line = `check_draw: ${frame}: ${result.beyondTolerance} pixels beyond their kind's tolerance; largest difference by kind, over its tolerance: ${describeKinds(result.byKind, kinds)}${describeRegions(result.beyondByRegion)}${firstBeyond}`;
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
  // `zig build` shows only a failed step's stderr.
  for (const line of failedFrameLines) console.error(line);
  console.error(`check_draw: ${failedFrameLines.length} of ${framesCompared} frames overflow or differ from the CPU reference's beyond a kind's tolerance; each frame that differs, drawn and its reference, is in ${failedImages ?? 'no directory'}`);
  process.exit(1);
}
console.log(`check_draw: ${framesCompared} frames drawn in Chromium match the CPU reference's within each kind's tolerance`);