## 保留原Projectile动画作为业务时钟，只替换飞行画面。
extends AnimatedSprite2D

var elapsed: float = 0.0


func _process(delta: float) -> void:
	elapsed += maxf(delta, 0.0)
	var original: AnimatedSprite2D = get_parent().get_node("AnimatedSprite2D")
	visible = PixelfxLibrary.enabled("ice_lance") and original.animation != &"hit"
	original.self_modulate.a = 0.0 if visible else 1.0
	if visible: frame = int(fmod(elapsed, 0.8) / 0.8 * sprite_frames.get_frame_count(&"default"))
