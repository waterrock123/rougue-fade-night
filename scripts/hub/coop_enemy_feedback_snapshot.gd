@tool
## 纯协议层：禁止依赖 Entity、原生反馈组件或自动加载，供编辑器阶段安全校验。
class_name CoopEnemyFeedbackSnapshot
extends RefCounted

const KEYS: Array[String] = [
	"v", "revision", "hit_seq", "break_seq", "poise", "max_poise", "poise_active",
	"broken", "stunned", "stun_remaining", "dead", "hit_animation", "pause_fallback",
]
const MAX_SERIAL: int = 2147483647
const MAX_VALUE: float = 1000000000.0


## 严格字段、标量类型、有限值、范围及状态一致性；拒绝额外字段及对象。
static func valid_snapshot(value: Variant) -> bool:
	if not value is Dictionary or value.size() != KEYS.size():
		return false
	var data: Dictionary = value
	for key: String in KEYS:
		if not data.has(key):
			return false
	for key: String in ["v", "revision", "hit_seq", "break_seq"]:
		if typeof(data[key]) != TYPE_INT or data[key] < 0 or data[key] > MAX_SERIAL:
			return false
	if data["v"] != 1 or data["break_seq"] > data["hit_seq"]:
		return false
	for key: String in ["poise_active", "broken", "stunned", "dead", "pause_fallback"]:
		if typeof(data[key]) != TYPE_BOOL:
			return false
	for key: String in ["poise", "max_poise", "stun_remaining"]:
		if not _valid_number(data[key], 3600.0 if key == "stun_remaining" else MAX_VALUE):
			return false
	if typeof(data["hit_animation"]) != TYPE_STRING or data["hit_animation"].length() > 64:
		return false
	return _valid_state(data)


static func _valid_number(value: Variant, limit: float) -> bool:
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return false
	return is_finite(float(value)) and float(value) >= 0.0 and float(value) <= limit


static func _valid_state(data: Dictionary) -> bool:
	if data["poise"] > data["max_poise"]:
		return false
	if data["poise_active"] and (data["broken"] or data["max_poise"] <= 0.0):
		return false
	if data["broken"] and (not data["stunned"] or data["poise"] != 0.0):
		return false
	if data["stunned"] != (data["stun_remaining"] > 0.0):
		return false
	return not data["dead"] or not (data["poise_active"] or data["broken"] or data["stunned"])
