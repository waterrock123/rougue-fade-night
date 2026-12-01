## 可信技能注册表。新增技能只需注册配置与执行器，不新增专用RPC。
@tool
class_name CoopSkillCatalog
extends RefCounted

const BASIC_SLOT: int = 0
const ACTIVE_SLOT: int = 1
const MAX_SLOTS: int = 7
static var definitions: Dictionary = {}
const ENERGY_RECOVERY: Resource = preload("res://custom_resource/player_energy_recovery.tres")


static func definition(key: StringName) -> CoopSkillDefinition:
	_ensure_defaults()
	return definitions.get(key) as CoopSkillDefinition


static func all_definitions() -> Array:
	_ensure_defaults()
	return definitions.values()


## 资源ID只用于匹配本地登记表，不允许由客户端传入新资源路径。
static func for_source(source: Resource) -> CoopSkillDefinition:
	if source == null: return null
	for entry: CoopSkillDefinition in all_definitions():
		var data: Resource = entry.source_data()
		if data != null and String(data.get("id")) == String(source.get("id")): return entry
	return null


static func _ensure_defaults() -> void:
	if not definitions.is_empty():
		return
	for path: String in ["res://custom_resource/coop_basic_shot.tres", "res://custom_resource/coop_sidestep_shot.tres", "res://custom_resource/coop_warrior_slash.tres", "res://custom_resource/coop_magic_missiles.tres"]:
		var entry: CoopSkillDefinition = load(path) as CoopSkillDefinition
		if entry != null:
			definitions[entry.skill_id] = entry
	for path: String in ["res://custom_resource/coop_shockwave.tres", "res://custom_resource/coop_fireball.tres", "res://custom_resource/coop_shield_spell.tres", "res://custom_resource/coop_haste_spell.tres"]:
		var entry: CoopSkillDefinition = load(path) as CoopSkillDefinition
		if entry != null: definitions[entry.skill_id] = entry
	var ice: CoopSkillDefinition = load("res://custom_resource/coop_ice_piton.tres") as CoopSkillDefinition
	definitions[ice.skill_id] = ice
	var club: CoopSkillDefinition = load("res://custom_resource/coop_axe_club.tres") as CoopSkillDefinition
	definitions[club.skill_id] = club
	var injection: CoopSkillDefinition = load("res://custom_resource/coop_instant_injection.tres") as CoopSkillDefinition
	definitions[injection.skill_id] = injection


static func register(entry: CoopSkillDefinition) -> bool:
	_ensure_defaults()
	if entry == null or not entry.valid() or definitions.has(entry.skill_id):
		return false
	definitions[entry.skill_id] = entry
	return true


static func default_loadout() -> Dictionary:
	return {BASIC_SLOT: &"scount_basic_shot", ACTIVE_SLOT: &"scount_sidestep_shot"}


static func character_loadout(character_id: String) -> Dictionary:
	match character_id:
		"scount": return default_loadout()
		"warrior": return {BASIC_SLOT: &"warrior_slash", ACTIVE_SLOT: &"shockwave"}
		"wizard": return {BASIC_SLOT: &"magic_missiles", ACTIVE_SLOT: &"fireball"}
	return {}


static func member_loadouts(members: Array) -> Dictionary:
	var layouts: Dictionary = {}
	for member: Dictionary in members:
		layouts[int(member["peer_id"])] = member.get("loadout", character_loadout(str(member["character_id"]))).duplicate()
	return layouts


static func input_action(slot: int) -> StringName:
	return StringName("ability_%d" % (slot + 1))


static func slot_definition(slot: int) -> CoopSkillDefinition:
	return definition(default_loadout().get(slot, &""))


static func regeneration_profiles(members: Array) -> Dictionary:
	var profiles: Dictionary = {}
	for member: Dictionary in members:
		var key: String = str(member["character_id"])
		if not CoopLobbyRules.valid_character(key): continue
		var stats: Resource = character_stats(key)
		if stats == null: continue
		profiles[int(member["peer_id"])] = {"period": ENERGY_RECOVERY.interval, "amount": maxf(EnergyRegeneration.tick_value(float(stats.get("base_energy_regen_tick_value")), float(stats.get("intelligence"))), 0.0)}
	return profiles


static func valid_input(slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	return slot >= 0 and slot < MAX_SLOTS and sequence >= 0 and sequence <= 2147483647 and aim.is_finite() and movement.is_finite() and is_finite(aim.length_squared()) and is_finite(movement.length_squared()) and aim.length_squared() >= 0.001


static func stat_profiles(members: Array) -> Dictionary:
	var profiles: Dictionary = {}
	for member: Dictionary in members:
		var key: String = str(member["character_id"])
		if not CoopLobbyRules.valid_character(key): continue
		var data: Resource = character_stats(key)
		var snapshot: SkillStatSnapshot = SkillStatSnapshot.from_character_data(data)
		if snapshot != null: profiles[int(member["peer_id"])] = snapshot
	return profiles


static func character_stats(key: String) -> Resource:
	var character: Resource = CoopLobbyRules.get_character(key)
	return character.get("start_stats") as Resource if character != null else null
