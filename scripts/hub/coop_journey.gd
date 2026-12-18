## 房主的联机局内流程。资料随等候室本次出发存活，不写入单人或局外存档。
class_name CoopJourney
extends Node

const CONFIG: CoopJourneyConfig = preload("res://custom_resource/coop_journey_config.tres")
var flow: CoopJourneyFlow = CoopJourneyFlow.new()
var members: Dictionary = {}
var names: Dictionary = {}
var serial: int = 0
var resource_cloner: Callable
var opening: bool = false
var shared_inventory: CoopSharedInventory = CoopSharedInventory.new()
var last_team_rest_bonus_ticket: int = -1


func begin_starting(ticket: int) -> bool:
	if opening or flow.in_rest or members.is_empty(): return false
	for member: CoopRunMember in members.values(): member.enter_starting_rewards()
	for member: CoopRunMember in members.values():
		if member.rewards.is_empty(): return false
	opening = true
	return flow.finish_battle(ticket)


func finish_starting() -> bool:
	if not opening: return false
	for phase: String in flow.phases.values():
		if phase != "rest": return false
	opening = false
	flow.begin(members.keys())
	return true


func configure(roster: Array, seed_value: int) -> bool:
	shared_inventory = CoopSharedInventory.new()
	last_team_rest_bonus_ticket = -1
	if not CoopLobbyRules.valid_party_size(roster.size()): return false
	var seen: Dictionary = {}
	for entry: Dictionary in roster:
		var id: int = int(entry.get("peer_id", 0))
		if id <= 0 or seen.has(id): return false
		seen[id] = true
	if not seen.has(1): return false
	for entry: Dictionary in roster:
		var id: int = int(entry["peer_id"])
		var character: Character = CoopLobbyRules.get_character(str(entry["character_id"])) as Character
		if character == null or character.start_stats == null: return false
		var member: CoopRunMember = CoopRunMember.new()
		member.resource_cloner = resource_cloner
		member.configure(character, seed_value ^ id, self, CONFIG)
		members[id] = member
		names[id] = str(entry["name"])
	flow.begin(members.keys())
	return members.size() == roster.size()


func get_member(id: int) -> CoopRunMember:
	return members.get(id)


func bag_for(id: int, locked: bool, runtime: Node = null) -> Dictionary:
	var member: CoopRunMember = members[id]
	var gear: Equipment = member.equipment
	var health: float = member.health
	var actor: CoopAuthorityEntity = member.preview
	if is_instance_valid(runtime) and runtime.get("consumables").has(id):
		gear = runtime.get("consumables")[id].equipment
		var active: CoopAuthorityEntity = runtime.get("players").get(id)
		if is_instance_valid(active):
			actor = active
			health = actor.current_health
	return {"shared_inventory": _slots(shared_inventory.slots), "shared_version": shared_inventory.version, "version": member.version, "locked": locked, "skills": member.skill_progression.snapshot(), "inventory": _slots(member.inventory.slots), "equipment": _slots(gear.equip_slots), "display_stats": _display_stats_for(actor), "health": health, "max_health": actor.max_health, "character_id": String(member.character.id)}


func edit_bag(id: int, version: int, operation: String, index: int, other: int) -> String:
	var member: CoopRunMember = members.get(id)
	if member == null or member.version != version: return "资料已更新，请重试"
	if operation not in ["equip", "unequip", "discard", "skill_toggle", "skill_move", "bag_swap", "unequip_to", "equipment_swap"]: return "当前只允许整理背包及技能"
	var reason: String = ""
	if operation == "skill_toggle":
		if not member.skill_progression.toggle(index): return "最多携带4个主动技能"
	elif operation == "skill_move":
		if not member.skill_progression.move_equipped(index, other): return "无法调整技能位置"
	else: reason = CoopRestTransactions.apply(member, operation, index, other)
	if reason.is_empty():
		member.deliver_vault_relics()
		member.refresh_preview()
		member.version += 1
	return reason


func finish_battle(ticket: int, runtime: CoopSharedAbilityRuntime) -> bool:
	if not is_instance_valid(runtime) or not _can_capture_battle(runtime): return false
	if not flow.finish_battle(ticket): return false
	for id: int in members:
		var member: CoopRunMember = members[id]
		member.capture(runtime.players[id], runtime.consumables[id])
		member.enter_rewards()
	return true


## 先验证完整名单和全员资料，再改阶段；避免半队已领奖、另一半实体失效造成软锁。
func _can_capture_battle(runtime: CoopSharedAbilityRuntime) -> bool:
	if runtime.model == null or runtime.model.result != "胜利" or members.is_empty(): return false
	if runtime.players.size() != members.size() or runtime.consumables.size() != members.size() or runtime.model.players.size() != members.size(): return false
	for id: int in members:
		if not runtime.players.has(id) or not runtime.consumables.has(id) or not runtime.model.players.has(id): return false
		var actor_value: Variant = runtime.players[id]
		var inventory_value: Variant = runtime.consumables[id]
		if not is_instance_valid(actor_value) or not actor_value is CoopAuthorityEntity: return false
		if not is_instance_valid(inventory_value) or not inventory_value is CoopConsumableRuntime: return false
		var actor: CoopAuthorityEntity = actor_value
		var inventory: CoopConsumableRuntime = inventory_value
		if not is_instance_valid(actor.stats_controller) or inventory.entity != actor: return false
		if inventory.equipment == null or not is_instance_valid(members[id].preview): return false
		if not CoopCombatState._health_valid(runtime.model.players[id], 1000000.0): return false
		if not is_finite(actor.current_health) or not is_finite(actor.current_energy) or actor.current_health < 0.0 or actor.current_energy < 0.0: return false
	return true


## 版本、阶段、身份均在房主验证；失败不扣费、不修改版本，快照会告知实际原因。
func act(id: int, ticket: int, version: int, operation: String, index: int, other: int = -1) -> String:
	var member: CoopRunMember = members.get(id)
	if member == null or not flow.in_rest or ticket != flow.battle_ticket: return "当前不处于可操作的修整期"
	if member.version != version: return "资料已更新，请重试"
	member.merge_notice = ""
	if operation == "reward_refresh":
		if flow.phases[id] != "reward" or not member.reroll_rewards(): return "当前无法刷新奖励或刷新次数不足"
		return ""
	if operation == "reward":
		if flow.phases[id] != "reward" or index < 0 or index >= member.rewards.size(): return "奖励已经领取或选项无效"
		if not member.choose_reward(index): return "奖励无法应用"
		flow.choose_reward(id)
		if flow.phases[id] == "rest" and not opening:
			_grant_team_rest_bonuses()
			for participant: CoopRunMember in members.values():
				participant.refresh_stock(false)
				participant.version += 1
		return ""
	if opening: return "请先等待全员选择开局技能"
	if operation == "ready":
		if index not in [0, 1] or not flow.set_ready(id, index == 1): return "无法改变准备状态"
		member.version += 1
		return ""
	if not flow.can_edit(id): return "准备后不能操作，请先取消准备"
	if operation == "skill_toggle":
		if not member.skill_progression.toggle(index): return "最多携带4个主动技能，请先卸下一个"
		member.version += 1
		return ""
	if operation == "skill_move":
		if not member.skill_progression.move_equipped(index, other): return "无法调整技能位置"
		member.version += 1
		return ""
	var reason: String = shared_inventory.transfer(member, operation, index, other) if operation in ["shared_put", "shared_take"] else CoopRestTransactions.apply(member, operation, index, other)
	if reason.is_empty():
		member.deliver_vault_relics()
		member.refresh_preview()
		member.version += 1
	return reason


func advance() -> bool:
	if not flow.can_advance(): return false
	for member: CoopRunMember in members.values(): member.leave_rest()
	return flow.advance()


func _grant_team_rest_bonuses() -> void:
	if opening or not flow.in_rest or last_team_rest_bonus_ticket == flow.battle_ticket: return
	for phase: String in flow.phases.values():
		if phase != "rest": return
	last_team_rest_bonus_ticket = flow.battle_ticket
	var amount: int = 0
	for member: CoopRunMember in members.values():
		for key: String in member.skill_progression.passives:
			var data: Resource = CoopSkillProgression.passive(key)
			if data == null: continue
			for effect: Resource in data.get("effects"):
				if effect == null or effect.get_script() == null: continue
				if (effect.get_script() as Script).resource_path == "res://scripts/skill/passive_team_rest_refresh_effect.gd":
					amount += clampi(int(effect.get("free_refreshes")), 1, 100)
	for member: CoopRunMember in members.values():
		member.add_shop_free_refreshes(amount)
		member.grant_vault_rest_gold()


func snapshot_for(id: int, message: String = "") -> Dictionary:
	serial += 1
	var member: CoopRunMember = members[id]
	var team: Array[Dictionary] = []
	for peer_id: int in members:
		team.append({"id": peer_id, "name": names[peer_id], "phase": flow.phases[peer_id], "ready": flow.ready[peer_id]})
	var upgrade: ShopLevelData = CoopRestTransactions.upgrade_data(member)
	return {"serial": serial, "ticket": flow.battle_ticket, "round": flow.round_index, "version": member.version,
		"shared_inventory": _slots(shared_inventory.slots), "shared_version": shared_inventory.version,
		"phase": flow.phases[id], "ready": flow.ready[id], "team": team, "can_advance": flow.can_advance(),
		"gold": member.gold, "health": member.health, "energy": member.energy,
		"max_health": member.preview.max_health, "max_energy": member.preview.max_energy,
		"stats": _primary_stats(member), "rewards": member.rewards.duplicate(), "reward_amount": CONFIG.primary_reward_amount,
		"reward_refresh_count": member.level_up_reward_refresh_count,
		"display_stats": _display_stats(member), "character_id": String(member.character.id), "opening": opening,
		"skills": member.skill_progression.snapshot(),
		"stock": _slots(member.visible_stock()), "inventory": _slots(member.inventory.slots), "equipment": _slots(member.equipment.equip_slots),
		"frozen": member.visible_frozen().duplicate(), "shop_level": member.shop.level,
		"shopkeeper_name": member.shop.shopkeeper.name.left(64) if member.shop.shopkeeper != null else "",
		"free_choice_count": member.free_choices.size(), "free_choice_level": member.free_choices[0]["level"] if not member.free_choices.is_empty() else -1,
		"upgrade_slots": _upgrade_slots(upgrade),
		"refresh_cost": member.refresh_price(), "free_refresh_count": member.free_refresh_count, "upgrade_cost": maxi(upgrade.upgrade_cost, 0) if upgrade != null else -1,
		"message": (message if not message.is_empty() else member.merge_notice).left(160)}


func _primary_stats(member: CoopRunMember) -> Dictionary:
	var result: Dictionary = {}
	for key: String in PrimaryStatRewardRules.KEYS: result[key] = member.preview.stats_controller.get_stat(StringName(key))
	return result


func _display_stats(member: CoopRunMember) -> Dictionary:
	return _display_stats_for(member.preview)


func _display_stats_for(actor: CoopAuthorityEntity) -> Dictionary:
	var values: Dictionary = {}
	for key: String in CoopJourneySnapshot.DISPLAY_STATS: values[key] = actor.stats_controller.get_stat(StringName(key))
	return values


func _upgrade_slots(upgrade: ShopLevelData) -> int:
	var total: int = 0
	if upgrade != null:
		for effect: ShopEffect in upgrade.effects:
			if effect is AddSlotEffect: total += maxi(effect.add_count, 0)
	return total


func _slots(slots: Array[Slot]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slot: Slot in slots:
		var item: Relic = slot.item if slot != null else null
		result.append({"id": item.id if item != null else "", "upgraded": item != null and item.leveltip == Relic.LevelTip.LEVELUP,
			"locked": slot != null and slot.is_locked, "price": maxi(item.price, 0) if item != null else 0,
			"sell": item.get_effective_sell_price() if item != null else 0})
	return result
