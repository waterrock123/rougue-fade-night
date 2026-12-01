## 导航只读取实体直属的物理形状，不把Area2D中的受击框、攻击框当成身体。
@tool
class_name NavigationBodyGeometry
extends RefCounted


static func get_world_bounds(body: Node2D) -> Rect2:
	var result: Rect2 = Rect2(body.global_position, Vector2.ZERO)
	var found: bool = false
	for child: Node in body.get_children():
		if not child is CollisionShape2D:
			continue
		var collider: CollisionShape2D = child as CollisionShape2D
		if collider.disabled or collider.shape == null:
			continue
		var bounds: Rect2 = collider.global_transform * collider.shape.get_rect()
		result = result.merge(bounds) if found else bounds
		found = true
	return result
