## 只同步已结算的伤害/治疗表现，不重新结算数值；同时最多保留64条短事件。
@tool
class_name CoopDamageFeedbackState
extends RefCounted

var serial: int = 0
var rows: Array[Dictionary] = []


func record(target: int, position: Vector2, text: String, color: Color, flash: bool, kind: String = "damage", impact: String = "", facing: int = 1) -> void:
	if rows.size() >= 64: return
	serial += 1
	rows.append({"id": serial, "target": target, "position": position, "text": text, "color": color, "flash": flash, "elapsed": 0.0, "kind": kind})
	if not impact.is_empty(): rows.back().merge({"impact": impact, "facing": -1 if facing < 0 else 1})


func tick(delta: float) -> void:
	for index: int in range(rows.size() - 1, -1, -1):
		rows[index]["elapsed"] += maxf(delta, 0.0)
		if rows[index]["elapsed"] >= 0.5: rows.remove_at(index)


func snapshot() -> Array[Dictionary]:
	return rows.duplicate(true)


static func flash_on(elapsed: float) -> bool:
	return elapsed >= 0.0 and elapsed < 0.2 and fmod(elapsed, 0.1) < 0.05


static func valid(data: Variant, players: Array, enemies: Array) -> bool:
	if not data is Array or data.size() > 64: return false
	var previous: int = 0
	for row: Variant in data:
		if not row is Dictionary or row.size() not in [8, 10]: return false
		if row.size() == 10:
			if row.get("kind") != "damage" or row.get("impact") not in ["bullet_impact", "zap_hit", "paralysis_strike", "critical_hit"]: return false
			if not row.get("facing") is int or row["facing"] not in [-1, 1] or row.get("text") == "miss": return false
		elif row.has("impact") or row.has("facing"): return false
		if not row.get("id") is int or row["id"] <= previous or row["id"] > 2147483647: return false
		if not row.get("target") is int: return false
		var target: int = row["target"]
		if not players.has(target) and not (target < 0 and enemies.has(-target - 1)): return false
		if not row.get("position") is Vector2 or not row["position"].is_finite() or row["position"].length_squared() >= 1000000000000.0: return false
		var text: Variant = row.get("text")
		if not text is String or text.length() > 24: return false
		if not _valid_text(text, row.get("kind")): return false
		if not row.get("flash") is bool: return false
		if (text == "miss" or row["kind"] == "heal") and row["flash"]: return false
		if not row.get("color") is Color: return false
		var color: Color = row["color"]
		for channel: float in [color.r, color.g, color.b, color.a]:
			if not is_finite(channel) or channel < 0 or channel > 1: return false
		var elapsed: Variant = row.get("elapsed")
		if typeof(elapsed) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(elapsed)) or float(elapsed) < 0 or float(elapsed) > 0.5: return false
		previous = row["id"]
	return true


## 分类限定展示文本，治疗不能伪装成伤害闪白，也不接受任意文案或路径。
static func _valid_text(text: String, kind: Variant) -> bool:
	if not kind is String or kind not in ["damage", "heal"]: return false
	if kind == "damage" and text == "miss": return true
	var digits: String = text.substr(1) if kind == "heal" else text
	if kind == "heal" and not text.begins_with("+"): return false
	return digits.is_valid_int() and int(digits) >= 0 and digits == str(int(digits))
