## 一次性逐帧反馈，无碰撞与结算。治疗附着目标，同目标刷新而不堆叠。
class_name PixelfxFeedbackVisual
extends Node2D

var sprite: AnimatedSprite2D
var elapsed: float = 0.0
var duration: float = 0.35
var tracked_target: Node2D


static func play(parent: Node, key: String, point: Vector2, age: float = 0.0, facing: int = 1) -> PixelfxFeedbackVisual:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or not PixelfxLibrary.enabled(key): return null
	# 同一世界最多16份暴击装饰，避免密集攻击遮挡。
	if key == "critical_hit":
		var count: int = 0
		for child: Node in parent.get_children():
			if child.get_meta("pixelfx_key", "") == key and not child.is_queued_for_deletion(): count += 1
		if count >= 16: return null
	var visual: PixelfxFeedbackVisual = new()
	visual.set_meta("pixelfx_key", key)
	visual.duration = float(PixelfxLibrary.definition(key)["duration"])
	visual.elapsed = maxf(age, 0.0)
	visual.sprite = AnimatedSprite2D.new()
	visual.sprite.sprite_frames = PixelfxLibrary.frames(key)
	visual.sprite.centered = false
	visual.sprite.position = PixelfxLibrary.offset(key)
	visual.add_child(visual.sprite)
	visual.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visual.z_index = 10
	parent.add_child(visual)
	visual.top_level = true
	visual.global_transform = Transform2D(0.0, point)
	# 镜像整个视觉分支，以受击原点为轴，避免仅flip_h导致非居中图集偏移。
	if bool(PixelfxLibrary.definition(key).get("directional", false)): visual.scale.x = -1.0 if facing < 0 else 1.0
	visual._sample()
	return visual


static func heal(target: Node2D, age: float = 0.0) -> PixelfxFeedbackVisual:
	if not is_instance_valid(target) or not target.is_inside_tree() or not PixelfxLibrary.enabled("heal"): return null
	var existing: PixelfxFeedbackVisual = target.get_node_or_null("PixelfxHeal") as PixelfxFeedbackVisual
	if existing != null and not existing.is_queued_for_deletion():
		existing.elapsed = maxf(age, 0.0)
		existing._sample()
		return existing
	var visual: PixelfxFeedbackVisual = play(target, "heal", target.global_position, age)
	if visual != null:
		visual.name = "PixelfxHeal"
		visual.tracked_target = target
	return visual


func _process(delta: float) -> void:
	elapsed += maxf(delta, 0.0)
	if elapsed >= duration or _target_finished():
		queue_free()
		return
	if is_instance_valid(tracked_target): global_position = tracked_target.global_position
	_sample()


static func revive(target: Node2D) -> PixelfxFeedbackVisual:
	if not is_instance_valid(target): return null
	var visual: PixelfxFeedbackVisual = play(target, "revive_wings", target.global_position)
	if visual != null: visual.tracked_target = target
	return visual


func _target_finished() -> bool:
	if not is_instance_valid(tracked_target): return false
	# 用只读属性兼容单人实体和联机身体，避免表现模块反向依赖Entity。
	if "is_dead" in tracked_target: return bool(tracked_target.get("is_dead"))
	if "downed" in tracked_target: return bool(tracked_target.get("downed"))
	if "health" in tracked_target: return float(tracked_target.get("health")) <= 0.0
	return false


func _sample() -> void:
	var count: int = sprite.sprite_frames.get_frame_count(&"default")
	sprite.frame = clampi(int(elapsed / duration * count), 0, maxi(count - 1, 0))
