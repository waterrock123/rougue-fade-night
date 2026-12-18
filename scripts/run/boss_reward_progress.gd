@tool
class_name BossRewardProgress
extends RefCounted

const FIXED_BAG_SLOTS := 3
const CHOICE_COUNT := 5
const CHARACTER_PATHS: Array[String] = [
	"res://character_resource/warrior/warrior.tres",
	"res://character_resource/scount/scount.tres",
	"res://character_resource/wizard/wizard.tres",
]
const ICON_DIRECTORY := "res://assets/Free - Raven Fantasy Icons/Separated Files/64x64/"
const ICONS := {
	"gem": "fc1845.png",
	"bag": "fc2031.png",
	"hand": "fc2172.png",
	"gloves": "fc2171.png",
	"gold": "fc113.png",
	"pill": "fc267.png",
	"deer": "fc2162.png",
	"double": "fc159.png",
}
const REWARDS := {
	"gem": ["远古宝石", "此后每次战斗的胜利奖励可免费刷新一次，不可累积。"],
	"bag": ["超大背包", "在固定奖励之外，再永久解锁 6 个背包格。"],
	"hand": ["第三只手", "永久增加 1 个装备栏位。"],
	"gloves": ["置换手套", "移除末尾 2 个装备栏位，原装备移入背包。每次进入修整期额外获得 5 次免费刷新，不可累积。"],
	"gold": ["一大袋钱", "下次进入修整期时，额外获得 10 金币。"],
	"pill": ["仙丹", "七项基础属性各永久增加 2 点。"],
	"deer": ["长腿鹿", "选路时可选下一列任意房间，无需连线，不能跳过整列。"],
	"double": ["替身灵", "随机切换为另一名角色。保留属性、技能和装备，后续升级奖励使用新角色的奖励池。"],
}

var settled_floors: Array[int] = []
var claimed_choices: Dictionary = {}
var pending_floor: int = -1
var options: Array[String] = []
var extra_battle_refreshes: int = 0
var battle_refreshes_remaining: int = 0
var extra_rest_refreshes: int = 0
var rest_refreshes_remaining: int = 0
var pending_rest_gold: int = 0
var ignore_route_connections: bool = false


func prepare_floor(floor: int, inventory: Inventory, rng: RandomNumberGenerator, test_key: String = "") -> bool:
	if floor < 0 or settled_floors.has(floor) or pending_floor >= 0 or inventory == null:
		return false
	settled_floors.append(floor)
	pending_floor = floor
	var pool: Array = REWARDS.keys()
	while options.size() < mini(CHOICE_COUNT, REWARDS.size()):
		options.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	if REWARDS.has(test_key) and not options.has(test_key):
		options[options.size() - 1] = test_key
	unlock_bag(inventory, FIXED_BAG_SLOTS)
	return true


func has_pending_choice(floor: int) -> bool:
	return pending_floor == floor and not options.is_empty()


func apply_choice(key: String, build: PlayerBuild, character: Character, rng: RandomNumberGenerator) -> Dictionary:
	if pending_floor < 0 or not options.has(key):
		return {"error": "该奖励不在本次选项中。"}
	if build == null or build.player_inventory == null or build.player_equipment == null or build.player_stats == null:
		return {"error": "当前构筑数据不完整，无法领取奖励。"}
	var next_character: Character = character
	match key:
		"gem":
			extra_battle_refreshes += 1
		"bag":
			unlock_bag(build.player_inventory, 6)
		"hand":
			build.player_equipment.equip_slots.append(Slot.new())
		"gloves":
			if not remove_equipment_slots(build.player_equipment, build.player_inventory, 2):
				return {"error": "请先留出常驻背包空位，用来存放最后两个栏位里的装备。"}
			extra_rest_refreshes += 5
		"gold":
			pending_rest_gold += 10
		"pill":
			for stat: String in PrimaryStatRewardRules.KEYS:
				PrimaryStatRewardRules.apply_to(build.player_stats, StringName(stat), 2.0)
		"deer":
			ignore_route_connections = true
		"double":
			next_character = _pick_other_character(character, rng)
			if next_character == null:
				return {"error": "目前没有可切换的其他角色。"}
		_:
			return {"error": "该奖励暂不可用。"}
	var receipt: Dictionary = {"key": key}
	if key == "double":
		receipt["character_name"] = next_character.character_name
	claimed_choices[str(pending_floor)] = receipt
	pending_floor = -1
	options.clear()
	return {"character": next_character}


static func _pick_other_character(current: Character, rng: RandomNumberGenerator) -> Character:
	var choices: Array[Character] = []
	for path: String in CHARACTER_PATHS:
		var candidate := load(path) as Character
		if candidate != null and (current == null or candidate.id != current.id):
			choices.append(candidate)
	return choices[rng.randi_range(0, choices.size() - 1)] if not choices.is_empty() else null


static func unlock_bag(inventory: Inventory, count: int) -> void:
	var remaining: int = count
	for slot: Slot in inventory.slots:
		if remaining <= 0:
			break
		if slot != null and slot.is_locked:
			slot.is_locked = false
			remaining -= 1
	for index: int in range(remaining):
		inventory.slots.append(Slot.new())


## Plan all item moves before removing any slot. Temporary unlocks are not safe destinations.
static func remove_equipment_slots(equipment: Equipment, inventory: Inventory, count: int) -> bool:
	if equipment == null or inventory == null or count <= 0 or equipment.equip_slots.size() <= count:
		return false
	var first_removed: int = equipment.equip_slots.size() - count
	var items: Array[Relic] = []
	for index: int in range(first_removed, equipment.equip_slots.size()):
		var slot: Slot = equipment.equip_slots[index]
		if slot != null and slot.item != null:
			items.append(slot.item)
	var destinations: Array[Slot] = []
	for slot: Slot in inventory.slots:
		if destinations.size() == items.size():
			break
		if slot != null and not slot.is_locked and slot.item == null:
			destinations.append(slot)
	if destinations.size() != items.size():
		return false
	for index: int in range(items.size()):
		destinations[index].item = items[index]
	equipment.equip_slots.resize(first_removed)
	return true


static func make_card(key: String) -> LevelUpReward:
	var card := LevelUpReward.new()
	card.id = StringName(key)
	card.title = REWARDS[key][0]
	card.desc = REWARDS[key][1]
	card.icon = load(ICON_DIRECTORY + ICONS[key]) as Texture2D
	return card


func get_save_data() -> Dictionary:
	return {
		"settled_floors": settled_floors.duplicate(),
		"claimed_choices": claimed_choices.duplicate(true),
		"pending_floor": pending_floor,
		"options": options.duplicate(),
		"extra_battle_refreshes": extra_battle_refreshes,
		"battle_refreshes_remaining": battle_refreshes_remaining,
		"extra_rest_refreshes": extra_rest_refreshes,
		"rest_refreshes_remaining": rest_refreshes_remaining,
		"pending_rest_gold": pending_rest_gold,
		"ignore_route_connections": ignore_route_connections,
	}


func restore(data: Dictionary) -> void:
	settled_floors.clear()
	for floor: Variant in data.get("settled_floors", []):
		var index := int(floor)
		if index >= 0 and not settled_floors.has(index):
			settled_floors.append(index)
	pending_floor = int(data.get("pending_floor", -1))
	claimed_choices.clear()
	var saved_choices: Variant = data.get("claimed_choices", {})
	if saved_choices is Dictionary:
		for floor: int in settled_floors:
			var receipt: Variant = saved_choices.get(str(floor))
			if floor != pending_floor and receipt is Dictionary and REWARDS.has(str(receipt.get("key", ""))):
				claimed_choices[str(floor)] = receipt.duplicate(true)
	options.clear()
	for option: Variant in data.get("options", []):
		var key := str(option)
		if REWARDS.has(key) and not options.has(key):
			options.append(key)
	extra_battle_refreshes = maxi(int(data.get("extra_battle_refreshes", 0)), 0)
	battle_refreshes_remaining = clampi(int(data.get("battle_refreshes_remaining", 0)), 0, extra_battle_refreshes)
	extra_rest_refreshes = maxi(int(data.get("extra_rest_refreshes", 0)), 0)
	rest_refreshes_remaining = clampi(int(data.get("rest_refreshes_remaining", 0)), 0, extra_rest_refreshes)
	pending_rest_gold = maxi(int(data.get("pending_rest_gold", 0)), 0)
	ignore_route_connections = bool(data.get("ignore_route_connections", false))
	_restore_known_legacy_choice()


func _restore_known_legacy_choice() -> void:
	if settled_floors.size() != 1 or pending_floor >= 0 or not claimed_choices.is_empty():
		return
	var possible: Array[String] = []
	if extra_battle_refreshes > 0:
		possible.append("gem")
	if extra_rest_refreshes > 0:
		possible.append("gloves")
	if ignore_route_connections:
		possible.append("deer")
	if pending_rest_gold > 0:
		possible.append("gold")
	if possible.size() == 1:
		claimed_choices[str(settled_floors[0])] = {"key": possible[0]}
