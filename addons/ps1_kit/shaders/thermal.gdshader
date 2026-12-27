shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, depth_test_disabled;
// Thermal goggles: a second pass on every body that ignores depth, so the
// warm shape shows through walls. It writes a key colour (red 1, blue 0) with
// the heat in green; shaders/post.gdshader turns that into the false-colour
// ramp and everything else into cold blue.

global uniform float ps1_wobble;
uniform float heat = 1.0;

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * (VIEW_MATRIX * wp);
	vec2 grid = vec2(240.0, 135.0);
	vec2 s = floor(clip.xy / clip.w * grid + 0.5) / grid;
	clip.xy = mix(clip.xy, s * clip.w, ps1_wobble);
	POSITION = clip;
}

void fragment() {
	// hottest facing the lens, cooler at the rim: reads as a body, not a blob
	float f = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	ALBEDO = vec3(1.0, clamp((0.25 + 0.75 * f) * heat, 0.0, 1.0), 0.0);
}
