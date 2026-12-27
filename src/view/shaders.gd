class_name Shaders
extends RefCounted
## Every shader in the game, written out here so the PS2-era look lives in one
## place: smooth textures, lighting worked out per vertex, a handful of moving
## lights, thick haze, additive glow. Nothing here uses screen-space effects.
##
## The lights and the haze are global uniforms (rc_*), set each frame by
## lights.gd, so every surface answers the same lamp, cannon glow and beam.

const GLOBALS := {
	# four moving lights. a: position and reach, b: far end for a line light
	# such as the beam (same as a for a point), c: colour times strength
	"rc_la0": Vector4.ZERO, "rc_lb0": Vector4.ZERO, "rc_lc0": Vector4.ZERO,
	"rc_la1": Vector4.ZERO, "rc_lb1": Vector4.ZERO, "rc_lc1": Vector4.ZERO,
	"rc_la2": Vector4.ZERO, "rc_lb2": Vector4.ZERO, "rc_lc2": Vector4.ZERO,
	"rc_la3": Vector4.ZERO, "rc_lb3": Vector4.ZERO, "rc_lc3": Vector4.ZERO,
	# light 0 is her suit lamp: a cone along this direction (w: cosine of its edge)
	"rc_lamp": Vector4(0, 0, -1, -1),
	"rc_ambient": Vector4(0.4, 0.38, 0.34, 1),
	"rc_fog": Vector4(0.285, 0.25, 0.2, 0),
	# near, far, height at which the haze thickens, height at which it is solid
	"rc_fog_range": Vector4(10, 60, 5, 18),
	"rc_time": Vector4.ZERO,
}

static var _cache := {}
static var _ready := false


## Declares the global uniforms. Call once before any shader is made.
static func setup() -> void:
	if _ready:
		return
	_ready = true
	for k: String in GLOBALS:
		RenderingServer.global_shader_parameter_add(k, RenderingServer.GLOBAL_VAR_TYPE_VEC4, GLOBALS[k])


static func set_global(key: String, v: Vector4) -> void:
	RenderingServer.global_shader_parameter_set(key, v)


static func _make(key: String, code: String) -> Shader:
	if _cache.has(key):
		return _cache[key]
	var s := Shader.new()
	s.code = code
	_cache[key] = s
	return s


const _GLOBAL_DECL := """
global uniform vec4 rc_la0; global uniform vec4 rc_lb0; global uniform vec4 rc_lc0;
global uniform vec4 rc_la1; global uniform vec4 rc_lb1; global uniform vec4 rc_lc1;
global uniform vec4 rc_la2; global uniform vec4 rc_lb2; global uniform vec4 rc_lc2;
global uniform vec4 rc_la3; global uniform vec4 rc_lb3; global uniform vec4 rc_lc3;
global uniform vec4 rc_lamp;
global uniform vec4 rc_ambient;
global uniform vec4 rc_fog;
global uniform vec4 rc_fog_range;
global uniform vec4 rc_time;
"""

const _LIGHT_FUNCS := """
vec3 rc_one(vec3 p, vec3 n, vec4 la, vec4 lb, vec4 lc, float w) {
	vec3 ab = lb.xyz - la.xyz;
	float t = clamp(dot(p - la.xyz, ab) / max(dot(ab, ab), 0.0001), 0.0, 1.0);
	vec3 d = la.xyz + ab * t - p;
	float dist = length(d);
	float att = max(1.0 - dist / max(la.w, 0.001), 0.0);
	att *= att;
	float nl = max(dot(n, d / max(dist, 0.0001)), 0.0) * (1.0 - w) + w;
	return lc.rgb * (att * nl);
}

// Three dim shafts of daylight that fall through the roof.
float rc_shaft(vec3 p, vec2 c, float r) {
	vec2 d = p.xz - c;
	return exp(-dot(d, d) / (r * r));
}

vec3 rc_light(vec3 p, vec3 n, float w) {
	vec3 l = rc_ambient.rgb * (0.62 + 0.38 * n.y);
	float sh = rc_shaft(p, vec2(-6.0, -6.5), 3.6) + rc_shaft(p, vec2(9.5, 1.5), 3.0) * 0.8 + rc_shaft(p, vec2(-13.0, 7.0), 2.6) * 0.6;
	l += vec3(0.52, 0.50, 0.40) * sh * (max(n.y, 0.0) * 0.8 + 0.2) * rc_ambient.a;
	// the suit lamp: a soft cone
	vec3 to0 = p - rc_la0.xyz;
	float cone = smoothstep(rc_lamp.w, mix(rc_lamp.w, 1.0, 0.55), dot(normalize(to0), rc_lamp.xyz));
	l += rc_one(p, n, rc_la0, rc_lb0, rc_lc0, w) * cone;
	l += rc_one(p, n, rc_la1, rc_lb1, rc_lc1, w);
	l += rc_one(p, n, rc_la2, rc_lb2, rc_lc2, w);
	l += rc_one(p, n, rc_la3, rc_lb3, rc_lc3, w);
	return l;
}

float rc_haze(float dist, float height) {
	float f = clamp((dist - rc_fog_range.x) / (rc_fog_range.y - rc_fog_range.x), 0.0, 1.0);
	f = 1.0 - (1.0 - f) * (1.0 - f);
	float h = smoothstep(rc_fog_range.z, rc_fog_range.w, height);
	return 1.0 - (1.0 - f) * (1.0 - h * 0.96);
}
"""


## The surface shader for everything solid: room, wrecks, suit, cannon, robots.
## Vertex colour tints the texture. UV2.x picks a glow slot from `emit` (0 is
## none); slot 5 is a gauge lit up to `gauge` along UV2.y.
## mirror draws the upside-down copy seen in the water.
static func lit(mirror := false, alpha_scissor := false) -> Shader:
	var key := "lit%d%d" % [int(mirror), int(alpha_scissor)]
	if _cache.has(key):
		return _cache[key]
	var code := """shader_type spatial;
render_mode unshaded, world_vertex_coords, %s;
%s
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint = vec3(1.0);
uniform vec3 emit[8];
uniform float gauge = 0.0;
uniform float flash = 0.0;
uniform float wrap = 0.18;
uniform float gain = 1.0;
// darkens surfaces just above the waterline, where they are wet
uniform float wet = 0.0;
uniform float fade = 1.0;

varying vec3 v_light;
varying vec3 v_emit;
varying float v_fog;
varying float v_y;
varying vec2 v_uv2;
%s
void vertex() {
	vec3 n = normalize(NORMAL);
	v_light = rc_light(VERTEX, n, wrap) * gain;
	if (wet > 0.0) {
		v_light *= mix(1.0, 0.55, wet * (1.0 - smoothstep(0.0, 0.7, VERTEX.y)));
	}
	int slot = int(UV2.x + 0.5);
	v_emit = slot > 0 && slot != 5 ? emit[slot] : vec3(0.0);
	v_uv2 = UV2;
	v_y = VERTEX.y;
	float height = VERTEX.y;
%s	v_fog = rc_haze(length(VERTEX - CAMERA_POSITION_WORLD), height);
}

void fragment() {
%s	vec4 t = texture(tex, UV);
%s	vec3 c = t.rgb * COLOR.rgb * tint * v_light + v_emit;
	if (int(v_uv2.x + 0.5) == 5) {
		c += emit[5] * step(v_uv2.y, gauge) + emit[5] * 0.06;
	}
	c = mix(c, vec3(1.0, 0.93, 0.8), flash);
	ALBEDO = mix(c, rc_fog.rgb * COLOR.a, v_fog)%s;
}
""" % [
		"cull_front" if mirror else "cull_back",
		_GLOBAL_DECL,
		_LIGHT_FUNCS,
		# the reflection: flipped through the water, swaying more the higher it was
		"""	float sway = sin(rc_time.x * 1.7 + VERTEX.x * 1.3 + VERTEX.y * 2.1) * 0.012 + sin(rc_time.x * 2.3 + VERTEX.z * 1.7) * 0.01;
	VERTEX.x += sway * min(VERTEX.y, 6.0);
	VERTEX.z += sway * 0.6 * min(VERTEX.y, 6.0);
	VERTEX.y = -VERTEX.y;
""" if mirror else "",
		"	if (v_y < 0.0) {\n		discard;\n	}\n" if mirror else "",
		"	if (t.a < 0.5) {\n		discard;\n	}\n" if alpha_scissor else "",
		" * fade" if mirror else "",
	]
	return _make(key, code)


## The still water: a dark sheet over the mirrored room, brightened by the
## lights and broken by slow ripples.
static func water() -> Shader:
	return _make("water", """shader_type spatial;
render_mode unshaded, world_vertex_coords, blend_mix, depth_draw_never, cull_back;
%s
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.016, 0.017, 0.014);
uniform float opacity = 0.6;

varying vec3 v_light;
varying float v_fog;
varying vec3 v_pos;
varying float v_graze;
%s
void vertex() {
	v_light = rc_light(VERTEX + vec3(0.0, 0.05, 0.0), vec3(0.0, 1.0, 0.0), 0.5);
	v_fog = rc_haze(length(VERTEX - CAMERA_POSITION_WORLD), 0.0);
	v_pos = VERTEX;
	vec3 to_cam = CAMERA_POSITION_WORLD - VERTEX;
	v_graze = 1.0 - clamp(to_cam.y / max(length(to_cam), 0.001), 0.0, 1.0);
}

void fragment() {
	float t = rc_time.x;
	float n1 = texture(noise, v_pos.xz * 0.11 + vec2(t * 0.012, t * 0.007)).r;
	float n2 = texture(noise, v_pos.xz * 0.37 - vec2(t * 0.02, t * 0.013)).r;
	float rip = n1 * 0.65 + n2 * 0.35;
	// a mirror at a glancing angle, darker looking straight down
	float a = mix(opacity + 0.22, opacity - 0.16, pow(v_graze, 3.0));
	a += (rip - 0.5) * 0.2;
	vec3 c = deep + v_light * (0.05 + rip * 0.09);
	c += v_light * pow(rip, 6.0) * 0.5;
	ALBEDO = mix(c, rc_fog.rgb, v_fog);
	ALPHA = clamp(mix(a, 1.0, v_fog * v_fog), 0.0, 1.0);
}
""" % [_GLOBAL_DECL, _LIGHT_FUNCS])


## Glow sprites and smoke, drawn as one MultiMesh. Each instance's transform
## gives its place and size; its colour is the tint; custom data is
## (frame, spin, 0, kind) where kind 1 stretches it along its X axis as a streak.
static func sprites(additive: bool) -> Shader:
	return _make("sprites%d" % int(additive), """shader_type spatial;
render_mode unshaded, %s, depth_draw_never, cull_disabled, skip_vertex_transform;
%s
uniform sampler2D atlas : source_color, filter_linear, repeat_disable;
uniform float cells = 4.0;
varying float v_fog;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float frame = INSTANCE_CUSTOM.x;
	float spin = INSTANCE_CUSTOM.y;
	vec3 wp;
	if (INSTANCE_CUSTOM.a > 0.5) {
		vec3 axis = MODEL_MATRIX[0].xyz;
		vec3 to_cam = normalize(CAMERA_POSITION_WORLD - origin);
		vec3 side = normalize(cross(axis, to_cam)) * length(MODEL_MATRIX[1].xyz);
		wp = origin + axis * VERTEX.x * 2.0 + side * VERTEX.y * 2.0;
	} else {
		float size = length(MODEL_MATRIX[0].xyz);
		float cs = cos(spin);
		float sn = sin(spin);
		vec2 q = vec2(VERTEX.x * cs - VERTEX.y * sn, VERTEX.x * sn + VERTEX.y * cs) * size * 2.0;
		wp = origin + INV_VIEW_MATRIX[0].xyz * q.x + INV_VIEW_MATRIX[1].xyz * q.y;
	}
	float f = floor(frame + 0.5);
	UV = (vec2(mod(f, cells), floor(f / cells)) + UV) / cells;
	float d = length(wp - CAMERA_POSITION_WORLD);
	v_fog = clamp((d - rc_fog_range.x) / (rc_fog_range.y - rc_fog_range.x), 0.0, 1.0);
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(wp, 1.0));
}

void fragment() {
	vec4 t = texture(atlas, UV);
	%s
}
""" % [
		"blend_add" if additive else "blend_mix",
		_GLOBAL_DECL,
		"ALBEDO = t.rgb * COLOR.rgb * COLOR.a * (1.0 - v_fog * 0.7);" if additive
		else "ALBEDO = mix(t.rgb * COLOR.rgb, rc_fog.rgb, v_fog * 0.6);\n	ALPHA = t.a * COLOR.a;",
	])


## Marks lying flat on a surface: beam scars on walls, ripples on the water.
## Instance colour is the tint, custom.x the atlas frame.
static func decals() -> Shader:
	return _make("decals", """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
%s
uniform sampler2D atlas : source_color, filter_linear, repeat_disable;
uniform float cells = 4.0;
varying float v_fog;

void vertex() {
	float f = floor(INSTANCE_CUSTOM.x + 0.5);
	UV = (vec2(mod(f, cells), floor(f / cells)) + UV) / cells;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(wp - CAMERA_POSITION_WORLD);
	v_fog = clamp((d - rc_fog_range.x) / (rc_fog_range.y - rc_fog_range.x), 0.0, 1.0);
}

void fragment() {
	vec4 t = texture(atlas, UV);
	ALBEDO = t.rgb * COLOR.rgb * COLOR.a * (1.0 - v_fog * 0.8);
}
""" % _GLOBAL_DECL)


## The beam: a ribbon from muzzle to target that always faces the camera,
## white at its core, with noise racing down its length.
static func beam() -> Shader:
	return _make("beam", """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform;
%s
uniform sampler2D noise : filter_linear, repeat_enable;
uniform vec3 from = vec3(0.0);
uniform vec3 to = vec3(0.0, 0.0, -1.0);
uniform float width = 0.3;
uniform vec3 color : source_color = vec3(1.0, 0.5, 0.2);
uniform float power = 1.0;
uniform float core = 0.25;
varying float v_len;

void vertex() {
	// the mesh is a strip: x runs 0..1 along the beam, y -0.5..0.5 across it
	vec3 p = mix(from, to, VERTEX.x);
	vec3 axis = normalize(to - from);
	vec3 side = normalize(cross(axis, normalize(CAMERA_POSITION_WORLD - p)));
	float taper = 0.55 + 0.45 * smoothstep(0.0, 0.03, VERTEX.x);
	vec3 wp = p + side * VERTEX.y * width * taper;
	v_len = length(to - from);
	UV = vec2(VERTEX.x, VERTEX.y + 0.5);
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(wp, 1.0));
}

void fragment() {
	float across = abs(UV.y - 0.5) * 2.0;
	float along = UV.x * v_len;
	float n = texture(noise, vec2(along * 0.09 - rc_time.x * 3.4, UV.y * 0.5 + rc_time.x * 0.7)).r;
	float n2 = texture(noise, vec2(along * 0.31 - rc_time.x * 6.1, UV.y)).r;
	float glow = pow(max(1.0 - across, 0.0), 2.2) * (0.55 + 0.75 * n);
	float hot = smoothstep(core * (1.25 + 0.5 * n2), core * 0.35, across);
	vec3 c = color * glow + vec3(1.0, 0.96, 0.9) * hot * 1.6;
	ALBEDO = c * power;
}
""" % _GLOBAL_DECL)


## The helmet visor and other glass: mostly clear, with a rim of reflection.
static func glass() -> Shader:
	return _make("glass", """shader_type spatial;
render_mode unshaded, world_vertex_coords, blend_mix, depth_draw_never, cull_back;
%s
uniform vec3 tint : source_color = vec3(0.5, 0.62, 0.6);
uniform float crack = 0.0;
varying float v_rim;
varying vec3 v_light;
varying float v_fog;
%s
void vertex() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(CAMERA_POSITION_WORLD - VERTEX);
	v_rim = 1.0 - max(dot(n, v), 0.0);
	v_light = rc_light(VERTEX, n, 0.3);
	v_fog = rc_haze(length(VERTEX - CAMERA_POSITION_WORLD), VERTEX.y);
}

void fragment() {
	float r = pow(v_rim, 2.5);
	vec3 c = tint * (0.25 + v_light * 0.9) * (0.4 + r * 1.4);
	ALBEDO = mix(c, rc_fog.rgb, v_fog);
	ALPHA = clamp(0.1 + r * 0.6 + crack * 0.2, 0.0, 0.92);
}
""" % [_GLOBAL_DECL, _LIGHT_FUNCS])


## Draws the small 3D picture to the window: smooth upscale, a little colour
## grading, the hit flash and the red of damage. `trail` blends in the frame
## before, used only while the rail beam fires.
static func screen() -> Shader:
	return _make("screen", """shader_type canvas_item;
render_mode unshaded;
uniform sampler2D view : filter_linear, repeat_disable;
uniform float flash = 0.0;
uniform float hurt = 0.0;
uniform float dim = 0.0;
uniform float heat = 0.0;
uniform float slow = 0.0;

void fragment() {
	vec3 c = texture(view, UV).rgb;
	// a soft glow, as the era's consoles did by blending the frame with itself
	vec2 px = 1.6 / vec2(textureSize(view, 0));
	vec3 b = texture(view, UV + px).rgb + texture(view, UV - px).rgb
		+ texture(view, UV + vec2(px.x, -px.y)).rgb + texture(view, UV + vec2(-px.x, px.y)).rgb;
	c += max(b * 0.25 - 0.55, 0.0) * 0.6;
	// lift the blacks a touch toward umber, roll off the whites
	c = c * (1.0 + 0.1 * c) + vec3(0.012, 0.010, 0.006);
	c = mix(c, vec3(dot(c, vec3(0.3, 0.55, 0.15))) * vec3(0.75, 0.95, 1.1), slow * 0.5);
	vec2 q = UV - 0.5;
	float edge = dot(q, q);
	c *= 1.0 - edge * (0.55 + dim * 1.2);
	c += vec3(0.55, 0.05, 0.02) * hurt * smoothstep(0.08, 0.5, edge);
	c += vec3(0.5, 0.2, 0.05) * heat * smoothstep(0.2, 0.55, edge) * 0.35;
	c = mix(c, vec3(1.0, 0.96, 0.88), flash);
	COLOR = vec4(c, 1.0);
}
""")


## Used by the frame-blend buffer: lays the new frame over what is already
## there at a strength, so bright things smear for a few frames.
static func trail() -> Shader:
	return _make("trail", """shader_type canvas_item;
render_mode unshaded, blend_mix;
uniform sampler2D view : filter_linear, repeat_disable;
uniform float keep = 0.0;

void fragment() {
	COLOR = vec4(texture(view, UV).rgb, 1.0 - keep);
}
""")
