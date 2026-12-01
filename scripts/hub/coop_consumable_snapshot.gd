## 严格网络边界：不做隐式类型转换，不接收对象、未知字段或无界容器。
@tool
class_name CoopConsumableSnapshot
extends RefCounted

const MAX_SLOTS: int = 64
const MAX_STATUSES: int = 256
const MAX_REVISION: int = 2147483647
const MAX_DURATION: float = 604800.0


static func valid(data: Variant) -> bool:
	if not _fields(data, ["revision", "slots", "statuses", "active"]): return false
	if not _integer(data["revision"], 0, MAX_REVISION) or not data["active"] is bool: return false
	if not data["slots"] is Array or data["slots"].size() > MAX_SLOTS: return false
	if not data["statuses"] is Array or data["statuses"].size() > MAX_STATUSES: return false
	var slots: Dictionary = {}
	for row: Variant in data["slots"]:
		if not _valid_slot(row): return false
		if slots.has(row["slot"]): return false
		slots[row["slot"]] = true
	var statuses: Dictionary = {}
	for row: Variant in data["statuses"]:
		if not _valid_status(row): return false
		if statuses.has(row["id"]): return false
		statuses[row["id"]] = true
	return true


static func _valid_slot(row: Variant) -> bool:
	if not _fields(row, ["slot", "id", "upgraded", "cooldown", "reusable", "unsupported"]): return false
	return _integer(row["slot"], 0, MAX_SLOTS - 1) and _identifier(row["id"]) \
		and row["upgraded"] is bool and row["reusable"] is bool \
		and _number(row["cooldown"], 0.0, 600.0) and _text(row["unsupported"], 256)


static func _valid_status(row: Variant) -> bool:
	if not _fields(row, ["id", "name", "desc", "stacks", "duration", "icon"]): return false
	if not _identifier(row["id"]) or not _text(row["name"], 256) or not _text(row["desc"], 8192): return false
	if not _integer(row["stacks"], 1, 1000000): return false
	if not _number(row["duration"], -1.0, MAX_DURATION): return false
	if float(row["duration"]) < 0.0 and float(row["duration"]) != -1.0: return false
	if not row["icon"] is String: return false
	var key: String = row["icon"]
	if key.is_empty(): return true
	if key.length() != 69 or not key.begins_with("icon:"): return false
	for index: int in range(5, key.length()):
		if not "0123456789abcdef".contains(key.substr(index, 1)): return false
	return true


static func _fields(value: Variant, fields: Array[String]) -> bool:
	if not value is Dictionary or value.size() != fields.size(): return false
	for key: Variant in value.keys():
		if not key is String or not fields.has(key): return false
	return true


static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return value is int and value >= minimum and value <= maximum


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	if not value is int and not value is float: return false
	return is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum


static func _text(value: Variant, limit: int) -> bool:
	return value is String and value.length() <= limit


static func _identifier(value: Variant) -> bool:
	if not _text(value, 256) or value.is_empty(): return false
	for forbidden: String in ["/", "\\", ":"]:
		if value.contains(forbidden): return false
	var identifier: String = value
	for index: int in range(identifier.length()):
		if identifier.unicode_at(index) <= 32 or identifier.unicode_at(index) == 127: return false
	return true
