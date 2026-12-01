## 不读取场景树或全局组的目标筛选规则。候选对象由各运行环境提供，伤害仍由原入口结算。
@tool
class_name SkillTargetQuery
extends RefCounted

# 顺序与AbilityGetTarget.TargetMode保持一致；player标记允许表达中立单位的特殊匹配规则。
enum Mode { AUTO_OPPONENT, PLAYER, ENEMY, ENTITY }
var mode: Mode = Mode.AUTO_OPPONENT
var source_id: int = 0
var source_player: bool = false
var source_enemy: bool = false
var include_self: bool = false
var origin: Vector2 = Vector2.ZERO
var radius: float = 30.0
var direction: Vector2 = Vector2.ZERO
var sector_angle: float = 360.0
## 单人碰撞查询已按形状相交取样，不再次按实体中心裁剪大体积目标。
var check_distance: bool = true


func select(candidates: Array[Dictionary], visible: Callable = Callable()) -> Array[Dictionary]:
	var selected: Array[Dictionary] = []
	var seen: Dictionary = {}
	for candidate: Dictionary in candidates:
		if not matches(candidate): continue
		var id: int = int(candidate["id"])
		if seen.has(id): continue
		seen[id] = true
		var point: Vector2 = candidate["position"]
		if not contains(point): continue
		if visible.is_valid() and not bool(visible.call(origin, point)): continue
		selected.append(candidate)
	return selected


func contains(point: Vector2) -> bool:
	return (not check_distance or in_radius(point - origin, radius)) and in_sector(point - origin, direction, sector_angle)


func matches(candidate: Dictionary) -> bool:
	if not candidate.has("id") or not candidate.get("position") is Vector2: return false
	if not (candidate["position"] as Vector2).is_finite(): return false
	if not bool(candidate.get("targetable", false)): return false
	if not include_self and int(candidate["id"]) == source_id: return false
	return matches_faction(mode, source_player, source_enemy, bool(candidate.get("player", false)), bool(candidate.get("enemy", false)), int(candidate["id"]) == source_id)


static func matches_faction(target_mode: Mode, caster_player: bool, caster_enemy: bool, target_player: bool, target_enemy: bool, same: bool) -> bool:
	match target_mode:
		Mode.PLAYER: return target_player
		Mode.ENEMY: return target_enemy
		Mode.ENTITY: return true
		Mode.AUTO_OPPONENT:
			if caster_player: return target_enemy
			if caster_enemy: return target_player
			return not same
	return false


static func in_radius(offset: Vector2, distance: float) -> bool:
	return offset.is_finite() and is_finite(distance) and distance >= 0.0 and offset.length_squared() <= distance * distance


static func in_sector(offset: Vector2, aim: Vector2, angle: float) -> bool:
	if not offset.is_finite() or not aim.is_finite() or not is_finite(angle): return false
	if angle >= 360.0 or aim.is_zero_approx() or offset.is_zero_approx(): return true
	return offset.normalized().dot(aim.normalized()) + 0.000001 >= cos(deg_to_rad(clampf(angle, 0.0, 360.0) * 0.5))
