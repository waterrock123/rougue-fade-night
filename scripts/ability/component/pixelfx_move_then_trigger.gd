## 原滑步实现不变；借原完成/撞墙/取消入口清理风痕。
extends "res://scripts/ability/component/ability_move_then_trigger.gd"

var visual_actor: Node2D


func _activate(context: AbilityContext) -> void:
	super._activate(context)
	if active_context == null or "body" in context.caster: return
	visual_actor = context.caster
	PixelfxSidestepVisual.sync(visual_actor, true, context.locked_direction)


func _finish(completed: bool) -> void:
	if is_instance_valid(visual_actor): PixelfxSidestepVisual.sync(visual_actor, false, Vector2.RIGHT)
	visual_actor = null
	super._finish(completed)
