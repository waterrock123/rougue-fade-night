## 每位玩家的局内持久资料。只由房主修改，跨关卡保存，不接单人存档或 EventBus。
class_name CoopRunMember
extends RefCounted

var character: Character
var stats: StatsData
var inventory: Inventory
var equipment: Equipment
var shop: Shop
var shop_config: ShopConfig
var preview: CoopAuthorityEntity
var random: RandomNumberGenerator = RandomNumberGenerator.new()
var reward_random: RandomNumberGenerator = RandomNumberGenerator.new()
var level_up_reward_refresh_count: int = 0
var rewards: Array[String] = []
var version: int = 1
var gold: int = 0
var health: float = -1.0
var energy: float = -1.0
var rest_count: int = 0
var preview_equipment: Equipment
var config: CoopJourneyConfig
var candidates: Array[Relic] = []
var resource_cloner: Callable
var candidate_cache: Dictionary = {}
var free_choices: Array[Dictionary] = []
var merge_notice: String = ""
var skill_progression: CoopSkillProgression = CoopSkillProgression.new()
var preview_passives: CoopPassiveController
var free_refresh_count: int = 0
var choosing_starting: bool = false
var vault_random: RandomNumberGenerator = RandomNumberGenerator.new()
var vault_all_stats: bool = false
var vault_immunity: bool = false
var vault_bounty_count: int = 0
var vault_rest_gold_remaining: int = 0
var vault_relics: Array[Relic] = []


func configure(data: Character, seed_value: int, parent: Node, rules: CoopJourneyConfig) -> void:
	character = data
	skill_progression.configure(String(data.id))
	config = rules
	stats = _copy(data.start_stats) as StatsData
	inventory = _copy(data.start_inventory) as Inventory if data.start_inventory != null else Inventory.new()
	equipment = _copy(data.start_equipment) as Equipment if data.start_equipment != null else Equipment.new()
	shop = _copy(data.start_shop) as Shop if data.start_shop != null else Shop.new()
	shop_config = _copy(data.start_shop_config) as ShopConfig if data.start_shop_config != null else ShopConfig.new()
	if shop.shopkeeper == null and not data.shop_keeper_pool.is_empty(): shop.shopkeeper = data.shop_keeper_pool[0]
	if inventory.slots.is_empty():
		for index: int in range(7): inventory.slots.append(Slot.new())
	if equipment.equip_slots.is_empty():
		for index: int in range(4): equipment.equip_slots.append(Slot.new())
	shop.ensure_slot_count()
	for slots: Array in [inventory.slots, equipment.equip_slots, shop.current_slot]:
		for index: int in range(slots.size()):
			if slots[index] == null: slots[index] = Slot.new()
	random.seed = seed_value
	# 奖励与商店使用独立随机流，刷新商店不会改变该玩家下一次奖励。
	reward_random.seed = seed_value ^ 1597463007
	vault_random.seed = seed_value ^ 1892437169
	var body: CharacterBody2D = CharacterBody2D.new()
	body.collision_layer = 0
	body.collision_mask = 0
	parent.add_child(body)
	preview = CoopAuthorityEntity.new()
	preview.configure(body, _copy(stats) as StatsData, true, Callable())
	parent.add_child(preview)
	preview_passives = CoopPassiveController.new()
	preview.add_child(preview_passives)
	refresh_preview()


func refresh_preview() -> void:
	if preview_passives != null: preview_passives.clear()
	if preview_equipment != null:
		for index: int in range(preview_equipment.equip_slots.size()):
			var item: Relic = preview_equipment.equip_slots[index].item
			if item != null and CoopRelicPolicy.supports(item, preview): item.deactivate_relic(preview, null, "preview_%d" % index)
	preview.stats_controller.stats_data = _copy(stats) as StatsData
	preview.stats_controller.recompute_stats()
	skill_progression.set_equipment(equipment)
	CoopRelicPolicy.activate_equipment(preview, equipment, "preview")
	if preview_passives != null: preview_passives.rebuild(preview, skill_progression.passives, _copy)
	CoopLuckRelic.refresh(preview, inventory, equipment)
	preview_equipment = _copy(equipment) as Equipment
	var maximum: float = preview.get_runtime_max_health()
	health = maximum if health < 0.0 else clampf(health, 0.0, maximum)
	energy = preview.max_energy if energy < 0.0 else clampf(energy, 0.0, preview.max_energy)


## 战斗结束只交接真实资源与消耗后的装备，临时战斗属性不会写入永久资料。
func capture(actor: CoopAuthorityEntity, consumables: CoopConsumableRuntime) -> void:
	health = actor.current_health
	energy = actor.current_energy
	equipment = _copy(consumables.equipment) as Equipment
	_clear_temporary()
	refresh_preview()
	if health <= 0.0: health = maxf(preview.max_health * config.revive_health_fraction, 1.0)
	else: health = minf(health + maxf(actor.stats_controller.get_stat("constitution"), 0.0), preview.max_health)


func restore_actor(actor: CoopAuthorityEntity) -> void:
	CoopRelicPolicy.activate_equipment(actor, equipment, "equipped")
	var passives: CoopPassiveController = actor.passive_controller as CoopPassiveController
	if not is_instance_valid(passives):
		passives = CoopPassiveController.new()
		actor.add_child(passives)
		actor.passive_controller = passives
	passives.rebuild(actor, skill_progression.passives, _copy)
	if vault_all_stats:
		var modifiers: Array[Modifier] = []
		for key: String in PrimaryStatRewardRules.KEYS:
			modifiers.append(Modifier.create_flat(StringName(key), 2.0, &"coop_vault"))
		actor.stats_controller.set_effect_modifiers(&"coop_vault", modifiers)
		vault_all_stats = false
	if vault_immunity:
		actor.status_controller.negative_status_immune = true
		vault_immunity = false
	actor.current_health = clampf(health, 1.0, actor.max_health)
	actor.current_energy = clampf(energy, 0.0, actor.max_energy)
	actor.stats_controller.current_health = actor.current_health
	actor.stats_controller.current_energy = actor.current_energy


func enter_rewards() -> void:
	rewards = _reward_options()
	version += 1


func reroll_rewards() -> bool:
	if level_up_reward_refresh_count <= 0 or rewards.is_empty(): return false
	level_up_reward_refresh_count -= 1
	rewards = skill_progression.starting_options(reward_random, config.reward_count) if choosing_starting else _reward_options()
	version += 1
	return true


func choose_reward(index: int) -> bool:
	if index < 0 or index >= rewards.size(): return false
	var key: String = rewards[index]
	if choosing_starting:
		if not key.begins_with("active:") or not skill_progression.acquire(key): return false
		choosing_starting = false
		rewards.clear()
		refresh_preview()
		version += 1
		return true
	if PrimaryStatRewardRules.KEYS.has(key):
		if not PrimaryStatRewardRules.apply_to(stats, StringName(key), config.primary_reward_amount): return false
	elif key == CoopLuckRelic.PASSIVE_KEY:
		if not _scatter_luck(): return false
	elif not skill_progression.acquire(key): return false
	rewards.clear()
	gold += config.base_rest_gold + rest_count * config.rest_gold_growth
	rest_count += 1
	refresh_preview()
	version += 1
	return true


func grant_vault_rest_gold() -> void:
	if vault_rest_gold_remaining <= 0: return
	gold = mini(gold + 1, 1000000)
	vault_rest_gold_remaining -= 1


func deliver_vault_relics() -> void:
	while not vault_relics.is_empty():
		if not CoopRelicMerge.receive(self, vault_relics.front(), false): return
		vault_relics.pop_front()


func _reward_options() -> Array[String]:
	var excluded: Array[String] = []
	if CoopLuckRelic.plan(inventory, stats.luck).is_empty(): excluded.append("046")
	return skill_progression.options(rest_count, reward_random, clampi(config.reward_count, 1, 7), excluded)


func _scatter_luck() -> bool:
	var plan: Dictionary = CoopLuckRelic.plan(inventory, stats.luck)
	if plan.is_empty(): return false
	var original: Relic = load(CoopLuckRelic.PATH) as Relic
	if original == null: return false
	var rewards_to_grant: Array[Relic] = []
	for index: int in range(plan["slots"].size()):
		var item: Relic = _copy(original) as Relic
		if item == null: return false
		item.leveltip = Relic.LevelTip.LEVELUP if index < plan["upgraded"] else Relic.LevelTip.UNLEVELUP
		rewards_to_grant.append(item)
	if not skill_progression.acquire(CoopLuckRelic.PASSIVE_KEY): return false
	stats.luck = 0
	for index: int in range(rewards_to_grant.size()): plan["slots"][index].item = rewards_to_grant[index]
	return true


func enter_starting_rewards() -> void:
	choosing_starting = true
	skill_progression.owned.clear()
	skill_progression.equipped.clear()
	rewards = skill_progression.starting_options(reward_random, config.reward_count)
	version += 1


func refresh_stock(clear_freeze: bool = true, start_index: int = 0) -> void:
	shop.ensure_slot_count()
	if clear_freeze: shop.clear_all_frozen()
	candidates.clear()
	if shop.shopkeeper == null: return
	if not candidate_cache.has(shop.level):
		var compatible: Array[Relic] = []
		for relic: Relic in shop.shopkeeper.get_available_relics(shop.level):
			if CoopRelicPolicy.supports(relic, preview): compatible.append(relic)
		candidate_cache[shop.level] = compatible
	candidates.assign(candidate_cache[shop.level])
	for index: int in range(start_index, shop.slot_count):
		if shop.is_slot_frozen(index): continue
		var relic: Relic = ShopRollRules.pick(candidates, _weight, random.randf()) as Relic
		shop.current_slot[index].item = _copy(relic) as Relic if relic != null else null
		if shop.current_slot[index].item != null: shop.current_slot[index].item.initialize_shop_price_reference()


func refresh_price() -> int:
	return 0 if free_refresh_count > 0 else maxi(shop_config.refresh_cost, 0)


## 按钮刷新与装备触发共用货架逻辑，费用由调用方处理。
func refresh_shop_now() -> void:
	if not free_choices.is_empty(): free_choices.pop_front()
	refresh_stock()


func add_shop_free_refreshes(amount: int) -> void:
	free_refresh_count += maxi(amount, 0)


func _weight(relic: Resource) -> float:
	return ShopRollRules.weight_for(relic, shop.shopkeeper)


func _clear_temporary() -> void:
	for slot: Slot in inventory.slots + equipment.equip_slots:
		if slot != null and slot.item != null and slot.item.is_temporary: slot.item = null


func leave_rest() -> void:
	for index: int in range(inventory.slots.size()):
		if inventory.is_slot_locked_for_use(index): inventory.slots[index].item = null
	if config.clear_gold_on_departure: gold = 0
	rewards.clear()
	if not free_choices.is_empty(): shop.clear_all_frozen()
	free_choices.clear()
	version += 1


## 等阶与具体选项在合成时一起锁定，升级商店不会改变排队奖励。
func queue_merge_reward() -> void:
	var level: int = maxi(shop.level + 1, 1)
	var pool: Array[Relic] = []
	if shop.shopkeeper != null:
		for item: Relic in shop.shopkeeper.get_available_relics_by_level(level):
			if CoopRelicPolicy.supports(item, preview): pool.append(item)
	var items: Array[Relic] = []
	for index: int in range(3):
		var source: Relic = ShopRollRules.pick(pool, _weight, random.randf()) as Relic
		if source == null: break
		var item: Relic = _copy(source) as Relic
		item.initialize_shop_price_reference()
		item.price = 0
		items.append(item)
	# 没有兼容候选时不伪造装备，也不阻止玩家继续整备。
	if items.size() == 3: free_choices.append({"level": level, "items": items, "frozen": [false, false, false]})
	else: merge_notice = "合成成功，但 Lv.%d 暂无已适配的免费奖励候选。" % level


func visible_stock() -> Array[Slot]:
	if free_choices.is_empty(): return shop.current_slot
	var result: Array[Slot] = shop.current_slot.duplicate()
	while result.size() < 3: result.append(Slot.new())
	for index: int in range(3):
		var slot: Slot = Slot.new()
		slot.item = free_choices[0]["items"][index]
		result[index] = slot
	return result


func visible_frozen() -> Array:
	if free_choices.is_empty(): return shop.frozen_slots
	var result: Array = shop.frozen_slots.duplicate()
	while result.size() < 3: result.append(false)
	for index: int in range(3): result[index] = free_choices[0]["frozen"][index]
	return result


## 默认深复制保证玩家之间独立；编辑器隔离测试可注入同等复制器避免非tool占位实例。
func _copy(value: Resource) -> Resource:
	return resource_cloner.call(value) as Resource if resource_cloner.is_valid() else value.duplicate(true)
