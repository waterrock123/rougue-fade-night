## Exercise the production ability, collision, status and snapshot paths in an isolated viewport.
extends "res://scripts/utils/coop_wave_editor_check.gd"

const STATS: Array[StringName] = [&"strength", &"dexterity", &"intelligence", &"constitution", &"speed", &"charm", &"luck"]


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var controller_script: GDScript = load("res://scripts/hub/coop_combat_controller.gd")
	_check(controller_script != null and controller_script.reload() == OK, "combat result routing compiles")
	var entry: CoopSkillDefinition = CoopSkillCatalog.definition(&"instant_injection")
	entry.cached_source = _executable_value(entry.source_data())
	_check(entry.valid() and entry.cost() == 12.0 and entry.cooldown_seconds() == 18.0, "balance settings from source resource")
	var progression: CoopSkillProgression = CoopSkillProgression.new()
	progression.configure("scount")
	_check(progression.acquire("active:instant_injection"), "scount may learn injection")
	progression.configure("warrior")
	_check(not progression.acquire("active:instant_injection") and entry.source_data().get("coop_only"), "co-op scount exclusive")
	var f: Dictionary = _ranged_fixture(1, 2, true)
	var model: CoopCombatState = f["model"]
	var runtime: Node = f["runtime"]
	var source: Node = runtime.get("players")[1]
	var ally: Node = runtime.get("players")[22]
	var enemy: Node = runtime.get("targets")[0]
	var missiles: RefCounted = runtime.get("manifests")
	model.skills.loadouts[1] = {0: &"scount_basic_shot", 1: &"instant_injection"}
	model.expected_loadouts[1] = model.skills.loadouts[1].duplicate()
	var baseline: Dictionary = {}
	for stat: StringName in STATS: baseline[stat] = ally.stats_controller.get_stat(stat)
	ally.call("set_combat_health", 8.0)
	enemy.call("set_combat_health", 5.0)
	runtime.call("synchronize")
	await physics_frame
	await physics_frame
	var energy_before: float = model.skills.energy[1]
	_check(model.request_action(1, 1, 1, Vector2.RIGHT, Vector2.ZERO), "production cast executes")
	_check(is_equal_approx(float(model.skills.energy[1]), energy_before - 12.0), "successful cast costs 12 energy")
	var shots: Array = missiles.call("snapshot", runtime.get("players"))
	_check(shots.size() == 1 and shots[0]["kind"] == CoopManifestProfile.INJECTION_KIND and CoopManifestProfile.valid_snapshot(shots, [1, 22]), "one synchronized injection bullet")
	missiles.call("tick", 0.15)
	_check(missiles.get("rows").is_empty() and model.enemies[0] == 5.0, "first teammate stops shot before enemy: %s; enemy %s, ally %s" % [missiles.call("snapshot", runtime.get("players")), model.enemies[0], model.players[22]])
	_check(not source.status_controller.has_status(&"instant_injection"), "cannot hit self")
	_check(is_equal_approx(float(model.players[22]), 28.0), "ally heals exactly 20 despite constitution change")
	for stat: StringName in STATS:
		_check(is_equal_approx(ally.stats_controller.get_stat(stat), baseline[stat] + 3.0), "ally gains three " + String(stat))
	ally.status_controller.call("_process", 5.0)
	ally.call("set_combat_health", 8.0)
	_check(_cast(model, 2), "second cast for refresh")
	missiles.call("tick", 0.15)
	var buff: Variant = ally.status_controller.get_status(&"instant_injection")
	_check(buff != null and buff.remaining_duration > 19.9 and buff.stacks == 1, "refresh duration without stacking")
	_check(is_equal_approx(float(model.players[22]), 28.0), "refresh does not halve health")
	ally.call("set_combat_health", 17.0)
	ally.status_controller.call("_process", 20.1)
	_check(is_equal_approx(float(model.players[22]), 8.5), "expiry halves then-current health in both model and actor")
	_check(is_equal_approx(ally.stats_controller.get_stat(&"constitution"), baseline[&"constitution"]), "expiry removes stats")
	_check(_cast(model, 3), "cast for early cleanup")
	missiles.call("tick", 0.15)
	var boosted_health: float = model.players[22]
	_check(ally.status_controller.has_status(&"instant_injection"), "boost exists before cleanup")
	ally.status_controller.remove_status(&"instant_injection")
	var clamped: float = minf(boosted_health, ally.get_runtime_max_health())
	_check(is_equal_approx(float(model.players[22]), clamped), "early cleanup only clamps to the restored maximum")
	# Keep the downed body in the line of fire; the shot must pass it.
	model.players[22] = 0.0
	runtime.call("synchronize")
	await physics_frame
	await physics_frame
	_check(_cast(model, 4), "cast toward enemy")
	missiles.call("tick", 0.15)
	var poison: Variant = enemy.status_controller.get_status(&"poison")
	_check(poison != null and poison.stacks == 10 and poison.source == source, "ten poison stacks attributed to shooter: %s" % enemy.status_controller.statuses)
	_check(is_equal_approx(float(model.enemies[0]), enemy.get_runtime_max_health()), "full enemy heal replicated")
	_check(model.players[22] == 0.0 and not ally.status_controller.has_status(&"instant_injection"), "downed teammate not revived or buffed")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = Vector2(16, 0)
	var collision: CollisionShape2D = CollisionShape2D.new()
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(4, 60)
	collision.shape = rect
	wall.add_child(collision)
	f["viewport"].add_child(wall)
	await physics_frame
	await physics_frame
	var enemy_before: float = model.enemies[0]
	_check(_cast(model, 5), "cast toward wall")
	missiles.call("tick", 0.15)
	_check(missiles.get("rows").is_empty() and model.enemies[0] == enemy_before, "wall blocks injection")
	runtime.call("synchronize")
	enemy.stats_controller.final_stats["dodge_rate"] = 0.0
	enemy.status_controller.call("_process", 1.0)
	_check(model.enemies[0] < enemy_before, "poison ticks through the damage pipeline")
	for index: int in range(4):
		if not model.result.is_empty(): break
		enemy.status_controller.call("_process", 1.0)
	_check(model.result == "胜利", "last enemy defeated by poison reaches victory state")
	model.close_execution()
	f["viewport"].free()
	resources.clear()
	print("Coop instant injection checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _cast(model: CoopCombatState, sequence: int) -> bool:
	model.skills.times(1)[1] = 0.0
	model.skills.energy[1] = model.skills.maximum_energy(1)
	return model.request_action(1, 1, sequence, Vector2.RIGHT, Vector2.ZERO)
