extends RelicEffect

const TARGETS := preload("res://scripts/relic/combat_relic_targets.gd")

@export var manifest_scene: PackedScene

var casts: Dictionary[String, Dictionary] = {}


func on_activate(context: RelicContext, effect_key) -> void:
	var actor := context.owner as Entity
	if not is_instance_valid(actor) or manifest_scene == null:
		return
	var controller := actor.get_node_or_null("AbilityController") as AbilityController
	if controller == null:
		return
	var key := "%s_%s" % [actor.get_instance_id(), effect_key]
	if casts.has(key):
		return
	var callback := _on_ability_triggered.bind(actor, key)
	casts[key] = {"controller": controller, "callback": callback, "item": context.own_relic}
	controller.ability_triggered.connect(callback)


func on_deactivate(context: RelicContext, effect_key) -> void:
	if not is_instance_valid(context.owner):
		return
	var key := "%s_%s" % [context.owner.get_instance_id(), effect_key]
	if not casts.has(key):
		return
	var controller := casts[key]["controller"] as AbilityController
	var callback: Callable = casts[key]["callback"]
	casts.erase(key)
	if is_instance_valid(controller) and controller.ability_triggered.is_connected(callback):
		controller.ability_triggered.disconnect(callback)


func _on_ability_triggered(ability: Ability, caster: Entity, owner: Entity, key: String) -> void:
	if not casts.has(key):
		return
	if not EventBus.is_battle_active or caster != owner or not is_instance_valid(caster) or caster.is_dead:
		return
	if not _is_non_basic_active(ability):
		return
	var landing := TARGETS.nearest_enemy_position(caster)
	var manifest := manifest_scene.instantiate() as AbilityManifest
	if manifest == null:
		return
	# Keep the field in the battle's entity layer so a scene transition removes it.
	caster.get_parent().add_child(manifest)
	manifest.global_position = landing
	EventBus.combat_item_triggered.emit(caster, casts[key]["item"])
	manifest.activate(AbilityContext.new(caster, null))


func _is_non_basic_active(ability: Ability) -> bool:
	return ability != null and ability.runtime_slot_index > 0 \
		and (ability.skill_data == null or not ability.skill_data.is_basic_attack)
