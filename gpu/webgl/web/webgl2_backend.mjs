import { layout } from "./webgl2_layout.mjs";

const { status } = layout;

const canvases = new Map();

/**
 * Lends the backend the canvas the host made for a window, by the id the
 * window's `.web` surface carries: an `OffscreenCanvas`, such as one a
 * worker was given by `transferControlToOffscreen`, or a canvas element.
 * A backend started for that surface makes its one context on it and
 * draws the surface's swapchain into its drawing buffer. It is registered
 * in the realm that instantiates the backend, before the backend starts.
 *
 *   onmessage = ({ data }) => registerCanvas(data.canvasId, data.canvas);
 */
export function registerCanvas(id, canvas) {
  canvases.set(id >>> 0, { canvas, heldBy: 0 });
}

/** Forgets a canvas `registerCanvas` lent; a backend drawing it keeps it until it stops. */
export function unregisterCanvas(id) {
  canvases.delete(id >>> 0);
}

/**
 * Whether the GPU is still drawing the last frame a backend executed on
 * the canvas registered as `id`. A host that draws on a timer waits for
 * it, so that frames slower than the timer do not queue up behind one
 * another; the browser's animation frames wait by themselves. Its answer
 * changes only between tasks.
 */
export function canvasIsBehind(id) {
  return canvases.get(id >>> 0)?.isBehind?.() ?? false;
}

/**
 * The imports through which `zui_gpu_webgl.WebGl2` draws: each started
 * backend's WebGL 2 context, on the registered canvas it was started for
 * or on an `OffscreenCanvas` of its own, its objects in tables by the
 * indices the backend hands out, and each execute's passes and draws
 * read from the records the backend packs into the instance's memory,
 * which `memory()` answers once the instance exists.
 *
 *   const { instance } = await WebAssembly.instantiate(bytes, webgl2Imports(() => instance.exports.memory));
 */
export function webgl2Imports(memory) {
  const contexts = new Map();
  let nextContext = 1;
  const decoder = new TextDecoder();

  const bytesAt = (address, length) => new Uint8Array(memory().buffer, address >>> 0, length >>> 0);
  // A decoder takes no view of shared memory, which a module on threads has.
  const textAt = (address, length) => decoder.decode(bytesAt(address, length).slice());
  const viewAt = (address, length) => new DataView(memory().buffer, address >>> 0, length);

  // A typed array over `length` bytes of memory, or over a copy where the
  // address is not aligned for it.
  function arrayAt(ArrayType, address, length) {
    if (address % ArrayType.BYTES_PER_ELEMENT === 0) return new ArrayType(memory().buffer, address, length / ArrayType.BYTES_PER_ELEMENT);
    return new ArrayType(bytesAt(address, length).slice().buffer);
  }

  function contextOf(id) {
    const state = contexts.get(id);
    if (!state) throw new Error(`no WebGL 2 context ${id}`);
    return state;
  }

  // What the calls since the last one raised, as the backend reads it.
  function statusAfter(state) {
    const { gl } = state;
    const error = gl.getError();
    if (state.lost || gl.isContextLost() || error === gl.CONTEXT_LOST_WEBGL) return status.context_lost;
    if (error === gl.NO_ERROR) return status.ok;
    if (error === gl.OUT_OF_MEMORY) return status.out_of_memory;
    state.raisedError = error;
    return status.raised_error;
  }

  function imageTable(state, table) {
    return table === layout.image_tables.swapchain ? state.swapchains : state.textures;
  }

  function bindForSetup(gl, texture) {
    gl.activeTexture(gl.TEXTURE0 + layout.setup_texture_unit);
    gl.bindTexture(gl.TEXTURE_2D, texture);
  }

  function writeStartReport(address, report) {
    const fields = layout.start_report;
    const view = viewAt(address, fields.bytes);
    for (const name of ["context", "canvas", "max_texture_side", "uniform_buffer_offset_alignment", "max_uniform_block_size", "extensions"]) view.setUint32(fields[name], report[name], true);
    const adapter = new TextEncoder().encode(report.adapter).subarray(0, fields.adapter.count);
    bytesAt(address + fields.adapter.at, adapter.length).set(adapter);
    view.setUint32(fields.adapter_length, adapter.length, true);
  }

  function compile(gl, kind, source) {
    const shader = gl.createShader(kind);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    return shader;
  }

  function enableAttributes(state, attributes) {
    const { gl, bound } = state;
    const locations = attributes.map(({ location }) => location);
    if (locations.join() === bound.enabledLocations.join()) return;
    for (const location of bound.enabledLocations) gl.disableVertexAttribArray(location);
    for (const location of locations) gl.enableVertexAttribArray(location);
    bound.enabledLocations = locations;
  }

  function bindAttributes(state, program, record, draw) {
    const { gl, bound } = state;
    const attributes = layout.attribute_sets[program.attributes];
    const fields = layout.draw_record.instances;
    const buffer = record.getUint32(draw + fields.at + fields.buffer, true);
    if (attributes.length === 0 || buffer === layout.none) {
      enableAttributes(state, []);
      // An integer input read from no array must be given an integer value.
      for (const attribute of attributes) if (attribute.integer) gl.vertexAttribI4ui(attribute.location, 0, 0, 0, 0);
      return;
    }
    enableAttributes(state, attributes);
    const offset = record.getUint32(draw + fields.at + fields.offset, true);
    const instances = `${buffer}:${offset}:${program.stride}:${program.attributes}`;
    if (bound.instances === instances) return;
    gl.bindBuffer(gl.ARRAY_BUFFER, state.buffers[buffer]);
    for (const attribute of attributes) {
      if (attribute.integer) gl.vertexAttribIPointer(attribute.location, attribute.size, gl[attribute.type], program.stride, offset + attribute.offset);
      else gl.vertexAttribPointer(attribute.location, attribute.size, gl[attribute.type], attribute.normalized, program.stride, offset + attribute.offset);
    }
    bound.instances = instances;
  }

  function drawOne(state, record, draw) {
    const { gl, bound } = state;
    const fields = layout.draw_record;
    const program = state.programs[record.getUint32(draw + fields.pipeline, true)];
    if (bound.program !== program) {
      gl.useProgram(program.program);
      bound.program = program;
    }
    if (bound.blend !== program.blend) {
      const factors = layout.blends[program.blend];
      gl.blendFuncSeparate(gl[factors.source], gl[factors.destination], gl[factors.source], gl[factors.destination]);
      bound.blend = program.blend;
    }
    const scissor = draw + fields.scissor.at;
    const scissorX = record.getUint32(scissor + fields.scissor.x, true);
    if (scissorX === layout.none) {
      gl.disable(gl.SCISSOR_TEST);
    } else {
      gl.enable(gl.SCISSOR_TEST);
      gl.scissor(scissorX, record.getUint32(scissor + fields.scissor.y, true), record.getUint32(scissor + fields.scissor.width, true), record.getUint32(scissor + fields.scissor.height, true));
    }
    const uniforms = fields.uniforms;
    for (let binding = 0; binding < uniforms.count; binding += 1) {
      const range = draw + uniforms.at + binding * uniforms.stride;
      const buffer = record.getUint32(range + uniforms.buffer, true);
      if (buffer === layout.none) continue;
      gl.bindBufferRange(gl.UNIFORM_BUFFER, binding, state.buffers[buffer], record.getUint32(range + uniforms.offset, true), record.getUint32(range + uniforms.size, true));
    }
    const textures = fields.textures;
    for (let unit = 0; unit < textures.count; unit += 1) {
      const index = record.getUint32(draw + textures.at + unit * textures.stride, true);
      const texture = index === layout.none ? null : state.textures[index].texture;
      if (bound.textures[unit] === texture) continue;
      gl.activeTexture(gl.TEXTURE0 + unit);
      gl.bindTexture(gl.TEXTURE_2D, texture);
      bound.textures[unit] = texture;
    }
    bindAttributes(state, program, record, draw);
    gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, record.getUint32(draw + fields.vertex_count, true), record.getUint32(draw + fields.instance_count, true));
  }

  function deleteImage(gl, image) {
    if (image.framebuffer) gl.deleteFramebuffer(image.framebuffer);
    gl.deleteTexture(image.texture);
  }

  return {
    zui_webgl2: {
      zuiWebgl2Start(power, frameSlots, canvasId, reportAddress) {
        canvasId >>>= 0;
        const registered = canvases.get(canvasId);
        const onRegisteredCanvas = registered !== undefined && registered.heldBy === 0;
        if (!onRegisteredCanvas && typeof OffscreenCanvas === "undefined") return status.missing;
        const canvas = onRegisteredCanvas ? registered.canvas : new OffscreenCanvas(1, 1);
        // A registered canvas is a window, presented opaque, which keeps the
        // frame it shows until the next is drawn, so it can be read back.
        const gl = canvas.getContext("webgl2", { alpha: !onRegisteredCanvas, antialias: false, depth: false, stencil: false, premultipliedAlpha: true, preserveDrawingBuffer: onRegisteredCanvas, powerPreference: layout.power_preferences[power] });
        if (!gl) return status.missing;
        const id = nextContext;
        nextContext += 1;
        const state = {
          canvas,
          canvasId: onRegisteredCanvas ? canvasId : layout.none,
          gl,
          vertexArray: null,
          lost: false,
          raisedError: 0,
          log: "",
          programs: [],
          textures: [],
          swapchains: [],
          buffers: [],
          frames: new Array(frameSlots).fill(null),
          lastFrameSlot: 0,
          bound: { program: null, blend: null, textures: new Array(layout.max_texture_bindings).fill(null), enabledLocations: [], instances: null },
        };
        state.onLost = (event) => {
          event.preventDefault();
          state.lost = true;
        };
        canvas.addEventListener("webglcontextlost", state.onLost);
        let extensions = 0;
        layout.extensions.forEach((name, bit) => {
          if (gl.getExtension(name)) extensions |= 1 << bit;
        });
        state.vertexArray = gl.createVertexArray();
        gl.bindVertexArray(state.vertexArray);
        for (const { location } of layout.attribute_sets.flat()) gl.vertexAttribDivisor(location, 1);
        gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
        gl.pixelStorei(gl.PACK_ALIGNMENT, 1);
        gl.disable(gl.DITHER);
        gl.enable(gl.BLEND);
        const answered = statusAfter(state);
        if (answered !== status.ok) {
          canvas.removeEventListener("webglcontextlost", state.onLost);
          return answered;
        }
        contexts.set(id, state);
        if (onRegisteredCanvas) {
          registered.heldBy = id;
          registered.isBehind = () => {
            const fence = state.frames[state.lastFrameSlot];
            if (!fence || state.lost || gl.isContextLost()) return false;
            return gl.getSyncParameter(fence, gl.SYNC_STATUS) !== gl.SIGNALED;
          };
        }
        writeStartReport(reportAddress, {
          context: id,
          canvas: state.canvasId,
          max_texture_side: gl.getParameter(gl.MAX_TEXTURE_SIZE),
          uniform_buffer_offset_alignment: gl.getParameter(gl.UNIFORM_BUFFER_OFFSET_ALIGNMENT),
          max_uniform_block_size: gl.getParameter(gl.MAX_UNIFORM_BLOCK_SIZE),
          extensions,
          adapter: gl.getParameter(gl.RENDERER) ?? "",
        });
        return status.ok;
      },

      zuiWebgl2Stop(context) {
        const state = contextOf(context);
        contexts.delete(context);
        const { gl, canvas } = state;
        // A context lost and given back holds none of the objects made before.
        if (!state.lost && !gl.isContextLost()) {
          for (const fence of state.frames) if (fence) gl.deleteSync(fence);
          for (const image of [...state.textures, ...state.swapchains]) if (image) deleteImage(gl, image);
          for (const buffer of state.buffers) if (buffer) gl.deleteBuffer(buffer);
          for (const program of state.programs) if (program) gl.deleteProgram(program.program);
          gl.deleteVertexArray(state.vertexArray);
        }
        canvas.removeEventListener("webglcontextlost", state.onLost);
        if (state.canvasId === layout.none) {
          // The browser keeps a context until it is collected, losing the
          // oldest once it holds too many.
          gl.getExtension("WEBGL_lose_context")?.loseContext();
          return;
        }
        // A canvas answers every later getContext with this same context,
        // so losing it would leave the window undrawable by the next start.
        const registered = canvases.get(state.canvasId);
        if (registered?.heldBy === context) {
          registered.heldBy = 0;
          registered.isBehind = null;
        }
      },

      zuiWebgl2CanvasRegistered: (canvas) => canvases.has(canvas >>> 0),

      zuiWebgl2RaisedError: (context) => contextOf(context).raisedError,

      zuiWebgl2CreateProgram(context, pipeline, vertex, vertexLength, fragment, fragmentLength, blend, attributes, stride, failedStageAddress) {
        const state = contextOf(context);
        const { gl } = state;
        const failedStage = new Uint32Array(memory().buffer, failedStageAddress, 1);
        const vertexShader = compile(gl, gl.VERTEX_SHADER, textAt(vertex, vertexLength));
        const fragmentShader = compile(gl, gl.FRAGMENT_SHADER, textAt(fragment, fragmentLength));
        const program = gl.createProgram();
        gl.attachShader(program, vertexShader);
        gl.attachShader(program, fragmentShader);
        gl.linkProgram(program);
        let rejected = null;
        if (!gl.getProgramParameter(program, gl.LINK_STATUS) && !gl.isContextLost()) {
          if (!gl.getShaderParameter(vertexShader, gl.COMPILE_STATUS)) rejected = { stage: layout.failed_stages.vertex, log: gl.getShaderInfoLog(vertexShader) };
          else if (!gl.getShaderParameter(fragmentShader, gl.COMPILE_STATUS)) rejected = { stage: layout.failed_stages.fragment, log: gl.getShaderInfoLog(fragmentShader) };
          else rejected = { stage: layout.failed_stages.link, log: gl.getProgramInfoLog(program) };
        }
        gl.deleteShader(vertexShader);
        gl.deleteShader(fragmentShader);
        if (rejected) {
          gl.deleteProgram(program);
          failedStage[0] = rejected.stage;
          state.log = rejected.log ?? "";
          return status.rejected;
        }
        gl.useProgram(program);
        state.bound.program = null;
        layout.texture_names.forEach((name, unit) => {
          const location = gl.getUniformLocation(program, name);
          if (location !== null) gl.uniform1i(location, unit);
        });
        layout.uniform_block_names.forEach((name, binding) => {
          const block = gl.getUniformBlockIndex(program, name);
          if (block !== gl.INVALID_INDEX) gl.uniformBlockBinding(program, block, binding);
        });
        const answered = statusAfter(state);
        if (answered !== status.ok) {
          gl.deleteProgram(program);
          return answered;
        }
        state.programs[pipeline] = { program, blend, attributes, stride };
        return status.ok;
      },

      zuiWebgl2TakeLog(context, into, capacity) {
        const state = contextOf(context);
        const log = new TextEncoder().encode(state.log).subarray(0, capacity);
        bytesAt(into, log.length).set(log);
        state.log = "";
        return log.length;
      },

      zuiWebgl2CreateImage(context, table, index, width, height, format, framebuffer, filtered) {
        const state = contextOf(context);
        const { gl } = state;
        const names = layout.texture_formats[format];
        const texture = gl.createTexture();
        bindForSetup(gl, texture);
        const filter = filtered ? gl.LINEAR : gl.NEAREST;
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        gl.texStorage2D(gl.TEXTURE_2D, 1, gl[names.internal_format], width, height);
        const image = { texture, framebuffer: null, width, height };
        let answered = status.ok;
        if (framebuffer) {
          image.framebuffer = gl.createFramebuffer();
          gl.bindFramebuffer(gl.FRAMEBUFFER, image.framebuffer);
          gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
          if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) answered = status.unsupported;
          gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        }
        const raised = statusAfter(state);
        if (raised !== status.ok) answered = raised;
        if (answered !== status.ok) {
          deleteImage(gl, image);
          return answered;
        }
        imageTable(state, table)[index] = image;
        return status.ok;
      },

      zuiWebgl2WriteTexture(context, index, x, y, width, height, format, texels, length) {
        const state = contextOf(context);
        const { gl } = state;
        const names = layout.texture_formats[format];
        bindForSetup(gl, state.textures[index].texture);
        gl.texSubImage2D(gl.TEXTURE_2D, 0, x, y, width, height, gl[names.format], gl[names.type], arrayAt(globalThis[names.array], texels >>> 0, length >>> 0));
        return statusAfter(state);
      },

      zuiWebgl2DestroyImage(context, table, index) {
        const state = contextOf(context);
        const images = imageTable(state, table);
        const image = images[index];
        images[index] = null;
        const { bound } = state;
        bound.textures = bound.textures.map((texture) => (texture === image.texture ? null : texture));
        deleteImage(state.gl, image);
      },

      zuiWebgl2SizeCanvas(context, swapchain, width, height) {
        const state = contextOf(context);
        const { canvas, gl } = state;
        canvas.width = width;
        canvas.height = height;
        state.swapchains[swapchain] = { texture: null, framebuffer: null, width, height };
        const answered = statusAfter(state);
        if (answered !== status.ok) return answered;
        return gl.drawingBufferWidth === width && gl.drawingBufferHeight === height ? status.ok : status.unsupported;
      },

      zuiWebgl2Present(context) {
        const state = contextOf(context);
        state.gl.flush();
        return statusAfter(state);
      },

      zuiWebgl2CreateBuffer(context, index, size, use) {
        const state = contextOf(context);
        const { gl } = state;
        const target = gl[layout.buffer_targets[use]];
        const buffer = gl.createBuffer();
        gl.bindBuffer(target, buffer);
        gl.bufferData(target, size, gl.DYNAMIC_DRAW);
        const answered = statusAfter(state);
        if (answered !== status.ok) {
          gl.deleteBuffer(buffer);
          return answered;
        }
        state.buffers[index] = buffer;
        return status.ok;
      },

      zuiWebgl2WriteBuffer(context, index, use, offset, bytes, length) {
        const state = contextOf(context);
        const { gl } = state;
        const target = gl[layout.buffer_targets[use]];
        gl.bindBuffer(target, state.buffers[index]);
        gl.bufferSubData(target, offset, bytesAt(bytes, length));
        return statusAfter(state);
      },

      zuiWebgl2DestroyBuffer(context, index) {
        const state = contextOf(context);
        const buffer = state.buffers[index];
        state.buffers[index] = null;
        if (state.bound.instances?.startsWith(`${index}:`)) state.bound.instances = null;
        state.gl.deleteBuffer(buffer);
      },

      zuiWebgl2ReadPixels(context, table, index, x, y, width, height, readType, into, length) {
        const state = contextOf(context);
        const { gl } = state;
        const names = layout.read_types[readType];
        const ArrayType = globalThis[names.array];
        into >>>= 0;
        length >>>= 0;
        gl.bindFramebuffer(gl.READ_FRAMEBUFFER, imageTable(state, table)[index].framebuffer);
        if (into % ArrayType.BYTES_PER_ELEMENT === 0) {
          gl.readPixels(x, y, width, height, gl[layout.read_format], gl[names.type], new ArrayType(memory().buffer, into, length / ArrayType.BYTES_PER_ELEMENT));
        } else {
          const read = new ArrayType(length / ArrayType.BYTES_PER_ELEMENT);
          gl.readPixels(x, y, width, height, gl[layout.read_format], gl[names.type], read);
          bytesAt(into, length).set(new Uint8Array(read.buffer));
        }
        gl.bindFramebuffer(gl.READ_FRAMEBUFFER, null);
        return statusAfter(state);
      },

      // WebGL waits for no fence, its longest wait often 0: a fence not yet
      // reached is waited for by finishing everything.
      zuiWebgl2WaitForFrame(context, slot) {
        const state = contextOf(context);
        const { gl } = state;
        const fence = state.frames[slot];
        if (!fence) return status.ok;
        state.frames[slot] = null;
        const reached = gl.clientWaitSync(fence, 0, 0);
        if (reached === gl.TIMEOUT_EXPIRED) gl.finish();
        gl.deleteSync(fence);
        if (reached === gl.WAIT_FAILED) return state.lost || gl.isContextLost() ? status.context_lost : statusAfter(state);
        return statusAfter(state);
      },

      zuiWebgl2Execute(context, passes, passCount, draws, frameSlot) {
        const state = contextOf(context);
        const { gl } = state;
        const passFields = layout.pass_record;
        const drawFields = layout.draw_record;
        const passRecords = viewAt(passes, passCount * passFields.bytes);
        for (let pass = 0; pass < passCount; pass += 1) {
          const at = pass * passFields.bytes;
          const target = imageTable(state, passRecords.getUint32(at + passFields.target_table, true))[passRecords.getUint32(at + passFields.target_index, true)];
          const { width, height } = target;
          gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, target.framebuffer);
          gl.viewport(0, 0, width, height);
          if (passRecords.getUint32(at + passFields.load, true) === layout.loads.clear) {
            const color = passFields.clear_color;
            gl.disable(gl.SCISSOR_TEST);
            gl.clearColor(...[0, 1, 2, 3].map((channel) => passRecords.getFloat32(at + color.at + channel * color.stride, true)));
            gl.clear(gl.COLOR_BUFFER_BIT);
          }
          const firstDraw = passRecords.getUint32(at + passFields.first_draw, true);
          const drawCount = passRecords.getUint32(at + passFields.draw_count, true);
          if (drawCount === 0) continue;
          const drawRecords = viewAt(draws + firstDraw * drawFields.bytes, drawCount * drawFields.bytes);
          for (let draw = 0; draw < drawCount; draw += 1) drawOne(state, drawRecords, draw * drawFields.bytes);
        }
        gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, null);
        state.frames[frameSlot] = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
        state.lastFrameSlot = frameSlot;
        gl.flush();
        return statusAfter(state);
      },
    },
  };
}
