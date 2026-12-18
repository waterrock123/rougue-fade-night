extends RelicEffect

@export var base_crit_per_kill: float = 0.002

var callbacks: Dictionary[String, Callable] = {}


func on_activate(context: RelicContext, effect_key) -> void:
	var actor := context.owner as Entity
	if not is_instance_valid(actor) or actor.stats_controller == null or actor.stats_controller.player_build == null:
		return
	var key := "%s_%s" % [actor.get_instance_id(), effect_key]
	if callbacks.has(key):
		return
	var callback := _on_enemy_killed.bind(actor, key, context.own_relic)
	callbacks[key] = callback
	EventBus.enemy_killed.connect(callback)


func on_deactivate(context: RelicContext, effect_key) -> void:
	if not is_instance_valid(context.owner):
		return
	var key := "%s_%s" % [context.owner.get_instance_id(), effect_key]
	if not callbacks.has(key):
		return
	var callback: Callable = callbacks[key]
	callbacks.erase(key)
	if EventBus.enemy_killed.is_connected(callback):
		EventBus.enemy_killed.disconnect(callback)


func _on_enemy_killed(enemy: Entity, killer: Entity, actor: Entity, key: String, item: Relic) -> void:
	if not callbacks.has(key):
		return
	if not EventBus.is_battle_active or killer != actor or not is_instance_valid(actor) or actor.is_dead:
		return
	if not is_instance_valid(enemy) or not enemy.is_enemy_side() or enemy.is_player_side():
		return
	var controller := actor.stats_controller
	if not is_instance_valid(controller) or controller.player_build == null:
		return
	var stats := controller.player_build.player_stats
	if stats == null or controller.stats_data == null:
		return
	# Update the saved base and the runtime copy without rebinding HP or energy.
	stats.base_crit_chance += base_crit_per_kill
	controller.stats_data.base_crit_chance = stats.base_crit_chance
	controller.recompute_stats()
	EventBus.combat_item_triggered.emit(actor, item)
