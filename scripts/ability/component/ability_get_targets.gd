## 目标搜索组件。
## 可按施法者或锁定位置为中心搜索玩家、敌人或所有实体，支持圆形范围与扇形范围。
## 常用于近战斩击、扇形攻击、冲击波等“先找目标，再造成伤害”的技能。
class_name AbilityGetTarget
extends AbilityComponent

enum TargetMode {
	AUTO_OPPONENT,
	PLAYER,
	ENEMY,
	ENTITY,
}

enum DirectionMode {
	AUTO,
	CURSOR,
	FACING,
	PLAYER,
	LOCKED_CONTEXT,
}

enum SearchShape {
	## 只按 radius 搜索范围，不限制方向。
	CIRCLE,
	## 先用 radius 搜索候选目标，再按 direction_mode 与 sector_angle 过滤成扇形。
	SECTOR,
}

enum OriginMode {
	## 以施法者为中心搜索，保留旧技能的默认行为。
	CASTER,
	## 以 AbilityContext.targets[0] 的位置为中心搜索，适合先锁定落点再结算范围伤害/控制。
	FIRST_TARGET,
}

## 搜索形状。SECTOR 适合扇形技能，CIRCLE 适合圆形光环/AOE。
@export var search_shape: SearchShape = SearchShape.CIRCLE
## 搜索半径。扇形模式下就是扇形半径。
@export var radius: float = 30.0
## 搜索圆心来源。默认以施法者为圆心；定点 AOE 可以改成 FIRST_TARGET。
@export var origin_mode: OriginMode = OriginMode.CASTER
## 要搜索的目标阵营。
@export var target_mode: TargetMode = TargetMode.AUTO_OPPONENT
## 扇形/前方判断使用的方向来源。
@export var direction_mode: DirectionMode = DirectionMode.AUTO
## 旧配置兼容项。开启后即使 search_shape 是 CIRCLE，也会按 front_angle 过滤前方目标。
@export var require_in_front: bool = false
## 旧配置兼容项。建议新技能使用 sector_angle。
@export_range(0.0, 360.0) var front_angle: float = 90.0
## 扇形角度。search_shape 为 SECTOR 时生效。
@export_range(1.0, 360.0, 1.0) var sector_angle: float = 90.0
@export var include_self: bool = false


func _activate(context: AbilityContext) -> void:
	context.targets = check_colliders_around_position(context, radius)


func check_colliders_around_position(context: AbilityContext, search_radius: float) -> Array[Entity]:
	if context == null or not context.is_caster_action_valid():
		return []
	var search_origin: Vector2 = _get_search_origin(context)
	var candidates: Array[Dictionary] = []
	for node: Variant in _get_candidate_entities(context, search_origin, search_radius):
		if typeof(node) != TYPE_OBJECT or not is_instance_valid(node) or not node is Entity: continue
		var target: Entity = node
		if not _matches_target_mode(context.caster, target): continue
		candidates.append({"id": target.get_instance_id(), "position": target.global_position,
			"player": target.matches_target_group(&"player"), "enemy": target.is_enemy_side(),
			"targetable": target.can_be_targeted(), "actor": target})
	var query: SkillTargetQuery = _make_target_query(context, search_origin, search_radius)
	var targets: Array[Entity] = []
	var per_target_direction: bool = _resolve_direction_mode(context.caster) == DirectionMode.LOCKED_CONTEXT and context.locked_direction == Vector2.ZERO
	if not candidates.is_empty() and _should_filter_by_sector() and not per_target_direction:
		query.direction = _get_reference_direction(context)
	for row: Dictionary in candidates:
		# LOCKED_CONTEXT未指定方向时，保留旧技能逐目标朝向的兼容行为。
		if _should_filter_by_sector() and per_target_direction:
			query.direction = _get_reference_direction(context, row["actor"])
		if query.matches(row) and query.contains(row["position"]):
			if not targets.has(row["actor"]): targets.append(row["actor"])
	return targets


## 保留子类扩展点，战斗专用查询可额外排除地图物件。
func _matches_target_mode(caster: Entity, target: Entity) -> bool:
	return SkillTargetQuery.matches_faction(target_mode as SkillTargetQuery.Mode, caster.is_player_side(), caster.is_enemy_side(), target.matches_target_group(&"player"), target.is_enemy_side(), caster == target)


func _make_target_query(context: AbilityContext, point: Vector2, search_radius: float) -> SkillTargetQuery:
	var query: SkillTargetQuery = SkillTargetQuery.new()
	query.mode = target_mode as SkillTargetQuery.Mode
	query.source_id = context.caster.get_instance_id()
	query.source_player = context.caster.is_player_side()
	query.source_enemy = context.caster.is_enemy_side()
	query.include_self = include_self
	query.origin = point
	query.radius = search_radius
	query.check_distance = not context.target_candidates_provider.is_null()
	query.sector_angle = (sector_angle if search_shape == SearchShape.SECTOR else front_angle) if _should_filter_by_sector() else 360.0
	return query


func _get_candidate_entities(context: AbilityContext, point: Vector2, search_radius: float) -> Array:
	if not context.target_candidates_provider.is_null():
		if not context.target_candidates_provider.is_valid(): return []
		var provided: Variant = context.target_candidates_provider.call()
		return provided if provided is Array else []
	if not context.caster.is_inside_tree() or search_radius <= 0.0: return []
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = search_radius
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform.origin = point
	query.collide_with_areas = true
	var candidates: Array = []
	for result: Dictionary in context.caster.get_world_2d().direct_space_state.intersect_shape(query):
		var collider: Variant = result.get("collider")
		if is_instance_valid(collider): candidates.append(collider.get_parent())
	return candidates


func _should_filter_by_sector() -> bool:
	return search_shape == SearchShape.SECTOR or require_in_front


func _is_target_in_sector(context: AbilityContext, target: Entity, search_origin: Vector2) -> bool:
	return SkillTargetQuery.in_sector(target.global_position - search_origin, _get_reference_direction(context, target), sector_angle if search_shape == SearchShape.SECTOR else front_angle)


func _get_reference_direction(context: AbilityContext, current_target: Entity = null) -> Vector2:
	var caster := context.caster
	match _resolve_direction_mode(caster):
		DirectionMode.CURSOR:
			return (context.get_aim_position() - caster.global_position).normalized()
		DirectionMode.FACING:
			return caster.get_facing_direction()
		DirectionMode.PLAYER:
			return _get_direction_to_player(caster, context)
		DirectionMode.LOCKED_CONTEXT:
			if context.locked_direction != Vector2.ZERO:
				return context.locked_direction.normalized()
			if current_target != null:
				return caster.global_position.direction_to(current_target.global_position)

	return caster.get_facing_direction()


func _resolve_direction_mode(caster: Entity) -> DirectionMode:
	if direction_mode != DirectionMode.AUTO:
		return direction_mode

	if caster.is_in_group("player"):
		return DirectionMode.CURSOR

	return DirectionMode.FACING


## 给敌人/Boss 技能使用：扇形搜索方向朝向玩家，而不是只按左右朝向判断。
func _get_direction_to_player(caster: Entity, context: AbilityContext) -> Vector2:
	var player_side_target: Entity = _find_nearest_player_side_target(caster, context)
	if player_side_target == null:
		return caster.get_facing_direction()

	var direction := caster.global_position.direction_to(player_side_target.global_position)
	return direction if direction != Vector2.ZERO else caster.get_facing_direction()


func _find_nearest_player_side_target(caster: Entity, context: AbilityContext) -> Entity:
	var nearest: Entity
	var nearest_distance: float = INF
	var nodes: Array = []
	if not context.target_candidates_provider.is_null():
		if not context.target_candidates_provider.is_valid(): return null
		var provided: Variant = context.target_candidates_provider.call()
		if provided is Array: nodes = provided
	elif is_inside_tree():
		for group_name: StringName in [&"player", &"player_ally", &"summon_pet"]:
			nodes.append_array(get_tree().get_nodes_in_group(group_name))
	for node: Variant in nodes:
		if typeof(node) != TYPE_OBJECT or not is_instance_valid(node) or not node is Entity: continue
		var candidate: Entity = node
		if candidate == caster or not candidate.is_player_side() or not candidate.can_be_targeted(): continue
		var distance: float = caster.global_position.distance_squared_to(candidate.global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = candidate
	return nearest


func _get_search_origin(context: AbilityContext) -> Vector2:
	if origin_mode == OriginMode.FIRST_TARGET and not context.targets.is_empty():
		var target = context.targets[0]
		if target is Vector2:
			return target
		if typeof(target) == TYPE_OBJECT and is_instance_valid(target) and target is Node2D:
			return (target as Node2D).global_position

	return context.caster.global_position
