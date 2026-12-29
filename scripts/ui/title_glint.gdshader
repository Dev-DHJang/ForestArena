shader_type canvas_item;

void fragment() {
	float sweep = mod(TIME * 0.38, 2.4) - 0.6;
	float distance_to_light = abs(UV.x + UV.y * 0.28 - sweep);
	float glint = 1.0 - smoothstep(0.0, 0.095, distance_to_light);
	COLOR.rgb += vec3(0.34, 0.31, 0.21) * glint * smoothstep(0.25, 0.84, COLOR.r);
}
