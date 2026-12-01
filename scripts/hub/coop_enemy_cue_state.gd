## 敌人声画提示的有界快照。网络只传槽位和组件相对路径，不传资源路径或伤害。
@tool
class_name CoopEnemyCueState
extends RefCounted

const MAX_SOUNDS: int = 8
const MAX_VISUALS: int = 8

var rows: Array[Dictionary] = []
var serial: int = 0


func record(kind: StringName, path: String, slot: int, parameters: Dictionary, duration: float) -> void:
	if not kind in [&"telegraph", &"manifest", &"afterimage", &"sound", &"encounter_warning"]: return
	if duration <= 0.0: return
	# 声音与视觉分别限额，密集命中音效不能挤掉出招预警或残影。
	var sound: bool = kind == &"sound"
	var count: int = 0
	for row: Dictionary in rows:
		if (row["kind"] == "sound") == sound: count += 1
	if count >= (MAX_SOUNDS if sound else MAX_VISUALS): return
	serial += 1
	rows.append({"serial": serial, "kind": String(kind), "slot": slot,
		"component": path, "position": parameters.get("position", Vector2.ZERO),
		"direction": parameters.get("direction", Vector2.RIGHT), "elapsed": 0.0, "duration": minf(duration, 60.0)})
	if kind == &"afterimage":
		for key: String in ["animation", "frame", "left"]: rows.back()[key] = parameters.get(key)
	elif kind == &"encounter_warning":
		for key: String in ["shape", "radius", "inner", "width", "lifetime"]: rows.back()[key] = parameters.get(key)


func tick(delta: float, cancelled: bool = false) -> void:
	for index: int in range(rows.size() - 1, -1, -1):
		rows[index]["elapsed"] += maxf(delta, 0.0)
		if cancelled or rows[index]["elapsed"] >= rows[index]["duration"]: rows.remove_at(index)


func snapshot() -> Array:
	var result: Array = []
	for source: Dictionary in rows:
		var row: Dictionary = source.duplicate()
		row.erase("duration")
		result.append(row)
	return result


static func valid(value: Variant) -> bool:
	if not value is Array or value.size() > MAX_SOUNDS + MAX_VISUALS: return false
	var seen: Dictionary = {}
	var sounds: int = 0
	var visuals: int = 0
	for row: Variant in value:
		if not row is Dictionary or not CoopJourneySnapshot.integer(row.get("serial"), 1, 2147483647): return false
		if seen.has(row["serial"]) or not row.get("kind") in ["telegraph", "manifest", "afterimage", "sound", "encounter_warning"]: return false
		if row["kind"] == "sound": sounds += 1
		else: visuals += 1
		if sounds > MAX_SOUNDS or visuals > MAX_VISUALS: return false
		if row["kind"] == "encounter_warning":
			if not CoopJourneySnapshot.integer(row.get("shape"), 0, 2): return false
			if not CoopJourneySnapshot.number(row.get("radius"), 1, 2000): return false
			if not CoopJourneySnapshot.number(row.get("inner"), 0, row["radius"]): return false
			if not CoopJourneySnapshot.number(row.get("width"), 0.01, 359.99): return false
			if not CoopJourneySnapshot.number(row.get("lifetime"), 0.01, 15): return false
		if row["kind"] == "afterimage":
			if not row.get("animation") is String or row["animation"].is_empty() or row["animation"].length() > 64: return false
			if not CoopJourneySnapshot.integer(row.get("frame"), 0, 4096) or not row.get("left") is bool: return false
		if not CoopJourneySnapshot.integer(row.get("slot"), 0, 15): return false
		var path: Variant = row.get("component")
		if not path is String or path.is_empty() or path.length() > 160: return false
		if path.begins_with("/") or path.contains(":") or path.split("/").has("..") or path.split("/").has("."): return false
		for key: String in ["position", "direction"]:
			if not row.get(key) is Vector2 or not row[key].is_finite() or row[key].length_squared() >= 1000000000000.0: return false
		var elapsed: Variant = row.get("elapsed")
		if typeof(elapsed) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(elapsed)) or float(elapsed) < 0.0 or float(elapsed) > 60.0: return false
		if row["direction"].length_squared() > 1.01: return false
		seen[row["serial"]] = true
	return true
