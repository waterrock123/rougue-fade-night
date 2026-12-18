extends RefCounted

const ALLY_GROUPS: Array[StringName] = [&"player", &"player_ally", &"summon_pet"]


static func nearby_allies(owner: Entity, center: Vector2, radius: float, include_owner: bool = true) -> Array[Entity]:
	var result: Array[Entity] = []
	if not is_instance_valid(owner) or not owner.is_inside_tree():
		return result
	for group: StringName in ALLY_GROUPS:
		for node: Node in owner.get_tree().get_nodes_in_group(group):
			var ally := node as Entity
			if not _in_area(ally, owner, center, radius) or (ally == owner and not include_owner):
				continue
			if ally.is_player_side() and not ally.is_enemy_side() and not result.has(ally):
				result.append(ally)
	return result


static func nearby_enemies(owner: Entity, center: Vector2, radius: float) -> Array[Entity]:
	var result: Array[Entity] = []
	if not is_instance_valid(owner) or not owner.is_inside_tree():
		return result
	for node: Node in owner.get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Entity
		if _in_area(enemy, owner, center, radius) and enemy.is_enemy_side() and not enemy.is_player_side():
			result.append(enemy)
	return result


static func nearest_enemy_position(owner: Entity) -> Vector2:
	var center := owner.global_position
	var landing := center
	var best_distance := INF
	for enemy: Entity in nearby_enemies(owner, center, INF):
		var distance := center.distance_squared_to(enemy.global_position)
		if distance < best_distance:
			best_distance = distance
			landing = enemy.global_position
	return landing


static func _in_area(target: Entity, owner: Entity, center: Vector2, radius: float) -> bool:
	return is_instance_valid(target) and target.is_inside_tree() and not target.is_queued_for_deletion() \
		and not target.is_dead and target.get_world_2d() == owner.get_world_2d() \
		and center.distance_squared_to(target.global_position) <= radius * radius
