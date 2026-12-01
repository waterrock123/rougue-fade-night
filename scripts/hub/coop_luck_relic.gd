class_name CoopLuckRelic
extends RefCounted

const ID: String = "214"
const PASSIVE_KEY: String = "passive:046"
const PATH: String = "res://relics/special/214_一缕运气.tres"
const MODIFIER_KEY: String = "coop_luck_relics"


static func is_luck(item: Relic) -> bool:
	return item != null and item.id == ID


## Build the entire conversion before mutating the inventory or the character.
static func plan(inventory: Inventory, points: int) -> Dictionary:
	var upgraded: int = floori(maxi(points, 0) / 3.0)
	var normal: int = maxi(points, 0) % 3
	var count: int = upgraded + normal
	var slots: Array[Slot] = []
	for index: int in range(inventory.slots.size()):
		if slots.size() == count: break
		var slot: Slot = inventory.slots[index]
		if slot != null and slot.item == null and not inventory.is_slot_locked_for_use(index): slots.append(slot)
	if slots.size() != count: return {}
	return {"slots": slots, "upgraded": upgraded}


static func refresh(actor: CoopAuthorityEntity, inventory: Inventory, equipment: Equipment) -> void:
	var amount: int = 0
	for slot: Slot in _slots(inventory, equipment):
		if slot == null or not is_luck(slot.item): continue
		amount += 3 if slot.item.leveltip == Relic.LevelTip.LEVELUP else 1
	if amount == 0:
		actor.stats_controller.clear_effect_modifiers(MODIFIER_KEY)
	else:
		var mods: Array[Modifier] = [Modifier.create_flat(&"luck", amount)]
		actor.stats_controller.set_effect_modifiers(MODIFIER_KEY, mods)


static func spend_upgrade(actor: CoopAuthorityEntity, inventory: Inventory, equipment: Equipment) -> bool:
	for slot: Slot in _slots(inventory, equipment):
		if slot == null or not is_luck(slot.item) or slot.item.leveltip != Relic.LevelTip.LEVELUP: continue
		slot.item = null
		refresh(actor, inventory, equipment)
		actor.apply_heal(actor.get_runtime_max_health() * 0.5)
		return true
	return false


static func _slots(inventory: Inventory, equipment: Equipment) -> Array[Slot]:
	var result: Array[Slot] = []
	for index: int in range(inventory.slots.size()):
		if not inventory.is_slot_locked_for_use(index): result.append(inventory.slots[index])
	result.append_array(equipment.equip_slots)
	return result
