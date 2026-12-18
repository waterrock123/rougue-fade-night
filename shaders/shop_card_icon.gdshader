shader_type canvas_item;

uniform bool muted = false;

void fragment() {
	if (muted) {
		float value = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
		COLOR.rgb = mix(COLOR.rgb, vec3(value), 0.88) * 0.78;
	}
}
