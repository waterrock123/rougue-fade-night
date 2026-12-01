## 命中候选索引专项；保持原顺序、阵营与保护规则，不启动主游戏。
extends "res://scripts/utils/coop_manifest_animation_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check((load("res://scripts/hub/coop_manifest_runtime.gd") as GDScript).reload() == OK, "命中查询生产脚本编译")
	var fixture: Dictionary = _ranged_fixture(0, 4, true)
	var context: RefCounted = _flight(fixture)
	var row: Dictionary = {"context": context, "direction": Vector2.RIGHT, "profile": CoopManifestProfile.build(load(CoopManifestProfile.SCENES[4]), {}, 1.0, _instantiate_editor_scene)}
	_check_lookup_order(fixture, row)
	_check_invalid_registry(fixture, row)
	_check_dense_candidates(fixture, row)
	await physics_frame
	await physics_frame
	_check_real_query(fixture, row)
	fixture["model"].close_execution()
	fixture["viewport"].free()
	resources.clear()
	print("联机Manifest命中索引检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_lookup_order(fixture: Dictionary, row: Dictionary) -> void:
	var runtime: Node = fixture["runtime"]
	var manifests: RefCounted = runtime.get("manifests")
	var players: Dictionary = runtime.get("players")
	var hits: Array[Dictionary] = []
	for id: int in [24, 1, 22, 23, 1]: hits.append({"collider": players[id].body})
	var visited: Array = []
	manifests.set("player_protected", func(id: int) -> bool: visited.append(id); return id == 22)
	var result: Array = manifests.call("_resolve_overlaps", hits, players, row, Vector2.ZERO, true)
	_check(result == [players[24], players[1], players[23]], "保留物理命中顺序，跳过保护玩家并去重")
	_check(visited == [24, 1, 22, 23], "只对实际命中且尚未入选的目标检查保护")
	visited.clear()
	hits.assign([{"collider": players[1].body}])
	manifests.call("_resolve_overlaps", hits, players, row, Vector2.ZERO, true)
	_check(visited == [1], "没有命中的候选不重复参与保护检查")
	players[23].is_dead = true
	hits.assign([{"collider": players[23].body}])
	_check(manifests.call("_resolve_overlaps", hits, players, row, Vector2.ZERO, true).is_empty(), "死亡目标不进入命中结果")
	players[23].is_dead = false
	hits.assign([{"collider": players[1].body}])
	var aliases: Dictionary = players.duplicate()
	aliases[55] = players[1]
	_check(manifests.call("_resolve_overlaps", hits, aliases, row, Vector2.ZERO, true).size() == 1, "同一实体的重复登记不产生重复命中")
	aliases[1] = players[24]
	aliases.erase(55)
	_check(manifests.call("_resolve_overlaps", hits, aliases, row, Vector2.ZERO, true).is_empty(), "同数量登记替换后不沿用旧索引")
	manifests.set("player_protected", Callable())
	_check(manifests.call("_resolve_overlaps", hits, players, row, Vector2.ZERO, false).size() == 1, "玩家侧查询不套用敌方复活保护检查")


func _check_invalid_registry(fixture: Dictionary, row: Dictionary) -> void:
	var runtime: Node = fixture["runtime"]
	var manifests: RefCounted = runtime.get("manifests")
	var players: Dictionary = runtime.get("players")
	var candidates: Dictionary = players.duplicate()
	var released: Node = Node.new()
	candidates[99] = released
	released.free()
	var wrong: Node = Node.new()
	candidates[98] = wrong
	candidates[97] = null
	var actor: Node = (load("res://scripts/hub/coop_authority_entity.gd") as Script).new()
	var body: CharacterBody2D = CharacterBody2D.new()
	actor.set("body", body)
	candidates[96] = actor
	body.free()
	var hits: Array[Dictionary] = [{"collider": players[1].body}, {"collider": null}, {"collider": released}]
	_check(manifests.call("_resolve_overlaps", hits, candidates, row, Vector2.ZERO, true) == [players[1]], "空、错误类型、已释放实体或身体均安全跳过")
	hits.clear()
	_check(manifests.call("_resolve_overlaps", hits, candidates, row, Vector2.ZERO, true).is_empty(), "空物理查询直接返回")
	hits.assign([{"collider": runtime.get("enemies")[0]}])
	_check(manifests.call("_resolve_overlaps", hits, players, row, Vector2.ZERO, true).is_empty(), "未在本次候选阵营登记的身体不能命中")
	wrong.free()
	actor.free()


func _check_real_query(fixture: Dictionary, row: Dictionary) -> void:
	var runtime: Node = fixture["runtime"]
	var manifests: RefCounted = runtime.get("manifests")
	var players: Dictionary = runtime.get("players")
	var result: Array = manifests.call("_overlaps", row, Vector2.ZERO)
	_check(result.size() == 4, "真实物理形状仍命中四名玩家")
	for target: Variant in result: _check(players.values().has(target), "真实查询不混入友军或地图身体")
	manifests.set("player_protected", func(id: int) -> bool: return id == 22)
	result = manifests.call("_overlaps", row, Vector2.ZERO)
	_check(result.size() == 3 and not result.has(players[22]), "真实查询保留复活保护")
	_check(manifests.call("_overlaps", row, Vector2(1000, 1000)).is_empty(), "空区域不产生假命中")
	var dead_source: Node = (load("res://scripts/hub/coop_authority_entity.gd") as Script).new()
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(dead_source, null)
	dead_source.free()
	var invalid: Dictionary = row.duplicate()
	invalid["context"] = context
	_check(manifests.call("_overlaps", invalid, Vector2.ZERO).is_empty(), "来源已释放时不访问物理世界")


func _check_dense_candidates(fixture: Dictionary, row: Dictionary) -> void:
	var manifests: RefCounted = fixture["runtime"].get("manifests")
	manifests.set("player_protected", Callable())
	var candidates: Dictionary = {}
	var bodies: Array[CharacterBody2D] = []
	for id: int in range(256):
		var actor: Node = (load("res://scripts/hub/coop_authority_entity.gd") as Script).new()
		var body: CharacterBody2D = CharacterBody2D.new()
		actor.set("body", body)
		candidates[id] = actor
		bodies.append(body)
	var hits: Array[Dictionary] = []
	for id: int in range(63, -1, -1): hits.append({"collider": bodies[id]})
	var expected: Array = []
	var comparisons: int = 0
	# 只在测试中保留原嵌套扫描，检查优化后的选择与顺序完全一致。
	for hit: Dictionary in hits:
		for target: Variant in candidates.values():
			comparisons += 1
			if target.body == hit["collider"] and not expected.has(target): expected.append(target)
	var result: Array = manifests.call("_resolve_overlaps", hits, candidates, row, Vector2.ZERO, false)
	_check(result == expected and result.size() == 64, "256候选与64碰撞的结果和原扫描顺序一致")
	_check(comparisons == 16384, "密集样例原嵌套扫描比较数为16384，不用耗时阈值冒充性能验收")
	for actor: Node in candidates.values(): actor.free()
	for body: Node in bodies: body.free()
