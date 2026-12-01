## 击退目标：多个目标同时物理扫掠，避免穿墙；支持权威实体委托给实际角色身体。
class_name AbilityKnockbackTargets
extends AbilityComponent

@export var distance: float = 90.0
@export var duration: float = 0.16
@export var ease_type: Tween.EaseType = Tween.EASE_OUT
@export var transition_type: Tween.TransitionType = Tween.TRANS_QUAD
var active_locks: Dictionary = {}
var lock_serial: int = 0


func _activate(context: AbilityContext) -> void:
	if not is_inside_tree() or context == null or not context.is_caster_action_valid(): return
	var targets: Array[Entity] = []
	var directions: Array[Vector2] = []
	lock_serial += 1
	var key: String = "knockback_%d_%d" % [get_instance_id(), lock_serial]
	for value: Variant in context.targets:
		if typeof(value) != TYPE_OBJECT or not is_instance_valid(value) or not value is Entity: continue
		var target: Entity = value
		if target == context.caster or target.is_dead or targets.has(target): continue
		targets.append(target)
		var direction: Vector2 = context.caster.global_position.direction_to(target.global_position)
		directions.append(direction if direction != Vector2.ZERO else context.caster.get_facing_direction())
		target.add_movement_lock(key)
	active_locks[key] = targets
	if context.execution != null: context.execution.cleanups.append(_release_locks.bind(targets, key))
	var tree: SceneTree = get_tree()
	var elapsed: float = 0.0
	var previous: float = 0.0
	while elapsed < maxf(duration, 0.001) and is_inside_tree() and context.is_caster_action_valid():
		elapsed = minf(elapsed + 1.0 / Engine.physics_ticks_per_second, maxf(duration, 0.001))
		var weight: float = Tween.interpolate_value(0.0, 1.0, elapsed, maxf(duration, 0.001), transition_type, ease_type)
		for index: int in range(targets.size()):
			if is_instance_valid(targets[index]) and not targets[index].is_dead:
				targets[index].move_direct_with_physics(directions[index] * distance * (weight - previous), false)
		previous = weight
		await tree.physics_frame
	_release_locks(targets, key)


func _release_locks(targets: Array[Entity], key: String) -> void:
	for target: Entity in targets:
		if is_instance_valid(target): target.remove_movement_lock(key)
	active_locks.erase(key)


func _exit_tree() -> void:
	for key: String in active_locks.keys(): _release_locks(active_locks[key], key)
