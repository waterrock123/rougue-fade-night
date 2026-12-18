extends RelicEffect

const TARGETS := preload("res://scripts/relic/combat_relic_targets.gd")
const CHECK_INTERVAL := 0.2

@export var radius: float = 160.0
@export var primary_stat_bonus: float = 2.0

var timers: Dictionary[String, Timer] = {}


func on_activate(context: RelicContext, effect_key) -> void:
	var actor := context.owner as Entity
	if not is_instance_valid(actor) or actor.stats_controller == null:
		return
	var key := "%s_%s" % [actor.get_instance_id(), effect_key]
	if timers.has(key):
		return
	var timer := Timer.new()
	timer.wait_time = CHECK_INTERVAL
	actor.add_child(timer)
	timers[key] = timer
	timer.timeout.connect(_refresh.bind(actor, key, timer))
	timer.start()
	_refresh(actor, key, timer)


func on_deactivate(context: RelicContext, effect_key) -> void:
	var actor := context.owner as Entity
	if not is_instance_valid(actor):
		return
	var key := "%s_%s" % [actor.get_instance_id(), effect_key]
	var timer := timers.get(key) as Timer
	timers.erase(key)
	if is_instance_valid(timer):
		timer.stop()
		timer.queue_free()
	if is_instance_valid(actor.stats_controller):
		actor.stats_controller.clear_effect_modifiers(key)


func _refresh(actor: Entity, key: String, timer: Timer) -> void:
	if not is_instance_valid(actor.stats_controller):
		return
	var active := EventBus.is_battle_active and not actor.is_dead \
		and not TARGETS.nearby_allies(actor, actor.global_position, radius, false).is_empty()
	if active == bool(timer.get_meta(&"bonus_active", false)):
		return
	timer.set_meta(&"bonus_active", active)
	if not active:
		actor.stats_controller.clear_effect_modifiers(key)
		return
	var modifiers: Array[Modifier] = []
	for stat: StringName in StatsController.PRIMARY_STATS:
		modifiers.append(Modifier.create_flat(stat, primary_stat_bonus, key))
	actor.stats_controller.set_effect_modifiers(key, modifiers)
