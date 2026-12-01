## 复用原始瞬移实现；仅在实际发生位移后，于原起点和真实落点播放纯表现。
extends "res://scripts/ability/component/ability_teleport_to_cursor.gd"


func _activate(context: AbilityContext) -> void:
	var caster: Node2D = context.caster
	var start: Vector2 = caster.global_position
	super._activate(context)
	show_endpoints(caster.get_parent(), start, caster.global_position)


func show_endpoints(parent: Node, start: Vector2, destination: Vector2) -> void:
	# 被墙完全挡住或无摄像机时不伪造一次传送；不隐藏、移动或延迟角色。
	if start.distance_squared_to(destination) < 0.0001: return
	PixelfxFeedbackVisual.play(parent, "blink_out", start)
	PixelfxFeedbackVisual.play(parent, "blink_in", destination)
