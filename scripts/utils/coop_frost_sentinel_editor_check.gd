## Editor-only isolated fixtures; no main scene, networking or player saves.
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_markers()
	_check_coverage()
	await _check_sentinel()
	resources.clear()
	print("Coop frost sentinel checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_markers() -> void:
	var world: Node2D = Node2D.new()
	world.position = Vector2(40, 80)
	var points: Node2D = Node2D.new()
	points.name = "SpawnPoints"
	world.add_child(points)
	var boss: Marker2D = Marker2D.new()
	boss.name = "BossSpawn"
	points.add_child(boss)
	_check(CoopEnemySpawnAnchor.marker(world, ^"../BattleMap/SpawnPoints/BossSpawn") == boss, "legacy fixed marker resolves inside world")
	_check(CoopEnemySpawnAnchor.marker(world, ^"SpawnPoints/BossSpawn") == boss, "local marker resolves")
	_check(CoopEnemySpawnAnchor.marker(world, ^"../BattleMap/SpawnPoints/Missing") == null, "missing marker rejected")
	_check(CoopEnemySpawnAnchor.marker(world, ^"SpawnPoints/../../other") == null, "cannot escape spawn points")
	_check(CoopEnemySpawnAnchor.marker(world, ^"/root/other") == null, "absolute paths rejected")
	world.free()


func _check_coverage() -> void:
	var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
	_check(schedule.configure(load("res://first_battle_pool/frost_07_boss_guard.tres"), 654321) and CoopEnemyCatalog.supports(schedule), "real frost boss and guards now supported")
	_check(schedule.total == 3, "original boss roster preserved")
	_check(schedule.configure(load("res://first_battle_pool/frost_01_first_contact.tres"), 654321) and CoopEnemyCatalog.supports(schedule), "hound rooms use original roster")
	_check(schedule.configure(load("res://first_battle_pool/mushroom_tree_boss_battle.tres"), 654321) and CoopEnemyCatalog.supports(schedule), "ancient tree uses its real roster")
	var row: Dictionary = {"id": 1, "owner": -1, "kind": 6, "position": Vector2.ZERO, "direction": Vector2.RIGHT, "phase": "fly", "elapsed": 0.0}
	_check(CoopManifestProfile.valid_snapshot([row], [1, 22, 23, 24]), "four player enemy bolt snapshot")
	row["owner"] = 1
	_check(not CoopManifestProfile.valid_snapshot([row], [1, 22]), "player cannot impersonate enemy bolt")


func _frost_scene(scene: PackedScene) -> Node:
	if scene.resource_path == "res://scenes/ability/frost_sentinel_volley.tscn": return _instantiate_editor_scene(scene)
	var node: Node = scene.instantiate()
	if "on_hit_status" in node: node.set("on_hit_status", _executable_value(node.get("on_hit_status")))
	return node


func _check_sentinel() -> void:
	var fixture: Dictionary = _ranged_fixture(6, 4)
	var runtime: Node = fixture["runtime"]
	var executor: Node = fixture["executor"]
	var body: CoopCombatEnemy = runtime.get("enemies")[0]
	executor.set("scene_instantiator", _frost_scene)
	var target: Node = runtime.get("players")[1]
	target.stats_controller.final_stats["dodge_rate"] = 0.0
	_check(executor.get("scenes").size() == 1 and executor.get("scenes")[0].resource_path.ends_with("frost_sentinel_volley.tscn"), "variant uses volley not inherited skeleton slash")
	_check(is_equal_approx(executor.get("cooldown_times")[0], 0.6), "variant opening delay preserved")
	_check(body.should_retreat(Vector2.ZERO) and body.retreat_goal(Vector2.ZERO).x > body.position.x, "sentinel retreats away from nearby target")
	_check(body.stop_distance == 190.0 and body.retreat_distance == 100.0, "original ranged movement distances")
	executor.call("tick", 0.61)
	await physics_frame
	await physics_frame
	_check(executor.call("try_cast", target), "native volley starts")
	_check(runtime.get("manifests").rows.is_empty(), "warning precedes projectiles")
	await create_timer(0.62).timeout
	_check(runtime.get("manifests").rows.size() == 1, "first shot after native delay")
	await create_timer(0.4).timeout
	var rows: Dictionary = runtime.get("manifests").rows
	_check(rows.size() == 3, "all three native shots emitted")
	if rows.size() == 3:
		var shots: Array = rows.values()
		_check(is_equal_approx(shots[0]["direction"].angle_to(shots[1]["direction"]), deg_to_rad(18.0)), "native spread angle preserved")
		var p: Dictionary = shots[1]["profile"]
		_check(p["damage"] == 9.0 and p["speed"] == 160.0 and p["max_distance"] == 310.0, "read original bolt numbers")
		_check(p.get("animated_projectile", false) and p.get("hit_duration", 0.0) > 0.0, "inherited bolt hit animation timeline")
		var before: float = target.current_health
		runtime.get("manifests").call("_damage", shots[1], target)
		_check(target.current_health < before and target.status_controller.has_status(&"frost_slow"), "native damage and slow applied")
		fixture["model"].revive_grace[1] = 2.0
		_check(not runtime.get("manifests").call("_overlaps", shots[1], target.global_position).has(target), "revive protection excludes player from collision candidates")
		fixture["model"].revive_grace.erase(1)
		await _check_wall(fixture, shots[1], target)
		var snapshot: Array = runtime.get("manifests").snapshot(runtime.get("players"))
		_check(CoopManifestProfile.valid_snapshot(snapshot, [1, 22, 23, 24]), "real four player projectile snapshot")
		var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
		controller.set("state", fixture["model"])
		controller.set("shared_runtime", runtime)
		controller.set("enemies", runtime.get("enemies"))
		_check(CoopCombatState.valid_snapshot(controller.call("_snapshot"), [1, 22, 23, 24], fixture["model"].expected_loadouts), "full four player snapshot accepted")
		controller.free()
	executor.get("scope").close()
	fixture["model"].close_execution()
	runtime.get("manifests").tick(0.01)
	_check(runtime.get("manifests").rows.is_empty(), "battle closure removes old bolts")
	fixture["viewport"].free()


func _check_wall(fixture: Dictionary, shot: Dictionary, target: Node) -> void:
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = Vector2(20, 0)
	var collider: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(2, 100)
	collider.shape = rectangle
	wall.add_child(collider)
	fixture["viewport"].add_child(wall)
	await physics_frame
	await physics_frame
	shot["position"] = Vector2(30, 0)
	shot["direction"] = Vector2.LEFT
	var health: float = target.current_health
	fixture["runtime"].get("manifests").tick(0.2)
	_check(shot["phase"] == "hit" and shot["position"].x > 20.0, "wall stops native ice bolt and starts hit animation")
	_check(target.current_health == health, "bolt cannot damage through wall")
