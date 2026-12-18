## 提取既有模板的静态图层，不运行地图生成、单人掉落或其他单人战斗逻辑。
class_name CoopDepartureWorld
extends Node2D

const AVATAR: PackedScene = preload("res://scenes/hub/coop_map_player.tscn")
const VISUAL_LAYERS: Array[String] = ["GroundLayer", "RoadLayer", "FrostIceLayer", "ObstacleLayer", "DecorationLayer"]
var avatars: Dictionary = {}
var session: CoopLobbySession
var snapshot_elapsed: float = 0.0
var map_ready: bool = false
var map_bounds: Rect2
var playable_cells: Dictionary = {}
var frost_ice_layer: TileMapLayer
var combat: CoopCombatController


func bind_session(value: CoopLobbySession) -> void:
	session = value
	session.map_motion_changed.connect(_apply_motion)


func build_map(scene: PackedScene, members: Array, local_id: int) -> bool:
	var template: Node = scene.instantiate()
	if template == null:
		return false
	var spawn_marker: Node2D = template.get_node_or_null("SpawnPoints/PlayerSpawn") as Node2D
	var spawn: Vector2 = spawn_marker.position if spawn_marker != null else Vector2.ZERO
	var mask: Variant = template.get("playable_area_cells")
	if mask is PackedVector2Array:
		for cell: Vector2 in mask:
			playable_cells[Vector2i(cell)] = true
	var ground_found: bool = _extract_layers(template)
	_extract_boundary(template)
	var scenery: Node2D = template.get_node_or_null("FrostScenery") as Node2D
	if scenery != null:
		template.remove_child(scenery)
		_clear_scene_ownership(scenery)
		add_child(scenery)
	var points: Node = template.get_node_or_null("SpawnPoints")
	if points != null:
		template.remove_child(points)
		_clear_scene_ownership(points)
		add_child(points)
	template.free()
	if not ground_found:
		return false
	y_sort_enabled = true
	return _build_members(members, local_id, spawn)


func _extract_layers(template: Node) -> bool:
	var ground_found: bool = false
	for layer_name: String in VISUAL_LAYERS:
		var layer: TileMapLayer = template.get_node_or_null(NodePath(layer_name)) as TileMapLayer
		if layer == null:
			continue
		ground_found = ground_found or layer_name == "GroundLayer"
		template.remove_child(layer)
		layer.owner = null
		layer.set_script(null)
		layer.collision_enabled = layer_name == "ObstacleLayer"
		layer.navigation_enabled = false
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		layer.y_sort_enabled = layer_name == "ObstacleLayer" or layer_name == "DecorationLayer"
		add_child(layer)
		if layer_name == "FrostIceLayer":
			frost_ice_layer = layer
		if is_inside_tree() and layer.collision_enabled:
			layer.update_internals()
	return ground_found


func _extract_boundary(template: Node) -> void:
	var ground: TileMapLayer = get_node_or_null("GroundLayer") as TileMapLayer
	if ground == null or ground.tile_set == null:
		return
	# 原模板无独立围栏时只补地图外侧的物理保险边界，不添加几何美术、不替代原墙体。
	var used: Rect2i = ground.get_used_rect()
	var cell: Vector2 = Vector2(ground.tile_set.tile_size)
	var bounds: Rect2 = ground.transform * Rect2(ground.map_to_local(used.position) - cell * 0.5, Vector2(used.size) * cell)
	map_bounds = bounds
	var authored: Node2D = template.get_node_or_null("GeneratedBoundary") as Node2D
	if authored != null:
		template.remove_child(authored)
		_clear_scene_ownership(authored)
		add_child(authored)
		return
	var wall: StaticBody2D = StaticBody2D.new()
	wall.name = "MapBoundary"
	wall.collision_layer = 1
	wall.collision_mask = 0
	add_child(wall)
	_add_wall(wall, Vector2(bounds.position.x - 8, bounds.get_center().y), Vector2(16, bounds.size.y + 32))
	_add_wall(wall, Vector2(bounds.end.x + 8, bounds.get_center().y), Vector2(16, bounds.size.y + 32))
	_add_wall(wall, Vector2(bounds.get_center().x, bounds.position.y - 8), Vector2(bounds.size.x, 16))
	_add_wall(wall, Vector2(bounds.get_center().x, bounds.end.y + 8), Vector2(bounds.size.x, 16))


func _clear_scene_ownership(node: Node) -> void:
	node.owner = null
	node.set_script(null)
	for child: Node in node.get_children():
		_clear_scene_ownership(child)


func _add_wall(body: StaticBody2D, center: Vector2, size: Vector2) -> void:
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = size
	collider.shape = shape
	collider.position = center
	body.add_child(collider)


func _build_members(members: Array, local_id: int, spawn: Vector2) -> bool:
	for index: int in range(members.size()):
		var entry: Dictionary = members[index].duplicate(true)
		var character: Character = CoopLobbyRules.get_character(str(entry["character_id"])) as Character
		if character == null or character.visual_data == null or character.visual_data.sprite_frames == null:
			return false
		# 两列排列，后两位不会沿单方向远离出生区域。
		entry["position"] = spawn + Vector2(float(index % 2) * 32.0 - 16.0, floorf(float(index) / 2.0) * 32.0)
		var avatar: CoopMapPlayer = AVATAR.instantiate() as CoopMapPlayer
		avatar.name = "TestPlayer_%d" % int(entry["peer_id"])
		add_child(avatar)
		avatar.configure(entry, int(entry["peer_id"]) == local_id, session != null and session.mode == CoopLobbySession.Mode.HOSTING)
		avatars[int(entry["peer_id"])] = avatar
	return true


## 瓦片物理体同步后再寻找安全出生点；两端顺序与候选位置一致，不使用随机数。
func finish_loading() -> bool:
	var reserved: Array[Vector2] = []
	for actor: CoopMapPlayer in avatars.values():
		var spawn: Variant = _find_spawn(actor, actor.position, reserved)
		if not spawn is Vector2:
			return false
		actor.reset_pose(spawn)
		reserved.append(spawn)
	map_ready = true
	combat = CoopCombatController.new()
	add_child(combat)
	combat.setup(self)
	return true


func _find_spawn(actor: CoopMapPlayer, anchor: Vector2, reserved: Array[Vector2]) -> Variant:
	for ring: int in range(5):
		for y: int in range(-ring, ring + 1):
			for x: int in range(-ring, ring + 1):
				if ring > 0 and absi(x) != ring and absi(y) != ring:
					continue
				var candidate: Vector2 = anchor + Vector2(x, y) * 16.0
				if _spawn_is_clear(actor, candidate, reserved):
					return candidate
	return null


func _spawn_is_clear(actor: CoopMapPlayer, candidate: Vector2, reserved: Array[Vector2]) -> bool:
	if not _spawn_is_on_ground(candidate):
		return false
	for previous: Vector2 in reserved:
		if previous.distance_squared_to(candidate) < 144.0:
			return false
	var collider: CollisionShape2D = actor.get_node("BodyCollisionShape2D") as CollisionShape2D
	var from: Transform2D = actor.global_transform
	from.origin = to_global(candidate)
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = collider.shape
	query.transform = from * collider.transform
	query.collision_mask = 1
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.margin = 0.05
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _spawn_is_on_ground(candidate: Vector2) -> bool:
	if not map_bounds.has_point(candidate):
		return false
	var ground: TileMapLayer = get_node("GroundLayer") as TileMapLayer
	var cell: Vector2i = ground.local_to_map(ground.to_local(to_global(candidate)))
	return ground.get_cell_source_id(cell) >= 0 and (playable_cells.is_empty() or playable_cells.has(cell))


func _physics_process(delta: float) -> void:
	if not map_ready or session == null or session.mode != CoopLobbySession.Mode.HOSTING or session.departure.phase != CoopDepartureState.Phase.ACTIVE:
		return
	if combat != null and (combat.intro_left > 0.0 or not combat.state.result.is_empty()):
		return
	for id: int in avatars.keys():
		var actor: CoopMapPlayer = avatars[id] as CoopMapPlayer
		if combat != null and bool(combat.state.presentation(id).get("blocks_movement", false)):
			actor.velocity = Vector2.ZERO
			continue
		actor.step_authority(session.map_motion.get_direction(id, Time.get_ticks_msec()), delta, is_on_frost_ice(actor.global_position))
	snapshot_elapsed += delta
	if snapshot_elapsed < CoopLobbyRules.SYNC_SECONDS:
		return
	snapshot_elapsed = 0.0
	var entries: Array = []
	for actor: CoopMapPlayer in avatars.values():
		entries.append(actor.motion_snapshot())
	session.publish_map_motion(entries)


func is_on_frost_ice(world_position: Vector2) -> bool:
	if not is_instance_valid(frost_ice_layer):
		return false
	var cell: Vector2i = frost_ice_layer.local_to_map(frost_ice_layer.to_local(world_position))
	return frost_ice_layer.get_cell_source_id(cell) >= 0


func _apply_motion(entries: Array) -> void:
	if not map_ready or session == null or session.mode != CoopLobbySession.Mode.CONNECTED:
		return
	for entry: Dictionary in entries:
		var id: int = int(entry["peer_id"])
		if avatars.has(id):
			(avatars[id] as CoopMapPlayer).apply_authority_pose(entry)


func _exit_tree() -> void:
	if is_instance_valid(session) and session.map_motion_changed.is_connected(_apply_motion):
		session.map_motion_changed.disconnect(_apply_motion)
