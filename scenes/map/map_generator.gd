class_name MapGenerator
extends Node

const X_DIST := 320.0
const Y_DIST := 210.0
const PLACEMENT_RANDOMNESS := 18.0
const FLOORS := 6
const MIN_ROOMS_PER_FLOOR := 2
const MAX_ROOMS_PER_FLOOR := 4
const PATH_MAX_CONNECTIONS := 2

const EVENT_ROOM_WEIGHT := 5.0
const SHOP_ROOM_WEIGHT := 2.5
const CAMPFIRE_ROOM_WEIGHT := 4.0
const TREASURE_ROOM_WEIGHT := 3.0

const GENERIC_EVENT_SCENE := preload("res://event_room/event_room.tscn")
const CAMPFIRE_EVENT_SCENE := preload("res://event_room/campfire_room.tscn")
const TREASURE_EVENT_SCENE := preload("res://event_room/treasure_room.tscn")
const SHOP_EVENT_SCENE := preload("res://event_room/shop_chosen_room.tscn")

@export var battle_stats_pool: BattleStatsPool
@export var event_room_pool: EventRoomPool

var random_room_type_weights := {
	Room.Type.CAMPFIRE: 0.0,
	Room.Type.SHOP: 0.0,
	Room.Type.EVENT: 0.0,
	Room.Type.TREASURE: 0.0,
}
var random_room_type_total_weight := 0.0
var map_data: Array[Array] = []
var floor_config: RunFloorConfig
## 联机路线只注入独立随机流，不推进单人RunRng，也不抽取尚未适配的事件。
var route_random: RandomNumberGenerator


func generate_combat_route(random: RandomNumberGenerator) -> Array[Array]:
	route_random = random
	map_data = _generate_initial_grid()
	_connect_columns()
	for rooms: Array in map_data:
		for room: Room in rooms: room.type = Room.Type.MONSTER
	return map_data


func _range(from: float, to: float) -> float:
	return route_random.randf_range(from, to) if route_random != null else RunRng.randf_range(from, to)


func _unit_roll() -> float:
	return route_random.randf() if route_random != null else RunRng.randf()


func configure_floor(config: RunFloorConfig) -> void:
	floor_config = config


func _get_column_count() -> int:
	return maxi(floor_config.column_count, 2) if floor_config != null else FLOORS


func _get_battle_pool() -> BattleStatsPool:
	if floor_config != null and floor_config.battle_pool != null:
		return floor_config.battle_pool
	return battle_stats_pool


func generate_map() -> Array[Array]:
	map_data = _generate_initial_grid()
	_connect_columns()

	_setup_battle_pools()

	_setup_random_room_weights()
	_setup_room_types()
	return map_data


## 总池与列池都只准备一次；setup不消耗随机数，不改变旧楼层的抽取顺序。
func _setup_battle_pools() -> void:
	var pools: Array[BattleStatsPool] = []
	var active_pool: BattleStatsPool = _get_battle_pool()
	if active_pool != null:
		pools.append(active_pool)
	if floor_config != null:
		for pool: BattleStatsPool in floor_config.column_battle_pools:
			if pool != null and not pools.has(pool):
				pools.append(pool)
	for pool: BattleStatsPool in pools:
		pool.setup()


func _generate_initial_grid() -> Array[Array]:
	var result: Array[Array] = []

	for floor_index in range(_get_column_count()):
		var rooms_in_floor: Array[Room] = []
		var vertical_slots := _get_random_vertical_slots()

		for slot_index in vertical_slots:
			var room := Room.new()
			var centered_y := (float(slot_index) - 1.5) * Y_DIST
			var offset := Vector2(
				_range(-PLACEMENT_RANDOMNESS, PLACEMENT_RANDOMNESS),
				_range(-PLACEMENT_RANDOMNESS, PLACEMENT_RANDOMNESS)
			)
			room.position = Vector2(floor_index * X_DIST, centered_y) + offset
			room.row = floor_index
			room.column = slot_index
			room.next_rooms = []
			rooms_in_floor.append(room)

		rooms_in_floor.sort_custom(func(a: Room, b: Room): return a.column < b.column)
		result.append(rooms_in_floor)

	return result


func _get_random_vertical_slots() -> Array[int]:
	var slot_pool := [0, 1, 2, 3]
	if route_random == null: RunRng.shuffle_array(slot_pool)
	else:
		for index: int in range(slot_pool.size() - 1, 0, -1):
			var target: int = route_random.randi_range(0, index)
			var previous: int = slot_pool[index]
			slot_pool[index] = slot_pool[target]
			slot_pool[target] = previous

	var room_count: int = route_random.randi_range(MIN_ROOMS_PER_FLOOR, MAX_ROOMS_PER_FLOOR) if route_random != null else RunRng.randi_range(MIN_ROOMS_PER_FLOOR, MAX_ROOMS_PER_FLOOR)
	var selected: Array[int] = []
	for slot_index in range(room_count):
		selected.append(int(slot_pool[slot_index]))
	selected.sort()
	return selected


func _connect_columns() -> void:
	for floor_index in range(_get_column_count() - 1):
		var current_floor: Array[Room] = map_data[floor_index]
		var next_floor: Array[Room] = map_data[floor_index + 1]

		for room in current_floor:
			var candidates := next_floor.duplicate()
			candidates.sort_custom(func(a: Room, b: Room): return abs(a.column - room.column) < abs(b.column - room.column))

			var connection_count = min(PATH_MAX_CONNECTIONS, candidates.size())
			if connection_count > 1 and _unit_roll() < 0.45:
				connection_count = 2
			else:
				connection_count = 1

			for candidate_index in range(connection_count):
				var next_room = candidates[candidate_index]
				_try_add_non_crossing_connection(room, next_room, current_floor)

			# 如果候选边都因为防交叉被跳过，至少补一条最近的不交叉连线。
			if room.next_rooms.is_empty():
				_connect_to_nearest_non_crossing_room(room, candidates, current_floor)

		_ensure_each_room_has_parent(floor_index)


func _ensure_each_room_has_parent(floor_index: int) -> void:
	var current_floor: Array[Room] = map_data[floor_index]
	var next_floor: Array[Room] = map_data[floor_index + 1]

	for next_room in next_floor:
		if _room_has_parent(next_room):
			continue

		var parents := current_floor.duplicate()
		parents.sort_custom(func(a: Room, b: Room): return abs(a.column - next_room.column) < abs(b.column - next_room.column))
		for parent in parents:
			if _try_add_non_crossing_connection(parent, next_room, current_floor):
				break
		if not _room_has_parent(next_room):
			_replace_crossing_connections_and_add(parents[0], next_room, current_floor)


func _connect_to_nearest_non_crossing_room(room: Room, candidates: Array, current_floor: Array[Room]) -> void:
	for candidate in candidates:
		if _try_add_non_crossing_connection(room, candidate, current_floor):
			return


# 添加连线的唯一入口：先检查是否会和同一段列间已有连线交叉，再真正写入 next_rooms。
func _try_add_non_crossing_connection(from_room: Room, to_room: Room, current_floor: Array[Room]) -> bool:
	if from_room == null or to_room == null:
		return false
	if from_room.next_rooms.has(to_room):
		return true
	if _would_connection_cross(from_room, to_room, current_floor):
		return false

	from_room.next_rooms.append(to_room)
	return true


# 判断 from_room -> to_room 是否会造成“上方房间连到下方、下方房间连到上方”的交叉线。
func _would_connection_cross(from_room: Room, to_room: Room, current_floor: Array[Room]) -> bool:
	for other_from in current_floor:
		if other_from == null or other_from == from_room:
			continue

		for other_to in other_from.next_rooms:
			if other_to == null or other_to == to_room:
				continue
			if _is_crossing_connection(from_room, to_room, other_from, other_to):
				return true

	return false


# 极少数情况下，为了保证下一列房间至少有一个父节点，会移除冲突边后再补上必需连线。
func _replace_crossing_connections_and_add(from_room: Room, to_room: Room, current_floor: Array[Room]) -> void:
	if from_room == null or to_room == null:
		return

	for other_from in current_floor:
		if other_from == null or other_from == from_room:
			continue

		for index in range(other_from.next_rooms.size() - 1, -1, -1):
			var other_to := other_from.next_rooms[index]
			if other_to != null and _is_crossing_connection(from_room, to_room, other_from, other_to):
				other_from.next_rooms.remove_at(index)

	if not from_room.next_rooms.has(to_room):
		from_room.next_rooms.append(to_room)


func _is_crossing_connection(a_from: Room, a_to: Room, b_from: Room, b_to: Room) -> bool:
	var from_delta := a_from.column - b_from.column
	var to_delta := a_to.column - b_to.column
	return from_delta * to_delta < 0


func _room_has_parent(room: Room) -> bool:
	if room.row <= 0:
		return false

	for parent_room in map_data[room.row - 1]:
		if parent_room.next_rooms.has(room):
			return true

	return false


func _setup_random_room_weights() -> void:
	random_room_type_weights[Room.Type.CAMPFIRE] = CAMPFIRE_ROOM_WEIGHT
	random_room_type_weights[Room.Type.SHOP] = random_room_type_weights[Room.Type.CAMPFIRE] + SHOP_ROOM_WEIGHT
	random_room_type_weights[Room.Type.EVENT] = random_room_type_weights[Room.Type.SHOP] + EVENT_ROOM_WEIGHT
	random_room_type_weights[Room.Type.TREASURE] = random_room_type_weights[Room.Type.EVENT] + TREASURE_ROOM_WEIGHT
	random_room_type_total_weight = random_room_type_weights[Room.Type.TREASURE]


func _setup_room_types() -> void:
	for floor_index in range(_get_column_count()):
		for room in map_data[floor_index]:
			if floor_index == 0:
				room.type = Room.Type.EVENT
			elif floor_index == _get_column_count() - 1:
				room.type = Room.Type.BOSS
			else:
				room.type = _get_random_room_type_by_weight()

			room.battle_stats = _get_battle_for_room(room)
			room.event_scene = _get_event_scene_for_room(room)


func _get_battle_for_room(room: Room) -> BattleStats:
	if room == null:
		return null
	var active_pool: BattleStatsPool = _get_battle_pool()
	if floor_config != null:
		var configured_tier: int = floor_config.get_battle_tier(room.row, room.type == Room.Type.BOSS)
		var column_pool: BattleStatsPool = floor_config.get_column_battle_pool(room.row)
		if column_pool != null:
			var battle: BattleStats = column_pool.get_random_battle_for_tier(configured_tier)
			if battle != null:
				return battle
		return active_pool.get_random_battle_for_tier(configured_tier) if active_pool != null else null
	if active_pool == null:
		return null

	if room.type == Room.Type.BOSS:
		return active_pool.get_random_battle_for_tier(3)

	var tier := 0
	if room.row >= 4:
		tier = 2
	elif room.row >= 2:
		tier = 1

	return active_pool.get_random_battle_for_tier(tier)


func _get_event_scene_for_room(room: Room) -> PackedScene:
	match room.type:
		Room.Type.CAMPFIRE:
			return CAMPFIRE_EVENT_SCENE
		Room.Type.TREASURE:
			return TREASURE_EVENT_SCENE
		Room.Type.SHOP:
			return SHOP_EVENT_SCENE
		Room.Type.EVENT:
			if event_room_pool != null:
				var random_event := event_room_pool.get_random()
				if random_event != null:
					return random_event
		Room.Type.BOSS:
			return CAMPFIRE_EVENT_SCENE

	return GENERIC_EVENT_SCENE


func _get_random_room_type_by_weight() -> Room.Type:
	var roll := RunRng.randf_range(0.0, random_room_type_total_weight)

	for type: Room.Type in random_room_type_weights:
		if random_room_type_weights[type] > roll:
			return type

	return Room.Type.EVENT
