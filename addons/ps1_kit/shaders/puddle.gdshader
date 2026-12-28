shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never;
// Standing water: a dark tinted pane over the mirrored world drawn beneath
// the floor, with the same vertex snap as the ground around it. In the rain
// the surface is pocked with tiny rings where drops land.

global uniform float ps1_wobble;
uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;
uniform vec3 fog_color : source_color = vec3(0.04, 0.07, 0.07);
uniform float fog_near = 20.0;
uniform float fog_far = 46.0;
uniform float opacity = 0.5;
uniform float rain = 0.0;      // 0 still water .. 1 heavy rain

varying vec3 v_light;
varying float v_fog;
varying vec3 v_wpos;

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_light = COLOR.rgb * 2.0;
	v_wpos = wp.xyz;
	vec4 view = VIEW_MATRIX * wp;
	vec4 clip = PROJECTION_MATRIX * view;
	vec2 grid = vec2(240.0, 135.0);
	vec2 s = floor(clip.xy / clip.w * grid + 0.5) / grid;
	clip.xy = mix(clip.xy, s * clip.w, ps1_wobble);
	POSITION = clip;
	v_fog = clamp((-view.z - fog_near) / (fog_far - fog_near), 0.0, 1.0);
}

void fragment() {
	vec3 c = texture(atlas, UV).rgb * v_light;
	// raindrops: each half-metre cell now and then gets one small ring that opens and fades
	float r = 0.0;
	if (rain > 0.0) {
		vec2 q = floor(v_wpos.xz * 24.0) / 24.0;
		vec2 cell = floor(q * 2.0);
		float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
		float tt = TIME * 1.6 + h * 7.0;
		float n = floor(tt);
		float k = fract(tt);
		vec2 rnd = fract(sin(vec2(dot(cell + n, vec2(127.1, 311.7)), dot(cell + n, vec2(269.5, 183.3)))) * 43758.5453);
		if (rnd.x * rnd.y < rain * 0.28) {
			vec2 centre = (cell + 0.25 + rnd * 0.5) * 0.5;
			float d = distance(q, centre);
			r = step(abs(d - k * 0.09), 0.021) * (1.0 - k);
			r = max(r, step(d, 0.03) * step(k, 0.18));
		}
	}
	ALBEDO = mix(c + vec3(0.30, 0.38, 0.42) * r, fog_color, v_fog);
	ALPHA = clamp(opacity + r * 0.35 + v_fog * 0.5, 0.0, 1.0);
}
