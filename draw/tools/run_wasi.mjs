// Runs a test binary built for wasm32-wasi, exiting with its status.
import { readFile } from "node:fs/promises";
import { argv, exit } from "node:process";
import { WASI } from "node:wasi";

const wasi = new WASI({ version: "preview1", args: [argv[2]], returnOnExit: true });
const module = await WebAssembly.compile(await readFile(argv[2]));

// Node 22 crashes (SIGSEGV) when the module calls its native WASI functions
// directly after memory.grow: a test that grows past about 16 MiB and then
// writes to stderr is enough. Calling them through JavaScript avoids it.
const { wasi_snapshot_preview1: preview1 } = wasi.getImportObject();
const throughJavaScript = Object.fromEntries(
  Object.entries(preview1).map(([name, call]) => [name, (...parameters) => call(...parameters)]),
);
const instance = await WebAssembly.instantiate(module, { wasi_snapshot_preview1: throughJavaScript });
exit(wasi.start(instance));
