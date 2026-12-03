// The imports of a module that is never given a canvas, for a check that
// draws nothing: each function it imports throws, as none may be called.
//
//   const module = await WebAssembly.compile(bytes);
//   const instance = await WebAssembly.instantiate(module, importsDrawingNothing(module));

export function importsDrawingNothing(module) {
  const imports = {};
  for (const { module: from, name, kind } of WebAssembly.Module.imports(module)) {
    if (kind !== "function") continue;
    imports[from] ??= {};
    imports[from][name] = () => {
      throw new Error(`${from}.${name} was called by a module that draws nothing`);
    };
  }
  return imports;
}
