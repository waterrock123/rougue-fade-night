## 单人只读监听既有发射/伤害事件；联机权威实体不走单人全局表现。
class_name PixelfxCombatObserver
extends Node


func _ready() -> void:
	get_parent().connect("projectile_launched", _on_projectile)
	get_parent().connect("combat_damage_resolved", _on_damage)


func _on_projectile(projectile: Node2D, context: RefCounted, direction: Vector2) -> void:
	if context == null or not is_instance_valid(context.get("caster")) or not projectile.is_inside_tree(): return
	if "body" in context.get("caster"): return
	var tags: Array = projectile.get("tags")
	var ability: Node = context.get("ability") as Node
	var skill: String = str(ability.get("id")) if is_instance_valid(ability) else ""
	if not PixelfxLibrary.is_gun_projectile(tags) and skill not in ["108", "110", "121", "122", "124"]: return
	var visual: PixelfxFeedbackVisual = PixelfxFeedbackVisual.play(projectile.get_tree().current_scene, "muzzle", projectile.global_position)
	if visual != null: visual.rotation = direction.angle()


func _on_damage(data: Resource, health_lost: float) -> void:
	if data == null or health_lost <= 0.0 or not is_instance_valid(data.get("target")): return
	var key: String = PixelfxLibrary.damage_effect(data)
	if key.is_empty(): return
	var target: Node2D = data.get("target") as Node2D
	if not target.is_inside_tree(): return
	var source: Node2D = data.get("source") as Node2D
	var facing: int = PixelfxLibrary.hit_facing(source.global_position, target.global_position) if is_instance_valid(source) else 1
	PixelfxFeedbackVisual.play(target.get_tree().current_scene, key, target.global_position, 0.0, facing)
