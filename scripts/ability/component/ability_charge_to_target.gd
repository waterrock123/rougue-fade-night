## 冲锋位移组件。让施法者朝 AbilityContext 中的目标或默认敌对目标冲刺一段距离；只负责位移，不负责伤害。
class_name AbilityChargeToTarget
extends AbilityComponent

# 冲锋位移组件。
# 作用是让施法者朝目标方向冲一段距离：
# 1. 优先使用前置组件写入到 context.targets 的目标；
# 2. 如果前面没有提供目标，就自动寻找默认敌对目标；
# 3. 这个组件只负责位移，不负责造成伤害。

@export var charge_distance: float = 100.0
@export var duration: float = 0.2
@export var hit_width: float = 48.0
@export var stop_at_target: bool = true
var active_locks: Dictionary = {}


func _activate(context: AbilityContext) -> void:
	if not context.is_caster_action_valid() or not context.caster.can_act(): return
	var target_value: Variant = _resolve_target_position(context)
	if not target_value is Vector2: return
	var caster: Entity = context.caster
	var direction: Vector2 = caster.global_position.direction_to(target_value)
	if direction.is_zero_approx(): direction = caster.get_facing_direction()
	var distance: float = maxf(charge_distance, 0.0)
	if stop_at_target: distance = minf(distance, caster.global_position.distance_to(target_value))
	if distance <= 0.0 or direction.is_zero_approx(): return
	var key: String = "charge:%d:%d" % [get_instance_id(), context.get_instance_id()]
	active_locks[key] = weakref(caster)
	caster.add_movement_lock(key)
	var release: Callable = _release_lock.bind(key)
	if context.execution != null: context.execution.cleanups.append(release)
	await _move_with_physics(context, direction.normalized(), distance)
	_release_lock(key)
	if context.execution != null: context.execution.cleanups.erase(release)


## 保留原SINE/EASE_OUT曲线，但逐物理帧推动实际碰撞体；不能用Tween直改数据代理的坐标。
func _move_with_physics(context: AbilityContext, direction: Vector2, distance: float) -> void:
	var elapsed: float = 0.0
	var progress: float = 0.0
	var period: float = maxf(duration, 0.001)
	while elapsed < period:
		var tree: SceneTree = get_tree() if is_inside_tree() else null
		if tree == null: return
		await tree.physics_frame
		if not is_inside_tree() or not context.is_caster_action_valid() or not context.caster.is_inside_tree() or not context.caster.can_act(): return
		var step: float = minf(maxf(get_physics_process_delta_time(), 0.0), period - elapsed)
		elapsed += step
		var next_progress: float = sin(clampf(elapsed / period, 0.0, 1.0) * PI * 0.5)
		var planned: Vector2 = direction * distance * (next_progress - progress)
		var actual: Vector2 = context.caster.move_direct_with_physics(planned, false)
		progress = next_progress
		if actual.length() + 0.01 < planned.length(): return


func _release_lock(key: String) -> void:
	var reference: WeakRef = active_locks.get(key)
	active_locks.erase(key)
	var caster: Entity = reference.get_ref() as Entity if reference != null else null
	if is_instance_valid(caster): caster.remove_movement_lock(key)


func _exit_tree() -> void:
	for key: String in active_locks.keys(): _release_lock(key)


# 优先读取前置组件已经选好的目标位置。
func _resolve_target_position(context: AbilityContext) -> Variant:
	if context.targets.size() > 0:
		var first_target = context.targets[0]
		if typeof(first_target) == TYPE_OBJECT and is_instance_valid(first_target) and first_target is Entity:
			return (first_target as Entity).global_position
		if first_target is Vector2:
			return first_target

	var target: Entity = _find_nearest_opponent(context.caster, context)
	return target.global_position if is_instance_valid(target) else null


# 如果没有前置目标，就自动找一个默认敌对目标。
func _find_default_target_position(caster: Entity):
	if caster == null or caster.get_tree() == null:
		return null

	var target := _find_nearest_opponent(caster)
	if target != null:
		return target.global_position

	return null


func _find_nearest_opponent(caster: Entity, context: AbilityContext = null) -> Entity:
	var nearest: Entity
	var nearest_distance: float = INF
	var candidates: Array = []
	if context != null and not context.target_candidates_provider.is_null():
		if context.target_candidates_provider.is_valid(): candidates = context.target_candidates_provider.call()
	elif caster.is_inside_tree():
		for group: StringName in _get_opponent_groups(caster): candidates.append_array(caster.get_tree().get_nodes_in_group(String(group)))
	for node: Variant in candidates:
		if typeof(node) != TYPE_OBJECT or not is_instance_valid(node) or not node is Entity: continue
		var candidate: Entity = node
		if candidate == caster or not candidate.can_be_targeted(): continue
		if caster.is_enemy_side() and not candidate.is_player_side(): continue
		if caster.is_player_side() and not candidate.is_enemy_side(): continue
		var distance: float = caster.global_position.distance_squared_to(candidate.global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = candidate
	return nearest


func _get_opponent_groups(caster: Entity) -> Array[StringName]:
	var groups: Array[StringName] = []
	if caster.is_enemy_side():
		groups.append(&"player")
		groups.append(&"player_ally")
		groups.append(&"summon_pet")
	else:
		groups.append(&"enemy")
	return groups
