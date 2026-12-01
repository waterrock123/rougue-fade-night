## 新角色普攻时序与表现记录。房主推进延迟命中，客户端只推进显示，不依赖异步协程。
@tool
class_name CoopBasicAttackState
extends RefCounted

const DURATION: float = 0.3
const SLASH_DELAY: float = 0.1
var actions: Dictionary = {}


func start(id: int, skill_id: String, serial: int, aim: Vector2) -> void:
	actions[id] = {"skill_id": skill_id, "serial": serial, "aim": aim.normalized(), "remaining": DURATION, "hit_pending": skill_id == "warrior_slash", "impact": false}


func advance(delta: float) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	for id: int in actions.keys():
		var row: Dictionary = actions[id]
		row["remaining"] = maxf(float(row["remaining"]) - maxf(delta, 0.0), 0.0)
		if bool(row.get("hit_pending", false)) and float(row["remaining"]) <= DURATION - SLASH_DELAY + 0.000001:
			row["hit_pending"] = false
			hits.append({"peer_id": id, "aim": row["aim"]})
	return hits


func tick_visual(delta: float) -> void:
	for row: Dictionary in actions.values():
		row["remaining"] = maxf(float(row["remaining"]) - maxf(delta, 0.0), 0.0)


func cancel(id: int) -> void:
	actions.erase(id)


func visual(id: int, _slot: int) -> Dictionary:
	var row: Dictionary = actions.get(id, {})
	var active: bool = float(row.get("remaining", 0.0)) > 0.0
	return {"phase": "attack" if active else "", "facing": row.get("aim", Vector2.ZERO) if active else Vector2.ZERO}


func snapshot() -> Dictionary:
	var rows: Dictionary = {}
	for id: int in actions.keys():
		rows[id] = actions[id].duplicate()
		rows[id].erase("hit_pending")
	return rows


func apply_snapshot(rows: Dictionary) -> void:
	actions = rows.duplicate(true)
	for row: Dictionary in actions.values():
		row["hit_pending"] = false


static func valid_snapshot(rows: Variant, ids: Array, layouts: Dictionary) -> bool:
	if not rows is Dictionary or rows.size() > ids.size():
		return false
	for id: Variant in rows:
		if typeof(id) != TYPE_INT or not ids.has(id) or not rows[id] is Dictionary:
			return false
		var row: Dictionary = rows[id]
		if row.has("impact") and not row["impact"] is bool: return false
		if typeof(row.get("serial")) != TYPE_INT or row["serial"] < 1 or row["serial"] > 2147483647:
			return false
		if typeof(row.get("skill_id")) != TYPE_STRING or row["skill_id"] != String(layouts.get(id, {}).get(0, &"")) or not row["skill_id"] in ["warrior_slash", "magic_missiles"]:
			return false
		if not row.get("aim") is Vector2 or not row["aim"].is_finite() or not is_equal_approx(row["aim"].length_squared(), 1.0):
			return false
		var remaining: Variant = row.get("remaining")
		if not typeof(remaining) in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(remaining)) or float(remaining) < 0.0 or float(remaining) > DURATION:
			return false
	return true
