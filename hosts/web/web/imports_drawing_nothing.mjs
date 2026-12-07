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
