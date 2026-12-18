## Production boss and network presentation in isolated editor fixtures.
extends "res://scripts/utils/coop_summon_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var script: GDScript = load("res://scripts/hub/coop_combat_controller.gd")
	_check(script != null and script.reload() == OK, "combat controller compiles")
	var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
	_check(schedule.configure(load("res://first_battle_pool/mushroom_tree_boss_battle.tres"), 654321) and CoopEnemyCatalog.supports(schedule), "authored ancient tree fight uses its original roster")
	_check(schedule.total == 1, "authored wave has one boss, no preview mobs")
	await _exercise_boss()
	resources.clear()
	print("Coop ancient tree checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _exercise_boss() -> void:
	var f: Dictionary = _ranged_fixture(CoopEnemyCatalog.ANCIENT_TREE, 2, true)
	var runtime: Node = f["runtime"]
	var model: CoopCombatState = f["model"]
	var executor: Node = f["executor"]
	var actor: Node = executor.get("actor")
	var body: Node2D = executor.get("body")
	var player: Node = runtime.get("players")[1]
	for hero: Node in runtime.get("players").values():
		var stats: Resource = (load("res://custom_resource/stats_data.gd") as Script).new()
		stats.set("base_max_health", 500.0)
		stats.set("base_max_energy", 30.0)
		hero.stats_controller.stats_data = stats
		hero.stats_controller.recompute_stats()
		hero.call("set_combat_health", 500.0)
	_check(player.current_health == 500.0 and model.players[1] == 500.0, "fixture exports adequate health for multiple boss skills")
	var manifests: RefCounted = runtime.get("manifests")
	var world: Node2D = (load("res://scripts/hub/coop_departure_world.gd") as Script).new()
	f["viewport"].add_child(world)
	_ground(world)
	var tiles: TileSet = world.get_node("GroundLayer").tile_set
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(0, "blocks_movement")
	tiles.set_custom_data_layer_type(0, TYPE_BOOL)
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(1, "move_cost")
	tiles.set_custom_data_layer_type(1, TYPE_FLOAT)
	var map: Node = (load("res://scripts/battlemap/battle_map.gd") as Script).new()
	map.get("ground_layers").append(world.get_node("GroundLayer"))
	map.call("rebuild_navigation_grid")
	executor.set("encounter_map", map)
	executor.get("anchors").assign([body.global_position, Vector2(210, 210)])
	runtime.call("synchronize")
	await physics_frame
	await physics_frame
	_check(actor.anchored and executor.get("templates").size() == 4 and executor.get("relocation_index") == 3, "real four original skills and anchored proxy")
	_check(is_equal_approx(body.get("sprite").scale.x, 1.6 * 0.70), "coop boss graphic is 30 percent smaller without shrinking its collider")
	_check(actor.move_direct_with_physics(Vector2.RIGHT * 90.0) == Vector2.ZERO, "ordinary knockback cannot move boss")
	_check(not executor.call("try_cast", player), "original opening delay is enforced")
	executor.call("tick", 2.01)
	_check(executor.call("try_cast", player), "root sweep starts")
	_check(executor.get("template").id == &"RootSweep" and executor.get("completed_attacks") == 0, "count only finished casts")
	var warnings: Array = executor.get("cues").snapshot()
	_check(CoopEnemyCueState.valid(warnings) and warnings.size() == 1 and warnings[0]["shape"] == 1, "root sweep sector warning is synchronized")
	var source: Node = (load(CoopEnemyCatalog.SCENES[CoopEnemyCatalog.ANCIENT_TREE]) as PackedScene).instantiate()
	var cue_view: Node = (load("res://scripts/hub/coop_enemy_cue_presenter.gd") as Script).new()
	cue_view.set("world", world)
	cue_view.set("source", source)
	cue_view.set("body", body)
	world.add_child(cue_view)
	cue_view.call("push", warnings)
	_check(cue_view.get("visuals").size() == 1, "client reconstructs the sector from real component")
	var health: float = player.current_health
	await create_timer(0.9).timeout
	_check(player.current_health < health, "root sweep's original delayed hit lands")
	_check(executor.get("runner") != null, "whole recovery window holds the authority runner")
	_end_sequence(executor)
	_check(executor.get("completed_attacks") == 1, "one completed attack counted")
	model.enemies[0] = actor.get_runtime_max_health() * 0.35
	runtime.call("synchronize")
	executor.set("relocation_health", actor.current_health)
	executor.call("tick", 2.0)
	_check(actor.encounter_phase == 2, "original health threshold starts phase two")
	_check(executor.call("try_cast", player, false) and executor.get("template").id == &"SporeScatter", "scatter works without line of sight")
	var rows: Dictionary = manifests.get("rows")
	_check(rows.size() == 4, "phase two creates four landing pods")
	var packet: Array = manifests.call("snapshot", runtime.get("players"))
	_check(not packet.is_empty() and CoopManifestProfile.valid_snapshot(packet, [1, 22]) and packet[0].has("target"), "landing targets included in validated snapshots")
	var shot_view: Node = (load("res://scripts/hub/coop_manifest_presenter.gd") as Script).new()
	shot_view.set("world", world)
	world.add_child(shot_view)
	shot_view.call("push", packet)
	shot_view.call("_process", 0.04)
	var views: Array = shot_view.get("views").values()
	_check(not views.is_empty() and views[0].get_node_or_null("LandingMarker") != null, "client shows the fixed landing marker")
	health = player.current_health
	manifests.call("tick", 0.95)
	_check(player.current_health == health, "no flight damage")
	manifests.call("tick", 0.06)
	_check(player.current_health < health and player.status_controller.has_status(&"spore_slow"), "impact damage and slow apply: health %s -> %s" % [health, player.current_health])
	shot_view.call("push", manifests.call("snapshot", runtime.get("players")))
	shot_view.call("_process", 0.01)
	var landed: Node = views[0]
	_check(landed.get_node("AreaVisual/Sprite2D").texture != null and landed.get_node("LandingMarker").outline_width > 1.0, "landed hazard displays a real texture and strong boundary")
	health = player.current_health
	manifests.call("tick", 0.35)
	_check(is_equal_approx(player.current_health, health), "ground pulses do not repeat damage")
	_end_sequence(executor)
	executor.call("tick", 2.1)
	_check(executor.call("try_cast", player, false) and executor.get("template").id == &"RingPulse", "phase two ring uses original scene: %s busy=%s rest=%s casts=%s model=%s" % [executor.get("template").id, executor.call("busy"), executor.get("rest_remaining"), executor.get("completed_attacks"), model.result])
	await create_timer(1.08).timeout
	_check(_ring_count(rows) == 24, "first ring emits 24 projectiles")
	await create_timer(1.0).timeout
	_check(_ring_count(rows) == 48, "phase two emits a second 24-projectile ring")
	var rings: Array = executor.get("cues").snapshot()
	_check(rings.any(func(row: Dictionary) -> bool: return row["shape"] == 2 and is_equal_approx(row["lifetime"], 0.65)), "second ring has its own warning")
	_end_sequence(executor)
	executor.call("tick", 4.0)
	_check(executor.get("completed_attacks") == 3 and executor.call("_choose", player, false) != executor.get("relocation_index"), "three completed attacks alone do not trigger relocation")
	var original_position: Vector2 = body.global_position
	var maximum: float = actor.get_runtime_max_health()
	executor.set("relocation_health", maximum)
	model.enemies[0] = maximum * 0.72
	runtime.call("synchronize")
	var nearby: Vector2 = player.global_position + Vector2(-124, 0)
	executor.get("anchors").assign([Vector2(210, 210), nearby])
	_check(executor.call("try_cast", player, false) and executor.get("relocation_point") == nearby, "health loss triggers relocation and skips the off-screen anchor")
	await create_timer(1.08).timeout
	_check(body.global_position == nearby and executor.get("teleport_sequence") == 1, "safe visible relocation moves the body and increments teleport sequence")
	_end_sequence(executor)
	_check(executor.get("completed_attacks") == 0, "relocation resets the completed count")
	executor.call("tick", 5.0)
	executor.set("completed_attacks", 3)
	model.enemies[0] = maximum * 0.43
	runtime.call("synchronize")
	executor.get("anchors").assign([Vector2(124, 0)])
	_check(executor.call("try_cast", player) and executor.get("relocation_point") == Vector2(124, 0), "fresh damage permits a second relocation")
	player.body.global_position = Vector2(0, 180)
	await create_timer(1.08).timeout
	_check(body.global_position == nearby and body.global_position != original_position and executor.get("teleport_sequence") == 1, "destination leaving target's screen aborts relocation after warning")
	actor.cancel_active_actions()
	executor.call("tick", 0.01)
	_check(executor.get("completed_attacks") == 3 and executor.get("rest_remaining") > 0.0, "interrupted sequence does not reset count")
	executor.call("stop_battle")
	manifests.call("tick", 0.01)
	_check(rows.is_empty() and executor.get("cues").snapshot().is_empty(), "battle close drops old warnings and projectiles")
	cue_view.call("push", [])
	cue_view.free()
	source.free()
	map.free()
	model.close_execution()
	f["viewport"].free()


func _end_sequence(executor: Node) -> void:
	var runner: Node = executor.get("runner")
	if is_instance_valid(runner) and runner.get("ability") != null:
		runner.get("ability").get_node("Sequence").call("_process", 4.0)


func _ring_count(rows: Dictionary) -> int:
	var count: int = 0
	for row: Dictionary in rows.values(): count += int(row["profile"]["kind"] == CoopManifestProfile.RING_SPORE)
	return count
