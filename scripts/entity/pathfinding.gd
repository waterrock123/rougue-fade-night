class_name Pathfinding
extends Node2D

@export_group("避让")
@export var neigbour_check_radius: float = 30.0
@export var separation_force: float = 300.0

@export_group("地图寻路")
## 优先使用地图路线；地图存在但不可达时等待重规划，不再退回撞墙式直线追击。
@export var use_battle_map_navigation: bool = true
## 细网格的到点误差上限为2.5像素；已跨过的路径点另按实际移动线段判断。
@export var path_point_arrive_distance: float = 2.5
## 路径按代理缓存；用实例ID错峰，不消耗局内种子的随机数。
@export var repath_interval: float = 0.45
@export var repath_stagger: float = 0.15
@export var failed_repath_interval: float = 0.9
@export var target_repath_distance: float = 24.0
## 读取直属BodyCollisionShape2D的中心与尺寸，不读取受击Area。
@export var respect_body_size: bool = true
@export var body_clearance_margin: float = 0.25
## 邻居与局部物理探测限频；真正移动仍由CharacterBody2D碰撞处理。
@export var neighbour_refresh_interval: float = 0.15
@export var steering_probe_interval: float = 0.1
@export var steering_probe_distance: float = 12.0

@export_group("卡住恢复")
## 开启后，如果一段时间内想移动但几乎没有位移，会临时向侧面偏转脱困。
@export var stuck_detection_enabled: bool = true
@export var stuck_check_interval: float = 0.35
@export var stuck_min_progress: float = 3.0
@export var stuck_recovery_duration: float = 0.65
@export var stuck_steer_angle_degrees: float = 65.0
## 卡住恢复期间降低分离力，避免敌人之间的推挤把自己继续顶在墙角。
@export_range(0.0, 1.0, 0.05) var stuck_separation_multiplier: float = 0.35

var battle_map_cache: BattleMap
var stuck_check_timer: float = 0.0
var stuck_recovery_timer: float = 0.0
var last_progress_position: Vector2 = Vector2.ZERO
var cached_path: PackedVector2Array = PackedVector2Array()
var path_index: int = 0
var path_revision: int = -1
var path_map_id: int = 0
var path_target: Vector2 = Vector2.INF
var repath_timer: float = 0.0
var minimum_repath_timer: float = 0.0
var stagger_seconds: float = 0.0
var body_center_offset: Vector2 = Vector2.ZERO
var body_half_extents: Vector2 = Vector2.ZERO
var neighbour_timer: float = 0.0
var cached_separation: Vector2 = Vector2.ZERO
var probe_timer: float = 0.0
var probe_input: Vector2 = Vector2.ZERO
var probe_result: Vector2 = Vector2.ZERO
var recovery_direction: Vector2 = Vector2.ZERO
var previous_route_position: Vector2 = Vector2.INF


func _ready() -> void:
	last_progress_position = _get_owner_position()
	stagger_seconds = float(get_instance_id() % 17) / 17.0 * maxf(repath_stagger, 0.0)
	repath_timer = stagger_seconds
	neighbour_timer = stagger_seconds
	_refresh_body_geometry()


func find_path(target_pos: Vector2) -> Vector2:
	var delta: float = maxf(get_process_delta_time(), 0.0)
	repath_timer -= delta
	minimum_repath_timer = maxf(minimum_repath_timer - delta, 0.0)
	neighbour_timer -= delta
	probe_timer -= delta
	var base_vector: Vector2 = _get_navigation_vector(target_pos)
	_update_stuck_state(base_vector)
	if base_vector.is_zero_approx():
		return Vector2.ZERO
	if neighbour_timer <= 0.0:
		cached_separation = separation(_collect_neighbours())
		neighbour_timer = maxf(neighbour_refresh_interval, 0.05) + stagger_seconds * 0.25
	var separation_scale: float = stuck_separation_multiplier if stuck_recovery_timer > 0.0 else 1.0
	# 分离力只作微调，不能把路线方向完全推反，更不能把身体推向墙里。
	var avoidance: Vector2 = (cached_separation * separation_force * separation_scale).limit_length(base_vector.length() * 0.4)
	return _apply_stuck_recovery(base_vector + avoidance)


func _get_navigation_vector(target_pos: Vector2) -> Vector2:
	if not use_battle_map_navigation:
		return target_pos - _get_owner_position()
	var battle_map: BattleMap = _get_battle_map()
	if battle_map == null:
		return target_pos - _get_owner_position()
	if path_revision != battle_map.navigation_revision or path_map_id != battle_map.get_instance_id():
		cached_path.clear()
		path_index = 0
		path_revision = battle_map.navigation_revision
		path_map_id = battle_map.get_instance_id()
		repath_timer = minf(repath_timer, stagger_seconds)
		probe_timer = 0.0
	if minimum_repath_timer <= 0.0 and target_pos.distance_squared_to(path_target) > target_repath_distance * target_repath_distance:
		repath_timer = minf(repath_timer, stagger_seconds)
	if repath_timer <= 0.0 and minimum_repath_timer <= 0.0:
		_refresh_route(battle_map, target_pos)
	var position: Vector2 = _get_owner_position() + body_center_offset
	_advance_path(position)
	if path_index >= cached_path.size():
		return Vector2.ZERO
	return cached_path[path_index] - position


func _advance_path(position: Vector2) -> void:
	var arrive: float = clampf(path_point_arrive_distance, 0.5, 2.5)
	var can_check_passed: bool = previous_route_position.is_finite() and position.distance_squared_to(previous_route_position) <= 4096.0
	while path_index < cached_path.size():
		var point: Vector2 = cached_path[path_index]
		var reached: bool = position.distance_to(point) <= arrive
		if not reached and can_check_passed:
			var closest: Vector2 = Geometry2D.get_closest_point_to_segment(point, previous_route_position, position)
			reached = closest.distance_to(point) <= arrive
		if not reached:
			break
		path_index += 1
	previous_route_position = position


func _refresh_route(battle_map: BattleMap, target_pos: Vector2) -> void:
	_refresh_body_geometry()
	var position: Vector2 = _get_owner_position() + body_center_offset
	previous_route_position = position
	cached_path = battle_map.get_agent_navigation_path(position, target_pos + body_center_offset, body_half_extents)
	path_index = _initial_path_index(position)
	path_target = target_pos
	path_revision = battle_map.navigation_revision
	repath_timer = maxf(repath_interval if not cached_path.is_empty() else failed_repath_interval, 0.15) + stagger_seconds
	minimum_repath_timer = 0.12 + stagger_seconds * 0.5


func _initial_path_index(position: Vector2) -> int:
	# 重规划时身体通常已离开格心；下一段确实可扫过才跳过起点，避免周期性倒走。
	if cached_path.size() < 2 or position.distance_to(cached_path[0]) > 6.0:
		return 0
	var body: CharacterBody2D = get_parent() as CharacterBody2D
	var step: Vector2 = cached_path[1] - position
	if body != null and not _can_step(body, step.normalized(), step.length()):
		return 0
	return 1


func _refresh_body_geometry() -> void:
	var body: Node2D = get_parent() as Node2D
	if body == null or not respect_body_size:
		body_center_offset = Vector2.ZERO
		body_half_extents = Vector2.ZERO
		return
	var bounds: Rect2 = NavigationBodyGeometry.get_world_bounds(body)
	body_center_offset = bounds.get_center() - body.global_position
	body_half_extents = bounds.size * 0.5 + Vector2.ONE * maxf(body_clearance_margin, 0.0)


func _collect_neighbours() -> Array[Enemy]:
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = neigbour_check_radius
	
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.collision_mask = 2
	query.transform.origin = _get_owner_position() + body_center_offset
	
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var results: Array[Dictionary] = space_state.intersect_shape(query)
	
	var neigbours: Array[Enemy] = []
	for result: Dictionary in results:
		var collider: Object = result.get("collider")
		if not (collider is Node):
			continue

		var parent: Node = collider as Node
		if not parent is Enemy:
			parent = parent.get_parent()
		if parent is Enemy and parent != self.get_parent():
			neigbours.push_back(parent)

	return neigbours


func separation(neigbours: Array[Enemy]) -> Vector2:
	var seperation_vector: Vector2 = Vector2.ZERO
	for neigbour: Enemy in neigbours:
		if not is_instance_valid(neigbour) or neigbour.is_dead:
			continue
		var to_me: Vector2 = self.global_position - neigbour.global_position
		var distance: float = to_me.length()
	
		if distance > 0.0:
			seperation_vector += to_me.normalized() / distance
			
	
	return seperation_vector


func _update_stuck_state(desired_vector: Vector2) -> void:
	if not stuck_detection_enabled:
		return

	var delta: float = get_process_delta_time()
	stuck_recovery_timer = max(stuck_recovery_timer - delta, 0.0)
	if desired_vector.length_squared() <= 1.0:
		last_progress_position = _get_owner_position()
		stuck_check_timer = stuck_check_interval
		return

	stuck_check_timer -= delta
	if stuck_check_timer > 0.0:
		return

	var current_position: Vector2 = _get_owner_position()
	var progress: float = current_position.distance_to(last_progress_position)
	last_progress_position = current_position
	stuck_check_timer = max(stuck_check_interval, 0.05)

	if progress >= stuck_min_progress:
		return

	# 卡住后作废旧路线；保留一次选定的脱困方向，避免每次检测都左右反转。
	cached_path.clear()
	path_index = 0
	repath_timer = minf(repath_timer, stagger_seconds)
	probe_timer = 0.0
	if stuck_recovery_timer <= 0.0:
		recovery_direction = Vector2.ZERO
	stuck_recovery_timer = max(stuck_recovery_duration, 0.0)


func _apply_stuck_recovery(base_vector: Vector2) -> Vector2:
	var body: CharacterBody2D = get_parent() as CharacterBody2D
	if body == null or base_vector.is_zero_approx():
		return base_vector
	var desired: Vector2 = base_vector.normalized()
	if probe_timer > 0.0 and desired.dot(probe_input) > 0.98:
		return probe_result * base_vector.length()
	probe_timer = maxf(steering_probe_interval, 0.03)
	probe_input = desired
	var distance: float = minf(maxf(steering_probe_distance, 1.0), base_vector.length())
	if stuck_recovery_timer > 0.0 and not recovery_direction.is_zero_approx() and _can_step(body, recovery_direction, distance):
		probe_result = recovery_direction
	elif _can_step(body, desired, distance):
		probe_result = desired
	else:
		probe_result = _find_open_direction(body, desired, distance)
		if stuck_recovery_timer > 0.0:
			recovery_direction = probe_result
	return probe_result * base_vector.length()


func _can_step(body: CharacterBody2D, direction: Vector2, distance: float) -> bool:
	return not body.test_move(body.global_transform, direction * distance, null, 0.02)


## 只选择实际身体能够扫过的方向；左右由实例稳定分配，不再盲目轮换。
func _find_open_direction(body: CharacterBody2D, desired: Vector2, distance: float) -> Vector2:
	var side: float = 1.0 if get_instance_id() % 2 == 0 else -1.0
	var angle: float = clampf(stuck_steer_angle_degrees, 20.0, 85.0)
	var angles: Array[float] = [30.0 * side, -30.0 * side, angle * side, -angle * side, 90.0 * side, -90.0 * side]
	if stuck_recovery_timer > 0.0:
		angles.append(135.0 * side)
		angles.append(-135.0 * side)
	for degrees: float in angles:
		var candidate: Vector2 = desired.rotated(deg_to_rad(degrees))
		if _can_step(body, candidate, distance):
			return candidate
	return Vector2.ZERO


func _get_owner_position() -> Vector2:
	var owner_node: Node2D = get_parent() as Node2D
	if owner_node == null:
		return global_position
	return owner_node.global_position


func _get_battle_map() -> BattleMap:
	if battle_map_cache != null and is_instance_valid(battle_map_cache):
		return battle_map_cache

	var maps: Array = get_tree().get_nodes_in_group("battle_map")
	for node in maps:
		if node is BattleMap:
			battle_map_cache = node
			return battle_map_cache

	return null
