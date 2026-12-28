shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// Falling water: a ribbon of chunky streaks that run down it. UV.x is across
// the stream, UV.y is metres along the fall. Same vertex snap as the world.

global uniform float ps1_wobble;
uniform vec3 fog_color : source_color = vec3(0.04, 0.07, 0.07);
uniform float fog_near = 20.0;
uniform float fog_far = 46.0;
uniform float speed = 3.4;

varying float v_fog;

void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * view;
	vec2 grid = vec2(240.0, 135.0);
	vec2 s = floor(clip.xy / clip.w * grid + 0.5) / grid;
	clip.xy = mix(clip.xy, s * clip.w, ps1_wobble);
	POSITION = clip;
	v_fog = clamp((-view.z - fog_near) / (fog_far - fog_near), 0.0, 1.0);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float col = floor(UV.x * 6.0);
	float rate = speed * (0.75 + 0.5 * hash(vec2(col, 3.0)));
	float run = UV.y * 5.0 - TIME * rate;
	float cell = floor(run);
	float n = hash(vec2(col, cell));
	float streak = step(0.38, n);
	float edge = 1.0 - step(0.42, abs(UV.x - 0.5)) * 0.6;
	vec3 c = mix(vec3(0.30, 0.52, 0.60), vec3(0.82, 0.96, 1.0), streak * n);
	ALBEDO = mix(c, fog_color, v_fog);
	ALPHA = clamp((0.34 + 0.5 * streak) * edge, 0.0, 1.0);
}
