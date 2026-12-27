shader_type canvas_item;
// In-viewport post process: 15-bit colour with a 4x4 ordered dither,
// the signature banding of late-90s console hardware.

uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform float dither = 1.0;
uniform float thermal = 0.0;    // thermal goggles: cold blue world, bodies in false colour

const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	if (thermal > 0.0) {
		vec3 t;
		if (c.r > 0.97 && c.b < 0.03) {
			// a body, keyed by shaders/thermal.gdshader: red through orange and yellow to white
			float h = c.g;
			t = h < 0.5 ? mix(vec3(0.75, 0.08, 0.10), vec3(1.0, 0.55, 0.08), h * 2.0)
				: mix(vec3(1.0, 0.55, 0.08), vec3(1.0, 0.98, 0.80), (h - 0.5) * 2.0);
		} else {
			float l = dot(c, vec3(0.299, 0.587, 0.114));
			t = mix(vec3(0.01, 0.03, 0.10), vec3(0.22, 0.42, 0.62), smoothstep(0.0, 0.9, l));
			t *= 0.92 + 0.08 * step(0.5, fract(FRAGCOORD.y * 0.5));     // faint scanlines
		}
		c = mix(c, t, thermal);
	}
	ivec2 p = ivec2(FRAGCOORD.xy);
	float b = BAYER[(p.x & 3) + (p.y & 3) * 4] / 16.0 - 0.5;
	c = floor(c * 31.0 + 0.5 + b * dither) / 31.0;
	COLOR = vec4(c, 1.0);
}
