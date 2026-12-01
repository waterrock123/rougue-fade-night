## 范围主动技能的房主时序及只读表现数据；取消不会退还已支付的成本。
@tool
class_name CoopAreaSkillState
extends RefCounted

var casts: Dictionary = {}
var effects: Dictionary = {}
var weak: Dictionary = {}
var serial: int = 0


func request(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2, runtime: CoopSkillRuntime) -> bool:
	if runtime.definition(id, slot) == null or runtime.definition(id, slot).skill_id != &"fireball": return false
	if not runtime.enqueue(id, slot, sequence, aim, movement, casts.has(id)):
		return false
	var input: Dictionary = runtime.consume(id, slot)
	if input.is_empty():
		return false
	var key: String = String(runtime.definition(id, slot).skill_id)
	casts[id] = {"slot": slot, "skill_id": key, "aim": input["aim"], "remaining": 0.1}
	return true


func advance(delta: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for id: int in casts.keys():
		casts[id]["remaining"] = float(casts[id]["remaining"]) - delta
		if float(casts[id]["remaining"]) <= 0.0:
			var event: Dictionary = casts[id].duplicate()
			event["peer_id"] = id
			events.append(event)
			casts.erase(id)
	tick_visual(delta)
	return events


func tick_visual(delta: float) -> void:
	for id: int in effects.keys():
		effects[id]["remaining"] = float(effects[id]["remaining"]) - delta
		if float(effects[id]["remaining"]) <= 0.0: effects.erase(id)
	for id: int in weak.keys():
		weak[id] = float(weak[id]) - delta
		if float(weak[id]) <= 0.0: weak.erase(id)


func add_effect(kind: String, point: Vector2, facing: int = 1) -> void:
	# 密集斩击允许丢弃装饰火花，避免挤掉已经登记的爆炸反馈。
	if kind == "slash_hit" and effects.size() >= 16: return
	serial += 1
	effects[serial] = {"kind": kind, "position": point, "remaining": 0.35}
	if kind == "slash_hit": effects[serial]["facing"] = -1 if facing < 0 else 1
	while effects.size() > 16:
		effects.erase(effects.keys()[0])


func cancel(id: int) -> void:
	casts.erase(id)


func visual(id: int, _slot: int) -> Dictionary:
	return {"phase": "cast" if casts.has(id) else "", "facing": casts.get(id, {}).get("aim", Vector2.ZERO)}


func snapshot() -> Dictionary:
	return {"casts": casts.duplicate(true), "effects": effects.duplicate(true), "weak": weak.duplicate()}


func apply_snapshot(data: Dictionary) -> void:
	casts = data["casts"].duplicate(true)
	effects = data["effects"].duplicate(true)
	weak = data["weak"].duplicate()


func clear() -> void:
	casts.clear()
	effects.clear()
	weak.clear()
	serial = 0


static func valid_snapshot(data: Variant, ids: Array, layouts: Dictionary) -> bool:
	if not data is Dictionary: return false
	for key: String in ["casts", "effects", "weak"]:
		if not data.get(key) is Dictionary: return false
	if data["casts"].size() > ids.size() or data["effects"].size() > 16 or data["weak"].size() > 3: return false
	for id: Variant in data["casts"]:
		var row: Variant = data["casts"][id]
		if not ids.has(id) or not row is Dictionary: return false
		var slot: Variant = row.get("slot", 1)
		if not slot is int or slot < 1 or slot >= CoopSkillCatalog.MAX_SLOTS: return false
		if row.get("skill_id") != "fireball" or row.get("skill_id") != String(layouts.get(id, {}).get(slot, &"")): return false
		if not row.get("aim") is Vector2 or not row["aim"].is_finite() or not is_equal_approx(row["aim"].length_squared(), 1.0): return false
		if not _time(row.get("remaining"), 0.58): return false
	for id: Variant in data["effects"]:
		var row: Variant = data["effects"][id]
		if typeof(id) != TYPE_INT or not row is Dictionary or not row.get("kind") in ["shockwave", "explosion", "slash_hit"]: return false
		if row["kind"] == "slash_hit" and (not row.get("facing") is int or row["facing"] not in [-1, 1]): return false
		if not row.get("position") is Vector2 or not row["position"].is_finite() or row["position"].length_squared() > 1000000000000.0 or not _time(row.get("remaining"), 0.35): return false
	for id: Variant in data["weak"]:
		if typeof(id) != TYPE_INT or id < 0 or id >= 3 or not _time(data["weak"][id], 5.0): return false
	return true


static func _time(value: Variant, maximum: float) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) >= 0.0 and float(value) <= maximum
