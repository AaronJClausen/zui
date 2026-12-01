@group(0) @binding(0) var zui_texture_0: texture_2d<f32>;
@group(0) @binding(1) var zui_texture_1: texture_2d<f32>;

struct Varyings {
    @builtin(position) position: vec4<f32>,
    @location(0) @interpolate(flat) shape: vec4<u32>,
    @location(1) @interpolate(flat) shape_bounds: vec4<f32>,
    @location(2) @interpolate(flat) shape_radii: vec4<f32>,
    @location(3) @interpolate(flat) shape_edge: vec4<f32>,
    @location(4) @interpolate(flat) first_color: vec4<f32>,
    @location(5) @interpolate(flat) second_color: vec4<f32>,
    @location(6) @interpolate(flat) clip: vec4<f32>,
    @location(7) @interpolate(flat) to_local_linear: vec4<f32>,
    @location(8) @interpolate(flat) to_local_offset_and_presence: vec4<f32>,
    @location(9) @interpolate(flat) atlas_rectangle: vec4<u32>,
};

var<private> shape: vec4<u32>;
var<private> shape_bounds: vec4<f32>;
var<private> shape_radii: vec4<f32>;
var<private> shape_edge: vec4<f32>;
var<private> first_color: vec4<f32>;
var<private> second_color: vec4<f32>;
var<private> clip: vec4<f32>;
var<private> to_local_linear: vec4<f32>;
var<private> to_local_offset_and_presence: vec4<f32>;
var<private> atlas_rectangle: vec4<u32>;

fn varyingsAt(position: vec4<f32>) -> Varyings {
    return Varyings(position, shape, shape_bounds, shape_radii, shape_edge, first_color, second_color, clip, to_local_linear, to_local_offset_and_presence, atlas_rectangle);
}

fn readVaryings(varyings: Varyings) {
    shape = varyings.shape;
    shape_bounds = varyings.shape_bounds;
    shape_radii = varyings.shape_radii;
    shape_edge = varyings.shape_edge;
    first_color = varyings.first_color;
    second_color = varyings.second_color;
    clip = varyings.clip;
    to_local_linear = varyings.to_local_linear;
    to_local_offset_and_presence = varyings.to_local_offset_and_presence;
    atlas_rectangle = varyings.atlas_rectangle;
}

const kind_rectangle = 0u;
const kind_glyph = 1u;
const kind_image = 2u;
const kind_shadow = 3u;
const fill_linear_gradient = 1u;
const corner_continuous = 1u;
const corner_chamfer = 2u;

fn encodeSigned(linear_rgb: vec3<f32>) -> vec3<f32> {
    let magnitude = abs(linear_rgb);
    let low = magnitude * 12.92;
    let high = 1.055 * pow(magnitude, vec3<f32>(1.0 / 2.4)) - 0.055;
    return sign(linear_rgb) * select(high, low, magnitude <= vec3<f32>(0.0031308));
}
