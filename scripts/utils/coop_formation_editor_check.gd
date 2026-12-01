## Editor-only battle-local formation checks, not a full multiplayer session.
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var f: Dictionary = _empty_runtime(4)
	var runtime: Node = f["runtime"]
	var model: CoopCombatState = f["model"]
	runtime.get("formation").clear()
	var members: Dictionary = {}
	for id: int in runtime.get("players"):
		var member: RefCounted = (load("res://scripts/hub/coop_run_member.gd") as Script).new()
		member.get("skill_progression").configure("warrior")
		if id in [1, 23]: _check(member.get("skill_progression").acquire("passive:045"), "warrior learns formation")
		members[id] = member
	var formation: RefCounted = (load("res://scripts/hub/coop_formation_controller.gd") as Script).new()
	var bodies: Dictionary = runtime.get("avatars")
	for id: int in bodies: bodies[id].position = Vector2(5000 + id * 1000, 0)
	bodies[1].position = Vector2.ZERO
	bodies[22].position = Vector2(150, 0)
	var base_reduction: float = runtime.get("players")[1].stats_controller.get_stat("damage_reduction_rate")
	formation.call("configure", model, runtime.get("players"), members)
	_check(model.formations[1]["active"] and model.formations[22]["active"], "inclusive 150 radius")
	bodies[22].position.x = 151
	formation.call("tick", 0.0)
	_check(not model.formations[1]["active"], "solo owner cannot form array")
	bodies[22].position.x = 50
	bodies[23].position = Vector2(500, 0)
	bodies[24].position = Vector2(550, 0)
	formation.call("tick", 0.0)
	var actor: Node = runtime.get("players")[1]
	var baseline: float = actor.stats_controller.get_stat("strength")
	_check(actor.stats_controller.get_stat("damage_reduction_rate") >= 0.1, "real reduction modifier")
	var allowed: Dictionary = {"value": true}
	for entry: CoopSkillDefinition in CoopSkillCatalog.all_definitions():
		model.handlers[entry.executor_key] = func(_id: int, _slot: int, _seq: int, _aim: Vector2, _move: Vector2) -> bool: return allowed["value"]
	_check(model.request_action(22, 1, 1, Vector2.RIGHT, Vector2.ZERO), "successful nonbasic dispatch")
	_check(_total(model.formations[1]) == 1 and _total(model.formations[22]) == 1, "caster and owner each get one random point")
	_check(_total(model.formations[23]) == 0 and _total(model.formations[24]) == 0, "separate formation receives no remote benefit")
	allowed["value"] = false
	_check(not model.request_action(22, 1, 2, Vector2.RIGHT, Vector2.ZERO) and _total(model.formations[1]) == 1, "failed request gives no stacks")
	allowed["value"] = true
	_check(model.request_action(22, 0, 3, Vector2.RIGHT, Vector2.ZERO) and _total(model.formations[1]) == 1, "basic attack excluded")
	bodies[23].position.x = 100
	bodies[24].position.x = 120
	formation.call("tick", 0.0)
	var reduction: float = actor.stats_controller.get_stat("damage_reduction_rate")
	_check(is_equal_approx(reduction, base_reduction + 0.1), "overlap reduction not doubled")
	model.request_action(22, 1, 4, Vector2.RIGHT, Vector2.ZERO)
	_check(_total(model.formations[1]) == 2 and _total(model.formations[23]) == 1, "overlap grants once per recipient")
	formation.call("tick", 6.0)
	model.request_action(22, 1, 5, Vector2.RIGHT, Vector2.ZERO)
	formation.call("tick", 5.0)
	_check(_total(model.formations[1]) == 3 and is_equal_approx(model.formations[1]["remaining"], 5.0), "one shared countdown resets all stat stacks")
	bodies[1].position.x = -1000
	formation.call("tick", 0.0)
	_check(not model.formations[1]["active"] and _total(model.formations[1]) == 3, "leave aura loses reduction but retains timed points")
	formation.call("tick", 5.1)
	_check(_total(model.formations[1]) == 0 and actor.stats_controller.get_stat("strength") == baseline, "all three stat increments expire together")
	_check(CoopFormationSnapshot.valid(model.formations, [1, 22, 23, 24]), "four player formation snapshot valid")
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", model)
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	_check(CoopCombatState.valid_snapshot(controller.call("_snapshot"), [1, 22, 23, 24], model.expected_loadouts), "production combat packet includes valid formation state")
	controller.free()
	var invalid: Dictionary = model.formations.duplicate(true)
	invalid[999] = invalid[1]
	_check(not CoopFormationSnapshot.valid(invalid, [1, 22, 23, 24]), "unknown peer rejected")
	invalid = model.formations.duplicate(true)
	invalid[1]["remaining"] = NAN
	_check(not CoopFormationSnapshot.valid(invalid, [1, 22, 23, 24]), "nonfinite duration rejected")
	model.players[23] = 0.0
	runtime.call("synchronize")
	formation.call("tick", 0.0)
	_check(not model.formations[23]["active"] and _total(model.formations[23]) == 0, "downed owner loses aura and stacks")
	model.result = "胜利"
	formation.call("tick", 0.0)
	_check(model.formations.is_empty(), "battle end clears projection")
	_check(not actor.stats_controller.effect_modifiers.has("coop_formation_aura") and not actor.stats_controller.effect_modifiers.has("coop_formation_bonus"), "cleanup removes owned modifiers")
	f["viewport"].free()
	resources.clear()
	print("Coop formation checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _total(row: Dictionary) -> int:
	return int(row["counts"][0]) + int(row["counts"][1]) + int(row["counts"][2])
