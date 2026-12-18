## 原读条负责锁定、时序和结算；附加视觉在原结束/取消路径立即清理。
extends "res://scripts/ability/component/ability_channel.gd"

var charge_visual: Node2D


func _activate(context: AbilityContext) -> void:
	super._activate(context)
	if active_context == null or "body" in context.caster or not PixelfxLibrary.enabled("spell_charge"): return
	charge_visual = (load("res://scenes/entity_aura_vfx/pixelfx_spell_charge.tscn") as PackedScene).instantiate()
	context.caster.add_child(charge_visual)


func _finish(completed: bool) -> void:
	if is_instance_valid(charge_visual): charge_visual.queue_free()
	charge_visual = null
	super._finish(completed)
