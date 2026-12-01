## 房主目标适配：只从本场注册的敌人构造候选，不枚举单人组或大厅对象。
@tool
class_name CoopSkillTargets
extends RefCounted


static func enemies_in_range(actors: Dictionary, health: Dictionary, point: Vector2, radius: float, aim: Vector2 = Vector2.ZERO, angle: float = 360.0, visible: Callable = Callable()) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	for id: int in actors.keys():
		var actor: Variant = actors[id]
		# 先判实例有效性，避免对已释放对象做类型转换。
		if typeof(actor) != TYPE_OBJECT or not is_instance_valid(actor) or not actor is Node2D: continue
		candidates.append({"id": id, "position": actor.position, "enemy": true,
			"targetable": float(health.get(id, 0.0)) > 0.0, "actor": actor})
	var query: SkillTargetQuery = SkillTargetQuery.new()
	query.mode = SkillTargetQuery.Mode.ENEMY
	query.source_id = -1
	query.origin = point
	query.radius = radius
	query.direction = aim
	query.sector_angle = angle
	return query.select(candidates, visible)
