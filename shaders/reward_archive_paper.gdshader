shader_type canvas_item;

void fragment() {
	vec3 shade = mix(vec3(0.87, 0.88, 0.81), vec3(0.95, 0.90, 0.80), 1.0 - UV.y);
	float lamp = 1.0 - smoothstep(0.09, 0.70, length((UV - vec2(0.5, 0.16)) * vec2(1.0, 0.85)));
	shade = mix(shade, vec3(0.99, 0.97, 0.90), lamp * 0.67);
	float grain = smoothstep(0.89, 0.98, fract(UV.x * 136.0 + UV.y * 88.0));
	COLOR = vec4(shade - vec3(0.018, 0.016, 0.012) * grain, 1.0);
}
