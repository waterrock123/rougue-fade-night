## 角色普攻的纯几何规则，碰撞/阵营与实际伤害由房主编排处理。
@tool
class_name CoopAttackRules
extends RefCounted

const SLASH_RADIUS: float = 30.0
const SLASH_DAMAGE: float = 10.0
const MISSILE_DAMAGE: float = 3.0
const MISSILE_SPEED: float = 180.0
const MISSILE_RANGE: float = 600.0
const ACQUIRE_RADIUS: float = 160.0
const TURN_SPEED: float = 2.5


static func in_slash(offset: Vector2, aim: Vector2) -> bool:
	return SkillTargetQuery.in_radius(offset, SLASH_RADIUS) and SkillTargetQuery.in_sector(offset, aim, 120.0)


static func nearest(point: Vector2, targets: Array[Vector2]) -> int:
	var chosen: int = -1
	var best: float = ACQUIRE_RADIUS * ACQUIRE_RADIUS
	for index: int in range(targets.size()):
		var distance: float = point.distance_squared_to(targets[index])
		if distance <= best:
			chosen = index
			best = distance
	return chosen


static func steer(direction: Vector2, offset: Vector2, delta: float) -> Vector2:
	if offset.is_zero_approx():
		return direction
	return Vector2.from_angle(rotate_toward(direction.angle(), offset.angle(), TURN_SPEED * maxf(delta, 0.0)))


static func volley(aim: Vector2) -> Array[Vector2]:
	return [aim.normalized().rotated(deg_to_rad(-10)), aim.normalized(), aim.normalized().rotated(deg_to_rad(10))]
