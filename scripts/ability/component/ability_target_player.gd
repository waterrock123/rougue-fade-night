## 玩家目标组件。联机优先使用本场注入的玩家候选；单人继续使用player组。
class_name AbilityTargetPlayer
extends AbilityComponent

func _activate(context: AbilityContext) -> void:
	context.targets.clear()
	var candidates: Array = []
	if not context.target_candidates_provider.is_null():
		if context.target_candidates_provider.is_valid(): candidates = context.target_candidates_provider.call()
	elif is_inside_tree():
		candidates = get_tree().get_nodes_in_group("player")
	var nearest: Entity
	var distance: float = INF
	for candidate: Variant in candidates:
		if not is_instance_valid(candidate) or not candidate is Entity or not candidate.can_be_targeted(): continue
		var length: float = context.caster.global_position.distance_squared_to(candidate.global_position)
		if length < distance:
			distance = length
			nearest = candidate
	if nearest != null:
		context.targets = [nearest]
		context.locked_direction = context.caster.global_position.direction_to(nearest.global_position)
