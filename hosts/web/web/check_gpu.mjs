// node check_gpu.mjs <chromium> <browser tests wasm> <webgl2 backend> <webgl2 layout>
// Runs zui_gpu_webgl's browser suite in headless Chromium, a test at a
// time, and fails unless every test passes or is skipped.

import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { openHeadlessPage } from "./headless_page.mjs";

const watchdogMilliseconds = 300_000;

const [chromiumPath, wasmPath, backendPath, layoutPath] = process.argv.slice(2);
const webDirectory = dirname(fileURLToPath(import.meta.url));

const served = {
  "/": { path: join(webDirectory, "check_gpu.html"), type: "text/html" },
  "/webgl2_backend.mjs": { path: backendPath, type: "text/javascript" },
  "/webgl2_layout.mjs": { path: layoutPath, type: "text/javascript" },
  "/browser_tests.wasm": { path: wasmPath, type: "application/wasm" },
};

let page = null;

async function fail(message) {
  console.error(`check_gpu: ${message}`);
  await page?.close();
  process.exit(1);
}

const watchdog = setTimeout(() => fail(`not done after ${watchdogMilliseconds / 1000} s`), watchdogMilliseconds);

try {
  page = await openHeadlessPage(chromiumPath, served);
} catch (error) {
  await fail(error.message);
}

const testCount = await page.evaluate("testCount");
// A step that succeeds has its output dropped by `zig build`, and one that
// fails shows only its stderr.
const failures = [];
let passed = 0;
let skipped = 0;
for (let index = 0; index < testCount; index += 1) {
  const result = await page.evaluate(`runTest(${index})`).catch((error) => fail(`test ${index}: ${error.message}`));
  const line = [`check_gpu: ${result.name}: ${result.outcome}`, ...result.printed.split("\n").filter((printed) => printed.length > 0).map((printed) => `  ${printed}`)].join("\n");
  console.log(line);
  if (result.outcome === "passed") passed += 1;
  else if (result.outcome === "skipped") skipped += 1;
  else failures.push(line);
  if (result.trapped) {
    failures.push(`check_gpu: the instance trapped, so the ${testCount - index - 1} tests after it did not run`);
    break;
  }
}
const pageErrors = page.pageErrors.slice();
clearTimeout(watchdog);
await page.close();
for (const error of pageErrors) failures.push(`check_gpu: the page: ${error}`);
if (failures.length > 0) {
  for (const line of failures) console.error(line);
  console.error(`check_gpu: ${failures.length} failures; ${passed} of ${testCount} tests passed, ${skipped} skipped`);
  process.exit(1);
}
console.log(`check_gpu: ${passed} of ${testCount} tests passed in Chromium, ${skipped} skipped`);
