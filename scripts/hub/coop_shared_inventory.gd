## Host-owned transfer storage. Moving an existing instance is not a new reward.
class_name CoopSharedInventory
extends RefCounted

const CAPACITY: int = 9
var slots: Array[Slot] = []
var version: int = 1


func _init() -> void:
	for index: int in range(CAPACITY): slots.append(Slot.new())


func transfer(member: CoopRunMember, operation: String, index: int, expected: int) -> String:
	if expected != version: return "公共背包已更新，请重试"
	var source: Slot
	var destination: Slot
	if operation == "shared_put":
		if index < 0 or index >= member.inventory.slots.size(): return "背包格不存在"
		source = member.inventory.slots[index]
		if source == null or source.item == null: return "来源格为空"
		if source.item.is_temporary: return "临时装备不能放入公共背包"
		for slot: Slot in slots:
			if slot.item == null:
				destination = slot
				break
		if destination == null: return "公共背包已满"
	elif operation == "shared_take":
		if index < 0 or index >= slots.size(): return "公共背包格不存在"
		source = slots[index]
		if source.item == null: return "该装备已被取走"
		var target: int = CoopRestTransactions._empty_inventory(member, false, source.item)
		if target < 0: return "没有可用的普通背包格"
		destination = member.inventory.slots[target]
	else: return "未知公共背包操作"
	destination.item = source.item
	source.item = null
	version += 1
	return ""
