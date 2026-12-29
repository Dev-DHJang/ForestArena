shader_type canvas_item;

// The source alpha, symbols, press states and the player's opacity are preserved.
uniform bool caption = false;
uniform bool pressed = false;
uniform bool gold = false;
uniform bool disabled = false;

void fragment() {
	vec2 offset = (UV - vec2(0.5)) * 2.0;
	offset.x *= TEXTURE_PIXEL_SIZE.y / TEXTURE_PIXEL_SIZE.x;
	float r = length(offset);
	float luminance = dot(COLOR.rgb, vec3(0.25, 0.62, 0.13));
	vec3 base = gold ? vec3(1.0, 0.73, 0.29) : vec3(0.30, 0.75, 0.85);
	vec3 shade = gold ? vec3(0.26, 0.13, 0.03) : vec3(0.04, 0.16, 0.26);
	vec3 face = mix(shade, base, pow(luminance, 1.6));
	face += vec3(0.16, 0.18, 0.17) * smoothstep(0.68, 0.98, luminance);
	float light = (pressed ? 1.0 : -1.0) * (offset.y + offset.x * 0.35);
	face += (0.14 * light + 0.06 * smoothstep(-0.04, 0.05, light)) * luminance;
	float rim = smoothstep(0.72, 0.78, r) * (1.0 - smoothstep(0.86, 0.90, r));
	vec3 silver = mix(vec3(0.22, 0.33, 0.40), vec3(0.95, 1.0, 1.0), clamp(0.55 + 0.65 * light, 0.0, 1.0));
	face = mix(face, silver, rim * 0.9);
	if (caption) {
		// Leave a calm, high-contrast center beneath the native action name.
		vec3 center = mix(shade, base, 0.21 + 0.12 * light);
		face = mix(center, face, smoothstep(0.38, 0.67, r));
	}
	if (disabled) face = mix(face, vec3(luminance * 0.68), 0.82);
	COLOR.rgb = face * (pressed ? 0.72 : 1.0);
}
