shader_type canvas_item;

uniform vec4 shadow_tint : source_color;
uniform vec4 mid_tint : source_color;
uniform vec4 light_tint : source_color;
uniform vec2 levels = vec2(0.14, 0.78);
uniform float preserve_warm = 0.0;

varying vec4 vertex_color;

void vertex() {
	vertex_color = COLOR;
}

void fragment() {
	vec4 texel = texture(TEXTURE, UV);
	float value = dot(texel.rgb, vec3(0.24, 0.65, 0.11));
	float tone = clamp((value - levels.x) / max(levels.y - levels.x, 0.001), 0.0, 1.0);
	vec3 tint = mix(shadow_tint.rgb, mid_tint.rgb, smoothstep(0.0, 0.52, tone));
	tint = mix(tint, light_tint.rgb, smoothstep(0.48, 1.0, tone));
	float warm = smoothstep(0.09, 0.34, texel.r - texel.b) * smoothstep(0.24, 0.62, value);
	COLOR = vec4(mix(tint, texel.rgb, warm * preserve_warm), texel.a) * vertex_color;
}
