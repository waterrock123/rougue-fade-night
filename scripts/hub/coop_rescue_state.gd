## 房主救援计时器；客户端不提交目标、位置或进度，按住意图需定期续期。
@tool
class_name CoopRescueState
extends RefCounted

const RANGE: float = 48.0
const DURATION: float = 3.0
var inputs: Dictionary = {}
var channels: Dictionary = {}


func configure(ids: Array) -> void:
	inputs.clear()
	channels.clear()
	for id: int in ids: inputs[id] = {"held": false, "sequence": -1, "received": 0}


func accept(id: int, held: bool, sequence: int, now: int) -> bool:
	if not inputs.has(id) or sequence < 0 or sequence > 2147483647 or sequence <= int(inputs[id]["sequence"]): return false
	inputs[id] = {"held": held, "sequence": sequence, "received": now}
	if not held: cancel(id)
	return true


func cancel(id: int) -> void:
	channels.erase(id)


func tick(delta: float, now: int, health: Dictionary, positions: Dictionary, moving: Dictionary, blocked: Dictionary, line_clear: Callable) -> Array[Dictionary]:
	var completed: Array[Dictionary] = []
	for id: int in inputs:
		var input: Dictionary = inputs[id]
		if not input["held"] or now - int(input["received"]) > 500 or float(health.get(id, 0.0)) <= 0.0 or moving.get(id, false) or blocked.get(id, false):
			cancel(id)
			continue
		var target: int = _target(id, health, positions, line_clear)
		if target < 0:
			cancel(id)
			continue
		var row: Dictionary = channels.get(id, {"target": target, "elapsed": 0.0})
		if row["target"] != target: row = {"target": target, "elapsed": 0.0}
		row["elapsed"] = float(row["elapsed"]) + clampf(delta, 0.0, 0.05)
		channels[id] = row
		if float(row["elapsed"]) >= DURATION - 0.000001:
			completed.append({"rescuer": id, "target": target})
			cancel(id)
			inputs[id]["held"] = false
	return completed


func _target(id: int, health: Dictionary, positions: Dictionary, line_clear: Callable) -> int:
	if not positions.get(id) is Vector2: return -1
	var best: int = -1
	var distance: float = RANGE * RANGE
	for other: int in health:
		if other == id or float(health[other]) > 0.0 or not positions.get(other) is Vector2: continue
		var squared: float = (positions[id] as Vector2).distance_squared_to(positions[other])
		if squared <= distance and line_clear.is_valid() and line_clear.call(positions[id], positions[other]):
			best = other
			distance = squared
	return best


func snapshot() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: int in channels:
		rows.append({"rescuer": id, "target": channels[id]["target"], "progress": clampf(float(channels[id]["elapsed"]) / DURATION, 0.0, 1.0)})
	return rows


static func valid_snapshot(value: Variant, ids: Array) -> bool:
	if not value is Array or value.size() > ids.size(): return false
	var seen: Dictionary = {}
	for row: Variant in value:
		if not row is Dictionary or row.size() != 3 or not row.get("rescuer") is int or not row.get("target") is int: return false
		if not ids.has(row["rescuer"]) or not ids.has(row["target"]) or row["rescuer"] == row["target"] or seen.has(row["rescuer"]): return false
		if not CoopJourneySnapshot.number(row.get("progress"), 0.0, 1.0): return false
		seen[row["rescuer"]] = true
	return true
