## 绕障编辑器隔离检查：真实AStar、物件覆盖格、体型、路线缓存与可控物理探测替身。
## 不运行PlayScene，不启动完整游戏，不访问玩家存档或局内随机数。
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const MAP_SOURCE: String = "res://scripts/battlemap/battle_map.gd"
const PATH_SOURCE: String = "res://scripts/entity/pathfinding.gd"
var map_script: GDScript


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	map_script = _fixture(FileAccess.get_file_as_string(MAP_SOURCE).replace("class_name BattleMap", "@tool"))
	_check_geometry()
	_check_clearance_paths()
	_check_narrow_passages()
	_check_unreachable()
	_check_blocker_lifecycle()
	_check_cached_route()
	_check_local_steering()
	_check_continuous_chase()
	_check_existing_maps()
	print("怪物绕障方案A编辑器检查：%d项，失败%d项；未启动游戏、未访问存档；实际物理手感需地图实测。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _body(size: Vector2, offset: Vector2 = Vector2.ZERO) -> CharacterBody2D:
	var body: CharacterBody2D = CharacterBody2D.new()
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = size
	collider.shape = shape
	collider.position = offset
	body.add_child(collider)
	return body


func _check_geometry() -> void:
	var body: CharacterBody2D = _body(Vector2(12, 16), Vector2(2, 7))
	body.position = Vector2(100, 50)
	body.scale = Vector2(2, 1)
	var area: Area2D = Area2D.new()
	var hitbox: CollisionShape2D = CollisionShape2D.new()
	var huge: CircleShape2D = CircleShape2D.new()
	huge.radius = 1000
	hitbox.shape = huge
	area.add_child(hitbox)
	body.add_child(area)
	var bounds: Rect2 = NavigationBodyGeometry.get_world_bounds(body)
	_check(bounds.get_center().is_equal_approx(Vector2(104, 57)), "身体中心包含节点偏移与缩放，不误用根节点")
	_check(bounds.size.is_equal_approx(Vector2(24, 16)), "只读取身体形状，不包含攻击或受击Area")
	(body.get_child(0) as CollisionShape2D).disabled = true
	_check(not NavigationBodyGeometry.get_world_bounds(body).has_area(), "禁用的身体形状不参与导航")
	body.free()


func _grid(region: Rect2i = Rect2i(-2, -2, 20, 16)) -> AStarGrid2D:
	var grid: AStarGrid2D = AStarGrid2D.new()
	grid.region = region
	grid.cell_size = Vector2(16, 16)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	return grid


func _check_clearance_paths() -> void:
	var base: AStarGrid2D = _grid()
	base.set_point_solid(Vector2i(6, 4), true)
	var cache: NavigationClearanceCache = NavigationClearanceCache.new()
	var half: Vector2 = Vector2(11, 13)
	var path: PackedVector2Array = cache.get_path(base, Vector2(2.5, 4.5), Vector2(12.5, 4.5), half, 5, false)
	_check(path.size() > 2, "有身体尺寸的路线能够绕过石头")
	var obstacle: Rect2 = Rect2(96, 64, 16, 16)
	for index: int in range(1, path.size()):
		for step: int in range(5):
			var center: Vector2 = path[index - 1].lerp(path[index], float(step) / 4.0) * 16.0
			var body: Rect2 = Rect2(center - half, half * 2.0).grow(-0.001)
			_check(not body.intersects(obstacle), "路径及线段不给身体穿过障碍角")
	var first: AStarGrid2D = cache.get_grid(base, half)
	_check(cache.get_grid(base, half) == first, "同体型复用网格缓存")
	_check(base.region.size == Vector2i(20, 16) and not base.is_point_solid(Vector2i(5, 4)), "体型扩张不污染出生与召唤的基础网格")
	for size: int in range(1, 12):
		cache.get_grid(base, Vector2(size, size))
	_check(cache.profiles.size() <= NavigationClearanceCache.MAX_PROFILES, "共享体型缓存有容量上限")
	var retained: Array = cache.profiles.values().duplicate()
	for size: int in range(1, 12):
		cache.get_grid(base, Vector2(size, size))
	_check(cache.profiles.values() == retained, "超过缓存种类上限后轮询各体型不会反复淘汰重建")
	cache.clear()
	_check(cache.profiles.is_empty(), "地图变化可以清空旧体型缓存")


func _corridor(rows: int) -> AStarGrid2D:
	var grid: AStarGrid2D = _grid(Rect2i(0, 0, 12, 10))
	for x: int in range(12):
		for y: int in range(10):
			grid.set_point_solid(Vector2i(x, y), y < 4 or y >= 4 + rows)
	return grid


func _check_narrow_passages() -> void:
	var cache: NavigationClearanceCache = NavigationClearanceCache.new()
	var one: AStarGrid2D = _corridor(1)
	var path: PackedVector2Array = cache.get_path(one, Vector2(2.5, 4.5), Vector2(9.5, 4.5), Vector2(6, 6), 0, false)
	_check(not path.is_empty(), "16宽的路保留给12宽的身体，不因细网格丢掉原格心")
	cache.clear()
	path = cache.get_path(one, Vector2(2.5, 4.5), Vector2(9.5, 4.5), Vector2(10, 10), 0, false)
	_check(path.is_empty(), "过宽的怪物不会被安排挤进物理上通不过的窄路")
	var two: AStarGrid2D = _corridor(2)
	cache.clear()
	path = cache.get_path(two, Vector2(2.5, 5), Vector2(9.5, 5), Vector2(12, 12), 0, false)
	_check(not path.is_empty(), "半格采样保留32宽通道中24宽身体可走的中线")


func _check_unreachable() -> void:
	var base: AStarGrid2D = _grid()
	for y: int in range(base.region.position.y, base.region.end.y):
		base.set_point_solid(Vector2i(7, y), true)
	var cache: NavigationClearanceCache = NavigationClearanceCache.new()
	var path: PackedVector2Array = cache.get_path(base, Vector2(2.5, 4.5), Vector2(12.5, 4.5), Vector2(6, 6), 0, false)
	_check(path.is_empty(), "完全封闭时返回无路，不伪造直线路线")
	path = cache.get_path(base, Vector2(2.5, 4.5), Vector2(12.5, 4.5), Vector2(6, 6), 0, true)
	_check(not path.is_empty() and path[path.size() - 1].x < 7.0, "部分路线只到障碍前，不追加墙后的目标点")


func _test_map() -> Node2D:
	if map_script == null:
		return null
	var map: Node2D = map_script.new()
	var tiles: TileSet = TileSet.new()
	tiles.tile_size = Vector2i(16, 16)
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(0, "blocks_movement")
	tiles.set_custom_data_layer_type(0, TYPE_BOOL)
	tiles.add_custom_data_layer()
	tiles.set_custom_data_layer_name(1, "move_cost")
	tiles.set_custom_data_layer_type(1, TYPE_FLOAT)
	var atlas: TileSetAtlasSource = TileSetAtlasSource.new()
	atlas.texture = load("res://assets/tileset/Sprout Lands - Sprites - Basic pack/Sprout Lands - Sprites - Basic pack/Tilesets/Grass.png") as Texture2D
	atlas.texture_region_size = Vector2i(16, 16)
	atlas.create_tile(Vector2i.ZERO)
	tiles.add_source(atlas, 0)
	atlas.get_tile_data(Vector2i.ZERO, 0).set_custom_data("move_cost", 1.0)
	for layer_name: String in ["GroundLayer", "ObstacleLayer"]:
		var layer: TileMapLayer = TileMapLayer.new()
		layer.name = layer_name
		layer.tile_set = tiles
		layer.collision_enabled = false
		map.add_child(layer)
	var ground: TileMapLayer = map.get_node("GroundLayer") as TileMapLayer
	for x: int in range(18):
		for y: int in range(14):
			ground.set_cell(Vector2i(x, y), 0, Vector2i.ZERO)
	map.call("refresh_layer_cache")
	map.call("rebuild_navigation_grid")
	return map


func _check_blocker_lifecycle() -> void:
	var map: Node2D = _test_map()
	if map == null:
		return
	var rock: CharacterBody2D = _body(Vector2(30, 25))
	rock.position = Vector2(115, 84)
	var bounds: Rect2 = NavigationBodyGeometry.get_world_bounds(rock)
	var revision: int = map.get("navigation_revision")
	var before: PackedVector2Array = map.call("get_agent_navigation_path", Vector2(40, 88), Vector2(220, 88), Vector2(6, 6))
	_check(not before.is_empty(), "实际地图体型路线可以查询")
	map.call("register_runtime_navigation_blocker", rock, rock.position, 0, bounds)
	_check(int(map.get("navigation_revision")) > revision, "登记石头使旧路线版本失效")
	var cells: Array = map.get("runtime_navigation_cells_by_blocker")[rock.get_instance_id()]
	_check(cells.size() > 1, "石头跨格的实际形状不是只登记脚下一格")
	_check(map.get("agent_navigation_cache").profiles.is_empty(), "动态障碍变化清空体型缓存")
	var grid: AStarGrid2D = map.get("navigation_grid")
	for cell: Vector2i in cells:
		_check(grid.is_point_solid(cell), "石头覆盖格确实写入基础网格")
	var other: Node = Node.new()
	map.call("register_runtime_navigation_blocker", other, rock.position, 0, bounds)
	map.call("unregister_runtime_navigation_blocker", rock)
	_check(grid.is_point_solid(cells[0]), "同格另一障碍尚在时不误开放")
	map.call("unregister_runtime_navigation_blocker", other)
	for cell: Vector2i in cells:
		_check(not grid.is_point_solid(cell), "最后一个障碍销毁后格子重新开放")
	var after: PackedVector2Array = map.call("get_agent_navigation_path", Vector2(40, 88), Vector2(220, 88), Vector2(6, 6))
	_check(after == before, "移除障碍后路线恢复且不受旧缓存影响")
	rock.free()
	other.free()
	map.free()


func _path_fixture() -> GDScript:
	var source: String = FileAccess.get_file_as_string(PATH_SOURCE).replace("class_name Pathfinding", "@tool")
	source = source.replace(": BattleMap", ": Node2D").replace(" -> BattleMap", " -> Node2D")
	var probe: String = _function_source(PATH_SOURCE, "_can_step").strip_edges()
	var replacement: String = "func _can_step(body: CharacterBody2D, direction: Vector2, distance: float) -> bool:\n\tprobe_calls += 1\n\tif test_navigation_map != null:\n\t\treturn test_can_sweep(body, direction * distance)\n\treturn allow_any_step or direction.dot(permitted_direction) > 0.99"
	source = source.replace(probe, replacement)
	source = source.replace(_function_source(PATH_SOURCE, "_collect_neighbours").strip_edges(), "func _collect_neighbours() -> Array[Enemy]:\n\treturn []")
	source = source.replace("get_process_delta_time()", "test_delta")
	source = source.replace("func _refresh_route(battle_map: Node2D, target_pos: Vector2) -> void:", "func _refresh_route(battle_map: Node2D, target_pos: Vector2) -> void:\n\ttest_route_queries += 1")
	source += "\nvar probe_calls: int = 0\nvar allow_any_step: bool = true\nvar permitted_direction: Vector2 = Vector2.ZERO\nvar test_delta: float = 0.016666667\nvar test_navigation_map: Node2D\nvar test_route_queries: int = 0\n"
	source += _sweep_fixture_source()
	return _fixture(source)


func _sweep_fixture_source() -> String:
	return "\nfunc test_can_sweep(body: CharacterBody2D, motion: Vector2) -> bool:\n\tvar bounds: Rect2 = NavigationBodyGeometry.get_world_bounds(body)\n\tvar grid: AStarGrid2D = test_navigation_map.get(\"navigation_grid\")\n\tvar steps: int = maxi(ceili(motion.length() / 2.0), 1)\n\tfor step: int in range(1, steps + 1):\n\t\tvar moved: Rect2 = Rect2(bounds.position + motion * float(step) / steps, bounds.size).grow(-0.01)\n\t\tvar cells: Array = test_navigation_map.call(\"_collect_navigation_bounds_cells\", moved, 0)\n\t\tfor cell: Vector2i in cells:\n\t\t\tif not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):\n\t\t\t\treturn false\n\treturn true\n"


func _route_map_fixture() -> GDScript:
	return _fixture("@tool\nextends Node2D\nvar navigation_revision: int = 1\nvar queries: int = 0\nvar failed: bool = false\nvar observed_center: Vector2\nvar observed_half: Vector2\nfunc get_agent_navigation_path(start: Vector2, target: Vector2, half: Vector2) -> PackedVector2Array:\n\tqueries += 1\n\tobserved_center = start\n\tobserved_half = half\n\treturn PackedVector2Array() if failed else PackedVector2Array([start, start + Vector2(8, 0), target])\n")


func _check_cached_route() -> void:
	var script: GDScript = _path_fixture()
	var fake_script: GDScript = _route_map_fixture()
	if script == null or fake_script == null:
		return
	var body: CharacterBody2D = _body(Vector2(12, 16), Vector2(0, 7))
	var helper: Node2D = script.new()
	var map: Node2D = fake_script.new()
	body.add_child(helper)
	helper.set("battle_map_cache", map)
	var target: Vector2 = Vector2(120, 0)
	helper.call("_get_navigation_vector", target)
	for frame: int in range(120):
		helper.call("_get_navigation_vector", target)
	_check(map.get("queries") == 1, "120次重复查询复用同一路线，不逐帧执行AStar")
	_check(map.get("observed_center") == Vector2(0, 7), "路线使用身体中心而非根节点")
	_check(map.get("observed_half") == Vector2(6.25, 8.25), "路线携带实际身体尺寸与小幅安全边距")
	helper.set("minimum_repath_timer", 0.0)
	map.set("navigation_revision", 2)
	helper.call("_get_navigation_vector", target)
	_check(map.get("queries") == 2, "障碍版本变化重新规划")
	map.set("failed", true)
	helper.set("minimum_repath_timer", 0.0)
	helper.set("repath_timer", 0.0)
	_check(helper.call("_get_navigation_vector", target) == Vector2.ZERO, "无路时不退回直线撞墙")
	for frame: int in range(120):
		helper.call("_get_navigation_vector", target)
	_check(map.get("queries") == 3 and float(helper.get("repath_timer")) >= 0.9, "失败路线也限频重试")
	body.free()
	map.free()


func _check_local_steering() -> void:
	var script: GDScript = _path_fixture()
	if script == null:
		return
	var body: CharacterBody2D = _body(Vector2(12, 12))
	var helper: Node2D = script.new()
	body.add_child(helper)
	helper.set("allow_any_step", false)
	helper.set("permitted_direction", Vector2.UP)
	var direction: Vector2 = helper.call("_apply_stuck_recovery", Vector2.RIGHT * 8.0)
	_check(direction.normalized().is_equal_approx(Vector2.UP), "前方挡住时只选择身体探测通过的侧向")
	var calls: int = helper.get("probe_calls")
	for frame: int in range(30):
		helper.call("_apply_stuck_recovery", Vector2.RIGHT * 8.0)
	_check(helper.get("probe_calls") == calls, "短时间内重复方向不重复做侧向物理探测")
	helper.set("probe_timer", 0.0)
	helper.set("permitted_direction", Vector2.ZERO)
	_check(helper.call("_apply_stuck_recovery", Vector2.RIGHT * 8.0) == Vector2.ZERO, "所有方向堵死时停下，不盲目反复旋转")
	helper.set("probe_timer", 0.0)
	helper.set("stuck_recovery_timer", 0.6)
	helper.set("recovery_direction", Vector2.UP)
	helper.set("permitted_direction", Vector2.UP)
	_check((helper.call("_apply_stuck_recovery", Vector2.RIGHT * 8.0) as Vector2).normalized().is_equal_approx(Vector2.UP), "恢复期间保留已验证的方向，避免左右抖动")
	body.free()


func _check_existing_maps() -> void:
	if map_script == null:
		return
	for path: String in ["res://scenes/battlemap/templates/grass_open_01.tscn", "res://scenes/battlemap/templates/grass_corridor_01.tscn", "res://scenes/battlemap/templates/grass_center_wall_01.tscn"]:
		var scene: PackedScene = load(path) as PackedScene
		_check(scene != null, "既有模板可加载：" + path)
		if scene == null:
			continue
		var map: Node2D = scene.instantiate() as Node2D
		map.set_script(map_script)
		map.call("refresh_layer_cache")
		map.call("rebuild_navigation_grid")
		var start: Vector2 = map.get_node("SpawnPoints/PlayerSpawn").position
		var target: Vector2 = map.get_node("SpawnPoints/EnemySpawnA").position
		var old_path: PackedVector2Array = map.call("get_navigation_path", start, target)
		var path_value: PackedVector2Array = map.call("get_agent_navigation_path", start, target, Vector2(6, 8))
		_check(not old_path.is_empty(), "旧召唤/出生导航接口仍可用：" + path)
		_check(not path_value.is_empty(), "既有地图可查询带身体尺寸的路线：" + path)
		map.free()


func _check_continuous_chase() -> void:
	for speed_value: float in [80.0, 360.0]:
		_simulate_chase(speed_value)


func _simulate_chase(speed_value: float) -> void:
	var map: Node2D = _test_map()
	var script: GDScript = _path_fixture()
	if map == null or script == null:
		return
	var rock: CharacterBody2D = _body(Vector2(32, 48))
	rock.position = Vector2(128, 112)
	map.call("register_runtime_navigation_blocker", rock, rock.position, 0, NavigationBodyGeometry.get_world_bounds(rock))
	var body: CharacterBody2D = _body(Vector2(12, 12), Vector2(0, 7))
	body.position = Vector2(48, 112)
	var helper: Node2D = script.new()
	body.add_child(helper)
	helper.set("battle_map_cache", map)
	helper.set("test_navigation_map", map)
	var target: Vector2 = Vector2(240, 112)
	var steps: int = 0
	while steps < 1500 and body.position.distance_to(target) > 10.0:
		var direction: Vector2 = helper.call("find_path", target)
		var motion: Vector2 = direction.normalized() * speed_value / 60.0
		if helper.call("test_can_sweep", body, motion):
			body.position += motion
		steps += 1
	_check(body.position.distance_to(target) <= 10.0, "速度%s的连续追击能实际绕过石头到达目标" % speed_value)
	_check(int(helper.get("test_route_queries")) < maxi(steps / 5, 1), "连续移动的AStar调用显著少于逐帧查询")
	_check(int(helper.get("probe_calls")) < steps * 2, "连续移动的物理方向探测有缓存与限频")
	body.free()
	rock.free()
	map.free()
