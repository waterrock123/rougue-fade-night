@tool
class_name CoopFormationSnapshot
extends RefCounted


static func valid(value: Variant, ids: Array) -> bool:
	if not value is Dictionary or value.size() > ids.size(): return false
	for id: Variant in value:
		if not id is int or not ids.has(id): return false
		var row: Variant = value[id]
		if not row is Dictionary or row.size() != 3 or not row.get("active") is bool: return false
		if not CoopJourneySnapshot.number(row.get("remaining"), 0.0, 10.0): return false
		if not row.get("counts") is Array or row["counts"].size() != 3: return false
		for count: Variant in row["counts"]:
			if not CoopJourneySnapshot.integer(count, 0, 100000): return false
		if row["remaining"] == 0.0 and row["counts"] != [0, 0, 0]: return false
	return true
