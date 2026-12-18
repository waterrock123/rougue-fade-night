## 联机成长白名单及纯数据规则。仅已审计技能可进入奖励，稳定ID不接受资源路径。
@tool
class_name CoopSkillProgression
extends RefCounted

const ACTIVE_OWNED_LIMIT := 6
const ACTIVE_EQUIPPED_LIMIT := 4
const PASSIVE_LIMIT := 2

const PASSIVES: Dictionary = {
	"002": "res://passive_skill/002_strong_body.tres",
	"003": "res://passive_skill/003_healthy.tres",
	"007": "res://passive_skill/007_iron_body.tres",
	"008": "res://passive_skill/008_invincible_body.tres",
	"044": "res://passive_skill/044_well_connected.tres",
	"045": "res://passive_skill/045_battle_formation.tres",
	"046": "res://passive_skill/046_scatter_luck.tres",
	"047": "res://passive_skill/047_shared_fate.tres",
}
var character_id: String = ""
var owned: Array[String] = []
var equipped: Array[String] = []
var passives: Array[String] = []
var extra: Array[String] = []


static func passive(key: String) -> Resource:
	return load(PASSIVES[key]) as Resource if PASSIVES.has(key) else null


static func valid_reward(key: String) -> bool:
	if PrimaryStatRewardRules.KEYS.has(key): return true
	if key.begins_with("passive:"): return PASSIVES.has(key.trim_prefix("passive:"))
	if key.begins_with("active:"):
		var entry: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(key.trim_prefix("active:")))
		return entry != null and not entry.is_basic
	return false


func configure(key: String) -> void:
	character_id = key
	owned.clear()
	equipped.clear()
	passives.clear()
	extra.clear()
	var layout: Dictionary = CoopSkillCatalog.character_loadout(key)
	for slot: int in layout:
		if slot == 0: continue
		owned.append(String(layout[slot]))
		equipped.append(String(layout[slot]))


func layout() -> Dictionary:
	var result: Dictionary = {0: CoopSkillCatalog.character_loadout(character_id)[0]}
	for index: int in range(equipped.size()): result[index + 1] = StringName(equipped[index])
	var extra_slot: int = ACTIVE_EQUIPPED_LIMIT + 1
	for key: String in extra:
		if equipped.has(key): continue
		if extra_slot >= CoopSkillCatalog.MAX_SLOTS: break
		result[extra_slot] = StringName(key)
		extra_slot += 1
	return result


## 开局只发已审计、归属匹配的初始主动技能，不以属性奖励补位。
func starting_options(random: RandomNumberGenerator, count: int) -> Array[String]:
	var pool: Array[String] = []
	for entry: CoopSkillDefinition in CoopSkillCatalog.all_definitions():
		if entry.is_basic or owned.has(String(entry.skill_id)): continue
		var data: Resource = entry.source_data()
		if data == null or bool(data.get("is_upgrade_skill")): continue
		var allowed: Array = data.get("allowed_character_ids")
		if allowed.is_empty() or allowed.has(StringName(character_id)): pool.append("active:" + String(entry.skill_id))
	var result: Array[String] = []
	while not pool.is_empty() and result.size() < count:
		var index: int = random.randi_range(0, pool.size() - 1)
		result.append(pool[index])
		pool.remove_at(index)
	return result


## 每次穿戴快照重建来源，而非向永久技能列表追加；同技能多件来源只显示一次。
func set_equipment(gear: Resource) -> void:
	extra.clear()
	for slot: Resource in gear.get("equip_slots"):
		if slot == null or slot.item == null or slot.item.is_consumable: continue
		var effects: Array = slot.item.effects.duplicate()
		if slot.item.leveltip == 1: effects.append_array(slot.item.great_effects)
		for effect: Resource in effects:
			if effect == null or (effect.get_script() as Script).resource_path != "res://relic_effect/grant_active_skill_effect.gd": continue
			var entry: CoopSkillDefinition = CoopSkillCatalog.for_source(effect.skill_data)
			if entry != null and not entry.is_basic and not extra.has(String(entry.skill_id)): extra.append(String(entry.skill_id))


func move_equipped(owned_index: int, target: int) -> bool:
	if owned_index < 0 or owned_index >= owned.size() or target < 0 or target >= ACTIVE_EQUIPPED_LIMIT: return false
	var key: String = owned[owned_index]
	var current: int = equipped.find(key)
	if current >= 0:
		if target >= equipped.size(): return false
		var swapped: String = equipped[target]
		equipped[target] = key
		equipped[current] = swapped
	elif target < equipped.size(): equipped[target] = key
	elif equipped.size() < ACTIVE_EQUIPPED_LIMIT: equipped.append(key)
	else: return false
	return true


func options(round_index: int, random: RandomNumberGenerator, count: int, excluded_passives: Array[String] = []) -> Array[String]:
	count = clampi(count, 1, PrimaryStatRewardRules.KEYS.size())
	var result: Array[String] = []
	var pool: Array[String] = []
	if round_index % 3 == 0:
		for key: String in passives:
			for upgrade: Resource in passive(key).get("upgrade_options"):
				var target: String = str(upgrade.get("id"))
				# 已拥有升级分支后仍可能重新学到基础技能，不能再发一个无法领取的同名升级。
				if PASSIVES.has(target) and _passive_allowed(target) and not passives.has(target) and not result.has("passive:" + target): result.append("passive:" + target)
		for key: String in PASSIVES:
			if excluded_passives.has(key): continue
			if _passive_allowed(key) and not passives.has(key) and not bool(passive(key).get("is_upgrade_skill")) and (passives.size() < PASSIVE_LIMIT or _all_final()): pool.append("passive:" + key)
	elif round_index % 3 == 1 and owned.size() < ACTIVE_OWNED_LIMIT:
		for entry: CoopSkillDefinition in CoopSkillCatalog.all_definitions():
			if entry.is_basic or owned.has(String(entry.skill_id)): continue
			var data: Resource = entry.source_data()
			if data == null: continue
			var allowed: Array = data.get("allowed_character_ids")
			if allowed.is_empty() or allowed.has(StringName(character_id)): pool.append("active:" + String(entry.skill_id))
	while not pool.is_empty() and result.size() < count:
		var index: int = random.randi_range(0, pool.size() - 1)
		result.append(pool[index])
		pool.remove_at(index)
	# 审核池暂时不够五项时，用属性补齐，不投放未适配技能。始终保留一个属性退路。
	var attributes: Array[String] = PrimaryStatRewardRules.KEYS.duplicate()
	while result.size() >= count: result.pop_back()
	while result.size() < count and not attributes.is_empty():
		var index: int = random.randi_range(0, attributes.size() - 1)
		result.append(attributes[index])
		attributes.remove_at(index)
	return result


func acquire(key: String) -> bool:
	if key.begins_with("active:"):
		var id: String = key.trim_prefix("active:")
		if not valid_reward(key) or owned.has(id) or owned.size() >= ACTIVE_OWNED_LIMIT: return false
		var data: Resource = CoopSkillCatalog.definition(StringName(id)).source_data()
		if data == null: return false
		var allowed: Array = data.get("allowed_character_ids")
		if not allowed.is_empty() and not allowed.has(StringName(character_id)): return false
		owned.append(id)
		if equipped.size() < ACTIVE_EQUIPPED_LIMIT: equipped.append(id)
		return true
	var id: String = key.trim_prefix("passive:")
	if not key.begins_with("passive:") or not PASSIVES.has(id) or passives.has(id): return false
	if not _passive_allowed(id): return false
	for index: int in range(passives.size()):
		for upgrade: Resource in passive(passives[index]).get("upgrade_options"):
			if str(upgrade.get("id")) == id:
				passives[index] = id
				return true
	if bool(passive(id).get("is_upgrade_skill")): return false
	if passives.size() >= PASSIVE_LIMIT:
		if not _all_final(): return false
		passives.pop_front()
	passives.append(id)
	return true


func toggle(index: int) -> bool:
	if index < 0 or index >= owned.size(): return false
	var key: String = owned[index]
	if equipped.has(key): equipped.erase(key)
	elif equipped.size() < ACTIVE_EQUIPPED_LIMIT: equipped.append(key)
	else: return false
	return true


func _all_final() -> bool:
	for key: String in passives:
		if not (passive(key).get("upgrade_options") as Array).is_empty(): return false
	return true


func _passive_allowed(key: String) -> bool:
	var data: Resource = passive(key)
	if data == null: return false
	var allowed: Array = data.get("allowed_character_ids")
	return allowed.is_empty() or allowed.has(StringName(character_id))


func snapshot() -> Dictionary:
	return {"owned": owned.duplicate(), "equipped": equipped.duplicate(), "passives": passives.duplicate(), "extra": extra.duplicate()}
