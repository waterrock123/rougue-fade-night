## 战后界面的纯数据协议。只传本人的库存与货架，不接收资源路径或对象。
@tool
class_name CoopJourneySnapshot
extends RefCounted

const OPERATIONS: Array[String] = ["reward", "reward_refresh", "buy", "equip", "unequip", "sell", "discard", "refresh", "freeze", "freeze_all", "upgrade", "ready", "skill_toggle", "skill_move", "bag_swap", "unequip_to", "equipment_swap", "shared_put", "shared_take"]
const DISPLAY_STATS: Array[String] = ["constitution", "strength", "dexterity", "intelligence", "speed", "charm", "luck", "move_speed", "crit_chance", "crit_damage", "dodge_rate", "static_damage_reduction", "damage_reduction_rate", "cooldown_reduction", "poise_damage_multiplier"]


static func valid(data: Variant, ids: Array, local_id: int) -> bool:
	if not data is Dictionary: return false
	if not valid_shared(data): return false
	if data.has("display_stats") and not valid_display_stats(data["display_stats"]): return false
	if data.has("opening") and not data["opening"] is bool: return false
	if data.has("shopkeeper_name") and (not data["shopkeeper_name"] is String or data["shopkeeper_name"].length() > 64): return false
	for key: String in ["serial", "ticket", "round", "version"]:
		if not integer(data.get(key), 1, 2147483647): return false
	if data.get("phase") not in ["reward", "waiting", "rest"] or not data.get("ready") is bool or not data.get("can_advance") is bool: return false
	if not _team(data.get("team"), ids, local_id, data): return false
	for key: String in ["gold", "refresh_cost", "shop_level"]:
		if not integer(data.get(key), 0, 1000000): return false
	if not integer(data.get("upgrade_cost"), -1, 1000000): return false
	if data.has("upgrade_slots") and not integer(data["upgrade_slots"], 0, 128): return false
	if data.has("free_refresh_count") and not integer(data["free_refresh_count"], 0, 1000000): return false
	if data.has("reward_refresh_count") and not integer(data["reward_refresh_count"], 0, 1000000): return false
	if not integer(data.get("free_choice_count"), 0, 128) or not integer(data.get("free_choice_level"), -1, 1000000): return false
	if (data["free_choice_count"] == 0) != (data["free_choice_level"] == -1): return false
	if data["free_choice_count"] > 0 and (not data.get("stock") is Array or data["stock"].size() < 3): return false
	if not number(data.get("max_health"), 1.0, 100000000.0) or not number(data.get("max_energy"), 0.0, 100000000.0): return false
	if not number(data.get("health"), 0.0, data["max_health"]) or not number(data.get("energy"), 0.0, data["max_energy"]): return false
	if not data.get("stats") is Dictionary or data["stats"].size() != PrimaryStatRewardRules.KEYS.size(): return false
	for key: String in PrimaryStatRewardRules.KEYS:
		if not number(data["stats"].get(key), -1000000.0, 1000000.0): return false
	if not number(data.get("reward_amount"), 0.0, 1000.0) or not data.get("rewards") is Array: return false
	if data["rewards"].size() > 7 or (data["phase"] != "reward" and not data["rewards"].is_empty()): return false
	var seen: Dictionary = {}
	for key: Variant in data["rewards"]:
		if not key is String or not CoopSkillProgression.valid_reward(key) or seen.has(key): return false
		if data.get("opening", false) and not key.begins_with("active:"): return false
		seen[key] = true
	if data.has("skills") and not valid_skills(data["skills"]): return false
	for key: String in ["stock", "inventory", "equipment"]:
		if not _slots(data.get(key)): return false
	if not data.get("frozen") is Array or data["frozen"].size() != data["stock"].size(): return false
	for frozen: Variant in data["frozen"]:
		if not frozen is bool: return false
	return data.get("message") is String and data["message"].length() <= 160


static func valid_display_stats(values: Variant) -> bool:
	if not values is Dictionary or values.size() != DISPLAY_STATS.size(): return false
	for key: String in DISPLAY_STATS:
		if not number(values.get(key), -100000000.0, 100000000.0): return false
	return true


static func valid_shared(data: Dictionary) -> bool:
	if not data.has("shared_inventory") and not data.has("shared_version"): return true
	return integer(data.get("shared_version"), 1, 2147483647) and _slots(data.get("shared_inventory")) and data["shared_inventory"].size() == 9


static func valid_skills(data: Variant) -> bool:
	if not data is Dictionary: return false
	if data.has("extra"):
		if not data["extra"] is Array or data["extra"].size() > 128: return false
		var granted: Dictionary = {}
		for key: Variant in data["extra"]:
			if not key is String or granted.has(key) or not CoopSkillProgression.valid_reward("active:" + key): return false
			granted[key] = true
	for key: String in ["owned", "equipped", "passives"]:
		if not data.get(key) is Array or data[key].size() > {"owned": 6, "equipped": 4, "passives": 2}[key]: return false
		var seen: Dictionary = {}
		for id: Variant in data[key]:
			if not id is String or seen.has(id): return false
			if key == "passives":
				if not CoopSkillProgression.PASSIVES.has(id): return false
			elif not CoopSkillProgression.valid_reward("active:" + id): return false
			if key == "equipped" and not data["owned"].has(id): return false
			seen[id] = true
	return true


static func _team(rows: Variant, ids: Array, local_id: int, data: Dictionary) -> bool:
	if not rows is Array or rows.size() != ids.size(): return false
	var seen: Dictionary = {}
	var all_ready: bool = true
	for row: Variant in rows:
		if not row is Dictionary or not row.get("id") is int or not ids.has(row["id"]) or seen.has(row["id"]): return false
		if not row.get("name") is String or row["name"].length() > 80 or row.get("phase") not in ["reward", "waiting", "rest"] or not row.get("ready") is bool: return false
		if row["phase"] != "rest" and row["ready"]: return false
		if row["id"] == local_id and (row["phase"] != data["phase"] or row["ready"] != data["ready"]): return false
		seen[row["id"]] = true
		all_ready = all_ready and row["phase"] == "rest" and row["ready"]
	return seen.has(local_id) and data["can_advance"] == all_ready


static func _slots(rows: Variant) -> bool:
	if not rows is Array or rows.size() > 128: return false
	for row: Variant in rows:
		if not row is Dictionary or not row.get("id") is String or row["id"].length() > 128: return false
		if row["id"].contains("/") or row["id"].contains("\\") or row["id"].contains(":"): return false
		if not row.get("upgraded") is bool or not row.get("locked") is bool: return false
		if not integer(row.get("price"), 0, 1000000) or not integer(row.get("sell"), 0, 1000000): return false
	return true


static func integer(value: Variant, minimum: int, maximum: int) -> bool:
	return typeof(value) == TYPE_INT and value >= minimum and value <= maximum


static func number(value: Variant, minimum: float, maximum: float) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and value >= minimum and value <= maximum
