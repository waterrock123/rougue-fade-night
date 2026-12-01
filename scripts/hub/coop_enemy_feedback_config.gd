## 仅复制原场景配置，不实例化原 Enemy 的战斗、掉落或全局监听逻辑。
class_name CoopEnemyFeedbackConfig
extends RefCounted

const HIT: Dictionary = {
	"hit_stun_enabled": "hit_stun_enabled", "hit_stun_duration": "hit_stun_duration",
	"hit_stun_recovery_time": "hit_stun_recovery_time", "hit_animation_name": "hit_animation_name",
	"pause_animation_without_hit_animation": "pause_animation_without_hit_animation",
	"ignored_damage_tags": "hit_stun_ignored_damage_tags",
}
const POISE: Dictionary = {
	"poise_enabled": "poise_enabled", "hit_stuns_required": "hit_stuns_required_for_poise",
	"max_poise": "max_poise", "base_poise_damage": "base_poise_damage",
	"damage_to_poise_ratio": "damage_to_poise_ratio", "outline_color": "poise_outline_color",
	"outline_width": "poise_outline_width", "break_stun_duration": "poise_break_stun_duration",
	"break_text": "poise_break_text", "break_text_color": "poise_break_text_color",
	"break_ui_feedback_duration": "poise_break_ui_feedback_duration",
	"show_debug_damage_popup": "show_poise_damage_popup", "debug_damage_color": "poise_debug_damage_color",
}
const FEEDBACK: Dictionary = {
	"body_glow_enabled": "poise_body_glow_enabled", "body_glow_color": "poise_body_glow_color",
	"body_glow_size": "poise_body_glow_size", "body_glow_alpha": "poise_body_glow_alpha",
	"body_glow_pulse_strength": "poise_body_glow_pulse_strength",
	"body_glow_pulse_speed": "poise_body_glow_pulse_speed",
	"break_flash_color": "poise_break_flash_color", "break_flash_in_duration": "poise_break_flash_in_duration",
	"break_flash_out_duration": "poise_break_flash_out_duration", "break_sound": "poise_break_sound",
	"camera_shake_strength": "poise_break_camera_shake_strength",
	"camera_shake_duration": "poise_break_camera_shake_duration",
}


static func copy_properties(source: Node, target: Node, mapping: Dictionary) -> void:
	var available: Dictionary = {}
	for entry: Dictionary in source.get_property_list():
		available[String(entry["name"])] = true
	for key: String in mapping:
		var source_key: String = mapping[key]
		if available.has(source_key):
			var value: Variant = source.get(source_key)
			if value is Array:
				value = value.duplicate()
			target.set(key, value)


static func bind_visual(proxy: Entity, body: Node, source: Node) -> AnimatedSprite2D:
	var sprite: AnimatedSprite2D = body.get("sprite") as AnimatedSprite2D
	if sprite == null:
		return null
	var original: AnimatedSprite2D = source.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if original != null and original.material != null:
		sprite.material = original.material.duplicate()
	elif sprite.material != null:
		sprite.material = sprite.material.duplicate()
	proxy.animated_sprite = sprite
	if not sprite.animation_finished.is_connected(proxy.on_animation_finished):
		sprite.animation_finished.connect(proxy.on_animation_finished)
	return sprite
