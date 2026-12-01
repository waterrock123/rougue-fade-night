## 权威空间适配：读取原敌人命中形状，只返回本场注册的敌对实体，不创建第二套Area2D。
class_name CoopOverlapQuery
extends RefCounted

var caster: CoopAuthorityEntity
var opponents: Dictionary = {}
var shapes: Dictionary = {}
var synchronize: Callable


func configure(actor: CoopAuthorityEntity, original: Node2D, ability: Ability, candidates: Dictionary, sync: Callable) -> void:
	shapes.clear()
	caster = actor
	opponents = candidates
	synchronize = sync
	for node: Node in ability.find_children("*", "", true, false):
		if not node is AbilityDealDamageOnOverlap: continue
		var path: NodePath = node.collision_area_path
		if shapes.has(path): continue
		shapes[path] = []
		var area: Area2D = original.get_node_or_null(path) as Area2D
		if area == null: continue
		for child: Node in area.get_children():
			if not child is CollisionShape2D or child.disabled or child.shape == null: continue
			var local: Transform2D = original.global_transform.affine_inverse() * child.global_transform
			local = Transform2D(0.0, original.scale, 0.0, Vector2.ZERO) * local
			shapes[path].append({"shape": child.shape, "transform": local})


func collect(path: NodePath) -> Array[Entity]:
	var result: Array[Entity] = []
	if not is_instance_valid(caster) or not caster.is_inside_tree() or not caster.can_act(): return result
	if synchronize.is_valid(): synchronize.call()
	for profile: Dictionary in shapes.get(path, []):
		var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
		query.shape = profile["shape"]
		query.transform = caster.global_transform * profile["transform"]
		query.collision_mask = 4 if caster.is_player_side() else 2
		for hit: Dictionary in caster.get_world_2d().direct_space_state.intersect_shape(query, 32):
			for value: Variant in opponents.values():
				if typeof(value) != TYPE_OBJECT or not is_instance_valid(value) or not value is CoopAuthorityEntity: continue
				var target: CoopAuthorityEntity = value
				if not target.can_be_targeted() or target == caster: continue
				if hit["collider"] == target.body and not result.has(target): result.append(target)
	return result
