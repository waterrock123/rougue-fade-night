@tool
class_name CoopAxeStockSnapshot
extends RefCounted


static func valid(data: Variant, ids: Array) -> bool:
	if not data is Dictionary or data.size() > ids.size(): return false
	for id: Variant in data:
		if not id is int or not ids.has(id) or not CoopJourneySnapshot.integer(data[id], 0, 32): return false
	return true
