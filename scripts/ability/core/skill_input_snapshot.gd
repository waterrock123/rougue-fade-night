## 可注入的技能输入，不读取Input、相机、全局玩家或场景树。单人组件与联机请求共用。
@tool
class_name SkillInputSnapshot
extends RefCounted

var aim_position: Vector2
var movement: Vector2
var direction_only: bool = false
var direction: Vector2


static func from_directions(origin: Vector2, aim: Vector2, move: Vector2) -> SkillInputSnapshot:
	var result: SkillInputSnapshot = SkillInputSnapshot.new()
	result.aim_position = origin + aim.normalized()
	result.direction_only = true
	result.direction = aim.normalized()
	result.movement = move.limit_length(1.0)
	return result


static func resolve_direction(move: Vector2, aim: Vector2, fallback: Vector2) -> Vector2:
	if not move.is_zero_approx(): return move.normalized()
	if not aim.is_zero_approx(): return aim.normalized()
	return fallback.normalized()
