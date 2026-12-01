## 通用成本与输入运行时：每人共享能量，每技能槽独立冷却、序号和最多一次输入缓冲。
@tool
class_name CoopSkillRuntime
extends RefCounted
signal energy_changed(id: int, amount: float)

const MAX_ENERGY: float = 30.0
var energy: Dictionary = {}
var loadouts: Dictionary = {}
var cooldowns: Dictionary = {}
var sequences: Dictionary = {}
var pending: Dictionary = {}
var visuals: Dictionary = {}
var last_rejection: String = ""
var regen_profiles: Dictionary = {}
var regen_elapsed: Dictionary = {}
var max_energy: Dictionary = {}
var cooldown_reduction: Dictionary = {}
var cooldown_provider: Callable


func begin(ids: Array, layouts: Dictionary = {}) -> bool:
	var chosen: Dictionary = {}
	for id: int in ids:
		var layout: Dictionary = layouts.get(id, CoopSkillCatalog.default_loadout())
		if not valid_loadout(layout):
			return false
		chosen[id] = layout.duplicate()
	energy.clear()
	max_energy.clear()
	cooldown_reduction.clear()
	regen_elapsed.clear()
	regen_profiles.clear()
	loadouts = chosen
	cooldowns.clear()
	sequences.clear()
	pending.clear()
	visuals.clear()
	last_rejection = ""
	for id: int in ids:
		energy[id] = MAX_ENERGY
		for slot: int in loadouts[id].keys():
			times(slot)[id] = 0.0
			serials(slot)[id] = -1
	return true


static func valid_loadout(layout: Dictionary) -> bool:
	var used: Dictionary = {}
	for slot: Variant in layout:
		if typeof(slot) != TYPE_INT or slot < 0 or slot >= CoopSkillCatalog.MAX_SLOTS or not typeof(layout[slot]) in [TYPE_STRING, TYPE_STRING_NAME]:
			return false
		var entry: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(layout[slot]))
		if entry == null or not entry.valid() or used.has(entry.skill_id):
			return false
		if entry.is_basic != (slot == CoopSkillCatalog.BASIC_SLOT):
			return false
		used[entry.skill_id] = true
	return layout.has(CoopSkillCatalog.BASIC_SLOT)


func definition(id: int, slot: int) -> CoopSkillDefinition:
	return CoopSkillCatalog.definition(StringName(loadouts.get(id, {}).get(slot, &"")))


func maximum_energy(id: int) -> float:
	return float(max_energy.get(id, MAX_ENERGY))


func times(slot: int) -> Dictionary:
	if not cooldowns.has(slot):
		cooldowns[slot] = {}
	return cooldowns[slot]


func serials(slot: int) -> Dictionary:
	if not sequences.has(slot):
		sequences[slot] = {}
	return sequences[slot]


func inputs(slot: int) -> Dictionary:
	if not pending.has(slot):
		pending[slot] = {}
	return pending[slot]


func enqueue(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2, blocked: bool = false) -> bool:
	last_rejection = ""
	var entry: CoopSkillDefinition = definition(id, slot)
	if entry == null or not energy.has(id):
		return _reject("unknown_slot")
	if not CoopSkillCatalog.valid_input(slot, sequence, aim, movement):
		return _reject("invalid_input")
	if sequence <= int(serials(slot).get(id, -1)):
		return _reject("stale_sequence")
	serials(slot)[id] = sequence
	if blocked:
		return _reject("busy")
	if entry.input_buffer <= 0.0 and float(times(slot)[id]) > 0.000001:
		return _reject("cooldown")
	if float(energy[id]) < entry.cost():
		return _reject("energy")
	var snapshot: SkillInputSnapshot = SkillInputSnapshot.from_directions(Vector2.ZERO, aim, movement)
	inputs(slot)[id] = {"aim": snapshot.aim_position, "movement": snapshot.movement, "remaining": entry.input_buffer}
	return true


## 执行器确认可执行后才扣费，不能先扣冷却再发现没有弹丸容量。
func consume(id: int, slot: int) -> Dictionary:
	var entry: CoopSkillDefinition = definition(id, slot)
	if entry == null or not inputs(slot).has(id) or float(times(slot)[id]) > 0.000001:
		return {}
	if float(energy[id]) < entry.cost():
		inputs(slot).erase(id)
		_reject("energy")
		return {}
	var event: Dictionary = inputs(slot)[id]
	inputs(slot).erase(id)
	energy[id] = float(energy[id]) - entry.cost()
	energy_changed.emit(id, float(energy[id]))
	var duration: float = entry.cooldown_seconds() * (1.0 - clampf(float(cooldown_reduction.get(id, 0.0)), 0.0, 0.9))
	times(slot)[id] = float(cooldown_provider.call(id, slot, duration)) if cooldown_provider.is_valid() else duration
	return event


func tick(delta: float) -> void:
	var step: float = maxf(delta, 0.0)
	for slot: int in cooldowns.keys():
		for id: int in cooldowns[slot].keys():
			cooldowns[slot][id] = maxf(float(cooldowns[slot][id]) - step, 0.0)
	for slot: int in pending.keys():
		for id: int in pending[slot].keys():
			pending[slot][id]["remaining"] = float(pending[slot][id]["remaining"]) - step
			if float(pending[slot][id]["remaining"]) <= 0.0:
				pending[slot].erase(id)


func cancel(id: int) -> void:
	for slot: int in pending.keys():
		pending[slot].erase(id)
	visuals.erase(id)


## 仅房主战斗步调用；客户端的tick仍只平滑冷却，不能自行恢复能量。
func regenerate(delta: float, alive: Array) -> void:
	for id: int in energy.keys():
		if not alive.has(id):
			regen_elapsed.erase(id)
			continue
		var profile: Dictionary = regen_profiles.get(id, {})
		if profile.is_empty(): continue
		var result: Dictionary = EnergyRegeneration.advance(float(energy[id]), maximum_energy(id), float(regen_elapsed.get(id, 0.0)), delta, float(profile["period"]), float(profile["amount"]))
		energy[id] = result["energy"]
		energy_changed.emit(id, float(energy[id]))
		regen_elapsed[id] = result["elapsed"]


func _reject(reason: String) -> bool:
	last_rejection = reason
	return false


func snapshot() -> Dictionary:
	var slots: Dictionary = {}
	for id: int in loadouts.keys():
		slots[id] = {}
		for slot: int in loadouts[id].keys():
			var visual: Dictionary = visuals.get(id, {}).get(slot, {})
			slots[id][slot] = {"skill_id": String(loadouts[id][slot]), "cooldown": times(slot)[id], "phase": str(visual.get("phase", "")), "invulnerable": bool(visual.get("invulnerable", false))}
			for flag: String in ["blocks_movement", "blocks_basic"]: slots[id][slot][flag] = bool(visual.get(flag, false))
	return {"energy": energy.duplicate(), "slots": slots, "max_energy": _maximum_snapshot()}


func _maximum_snapshot() -> Dictionary:
	var result: Dictionary = {}
	for id: int in energy.keys(): result[id] = maximum_energy(id)
	return result


func apply_snapshot(data: Dictionary) -> bool:
	if not valid_snapshot(data, loadouts.keys(), loadouts):
		return false
	for id: int in energy.keys():
		max_energy[id] = float(data.get("max_energy", {}).get(id, MAX_ENERGY))
		energy[id] = float(data["energy"][id])
		visuals[id] = data["slots"][id].duplicate(true)
		for slot: int in loadouts[id].keys():
			times(slot)[id] = float(data["slots"][id][slot]["cooldown"])
	return true


static func valid_snapshot(data: Variant, ids: Array, expected: Dictionary = {}) -> bool:
	if not data is Dictionary or not data.get("energy") is Dictionary or not data.get("slots") is Dictionary:
		return false
	if data.has("max_energy") and (not data["max_energy"] is Dictionary or data["max_energy"].size() != ids.size()): return false
	if data["energy"].size() != ids.size() or data["slots"].size() != ids.size():
		return false
	for id: int in ids:
		if data.has("max_energy") and not data["max_energy"].has(id): return false
		var amount: Variant = data["energy"].get(id)
		var maximum: Variant = data.get("max_energy", {}).get(id, MAX_ENERGY)
		if not _number(maximum, 1000000.0): return false
		if not _number(amount, float(maximum)) or not data["slots"].get(id) is Dictionary:
			return false
		var layout: Dictionary = expected.get(id, CoopSkillCatalog.default_loadout())
		var rows: Dictionary = data["slots"][id]
		if rows.size() != layout.size():
			return false
		for slot: int in layout.keys():
			var row: Variant = rows.get(slot)
			var entry: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(layout[slot]))
			if not row is Dictionary or entry == null or typeof(row.get("skill_id")) != TYPE_STRING or row["skill_id"] != String(entry.skill_id):
				return false
			for flag: String in ["blocks_movement", "blocks_basic"]:
				if row.has(flag) and not row[flag] is bool: return false
			if not _number(row.get("cooldown"), entry.cooldown_seconds()) or typeof(row.get("phase")) != TYPE_STRING or not entry.allowed_phases.has(row["phase"]) or typeof(row.get("invulnerable")) != TYPE_BOOL:
				return false
	return true


static func _number(value: Variant, maximum: float) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) >= 0.0 and float(value) <= maximum
