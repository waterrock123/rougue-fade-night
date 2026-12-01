## Isolated editor fixtures only; never launch the main game or write saves.
extends "res://scripts/utils/coop_frost_sentinel_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for column: int in range(7):
		var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
		var battle: Resource = CoopCampaignRules.battle(1, column, 0)
		_check(schedule.configure(battle, 654321) and CoopEnemyCatalog.supports(schedule), "frost column supported: %d" % column)
	await _hound(false)
	await _hound(true)
	await _hound(false, true)
	await _shell()
	await _shell_hit()
	_check_packets()
	resources.clear()
	print("Coop frost melee checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _variant(kind: int) -> Dictionary:
	var fixture: Dictionary = _ranged_fixture(kind, 4)
	var executor: Node = fixture["executor"]
	var raw: Node2D = (load(CoopEnemyCatalog.SCENES[kind]) as PackedScene).instantiate() as Node2D
	var body: CoopCombatEnemy = fixture["runtime"].get("enemies")[0]
	body.apply_original_config(raw)
	for index: int in range(executor.get("queries").size()):
		executor.get("queries")[index].configure(executor.get("actor"), raw, executor.get("templates")[index], fixture["runtime"].get("players"), fixture["runtime"].synchronize)
	raw.free()
	executor.call("tick", 0.61)
	fixture["actor"] = executor.get("actor")
	fixture["body"] = body
	fixture["target"] = fixture["runtime"].get("players")[1]
	fixture["target"].stats_controller.final_stats["dodge_rate"] = 0.0
	return fixture


func _hound(cancel: bool, protected: bool = false) -> void:
	var f: Dictionary = _variant(7)
	var executor: Node = f["executor"]
	var target: Node = f["target"]
	var before: float = target.current_health
	var origin: Vector2 = f["body"].global_position
	if protected: f["model"].revive_grace[1] = 2.0
	await physics_frame
	await physics_frame
	_check(executor.call("try_cast", target), "original pounce starts")
	_check(executor.get("templates")[0].id == &"frost_fang_pounce", "variant ability id retained")
	_check(f["actor"].facing.x < 0.0, "pounce locks actual target direction")
	if cancel:
		f["actor"].cancel_active_actions()
		executor.call("tick", 0.01)
	await create_timer(1.05).timeout
	_check((target.current_health < before) == (not cancel and not protected), "only unprotected uninterrupted pounce deals damage")
	_check(target.status_controller.has_status(&"frost_slow") == (not cancel and not protected), "slow window follows actual successful pounce")
	_check((f["body"].global_position.distance_to(origin) > 10.0) != cancel, "cancelled pounce cannot move")
	f["viewport"].free()


func _shell() -> void:
	var f: Dictionary = _variant(8)
	var actor: Node = f["actor"]
	var target: Node = f["target"]
	actor.turn_combat_facing(Vector2.UP, 0.1)
	_check(is_equal_approx(actor.facing.angle(), -0.12), "native slow turning speed")
	actor.facing = Vector2.RIGHT
	_check(f["executor"].call("try_cast", target), "original guard and sweep starts")
	_check(actor.status_controller.has_status(&"frost_shell_guard"), "original guard status active")
	actor.turn_combat_facing(Vector2.LEFT, 1.0)
	_check(actor.facing == Vector2.RIGHT, "guard direction stays locked")
	var damage_script: Script = load("res://scripts/stats/damage_data.gd")
	var damage_types: Array[int] = [0]
	var damage_tags: Array[String] = ["melee"]
	var hit: RefCounted = damage_script.call("create", 20.0, damage_types, damage_tags, target, actor, false)
	target.global_position = actor.global_position + Vector2(40, 0)
	var front: float = actor.stats_controller._get_incoming_damage_taken_multiplier(hit)
	target.global_position = actor.global_position - Vector2(40, 0)
	var back: float = actor.stats_controller._get_incoming_damage_taken_multiplier(hit)
	_check(is_equal_approx(front, 0.4) and is_equal_approx(back, 1.0), "front reduction and back vulnerability use native rules")
	f["body"].show_guard(true)
	actor.cancel_active_actions()
	_check(not f["body"].guarded, "interruption immediately removes guard presentation")
	f["executor"].call("tick", 0.01)
	_check(not actor.status_controller.has_status(&"frost_shell_guard") and actor.facing_lock_remaining == 0.0, "interruption immediately clears guard and direction lock")
	var health: float = target.current_health
	await create_timer(1.3).timeout
	_check(target.current_health == health, "interrupted sweep has no delayed damage")
	f["viewport"].free()


func _shell_hit() -> void:
	var f: Dictionary = _variant(8)
	f["actor"].facing = Vector2.LEFT
	var health: float = f["target"].current_health
	_check(f["executor"].call("try_cast", f["target"]), "uninterrupted sweep starts")
	await create_timer(1.35).timeout
	_check(f["target"].current_health < health, "native sweep damages player in locked sector")
	_check(not f["actor"].status_controller.has_status(&"frost_shell_guard"), "guard expires on native one second timer")
	f["viewport"].free()


func _check_packets() -> void:
	var f: Dictionary = _variant(8)
	f["body"].show_guard(true)
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", f["model"])
	controller.set("shared_runtime", f["runtime"])
	controller.set("enemies", f["runtime"].get("enemies"))
	var data: Dictionary = controller.call("_snapshot")
	_check(data["enemies"][0]["guarded"] and CoopCombatState.valid_snapshot(data, [1, 22, 23, 24], f["model"].expected_loadouts), "four player guarded snapshot accepted")
	data["enemies"][0]["guarded"] = "yes"
	_check(not CoopCombatState.valid_snapshot(data, [1, 22, 23, 24], f["model"].expected_loadouts), "invalid guard field rejected")
	controller.free()
	f["viewport"].free()
