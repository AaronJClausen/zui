// node check_review.mjs <chromium> <review directory>
//
// Serves the appearance review on `zui_web.Host`, as `zig build review`
// writes it, cross-origin isolated, and opens it in headless Chromium,
// reading the worker the review runs in through the DevTools protocol.
// The worker must draw the review on the canvas the page transferred to
// it, in more colors than a blank or failed page shows.

import { readdir } from "node:fs/promises";
import { extname, join, relative, sep } from "node:path";
import { openHeadlessPage } from "./headless_page.mjs";

const watchdogMilliseconds = 90_000;
const settleMilliseconds = 30_000;
const fewestDistinctColors = 16;
const [chromiumPath, reviewDirectory] = process.argv.slice(2);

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
for (const entry of await readdir(reviewDirectory, { recursive: true, withFileTypes: true })) {
  if (!entry.isFile()) continue;
  const path = join(entry.parentPath, entry.name);
  const url = `/${relative(reviewDirectory, path).split(sep).join("/")}`;
  served[url === "/index.html" ? "/" : url] = { path, type: contentTypes[extname(path)] ?? "application/octet-stream" };
}

let page = null;

async function fail(message) {
  console.error(`check_review: ${message}`);
  await page?.close();
  process.exit(1);
}

const watchdog = setTimeout(() => fail(`not done after ${watchdogMilliseconds / 1000} s`), watchdogMilliseconds);

try {
  page = await openHeadlessPage(chromiumPath, served, { headers: isolationHeaders, attachWorkers: true });
} catch (error) {
  await fail(error.message);
}
const inWorkerOrNot = (expression) => page.evaluateInWorker("host_worker.mjs", expression);

const pollMilliseconds = 50;
for (let waited = 0; !(await inWorkerOrNot("zuiHost.framesDrawn > 0").catch(() => false)); waited += pollMilliseconds) {
  const hostFailure = await page.evaluate("window.hostFailure ?? null");
  const failed = [...page.pageErrors, ...(hostFailure ? [hostFailure] : [])];
  if (failed.length > 0) await fail(`the page failed: ${failed.join("\n")}`);
  if (waited >= settleMilliseconds) await fail(`the worker drew no frame within ${settleMilliseconds / 1000} s`);
  await new Promise((resolve) => setTimeout(resolve, pollMilliseconds));
}

const distinctColors = await inWorkerOrNot(`(() => {
  const gl = zuiHost.canvases.get(0).getContext("webgl2");
  const pixels = new Uint32Array(gl.drawingBufferWidth * gl.drawingBufferHeight);
  gl.readPixels(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(pixels.buffer));
  return new Set(pixels).size;
})()`).catch((error) => fail(`the worker: ${error.message}`));
if (distinctColors < fewestDistinctColors) await fail(`the canvas shows ${distinctColors} colors, not a frame of the review`);

console.log(`check_review: the review drew on the web host, in ${distinctColors} colors`);
clearTimeout(watchdog);
await page.close();