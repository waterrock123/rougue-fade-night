## 附着真实身体，仅按原slide阶段显示，不产生位移或无敌。
class_name PixelfxSidestepVisual
extends Node2D

var actor: Node2D
var elapsed: float = 0.0
var sprite: AnimatedSprite2D
var previous_position: Vector2


static func sync(target: Node2D, active: bool, direction: Vector2) -> void:
	if not is_instance_valid(target): return
	var visual: PixelfxSidestepVisual = target.get_node_or_null("PixelfxSidestep") as PixelfxSidestepVisual
	if not active or not PixelfxLibrary.enabled("sidestep_wind"):
		if is_instance_valid(visual):
			visual.hide()
			visual.name = "RetiringSidestep"
			visual.queue_free()
		return
	if visual == null or visual.is_queued_for_deletion():
		visual = new()
		visual.name = "PixelfxSidestep"
		visual.actor = target
		target.add_child(visual)
	visual.global_transform = Transform2D(direction.angle() if not direction.is_zero_approx() else visual.global_rotation, target.global_position)


func _ready() -> void:
	top_level = true
	previous_position = actor.global_position
	sprite = AnimatedSprite2D.new()
	sprite.sprite_frames = PixelfxLibrary.frames("sidestep_wind")
	sprite.animation = &"active"
	sprite.centered = false
	sprite.position = PixelfxLibrary.offset("sidestep_wind")
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)


func _process(delta: float) -> void:
	if not is_instance_valid(actor):
		queue_free()
		return
	var motion: Vector2 = actor.global_position - previous_position
	if not motion.is_zero_approx(): global_rotation = motion.angle()
	previous_position = actor.global_position
	global_position = actor.global_position
	elapsed += maxf(delta, 0.0)
	sprite.frame = int(fmod(elapsed, 1.2) / 1.2 * sprite.sprite_frames.get_frame_count(&"active"))
