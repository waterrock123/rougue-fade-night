shader_type canvas_item;
render_mode blend_mix;

// 用原动画的明暗分层表现幽蓝刀锋，不改变透明轮廓、帧数或采样时间。
uniform vec4 shadow_color : source_color = vec4(0.12, 0.28, 0.52, 1.0);
uniform vec4 edge_color : source_color = vec4(0.48, 0.85, 1.0, 1.0);
uniform vec4 core_color : source_color = vec4(0.94, 0.98, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 2.0) = 1.15;
varying vec4 vertex_tint;

void vertex() {
	vertex_tint = COLOR;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float light = max(tex.r, max(tex.g, tex.b));
	vec3 blade = mix(shadow_color.rgb, edge_color.rgb, smoothstep(0.12, 0.65, light));
	blade = mix(blade, core_color.rgb, smoothstep(0.65, 1.0, light));
	COLOR = vec4(blade * intensity, tex.a) * vertex_tint;
}
