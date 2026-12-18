## 只观察原格挡是否实际降低伤害；精准格挡继续沿用原火花，不重复显示普通护障。
extends "res://scripts/ability/component/ability_directional_guard.gd"


func _on_incoming(data: DamageData) -> void:
	var before: float = data.final_damage if data != null else 0.0
	var ordinary: bool = active_context != null and (counter_pending or elapsed > maxf(perfect_seconds, 0.0))
	super._on_incoming(data)
	if ordinary and data != null and not data.is_miss and data.final_damage < before and active_context != null:
		_show_block.call_deferred(active_context.caster, active_context.locked_direction)


func _show_block(actor: Node2D, direction: Vector2) -> void:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not EventBus.is_battle_active: return
	if "is_dead" in actor and actor.get("is_dead"): return
	var existing: Node = actor.get_node_or_null("PixelfxGuardBlock")
	if is_instance_valid(existing) and not existing.is_queued_for_deletion(): return
	var visual: PixelfxFeedbackVisual = PixelfxFeedbackVisual.play(actor, "guard_block", actor.global_position)
	if visual != null:
		visual.name = "PixelfxGuardBlock"
		visual.rotation = direction.angle()
