## 第二层按列编排与波次的编辑器隔离检查；不入树运行战斗，不访问真实存档。
extends SceneTree

const FLOOR_PATH: String = "res://custom_resource/run_floor_02.tres"
const GENERATOR_PATH: String = "res://scenes/map/map_generator.gd"
const POOL_PATH: String = "res://custom_resource/battle_stats_pool.gd"
const MAP_PATH: String = "res://scripts/battlemap/battle_map.gd"

var checks: int = 0
var failures: int = 0
var local_rng: Node
var pool_script: GDScript
var floor_script: GDScript
var generator_script: GDScript
var battle_script: GDScript
var battle_copies: Dictionary = {}
var generator_source_code: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_prepare_fixtures()
	if failures > 0:
		local_rng.free()
		quit(1)
		return
	_check_resources()
	_check_selection()
	_check_reproducibility()
	_check_first_floor_compatibility()
	_check_route_background()
	_check_shared_pool_weights()
	_check_maps()
	_check_wave_progression()
	print("第二层战斗编排编辑器检查：%d项，失败%d项；未启动游戏、未访问真实存档。" % [checks, failures])
	local_rng.free()
	quit(0 if failures == 0 else 1)


## 只替换随机数服务为独立实例，其余保留生产源码，避免推进正式随机流。
func _prepare_fixtures() -> void:
	var source: String = FileAccess.get_file_as_string("res://scripts/autoload/run_rng.gd")
	local_rng = _fixture("@tool\n" + source).new()
	var battle_source: String = "@tool\nextends BattleStats\n"
	for method: String in ["get_wave_count", "get_wave_data"]:
		battle_source += _function_source("res://custom_resource/battle_stats.gd", method) + "\n"
	battle_script = _fixture(battle_source)
	var pool_source: String = FileAccess.get_file_as_string(POOL_PATH)
	pool_source = pool_source.substr(pool_source.find("func _get_all_battles_for_tier"))
	pool_source = pool_source.replace("var roll :=", "var roll: float =")
	pool_script = _fixture("@tool\nextends BattleStatsPool\nvar local_rng: Node\n" + pool_source.replace("RunRng.", "local_rng."))
	var floor_source: String = FileAccess.get_file_as_string("res://custom_resource/run_floor_config.gd")
	floor_source = floor_source.substr(floor_source.find("func get_column_battle_pool"))
	floor_script = _fixture("@tool\nextends RunFloorConfig\n" + floor_source)
	var generator_source: String = FileAccess.get_file_as_string(GENERATOR_PATH)
	generator_source = generator_source.replace("class_name MapGenerator", "@tool").replace("RunRng.", "local_rng.")
	generator_source = generator_source.replace("var roll :=", "var roll: float =").replace("var room_count :=", "var room_count: int =")
	generator_source_code = generator_source + "\nvar local_rng: Node\n"
	generator_script = _fixture(generator_source_code)


func _live_pool(resource: Resource) -> Resource:
	if resource == null:
		return null
	var pool: Resource = pool_script.new()
	for battle: Resource in resource.get("pool"):
		pool.pool.append(_live_battle(battle))
	pool.set("local_rng", local_rng)
	return pool


## 编辑器占位资源不含运行时累计权重；只在此进程的内存缓存中换为可执行副本。
func _live_battle(resource: Resource) -> Resource:
	if resource.get_meta("fixture_live", false):
		return resource
	var key: int = resource.get_instance_id()
	if battle_copies.has(key):
		return battle_copies[key]
	var battle: Resource = battle_script.new()
	for name: String in ["resource_name", "battle_tier", "weight", "battle_map_template_path", "packed_enemies", "max_enemies", "spawn_interval", "spawn_batch_size", "next_wave_delay", "advance_mode", "waves"]:
		battle.set(name, resource.get(name))
	battle.set_meta("fixture_live", true)
	if not resource.resource_path.is_empty():
		battle.take_over_path(resource.resource_path)
	battle_copies[key] = battle
	return battle


func _live_floor(path: String) -> Resource:
	var resource: Resource = load(path)
	var floor: Resource = floor_script.new()
	floor.column_count = int(resource.get("column_count"))
	floor.normal_battle_tiers.assign(resource.get("normal_battle_tiers"))
	floor.battle_pool = _live_pool(resource.get("battle_pool"))
	for pool: Resource in resource.get("column_battle_pools"):
		floor.column_battle_pools.append(_live_pool(pool))
	return floor


func _generator(floor: Resource) -> Node:
	var generator: Node = generator_script.new()
	generator.set("local_rng", local_rng)
	generator.set("floor_config", floor)
	generator.call("_setup_battle_pools")
	return generator


func _check_route_background() -> void:
	var grass_floor: Resource = load("res://custom_resource/run_floor_01.tres")
	var frost_floor: Resource = CoopCampaignRules.floor_config(1)
	var frost_texture: Texture2D = frost_floor.get("route_background") as Texture2D
	_check(grass_floor.get("route_background") == null, "草原沿用原路线背景")
	_check(frost_texture != null and frost_texture.resource_path.ends_with("frost_route_background.png"), "联机与单人共用第二层冰原路线背景资源")
	if frost_texture == null:
		return
	var packed: PackedScene = load("res://scenes/map/map.tscn") as PackedScene
	_check(packed != null, "路线场景可加载")
	if packed == null:
		return
	var view: Node2D = packed.instantiate()
	var rect: TextureRect = view.get_node("MapBackground/TextureRect")
	var original: Texture2D = rect.texture
	var sprite: AnimatedSprite2D = view.get_node("MapBackground/AnimatedSprite2D")
	var source: String = "@tool\nextends Node2D\nvar route_background_rect: TextureRect\nvar default_route_background: Texture2D\nvar default_route_stretch_mode: TextureRect.StretchMode\nvar meadow_animations: Array[AnimatedSprite2D]\n"
	source += _function_source("res://scenes/map/map.gd", "apply_route_background")
	view.set_script(_fixture(source))
	view.set("route_background_rect", rect)
	view.set("default_route_background", original)
	view.set("default_route_stretch_mode", rect.stretch_mode)
	var meadow: Array[AnimatedSprite2D] = [sprite]
	view.set("meadow_animations", meadow)
	view.call("apply_route_background", frost_floor)
	_check(rect.texture == frost_texture and rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED, "第二层显示铺满画面的冰原背景")
	_check(not sprite.visible and not sprite.is_playing(), "草原装饰不会显示在冰原")
	view.call("apply_route_background", grass_floor)
	_check(rect.texture == original and sprite.visible, "切回草原恢复原背景和装饰")
	view.free()


func _check_resources() -> void:
	var floor: Resource = _live_floor(FLOOR_PATH)
	_check(floor.column_count == 7 and floor.column_battle_pools.size() == 7, "七列均配置战斗池")
	var expected: Array = [
		[[2, 1, 0], [3, 1, 0]],
		[[2, 2, 0], [1, 3, 0]],
		[[2, 2, 0], [2, 1, 1]],
		[[4, 0, 0], [1, 2, 1]],
		[[3, 2, 0], [2, 1, 1]],
		[[0, 2, 1], [3, 0, 1], [2, 1, 1]],
		[[0, 2, 0]],
	]
	for column: int in range(7):
		var battles: Array = floor.column_battle_pools[column].pool
		_check(battles.size() == 1, "首版每列有一套独立基线")
		var battle: Resource = battles[0]
		_check(battle.resource_path.begins_with("res://first_battle_pool/frost_0"), "战斗为独立外部资源，可稳定保存路径")
		_check(int(battle.get("battle_tier")) == floor.get_battle_tier(column, column == 6), "战斗tier匹配列配置")
		_check(ResourceLoader.exists(str(battle.get("battle_map_template_path"))), "配套地图存在")
		var waves: Array = battle.get("waves")
		_check(waves.size() == expected[column].size(), "波次数符合方案")
		for wave_index: int in range(waves.size()):
			_check_wave(waves[wave_index], expected[column][wave_index], wave_index < waves.size() - 1)
			if column == 6:
				var entries: Array = waves[wave_index].get("fixed_spawns")
				_check(entries.size() == 3 and entries[0].get("spawn_role") == &"boss", "Boss一只、独立护卫两只")
				_check(entries[0].get("enemy_scene").resource_path.ends_with("skeleton_boss.tscn"), "沿用现有Boss，不改属性")
		if column < 6:
			_check_coop_wave_timing(battle, expected[column])
	var legacy: Resource = load("res://first_battle_pool/frost_battle_pool.tres")
	_check(legacy.get("pool").size() == 5, "旧战斗池保留原子资源，兼容旧存档")
	var first: Resource = _live_floor("res://custom_resource/run_floor_01.tres")
	_check(first.column_battle_pools.is_empty() and first.column_count == 6, "第一层未启用新编排")


func _check_wave(wave: Resource, counts: Array, needs_delay: bool) -> void:
	var actual: Array[int] = [0, 0, 0]
	var names: Array[String] = ["frost_fang_hound.tscn", "frost_crystal_sentinel.tscn", "frost_shell_beast.tscn"]
	_check(int(wave.get("max_enemies")) == 0 and int(wave.get("advance_mode")) == 1, "固定组合且清怪后推进")
	for entry: Resource in wave.get("fixed_spawns"):
		var enemy: PackedScene = entry.get("enemy_scene")
		_check(enemy != null and int(entry.get("count")) > 0, "生成条目有效")
		for i: int in range(names.size()):
			if enemy.resource_path.ends_with(names[i]):
				actual[i] += int(entry.get("count"))
	_check(actual == counts, "敌人数量符合编排：%s" % [actual])
	_check(is_equal_approx(float(wave.get("next_wave_delay")), 2.0 if needs_delay else 0.0), "增援间隔2秒，末波不额外等待")


func _check_selection() -> void:
	var floor: Resource = _live_floor(FLOOR_PATH)
	var generator: Node = _generator(floor)
	for column: int in range(7):
		var room: Resource = (load("res://scripts/map/room.gd") as GDScript).new()
		room.row = column
		room.type = 5 if column == 6 else 6
		var battle: Resource = generator.call("_get_battle_for_room", room)
		_check(battle == floor.column_battle_pools[column].pool[0], "按路线列选择正确战斗，不依赖纵向槽位")
	var room: Resource = (load("res://scripts/map/room.gd") as GDScript).new()
	room.row = 0
	var original: Resource = floor.column_battle_pools[0]
	floor.column_battle_pools[0] = null
	_check(generator.call("_get_battle_for_room", room) != null, "空列池回退总池")
	floor.column_battle_pools[0] = _live_pool(original)
	floor.column_battle_pools[0].pool.clear()
	generator.call("_setup_battle_pools")
	_check(generator.call("_get_battle_for_room", room) != null, "无对应tier或空池回退总池")
	floor.battle_pool = null
	floor.column_battle_pools[0] = original
	_check(generator.call("_get_battle_for_room", room) != null, "仅配置列池也可工作")
	_check(floor.get_column_battle_pool(-1) == null and floor.get_column_battle_pool(99) == null, "列索引越界安全回退")
	_check(generator.call("_get_battle_for_room", null) == null, "空房间安全返回")
	generator.free()


func _check_reproducibility() -> void:
	var generator: Node = _generator(_live_floor(FLOOR_PATH))
	local_rng.call("start_new_run", 654321)
	var first: Array[Array] = generator.call("generate_map")
	var before: String = _map_digest(first)
	local_rng.call("start_new_run", 654321)
	var second: Array[Array] = generator.call("generate_map")
	_check(before == _map_digest(second), "同种子生成相同路线、事件类型与阶段战斗")
	_check(second.size() == 7, "生成完整七列路线")
	for column: Array in second:
		for room: Resource in column:
			_check(room.battle_stats != null, "每个事件房间都有后续战斗")
	_check_save_roundtrip(first)
	generator.free()


func _map_digest(columns: Array[Array]) -> String:
	var data: Array = []
	for column: Array in columns:
		for room: Resource in column:
			var next_keys: Array[String] = []
			for next: Resource in room.next_rooms:
				next_keys.append("%d:%d" % [next.row, next.column])
			data.append([room.row, room.column, room.type, str(room.position), room.battle_stats.resource_path, next_keys])
	return JSON.stringify(data)


func _check_first_floor_compatibility() -> void:
	var body: String = _function_source(GENERATOR_PATH, "_get_battle_for_room").strip_edges()
	var start: int = body.find("\t\tvar column_pool:")
	var end: int = body.find("\n\t\treturn active_pool.", start)
	var legacy: String = body.left(start) + body.substr(end + 1)
	var baseline_script: GDScript = _fixture(generator_source_code.replace(body, legacy))
	var floor: Resource = _live_floor("res://custom_resource/run_floor_01.tres")
	var current: Node = _generator(floor)
	var baseline: Node = baseline_script.new()
	baseline.set("local_rng", local_rng)
	baseline.set("floor_config", floor)
	var pool: Resource = _live_pool(load("res://first_battle_pool/grass_battle_pool.tres"))
	current.set("battle_stats_pool", pool)
	baseline.set("battle_stats_pool", pool)
	for seed_value: int in [654321, 123456, 710203]:
		local_rng.call("start_new_run", seed_value)
		var first: Array[Array] = current.call("generate_map")
		local_rng.call("start_new_run", seed_value)
		var old: Array[Array] = baseline.call("generate_map")
		_check(_map_digest(first) == _map_digest(old), "第一层未配置列池时同种子结果保持旧逻辑")
	current.free()
	baseline.free()


func _check_shared_pool_weights() -> void:
	var floor: Resource = _live_floor(FLOOR_PATH)
	var first: Resource = _live_pool(floor.column_battle_pools[0])
	var second: Resource = _live_pool(floor.column_battle_pools[1])
	first.pool.append(second.pool[0])
	first.call("setup")
	second.call("setup")
	var seen: Dictionary = {}
	local_rng.call("start_new_run", 654321)
	for i: int in range(64):
		var battle: Resource = first.call("get_random_battle_for_tier", 1)
		_check(battle != null, "共用战斗资源的其他池setup不会破坏抽取")
		if battle != null:
			seen[battle.resource_path] = true
	_check(seen.size() == 2, "共用资源时两种战斗均可按权重出现")


## 直接执行Map的序列化/恢复函数，全部数据只在内存中往返。
func _check_save_roundtrip(columns: Array[Array]) -> void:
	var source: String = "@tool\nextends RefCounted\nvar map_data: Array[Array] = []\n"
	for method: String in ["_serialize_map_data", "_deserialize_map_data", "_restore_room_connections", "_serialize_next_room_keys", "_serialize_room_key", "_room_lookup_key", "_load_resource_or_null"]:
		source += _function_source("res://scenes/map/map.gd", method) + "\n"
	var helper: RefCounted = _fixture(source).new()
	helper.set("map_data", columns)
	var saved: Array = helper.call("_serialize_map_data")
	var restored: Array[Array] = helper.call("_deserialize_map_data", saved)
	_check(_map_digest(restored) == _map_digest(columns), "读档按独立战斗路径恢复，不重新抽关卡")
	var old: Resource = load("res://first_battle_pool/frost_battle_pool.tres")
	var old_path: String = _live_pool(old).pool[0].resource_path
	var loaded: Resource = helper.call("_load_resource_or_null", old_path)
	_check(loaded != null and loaded.resource_path == old_path, "旧存档子资源路径仍可加载")


func _check_maps() -> void:
	for name: String in ["frost_open_01", "frost_cover_01", "frost_boss_arena_01"]:
		var packed: PackedScene = load("res://scenes/battlemap/templates/" + name + ".tscn")
		_check(packed != null, "地图继承场景可加载：" + name)
		if packed == null:
			continue
		var map_root: Node2D = packed.instantiate()
		_check(not map_root.is_inside_tree(), "地图离树检查，不运行游戏生命周期")
		_check(map_root.has_node("ObjectSpawnerFromTileMap"), "保留标签/地图物件入口")
		if name != "frost_boss_arena_01":
			_check((map_root.get_node("EffectLayer") as TileMapLayer).get_used_cells().is_empty(), "普通场清除预摆危险地形")
		else:
			_check(not _has_end_point(map_root), "Boss场无跳过战斗的结束点")
		_check_map_navigation(map_root, name == "frost_boss_arena_01")
		_check_frost_layers(map_root, name)
		map_root.free()
		_check_coop_frost_layers(packed)


func _check_frost_layers(map_root: Node2D, map_id: String) -> void:
	for layer_name: String in ["GroundLayer", "RoadLayer", "ObstacleLayer", "DecorationLayer"]:
		_check(map_root.get_node(layer_name).material is ShaderMaterial, "冰原独立材质：" + layer_name)
	var ice: TileMapLayer = map_root.get_node("FrostIceLayer") as TileMapLayer
	var counts: Dictionary = {"frost_open_01": 282, "frost_cover_01": 40, "frost_boss_arena_01": 31}
	_check(ice != null and ice.get_used_cells().size() == int(counts[map_id]), "模板有预铺冻地：" + map_id)
	if ice == null:
		return
	var valid: bool = ice.material is ShaderMaterial and not ice.collision_enabled
	for cell: Vector2i in ice.get_used_cells():
		var position: Vector2 = ice.to_global(ice.map_to_local(cell))
		var profile: Dictionary = map_root.call("get_terrain_motion_profile", position)
		valid = valid and profile.get("motion_id") == &"ice"
		valid = valid and map_root.call("is_world_position_walkable", position)
		valid = valid and not map_root.call("blocks_projectile", position)
	_check(valid, "预铺冻地可滑行、不挡路、不挡弹")
	for marker: Node2D in map_root.get_node("SpawnPoints").get_children():
		var cell: Vector2i = ice.local_to_map(ice.to_local(marker.position))
		_check(ice.get_cell_source_id(cell) == -1, "出生点没有被冻地覆盖：" + marker.name)


func _check_coop_frost_layers(packed: PackedScene) -> void:
	var source: String = FileAccess.get_file_as_string("res://scripts/hub/coop_departure_world.gd")
	# The detached fixture only extracts tiles; the real combat setup requires a CoopDepartureWorld.
	source = source.replace("\tcombat.setup(self)", "")
	var world: Node2D = Node2D.new()
	world.set_script(_fixture(source.replace("class_name CoopDepartureWorld", "@tool")))
	_check(world.call("build_map", packed, [], 1), "联机提取可显示的地图")
	var ice: TileMapLayer = world.get_node_or_null("FrostIceLayer") as TileMapLayer
	_check(ice != null and ice.material is ShaderMaterial and not ice.collision_enabled, "联机保留冰面材质与无碰撞配置")
	if ice != null and not ice.get_used_cells().is_empty():
		_check(world.call("is_on_frost_ice", ice.map_to_local(ice.get_used_cells().front())), "联机房主可识别预铺冰面")
	_check(world.get_node_or_null("FrostScenery") != null, "联机保留松树与冰封树")
	world.free()


func _check_map_navigation(map_root: Node2D, is_boss: bool) -> void:
	var saved_mask: Variant = map_root.get("playable_area_cells")
	var mask: PackedVector2Array = saved_mask if saved_mask is PackedVector2Array else PackedVector2Array()
	var ground_paths: Array[NodePath] = map_root.get("ground_layer_paths")
	var source: String = FileAccess.get_file_as_string(MAP_PATH).replace("class_name BattleMap", "@tool")
	map_root.set_script(_fixture(source))
	map_root.set("playable_area_cells", mask)
	map_root.set("ground_layer_paths", ground_paths)
	map_root.call("refresh_layer_cache")
	map_root.call("rebuild_navigation_grid")
	var spawn: Vector2 = map_root.get_node("SpawnPoints/PlayerSpawn").position
	_check(map_root.call("is_world_position_walkable", spawn), "玩家出生点可行走")
	for marker: Node2D in map_root.get_node("SpawnPoints").get_children():
		_check(map_root.call("is_world_position_walkable", marker.position), "出生点未落入墙体：" + marker.name)
		var path: PackedVector2Array = map_root.call("get_navigation_path", spawn, marker.position)
		_check(not path.is_empty(), "玩家可到达出生点：" + marker.name)
	if is_boss:
		for id: String in ["BossSpawn", "GuardSpawn1", "GuardSpawn2"]:
			var marker: Node2D = map_root.get_node("SpawnPoints/" + id)
			_check(map_root.call("is_world_position_in_playable_region", marker.position, 1), "Boss/护卫出生区有实体间隙")


func _has_end_point(node: Node) -> bool:
	if node.get_script() != null and node.get_script().resource_path.ends_with("battle_end_point.gd"):
		return true
	for child: Node in node.get_children():
		if _has_end_point(child):
			return true
	return false


## 执行真实波次推进与胜利判定，只将实际生成敌人的入口替换为记录器。
func _check_wave_progression() -> void:
	var source: String = "@tool\nextends EnemySpawner\nvar started: int = -1\n"
	for method: String in ["_get_current_wave_data", "_process_next_wave", "_try_finish_battle"]:
		source += _function_source("res://scripts/entity/enemy_spawner.gd", method) + "\n"
	source += "func _start_wave(index: int) -> void:\n\tstarted = index\n\tcurrent_wave_index = index\n\tnext_wave_timer = 0.0\n"
	var stats_source: String = "@tool\nextends BattleStats\n"
	for method: String in ["get_wave_count", "get_wave_data"]:
		stats_source += _function_source("res://custom_resource/battle_stats.gd", method) + "\n"
	var stats_script: GDScript = _fixture(stats_source)
	for id: String in ["01_first_contact", "02_cover_crossfire", "03_shell_front", "04_alternating_hunt", "05_mixed_flank", "06_final_trial"]:
		var resource: Resource = load("res://first_battle_pool/frost_" + id + ".tres")
		var stats: Resource = stats_script.new()
		stats.waves.assign(resource.get("waves"))
		_check_wave_timing(_fixture(source), stats)


func _check_wave_timing(script: GDScript, stats: Resource) -> void:
	var spawner: Node = script.new()
	spawner.battle_stats = stats
	spawner.current_wave_index = 0
	spawner.current_wave_spawned = 3
	spawner.current_wave_total_to_spawn = 3
	var enemy: Node = (load("res://scripts/entity/enemy.gd") as GDScript).new()
	for index: int in range(stats.waves.size() - 1):
		var started: int = -1 if index == 0 else index
		spawner.active_enemies.append(enemy)
		spawner.call("_process_next_wave", 10.0)
		_check(spawner.get("started") == started, "前波未清完不生成增援")
		spawner.active_enemies.clear()
		spawner.call("_try_finish_battle")
		_check(not spawner.battle_finished, "非末波清完不会提前胜利")
		spawner.call("_process_next_wave", 1.9)
		_check(spawner.get("started") == started, "清完后仍等待2秒")
		spawner.call("_process_next_wave", 0.2)
		_check(spawner.get("started") == index + 1, "2秒后进入下一波")
	spawner.current_wave_spawned = 0
	spawner.call("_try_finish_battle")
	_check(not spawner.battle_finished, "末波未生成完成不能胜利")
	spawner.current_wave_spawned = 3
	spawner.active_enemies.append(enemy)
	spawner.call("_try_finish_battle")
	_check(not spawner.battle_finished, "末波仍有敌人不能胜利")
	spawner.active_enemies.clear()
	spawner.call("_try_finish_battle")
	_check(spawner.battle_finished, "末波生成完并清空后胜利")
	enemy.free()
	spawner.free()


func _check_coop_wave_timing(battle: Resource, expected_waves: Array) -> void:
	var schedule: RefCounted = (load("res://scripts/hub/coop_wave_schedule.gd") as GDScript).new()
	if not schedule.call("configure", battle, 654321):
		_check(false, "联机可以加载相同的编排")
		return
	_check(schedule.waves.size() == expected_waves.size(), "联机波次数与单人一致")
	var total := 0
	for index: int in range(expected_waves.size()):
		var counts: Array = expected_waves[index]
		var expected_count: int = int(counts[0]) + int(counts[1]) + int(counts[2])
		total += expected_count
		_check(schedule.call("advance", 0.016, 0).size() == expected_count, "联机每波完整生成")
		if index == expected_waves.size() - 1:
			break
		_check(schedule.call("advance", 10.0, 1).is_empty() and schedule.wave_index == index, "联机前波有敌时不会推进")
		_check(schedule.call("advance", 1.9, 0).is_empty() and schedule.wave_index == index, "联机也有清怪后的缓冲时间")
		schedule.call("advance", 0.2, 0)
		_check(schedule.wave_index == index + 1, "联机等待后开始下一波")
	schedule.call("advance", 0.016, 0)
	_check(schedule.finished and schedule.emitted == total, "联机完整生成全部敌人后结束计划")


func _function_source(path: String, method: String) -> String:
	var source: String = FileAccess.get_file_as_string(path)
	var start: int = source.find("func " + method + "(")
	_check(start >= 0, "生产函数存在：" + method)
	var end: int = source.find("\nfunc ", start + 1)
	return source.substr(start, end - start if end >= 0 else -1).strip_edges() + "\n"


func _fixture(source: String) -> GDScript:
	var script: GDScript = GDScript.new()
	script.source_code = source
	_check(script.reload() == OK, "隔离脚本解析")
	return script


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[失败] " + message)
