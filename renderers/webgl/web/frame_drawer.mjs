const batchBytes = 16;
const backdropBlurBytes = 24;
const materialFloats = 16;
const none = 0xffffffff;
const glyphAtlasSide = 1024;
const drawnFrameBytes = 76;
const clipFloats = 4;
const transformFloats = 12;
// Clips, then transforms, one RGBA32F texel per four floats, each table
// starting a row of its own: 4,096 clips and 1,024 transforms of three
// texels each, as zui_draw's builder holds at most.
const tableWidth = 1024;
const clipRows = 4;
const transformRows = 3;
// The primitives, four 32-bit words to an RGBA32UI texel, as many as
// zui_draw's builder holds at most, 72 bytes each when colors are linear.
const recordTableWidth = 1024;
const recordTableRows = ((1 << 16) * 72) / 16 / recordTableWidth;
const verticesPerPrimitive = 6;

// Six vertices a primitive, read from the records by `gl_VertexID`, its
// quad the device pixels it may cover: its painted area through its
// transform, grown by a pixel, rounded out and cut by its clip and the
// target. SwiftShader draws each instance of an instanced draw at about
// the cost of a draw of its own, so the primitives are not instances.
const primitiveVertexShaderSource = (colorsAreLinear) => `#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D tables;
uniform highp usampler2D records;
uniform vec2 targetSize;
flat out vec4 drawnBounds;
flat out vec4 drawnRadii;
flat out uvec4 drawnAtlasRectangle;
flat out vec4 drawnEdge;
flat out vec4 drawnFirstColor;
flat out vec4 drawnSecondColor;
flat out vec4 drawnClip;
flat out vec4 toLocalLinear;
flat out vec2 toLocalOffset;
const vec2 corners[6] = vec2[6](vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0));

vec4 tableTexel(int index) {
  return texelFetch(tables, ivec2(index % ${tableWidth}, index / ${tableWidth}), 0);
}

vec2 mapped(vec4 linear, vec2 offset, vec2 point) {
  return vec2(linear.x * point.x + linear.z * point.y + offset.x, linear.y * point.x + linear.w * point.y + offset.y);
}

const int recordWords = ${colorsAreLinear ? 18 : 16};

uint recordWord(int primitive, int word) {
  int index = primitive * recordWords + word;
  int texel = index / 4;
  return texelFetch(records, ivec2(texel % ${recordTableWidth}, texel / ${recordTableWidth}), 0)[index % 4];
}

vec4 recordFloats(int primitive, int firstWord) {
  return uintBitsToFloat(uvec4(recordWord(primitive, firstWord), recordWord(primitive, firstWord + 1), recordWord(primitive, firstWord + 2), recordWord(primitive, firstWord + 3)));
}

vec4 unpackedUnorm8(uint word) {
  return vec4(uvec4(word, word >> 8u, word >> 16u, word >> 24u) & 0xffu) / 255.0;
}

vec4 unpackedHalves(uint low, uint high) {
  return vec4(unpackHalf2x16(low), unpackHalf2x16(high));
}

void main() {
  int primitive = gl_VertexID / ${verticesPerPrimitive};
  uint header = recordWord(primitive, 0);
  uint clipAndTransform = recordWord(primitive, 1);
  vec4 bounds = recordFloats(primitive, 2);
  uint atlasLow = recordWord(primitive, 6);
  uint atlasHigh = recordWord(primitive, 7);
  vec4 edge = recordFloats(primitive, 10);
  uint clipIndex = clipAndTransform & 0xffffu;
  uint transformIndex = clipAndTransform >> 16u;
  vec4 painted = bounds;
  const uint shadowKind = 3u;
  if ((header & 0xffu) == shadowKind && edge.x > 0.0) painted += vec4(-1.0, -1.0, 1.0, 1.0) * max(edge.x, 1.0);
  vec4 device = painted;
  toLocalLinear = vec4(1.0, 0.0, 0.0, 1.0);
  toLocalOffset = vec2(0.0);
  if (transformIndex != 0u) {
    int firstTexel = ${clipRows * tableWidth} + 3 * int(transformIndex);
    vec4 first4 = tableTexel(firstTexel);
    vec4 second4 = tableTexel(firstTexel + 1);
    vec4 third4 = tableTexel(firstTexel + 2);
    vec4 toDeviceLinear = first4;
    vec2 toDeviceOffset = second4.xy;
    toLocalLinear = vec4(second4.zw, third4.xy);
    toLocalOffset = third4.zw;
    vec2 a = mapped(toDeviceLinear, toDeviceOffset, painted.xy);
    vec2 b = mapped(toDeviceLinear, toDeviceOffset, painted.zy);
    vec2 c = mapped(toDeviceLinear, toDeviceOffset, painted.zw);
    vec2 d = mapped(toDeviceLinear, toDeviceOffset, painted.xw);
    device = vec4(min(min(a, b), min(c, d)), max(max(a, b), max(c, d)));
  }
  vec4 clip = tableTexel(int(clipIndex));
  vec2 low = max(max(floor(device.xy - 1.0), floor(clip.xy)), vec2(0.0));
  vec2 high = min(min(ceil(device.zw + 1.0), ceil(clip.zw)), targetSize);
  high = max(high, low);
  vec2 position = mix(low, high, corners[gl_VertexID % ${verticesPerPrimitive}]);
  gl_Position = vec4(2.0 * position.x / targetSize.x - 1.0, 1.0 - 2.0 * position.y / targetSize.y, 0.0, 1.0);
  drawnBounds = bounds;
  drawnRadii = uintBitsToFloat(uvec4(atlasLow, atlasHigh, recordWord(primitive, 8), recordWord(primitive, 9)));
  drawnAtlasRectangle = uvec4(atlasLow & 0xffffu, atlasLow >> 16u, atlasHigh & 0xffffu, atlasHigh >> 16u);
  drawnEdge = edge;
${
  colorsAreLinear
    ? `  drawnFirstColor = unpackedHalves(recordWord(primitive, 14), recordWord(primitive, 15));
  drawnSecondColor = unpackedHalves(recordWord(primitive, 16), recordWord(primitive, 17));`
    : `  drawnFirstColor = unpackedUnorm8(recordWord(primitive, 14));
  drawnSecondColor = unpackedUnorm8(recordWord(primitive, 15));`
}
  drawnClip = clip;
}`;

// Each pixel's coverage, gradient, shadow and glyph sample, as zui_draw's
// CPU reference computes them, blended premultiplied over the target, for
// one variant `variantOf` names, with linear colors or 8-bit ones. A
// material's pattern is zui-sokol's material shader's; a backdrop blur's
// tint is drawn over the blurred backdrop inside its shape. SwiftShader,
// which draws where the browser has no GPU, drew the tour ten times
// slower with one shader for every kind, so each variant holds only the
// code it runs.
const primitiveFragmentShaderSource = (variant, colorsAreLinear) => `#version 300 es
${variant.split(" ").map((name) => `#define ${name}`).join("\n")}
${colorsAreLinear ? "#define LINEAR_COLORS" : ""}
precision highp float;
precision highp int;
uniform highp sampler2D glyphAtlas;
uniform highp sampler2D blurredBackdrop;
uniform float targetHeight;
uniform float pixelsPerUnit;
uniform vec4 materialFirstColor;
uniform vec4 materialSecondColor;
uniform vec4 materialSizeAndScale;
uniform vec4 materialPatternAndPhase;
flat in vec4 drawnBounds;
flat in vec4 drawnRadii;
flat in uvec4 drawnAtlasRectangle;
flat in vec4 drawnEdge;
flat in vec4 drawnFirstColor;
flat in vec4 drawnSecondColor;
flat in vec4 drawnClip;
flat in vec4 toLocalLinear;
flat in vec2 toLocalOffset;
out vec4 fragmentColor;

const float tau = 6.2831853;
const float sqrtHalf = 0.70710677;
const float chamferInset = 0.58578646;

float sheen(vec2 local, vec2 size, float phase) {
  float along = dot(local / max(size, vec2(1.0)), vec2(0.5));
  float fromBand = along - (fract(phase) * 1.6 - 0.3);
  return exp(-fromBand * fromBand * 60.0);
}

float aurora(vec2 local, float scale, float phase) {
  vec2 point = local / max(scale, 1.0);
  float turn = phase * tau;
  float curtain = sin(point.x * 1.7 + turn + 1.3 * sin(point.y * 0.8 - turn * 0.5));
  float ripple = sin(point.y * 2.3 - turn * 0.7 + sin(point.x * 0.9 + turn));
  return clamp(0.5 + 0.3 * curtain + 0.2 * ripple, 0.0, 1.0);
}

vec4 material(vec2 local) {
  float pattern = materialPatternAndPhase.x;
  float phase = materialPatternAndPhase.y;
  float amount = 0.0;
  if (pattern > 1.5) {
    amount = aurora(local, materialSizeAndScale.z, phase);
  } else if (pattern > 0.5) {
    amount = sheen(local, materialSizeAndScale.xy, phase);
  }
  return mix(materialFirstColor, materialSecondColor, amount);
}

float quantized(float coverage) {
  return floor(clamp(coverage, 0.0, 1.0) * 255.0 + 0.5) / 255.0;
}

float encoded(float linear) {
  float magnitude = abs(linear);
  float value = magnitude <= 0.0031308 ? magnitude * 12.92 : 1.055 * pow(magnitude, 1.0 / 2.4) - 0.055;
  return linear < 0.0 ? -value : value;
}

float decoded(float value) {
  return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
}

vec4 workingColor(vec4 color) {
#ifdef LINEAR_COLORS
  return vec4(encoded(color.r), encoded(color.g), encoded(color.b), color.a);
#else
  return color;
#endif
}

float cubeRoot(float value) {
  return sign(value) * pow(abs(value), 1.0 / 3.0);
}

vec3 oklabFromLinear(vec3 rgb) {
  float l = cubeRoot(0.4122214708 * rgb.r + 0.5363325363 * rgb.g + 0.0514459929 * rgb.b);
  float m = cubeRoot(0.2119034982 * rgb.r + 0.6806995451 * rgb.g + 0.1073969566 * rgb.b);
  float s = cubeRoot(0.0883024619 * rgb.r + 0.2817188376 * rgb.g + 0.6299787005 * rgb.b);
  return vec3(
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s);
}

vec3 linearFromOklab(vec3 lab) {
  float l = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
  float m = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
  float s = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
  l = l * l * l;
  m = m * m * m;
  s = s * s * s;
  return vec3(
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
}

// As zui.Color.mixOklab, rounded to 8 bits, or zui.ExtendedColor's, then
// as the target blends it.
vec4 mixedOklab(vec4 from, vec4 to, float amount) {
#ifdef LINEAR_COLORS
  vec3 mixed = linearFromOklab(mix(oklabFromLinear(from.rgb), oklabFromLinear(to.rgb), amount));
  return workingColor(vec4(mixed, from.a + (to.a - from.a) * amount));
#else
  vec3 fromLinear = vec3(decoded(from.r), decoded(from.g), decoded(from.b));
  vec3 toLinear = vec3(decoded(to.r), decoded(to.g), decoded(to.b));
  vec3 mixed = clamp(linearFromOklab(mix(oklabFromLinear(fromLinear), oklabFromLinear(toLinear), amount)), 0.0, 1.0);
  vec3 encodedMixed = vec3(encoded(mixed.r), encoded(mixed.g), encoded(mixed.b));
  float alpha = from.a * 255.0 + (to.a * 255.0 - from.a * 255.0) * amount;
  return vec4(floor(encodedMixed * 255.0 + 0.5), floor(alpha + 0.5)) / 255.0;
#endif
}

float clipCoverage(vec2 centre) {
  float across = clamp(min(centre.x + 0.5, drawnClip.z) - max(centre.x - 0.5, drawnClip.x), 0.0, 1.0);
  float down = clamp(min(centre.y + 0.5, drawnClip.w) - max(centre.y - 0.5, drawnClip.y), 0.0, 1.0);
  return across * down;
}

float edgeCoverage(float d, vec2 n) {
  float a = max(abs(n.x), abs(n.y));
  float b = min(abs(n.x), abs(n.y));
  if (b < 0.000244140625) b = 0.0;
  float outer = (a + b) * 0.5;
  float inner = (a - b) * 0.5;
  if (d <= -outer) return 1.0;
  if (d >= outer) return 0.0;
  if (abs(d) <= inner) return 0.5 - d / a;
  if (d < 0.0) return 1.0 - (d + outer) * (d + outer) / (2.0 * a * b);
  return (outer - d) * (outer - d) / (2.0 * a * b);
}

float deviceEdge(float d, vec2 n) {
#ifndef TRANSFORMED
  return edgeCoverage(d, n);
#else
  vec4 m = toLocalLinear;
  vec2 g = vec2(m.x * n.x + m.y * n.y, m.z * n.x + m.w * n.y);
  float length = sqrt(g.x * g.x + g.y * g.y);
  if (length < 0.00000095367431640625) return d <= 0.0 ? 1.0 : 0.0;
  return edgeCoverage(d / length, g / length);
#endif
}

// The corner's distance, then its normal.
vec3 cornerDistance(vec2 q, float r) {
#if defined(CORNERS_ROUND)
  float length = sqrt(q.x * q.x + q.y * q.y);
  if (length < 0.0009765625) return vec3(-r, sqrtHalf, sqrtHalf);
  return vec3(length - r, q / length);
#elif defined(CORNERS_CONTINUOUS)
  vec2 squares = q * q;
  float norm = sqrt(sqrt(squares.x * squares.x + squares.y * squares.y));
  if (norm < 0.0009765625) return vec3(-r, sqrtHalf, sqrtHalf);
  vec2 cubes = squares * q;
  float gradient = sqrt(cubes.x * cubes.x + cubes.y * cubes.y);
  return vec3((norm - r) * (norm * norm * norm) / gradient, cubes / gradient);
#else
  return vec3((q.x + q.y - r) * sqrtHalf, sqrtHalf, sqrtHalf);
#endif
}

vec2 fromCorner(int corner, vec2 p, vec4 box, float r) {
  if (corner == 0) return vec2((box.x + r) - p.x, (box.y + r) - p.y);
  if (corner == 1) return vec2(p.x - (box.z - r), (box.y + r) - p.y);
  if (corner == 2) return vec2(p.x - (box.z - r), p.y - (box.w - r));
  return vec2((box.x + r) - p.x, p.y - (box.w - r));
}

// Whether the pixel lies so far inside the shape, clear of every edge and
// rounded corner, that shapeCoverage would answer exactly 1. SwiftShader
// skips a branch no pixel of a quad takes, so the interior of a large
// rectangle costs little.
bool isInterior(vec2 p, vec4 box, vec4 cornerRadii) {
#ifdef TRANSFORMED
  return false;
#else
  float largestRadius = max(max(cornerRadii.x, cornerRadii.y), max(cornerRadii.z, cornerRadii.w));
  vec4 inset = vec4(p - box.xy, box.zw - p) - 0.5;
  float across = min(inset.x, inset.z);
  float down = min(inset.y, inset.w);
  return (across >= 0.0 && down >= largestRadius) || (across >= largestRadius && down >= 0.0);
#endif
}

float shapeCoverage(vec2 p, vec4 box, vec4 cornerRadii) {
  if (isInterior(p, box, cornerRadii)) return 1.0;
  if (!(box.x < box.z && box.y < box.w)) return 0.0;
  float across = max(0.0, deviceEdge(box.x - p.x, vec2(1.0, 0.0)) + deviceEdge(p.x - box.z, vec2(1.0, 0.0)) - 1.0);
  float down = max(0.0, deviceEdge(box.y - p.y, vec2(0.0, 1.0)) + deviceEdge(p.y - box.w, vec2(0.0, 1.0)) - 1.0);
  float coverage = across * down;
  for (int corner = 0; corner < 4; corner += 1) {
    float r = cornerRadii[corner];
    if (r == 0.0) continue;
    vec2 q = fromCorner(corner, p, box, r);
    if (!(q.x > 0.0 && q.y > 0.0 && q.x < r + 1.0 && q.y < r + 1.0)) continue;
    vec3 distanceAndNormal = cornerDistance(q, r);
    float curve = deviceEdge(distanceAndNormal.x, distanceAndNormal.yz);
#ifdef CORNERS_CHAMFER
    coverage = (min(coverage, curve) + coverage * curve) * 0.5;
#else
    coverage = min(coverage, curve);
#endif
  }
  return coverage;
}

float shadowDistance(vec2 p, vec4 box, vec4 cornerRadii) {
  bool isLeft = p.x < (box.x + box.z) * 0.5;
  bool isTop = p.y < (box.y + box.w) * 0.5;
  int corner = isTop ? (isLeft ? 0 : 1) : (isLeft ? 3 : 2);
  float r = cornerRadii[corner];
  vec2 q = fromCorner(corner, p, box, r);
  float sides = max(q.x, q.y) - r;
  if (!(q.x > 0.0 && q.y > 0.0)) return sides;
  return max(sides, cornerDistance(q, r).x);
}

float glyphCoverageTexel(int column, int row) {
  ivec2 size = ivec2(drawnAtlasRectangle.zw);
  if (column < 0 || row < 0 || column >= size.x || row >= size.y) return 0.0;
  return texelFetch(glyphAtlas, ivec2(drawnAtlasRectangle.xy) + ivec2(column, row), 0).g;
}

float glyphCoverage(vec2 p) {
  vec2 size = vec2(drawnAtlasRectangle.zw);
  float u = (p.x - drawnBounds.x) * size.x / (drawnBounds.z - drawnBounds.x) - 0.5;
  float v = (p.y - drawnBounds.y) * size.y / (drawnBounds.w - drawnBounds.y) - 0.5;
  float columnFloor = floor(u);
  float rowFloor = floor(v);
  float x = u - columnFloor;
  float y = v - rowFloor;
  int column = int(clamp(columnFloor, -1048576.0, 1048576.0));
  int row = int(clamp(rowFloor, -1048576.0, 1048576.0));
  float topLeft = glyphCoverageTexel(column, row);
  float topRight = glyphCoverageTexel(column + 1, row);
  float bottomLeft = glyphCoverageTexel(column, row + 1);
  float bottomRight = glyphCoverageTexel(column + 1, row + 1);
  float top = topLeft + (topRight - topLeft) * x;
  float bottom = bottomLeft + (bottomRight - bottomLeft) * x;
  return top + (bottom - top) * y;
}

// A straight color covering \`coverage\` of the pixel, premultiplied.
vec4 covered(vec4 color, float coverage) {
  float alpha = color.a * coverage;
  return vec4(color.rgb * alpha, alpha);
}

vec4 solidRectangle(vec2 p, float clip) {
  vec4 widths = drawnEdge;
  vec4 inner = vec4(drawnBounds.xy + widths.xy, drawnBounds.zw - widths.zw);
  float halfShorter = min(inner.z - inner.x, inner.w - inner.y) * 0.5;
#ifdef CORNERS_CHAMFER
  float growth = chamferInset;
#else
  float growth = 1.0;
#endif
  vec4 largerWidths = vec4(max(widths.x, widths.y), max(widths.z, widths.y), max(widths.z, widths.w), max(widths.x, widths.w));
  vec4 innerRadii = min(max(drawnRadii - growth * largerWidths, 0.0), halfShorter);
  float fillCoverage = shapeCoverage(p, inner, innerRadii);
  vec2 local = (p - drawnBounds.xy) / pixelsPerUnit;
#ifdef MATERIAL
  vec4 fill = material(local);
#else
  vec4 fill = workingColor(drawnFirstColor);
#endif
  float fillLevel = quantized(fillCoverage * clip);
  float fillAlpha = fill.a * fillLevel;
#ifdef BLURRED_BACKDROP
  vec3 blurred = texelFetch(blurredBackdrop, ivec2(gl_FragCoord.xy), 0).rgb;
  return vec4(fill.rgb * fillAlpha + blurred * fillLevel * (1.0 - fillAlpha), fillAlpha + fillLevel * (1.0 - fillAlpha));
#else
#ifdef BORDER
  float borderCoverage = max(0.0, shapeCoverage(p, drawnBounds, drawnRadii) - fillCoverage);
  vec4 border = workingColor(drawnSecondColor);
  float borderAlpha = border.a * quantized(borderCoverage * clip);
  return vec4(fill.rgb * fillAlpha + border.rgb * borderAlpha, min(1.0, fillAlpha + borderAlpha));
#else
  return vec4(fill.rgb * fillAlpha, min(1.0, fillAlpha));
#endif
#endif
}

void main() {
  vec2 centre = vec2(gl_FragCoord.x, targetHeight - gl_FragCoord.y);
  float clip = clipCoverage(centre);
#ifdef TRANSFORMED
  vec2 p = vec2(
    toLocalLinear.x * centre.x + toLocalLinear.z * centre.y + toLocalOffset.x,
    toLocalLinear.y * centre.x + toLocalLinear.w * centre.y + toLocalOffset.y);
#else
  vec2 p = centre;
#endif
  fragmentColor = vec4(0.0);
  if (clip == 0.0) return;
#if defined(GRADIENT)
  float coverage = quantized(shapeCoverage(p, drawnBounds, drawnRadii) * clip);
  float along = clamp((drawnEdge.x * p.x + drawnEdge.y * p.y) + drawnEdge.z, 0.0, 1.0);
  fragmentColor = covered(mixedOklab(drawnFirstColor, drawnSecondColor, along), coverage);
#elif defined(GLYPH)
  fragmentColor = covered(workingColor(drawnFirstColor), quantized(glyphCoverage(p) * clip));
#elif defined(SHADOW)
  float blur = drawnEdge.x;
  float coverage = blur == 0.0
    ? shapeCoverage(p, drawnBounds, drawnRadii)
    : 1.0 - smoothstep(0.0, 1.0, clamp(shadowDistance(p, drawnBounds, drawnRadii) / max(blur, 1.0), 0.0, 1.0));
  fragmentColor = covered(workingColor(drawnFirstColor), quantized(coverage * clip));
#else
  fragmentColor = solidRectangle(p, clip);
#endif
}`;

const cornerShapeVariants = ["CORNERS_ROUND", "CORNERS_CONTINUOUS", "CORNERS_CHAMFER"];

/**
 * The program variant that draws the primitive at `at` of `records`, by
 * the names it defines: what it is (a rectangle's `SOLID` fill, its
 * `MATERIAL` pattern or `BLURRED_BACKDROP` for a batch that names one, a
 * `GRADIENT`, a `GLYPH` or a `SHADOW`), its corners, whether it has a
 * `BORDER` and whether it is `TRANSFORMED`; or null for an image, which
 * the page does not draw yet.
 */
function variantOf(records, at, batchVariant) {
  const [kind, shape, fill] = records.subarray(at, at + 3);
  const transformed = records[at + 6] !== 0 || records[at + 7] !== 0 ? " TRANSFORMED" : "";
  if (kind === 1) return `GLYPH${transformed}`;
  if (kind === 2) return null;
  const corners = ` ${cornerShapeVariants[shape]}`;
  if (kind === 3) return `SHADOW${corners}${transformed}`;
  if (batchVariant) return `${batchVariant}${corners}${transformed}`;
  if (fill === 1) return `GRADIENT${corners}${transformed}`;
  const border = records.subarray(at + 40, at + 56).some((byte) => byte !== 0) ? " BORDER" : "";
  return `SOLID${corners}${border}${transformed}`;
}

// One instance per tap, each a quad over the region adding its weighted
// sample, so the taps sum in the float target as zui-sokol's blending sums
// them. The sample is found per pixel, clamped to the region's edge pixels.
const blurVertexShaderSource = `#version 300 es
uniform vec4 region;
uniform vec2 targetSize;
in vec2 tap;
flat out vec2 drawnTap;
const vec2 corners[6] = vec2[6](vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0));
void main() {
  vec2 position = mix(region.xy, region.zw, corners[gl_VertexID]);
  gl_Position = vec4(2.0 * position / targetSize - 1.0, 0.0, 1.0);
  drawnTap = tap;
}`;

const blurFragmentShaderSource = `#version 300 es
precision highp float;
uniform highp sampler2D source;
uniform vec4 region;
uniform vec2 targetSize;
uniform vec2 sampleDirection;
flat in vec2 drawnTap;
out vec4 fragmentColor;
void main() {
  vec2 sampled = clamp(gl_FragCoord.xy + sampleDirection * drawnTap.x, region.xy + 0.5, region.zw - 0.5);
  fragmentColor = texture(source, sampled / targetSize) * drawnTap.y;
}`;

const glyphAtlasUnit = 0;
const blurredBackdropUnit = 1;
const blurSourceUnit = 2;
const tablesUnit = 3;
const recordsUnit = 4;
const blurTapBytes = 8;

function makeTexture(gl, unit, filter) {
  const texture = gl.createTexture();
  gl.activeTexture(gl.TEXTURE0 + unit);
  gl.bindTexture(gl.TEXTURE_2D, texture);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  return texture;
}

function compile(gl, type, source) {
  const shader = gl.createShader(type);
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
  return shader;
}

function link(gl, vertexSource, fragmentSource) {
  const program = gl.createProgram();
  gl.attachShader(program, compile(gl, gl.VERTEX_SHADER, vertexSource));
  gl.attachShader(program, compile(gl, gl.FRAGMENT_SHADER, fragmentSource));
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program));
  return program;
}

function uniformsOf(gl, program, names) {
  return Object.fromEntries(names.map((name) => [name, gl.getUniformLocation(program, name)]));
}

/**
 * The float format backdrop blurs are summed in, as zui-sokol's renderer
 * chooses it: the first the context can render, blend and filter. Each tap
 * is added by blending and rounded to the format, and drivers round half
 * floats differently, so RGBA16F is only the fallback.
 * @returns {{ name: string, internalFormat: number } | null}
 */
function blurAccumulationFormat(gl) {
  if (!gl.getExtension("EXT_color_buffer_float")) return null;
  if (gl.getExtension("EXT_float_blend") && gl.getExtension("OES_texture_float_linear")) return { name: "RGBA32F", internalFormat: gl.RGBA32F };
  return { name: "RGBA16F", internalFormat: gl.RGBA16F };
}

/**
 * Where a frame is drawn, sized to the canvas, `samplesPerPixel` samples a
 * pixel, and the texture they are resolved into, which backdrop blurs
 * sample and the canvas is given at the end.
 */
class SceneTargets {
  constructor(gl, width, height, samplesPerPixel) {
    this.gl = gl;
    this.width = width;
    this.height = height;
    this.samples = gl.createRenderbuffer();
    gl.bindRenderbuffer(gl.RENDERBUFFER, this.samples);
    // 0 asks for one sample per pixel; 1 may give more.
    gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samplesPerPixel > 1 ? samplesPerPixel : 0, gl.RGBA8, width, height);
    this.samplesFramebuffer = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.samplesFramebuffer);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, this.samples);
    this.resolved = makeTexture(gl, blurSourceUnit, gl.LINEAR);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, width, height);
    this.resolvedFramebuffer = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.resolvedFramebuffer);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, this.resolved, 0);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  }

  /** Resolves what is drawn into `resolved`; the scissor test must be off. */
  resolve() {
    const { gl, width, height } = this;
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, this.samplesFramebuffer);
    gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, this.resolvedFramebuffer);
    gl.blitFramebuffer(0, 0, width, height, 0, 0, width, height, gl.COLOR_BUFFER_BIT, gl.NEAREST);
  }

  /** Resolves what is drawn and copies it to the canvas. */
  present() {
    const { gl, width, height } = this;
    this.resolve();
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, this.resolvedFramebuffer);
    gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, null);
    gl.blitFramebuffer(0, 0, width, height, 0, 0, width, height, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  }

  delete() {
    const { gl } = this;
    gl.deleteRenderbuffer(this.samples);
    gl.deleteTexture(this.resolved);
    for (const framebuffer of [this.samplesFramebuffer, this.resolvedFramebuffer]) gl.deleteFramebuffer(framebuffer);
  }
}

/**
 * The two float targets that zui-sokol's renderer blurs a frame's
 * backdrop blurs into, along x and then along y, sized to the canvas.
 */
class BlurTargets {
  constructor(gl, width, height, accumulationFormat) {
    this.gl = gl;
    this.width = width;
    this.height = height;
    this.accumulationFormat = accumulationFormat;
    [this.alongX, this.alongXFramebuffer] = this.makeFloatTarget(blurSourceUnit);
    [this.blurred, this.blurredFramebuffer] = this.makeFloatTarget(blurredBackdropUnit);
  }

  makeFloatTarget(unit) {
    const { gl } = this;
    const texture = makeTexture(gl, unit, gl.LINEAR);
    gl.texStorage2D(gl.TEXTURE_2D, 1, this.accumulationFormat.internalFormat, this.width, this.height);
    const framebuffer = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    return [texture, framebuffer];
  }

  delete() {
    const { gl } = this;
    for (const texture of [this.alongX, this.blurred]) gl.deleteTexture(texture);
    for (const framebuffer of [this.alongXFramebuffer, this.blurredFramebuffer]) gl.deleteFramebuffer(framebuffer);
  }
}

/**
 * The imports through which `zui_webgl.Renderer` draws: each frame it
 * builds is handed to the `FrameDrawer` of the canvas its `.web` surface
 * names, by its id in `drawers`, in the instance's memory, which
 * `memory()` answers once the instance exists.
 *
 *   const drawers = new Map();
 *   const { instance } = await WebAssembly.instantiate(bytes, frameDrawerImports(drawers, () => instance.exports.memory));
 *   drawers.set(0, new FrameDrawer(canvas));
 */
export function frameDrawerImports(drawers, memory) {
  const drawerOf = (canvas) => {
    const drawer = drawers.get(canvas);
    if (!drawer) throw new Error(`no FrameDrawer draws canvas ${canvas}`);
    return drawer;
  };
  return {
    zui_webgl: {
      zuiWebglBlursBackdrops: (canvas) => drawerOf(canvas).blursBackdrops,
      zuiWebglDraw: (canvas, frame) => drawerOf(canvas).draw(memory().buffer, frame >>> 0),
    },
  };
}

/** What a `zui_webgl.DrawnFrame` holds, read from `memory` at `address`. */
function drawnFrameAt(memory, address) {
  const words = new Uint32Array(memory, address, drawnFrameBytes / 4);
  const floats = new Float32Array(memory, address, drawnFrameBytes / 4);
  return {
    primitives: words[0],
    primitiveCount: words[1],
    primitiveBytes: words[2],
    clips: words[3],
    clipCount: words[4],
    transforms: words[5],
    transformCount: words[6],
    batches: words[7],
    batchCount: words[8],
    materials: words[9],
    materialCount: words[10],
    backdropBlurs: words[11],
    backdropBlurCount: words[12],
    blurTaps: words[13],
    blurTapCount: words[14],
    changedGlyphAtlas: words[15],
    targetSize: [words[16], words[17]],
    pixelsPerUnit: floats[18],
  };
}

/**
 * Draws the frames `zui_webgl.Renderer` builds on a canvas through WebGL
 * 2: the scene's primitives uploaded once a frame, each batch drawn in
 * runs of one variant of the program, one draw call a run, a
 * material's batch drawn by its pattern and a backdrop blur run before
 * its batch, which draws its tint over it, with the glyph atlas
 * uploaded again whenever the renderer added glyphs to it. After each
 * frame, `drawn` holds the bytes it uploaded, the glyph atlas's apart, and
 * the draw calls it made.
 */
export class FrameDrawer {
  /**
   * @param {HTMLCanvasElement | OffscreenCanvas} canvas sized to each frame
   *   as it is drawn
   * @param {{ samplesPerPixel?: number }} options 4 by default; each
   *   primitive covers whole pixels and computes its own coverage, so the
   *   samples of a pixel agree and 1 draws the same
   */
  constructor(canvas, { samplesPerPixel = 4 } = {}) {
    // Nothing is composed with the page's background, and the canvas is
    // given each frame already resolved from the scene's samples.
    const gl = canvas.getContext("webgl2", { alpha: false, antialias: false, depth: false, stencil: false, preserveDrawingBuffer: true });
    if (!gl) throw new Error("this browser has no WebGL 2");
    this.canvas = canvas;
    this.gl = gl;
    this.samplesPerPixel = Math.min(samplesPerPixel, gl.getParameter(gl.MAX_SAMPLES));
    this.sceneTargets = null;
    this.drawn = { uploadedBytes: 0, glyphAtlasBytes: 0, drawCalls: 0 };
    this.lastFrameDrawn = null;

    // Without float render targets, backdrop blurs are built as their tint
    // alone.
    this.blurAccumulationFormat = blurAccumulationFormat(gl);
    this.blursBackdrops = this.blurAccumulationFormat !== null;
    this.blurTargets = null;
    const blurProgram = link(gl, blurVertexShaderSource, blurFragmentShaderSource);
    gl.useProgram(blurProgram);
    this.blurProgram = blurProgram;
    this.blurUniforms = uniformsOf(gl, blurProgram, ["region", "targetSize", "sampleDirection"]);
    gl.uniform1i(gl.getUniformLocation(blurProgram, "source"), blurSourceUnit);
    this.blurVertexArray = gl.createVertexArray();
    gl.bindVertexArray(this.blurVertexArray);
    this.blurTapBuffer = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, this.blurTapBuffer);
    this.blurTapLocation = gl.getAttribLocation(blurProgram, "tap");
    gl.enableVertexAttribArray(this.blurTapLocation);
    gl.vertexAttribDivisor(this.blurTapLocation, 1);

    this.primitivePrograms = new Map();
    this.vertexArray = gl.createVertexArray();
    this.records = makeTexture(gl, recordsUnit, gl.NEAREST);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA32UI, recordTableWidth, recordTableRows);
    this.recordTail = new Uint32Array(4);

    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    this.glyphAtlas = makeTexture(gl, glyphAtlasUnit, gl.NEAREST);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RG8, glyphAtlasSide, glyphAtlasSide);
    this.tables = makeTexture(gl, tablesUnit, gl.NEAREST);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA32F, tableWidth, clipRows + transformRows);

    gl.enable(gl.BLEND);
    this.blendOver();
  }

  /**
   * The program of `variant`, for linear colors or 8-bit ones, linked the
   * first time it is asked for, with its uniforms' locations.
   */
  primitiveProgram(variant, colorsAreLinear) {
    const key = `${variant}${colorsAreLinear ? " linear" : ""}`;
    const known = this.primitivePrograms.get(key);
    if (known) return known;
    const { gl } = this;
    const program = link(gl, primitiveVertexShaderSource(colorsAreLinear), primitiveFragmentShaderSource(variant, colorsAreLinear));
    gl.useProgram(program);
    gl.uniform1i(gl.getUniformLocation(program, "glyphAtlas"), glyphAtlasUnit);
    gl.uniform1i(gl.getUniformLocation(program, "tables"), tablesUnit);
    gl.uniform1i(gl.getUniformLocation(program, "records"), recordsUnit);
    gl.uniform1i(gl.getUniformLocation(program, "blurredBackdrop"), blurredBackdropUnit);
    const made = { program, uniforms: uniformsOf(gl, program, ["targetSize", "targetHeight", "pixelsPerUnit", "materialFirstColor", "materialSecondColor", "materialSizeAndScale", "materialPatternAndPhase"]), frame: -1 };
    this.primitivePrograms.set(key, made);
    return made;
  }

  blendOver() {
    this.gl.blendFunc(this.gl.ONE, this.gl.ONE_MINUS_SRC_ALPHA);
  }

  /**
   * Writes `values`, four to a texel, into the bound texture `width` texels
   * wide from the start of `firstRow`, as `format` and `type`.
   */
  uploadRows(width, firstRow, values, format, type) {
    const { gl } = this;
    const texels = values.length / 4;
    const fullRows = Math.floor(texels / width);
    const rest = texels % width;
    if (fullRows > 0) gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, firstRow, width, fullRows, format, type, values, 0);
    if (rest > 0) gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, firstRow + fullRows, rest, 1, format, type, values, fullRows * width * 4);
  }

  /**
   * Writes the frame's primitives into the records texture, the words
   * that do not fill its last texel padded with zeros.
   */
  uploadRecords(memory, frame) {
    const { gl } = this;
    const words = new Uint32Array(memory, frame.primitives, (frame.primitiveCount * frame.primitiveBytes) / 4);
    const wholeTexels = Math.floor(words.length / 4);
    gl.activeTexture(gl.TEXTURE0 + recordsUnit);
    gl.bindTexture(gl.TEXTURE_2D, this.records);
    this.uploadRows(recordTableWidth, 0, words.subarray(0, wholeTexels * 4), gl.RGBA_INTEGER, gl.UNSIGNED_INT);
    const tail = words.subarray(wholeTexels * 4);
    if (tail.length === 0) return;
    this.recordTail.fill(0);
    this.recordTail.set(tail);
    gl.texSubImage2D(gl.TEXTURE_2D, 0, wholeTexels % recordTableWidth, Math.floor(wholeTexels / recordTableWidth), 1, 1, gl.RGBA_INTEGER, gl.UNSIGNED_INT, this.recordTail);
  }

  /**
   * Blurs what is drawn inside the blur's region, as zui-sokol's renderer
   * does, into the texture at `blurredBackdropUnit`.
   */
  runBackdropBlur(blur, width, height) {
    const { gl } = this;
    if (this.blurTargets?.width !== width || this.blurTargets?.height !== height) {
      this.blurTargets?.delete();
      this.blurTargets = new BlurTargets(gl, width, height, this.blurAccumulationFormat);
    }
    const targets = this.blurTargets;
    this.sceneTargets.resolve();
    gl.activeTexture(gl.TEXTURE0 + blurSourceUnit);
    gl.useProgram(this.blurProgram);
    gl.bindVertexArray(this.blurVertexArray);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.blurTapBuffer);
    gl.vertexAttribPointer(this.blurTapLocation, 2, gl.FLOAT, false, blurTapBytes, blur.firstTap * blurTapBytes);
    gl.blendFunc(gl.ONE, gl.ONE);
    gl.clearColor(0, 0, 0, 0);
    const [left, top, right, bottom] = blur.region;
    gl.uniform4f(this.blurUniforms.region, left, height - bottom, right, height - top);
    gl.uniform2f(this.blurUniforms.targetSize, width, height);
    const passes = [
      { into: targets.alongXFramebuffer, source: this.sceneTargets.resolved, direction: [1, 0] },
      // The region is from the top, the target's rows from the bottom.
      { into: targets.blurredFramebuffer, source: targets.alongX, direction: [0, -1] },
    ];
    for (const pass of passes) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, pass.into);
      gl.clear(gl.COLOR_BUFFER_BIT);
      gl.bindTexture(gl.TEXTURE_2D, pass.source);
      gl.uniform2f(this.blurUniforms.sampleDirection, ...pass.direction);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, blur.tapCount);
      this.drawn.drawCalls += 1;
    }

    gl.bindFramebuffer(gl.FRAMEBUFFER, this.sceneTargets.samplesFramebuffer);
    gl.bindVertexArray(this.vertexArray);
    this.blendOver();
  }

  backdropBlursOf(memory, frame) {
    const count = frame.backdropBlurCount;
    const words = new Uint32Array(memory, frame.backdropBlurs, count * backdropBlurBytes / 4);
    const floats = new Float32Array(memory, frame.backdropBlurs, count * backdropBlurBytes / 4);
    return Array.from({ length: count }, (_, index) => {
      const at = index * backdropBlurBytes / 4;
      return { firstTap: words[at], tapCount: words[at + 1], region: floats.subarray(at + 2, at + 6) };
    });
  }

  /**
   * Draws the `zui_webgl.DrawnFrame` at `address` in `memory`, an
   * `ArrayBuffer`, cleared to black, with `samplesPerPixel` samples a pixel.
   */
  draw(memory, address) {
    const { gl } = this;
    const frame = drawnFrameAt(memory, address);
    const [width, height] = frame.targetSize;
    if (this.canvas.width !== width || this.canvas.height !== height) {
      this.canvas.width = width;
      this.canvas.height = height;
    }
    if (this.sceneTargets?.width !== width || this.sceneTargets?.height !== height) {
      this.sceneTargets?.delete();
      this.sceneTargets = new SceneTargets(gl, width, height, this.samplesPerPixel);
    }

    gl.bindFramebuffer(gl.FRAMEBUFFER, this.sceneTargets.samplesFramebuffer);
    gl.viewport(0, 0, width, height);
    gl.clearColor(0, 0, 0, 1);
    gl.clear(gl.COLOR_BUFFER_BIT);
    this.drawn = { uploadedBytes: 0, glyphAtlasBytes: 0, drawCalls: 0 };
    if (frame.changedGlyphAtlas !== 0) {
      this.drawn.glyphAtlasBytes = glyphAtlasSide * glyphAtlasSide * 2;
      gl.activeTexture(gl.TEXTURE0 + glyphAtlasUnit);
      gl.bindTexture(gl.TEXTURE_2D, this.glyphAtlas);
      gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, glyphAtlasSide, glyphAtlasSide, gl.RG, gl.UNSIGNED_BYTE, new Uint8Array(memory, frame.changedGlyphAtlas, this.drawn.glyphAtlasBytes));
    }
    if (frame.batchCount > 0 && frame.primitiveCount > 0) this.drawBatches(memory, frame, width, height);
    this.sceneTargets.present();
    if (this.lastFrameDrawn) gl.deleteSync(this.lastFrameDrawn);
    this.lastFrameDrawn = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
    gl.flush();
  }

  /**
   * Whether the GPU is still drawing the last frame handed to it. A host
   * that draws on a timer waits for it, so that frames slower than the
   * timer do not queue up behind one another; the browser's animation
   * frames wait by themselves. Its answer changes only between tasks.
   */
  get isBehind() {
    const { gl } = this;
    if (this.lastFrameDrawn === null || gl.isContextLost()) return false;
    if (gl.getSyncParameter(this.lastFrameDrawn, gl.SYNC_STATUS) !== gl.SIGNALED) return true;
    gl.deleteSync(this.lastFrameDrawn);
    this.lastFrameDrawn = null;
    return false;
  }

  drawBatches(memory, frame, width, height) {
    const { gl } = this;
    gl.bindVertexArray(this.vertexArray);
    const primitiveBytes = frame.primitiveCount * frame.primitiveBytes;
    this.uploadRecords(memory, frame);
    gl.activeTexture(gl.TEXTURE0 + tablesUnit);
    gl.bindTexture(gl.TEXTURE_2D, this.tables);
    this.uploadRows(tableWidth, 0, new Float32Array(memory, frame.clips, frame.clipCount * clipFloats), gl.RGBA, gl.FLOAT);
    if (frame.transformCount > 1) this.uploadRows(tableWidth, clipRows, new Float32Array(memory, frame.transforms, frame.transformCount * transformFloats), gl.RGBA, gl.FLOAT);
    this.drawn.uploadedBytes += primitiveBytes + frame.clipCount * clipFloats * 4 + (frame.transformCount > 1 ? frame.transformCount * transformFloats * 4 : 0);

    const records = new Uint8Array(memory, frame.primitives, frame.primitiveCount * frame.primitiveBytes);
    const colorsAreLinear = frame.primitiveBytes === 72;
    this.framesDrawn = (this.framesDrawn ?? 0) + 1;
    const use = (variant) => {
      const made = this.primitiveProgram(variant, colorsAreLinear);
      gl.useProgram(made.program);
      if (made.frame !== this.framesDrawn) {
        made.frame = this.framesDrawn;
        gl.uniform2f(made.uniforms.targetSize, width, height);
        gl.uniform1f(made.uniforms.targetHeight, height);
        gl.uniform1f(made.uniforms.pixelsPerUnit, frame.pixelsPerUnit);
      }
      return made.uniforms;
    };
    const drawRun = (first, count) => {
      gl.drawArrays(gl.TRIANGLES, first * verticesPerPrimitive, count * verticesPerPrimitive);
      this.drawn.drawCalls += 1;
    };
    const batches = new Uint32Array(memory, frame.batches, frame.batchCount * batchBytes / 4);
    const materials = new Float32Array(memory, frame.materials, frame.materialCount * materialFloats);
    this.drawn.uploadedBytes += frame.materialCount * materialFloats * 4;
    const blurs = this.backdropBlursOf(memory, frame);
    if (blurs.length > 0) {
      gl.bindBuffer(gl.ARRAY_BUFFER, this.blurTapBuffer);
      gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(memory, frame.blurTaps, frame.blurTapCount * blurTapBytes), gl.STREAM_DRAW);
      this.drawn.uploadedBytes += frame.blurTapCount * blurTapBytes + frame.backdropBlurCount * backdropBlurBytes;
    }
    for (let at = 0; at < batches.length; at += batchBytes / 4) {
      const [firstPrimitive, primitiveCount, material, backdropBlur] = batches.subarray(at, at + 4);
      if (primitiveCount === 0) continue;
      if (backdropBlur !== none) {
        this.runBackdropBlur(blurs[backdropBlur], width, height);
        use(variantOf(records, firstPrimitive * frame.primitiveBytes, "BLURRED_BACKDROP"));
        drawRun(firstPrimitive, primitiveCount);
      } else if (material !== none) {
        const uniforms = use(variantOf(records, firstPrimitive * frame.primitiveBytes, "MATERIAL"));
        const pattern = materials.subarray(material * materialFloats, (material + 1) * materialFloats);
        gl.uniform4fv(uniforms.materialFirstColor, pattern.subarray(0, 4));
        gl.uniform4fv(uniforms.materialSecondColor, pattern.subarray(4, 8));
        gl.uniform4fv(uniforms.materialSizeAndScale, pattern.subarray(8, 12));
        gl.uniform4fv(uniforms.materialPatternAndPhase, pattern.subarray(12, 16));
        drawRun(firstPrimitive, primitiveCount);
      } else {
        this.drawRunsOfVariants(records, frame.primitiveBytes, firstPrimitive, primitiveCount, use, drawRun);
      }
    }
  }

  /**
   * Draws the batch's primitives in order, each run of one variant with
   * that variant's program.
   */
  drawRunsOfVariants(records, primitiveBytes, firstPrimitive, primitiveCount, use, drawRun) {
    let runStart = firstPrimitive;
    let runVariant = null;
    const end = firstPrimitive + primitiveCount;
    for (let primitive = firstPrimitive; primitive <= end; primitive += 1) {
      const at = primitive * primitiveBytes;
      const variant = primitive === end ? null : variantOf(records, at);
      if (primitive < end && variant === runVariant) continue;
      if (runVariant !== null) {
        use(runVariant);
        drawRun(runStart, primitive - runStart);
      }
      runStart = primitive;
      runVariant = variant;
    }
  }
}
