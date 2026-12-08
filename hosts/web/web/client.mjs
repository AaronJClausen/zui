import { registerCanvas, webgl2Imports } from "./webgl2_backend.mjs";

export async function startClient({ fonts = true, canvas = null, canvasId = 0, attachCanvas = "zuiWebAttachCanvas" } = {}) {
  let wasm = null;
  const imports = webgl2Imports(() => wasm.memory);
  ({ exports: wasm } = (await WebAssembly.instantiateStreaming(fetch("zui-web.wasm"), imports)).instance);
  const errorName = () => {
    const memory = new Uint8Array(wasm.memory.buffer);
    const start = wasm.zuiWebErrorName() >>> 0;
    return new TextDecoder().decode(memory.subarray(start, memory.indexOf(0, start)));
  };
  if (!wasm.zuiWebInit()) throw new Error("the client could not reserve its memory");
  if (canvas) {
    registerCanvas(canvasId, canvas);
    if (!wasm[attachCanvas](canvasId)) throw new Error(`the client could not draw on its canvas: ${errorName()}`);
  }
  if (!fonts) return { wasm, errorName };

  for (const url of await (await fetch("truetype-fonts.json")).json()) {
    const font = new Uint8Array(await (await fetch(url)).arrayBuffer());
    const room = wasm.zuiWebRoomForFont(font.length) >>> 0;
    if (room === 0) throw new Error(`no room for ${url}`);
    new Uint8Array(wasm.memory.buffer, room, font.length).set(font);
    if (wasm.zuiWebAddTrueTypeFont(font.length) < 0) throw new Error(`${url}: ${errorName()}`);
  }
  return { wasm, errorName };
}
