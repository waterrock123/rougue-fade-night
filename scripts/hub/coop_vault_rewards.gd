extends RefCounted

const IDS: Array[String] = ["dexterity", "speed", "cleanse", "strength", "compound", "luck", "cornucopia", "bounty", "coins", "puzzle", "cross"]


static func grant(key: String, member: CoopRunMember, team: Array) -> String:
	var stat: String = key
	var amount: float = 2.0
	var result: String = ""
	var item: Relic
	match key:
		"dexterity", "speed", "strength":
			var tag: String = "凶器" if key == "strength" else "灵动敏锐"
			item = _pick(member, tag, member.shop.level + 1, member.shop.level + 1)
		"luck":
			item = _pick(member, "贵人")
		"cross":
			stat = "constitution"
			member.vault_immunity = true
			item = _pick(member, "疗愈", 1, member.shop.level)
		"cleanse":
			stat = PrimaryStatRewardRules.KEYS[member.vault_random.randi_range(0, PrimaryStatRewardRules.KEYS.size() - 1)]
			amount = 1.0
			member.level_up_reward_refresh_count += 3
			result = "随机一项基础属性 +1；技能奖励刷新次数 +3。"
		"compound":
			member.vault_all_stats = true
			member.health = member.preview.get_runtime_max_health()
			result = "已回满生命；下一场战斗全基础属性 +2。"
		"cornucopia":
			member.gold = mini(member.gold + 2, 1000000)
			member.vault_rest_gold_remaining += 2
			result = "已获得 2 金币；接下来两次休整各额外获得 1 金币。"
		"bounty":
			member.vault_bounty_count += 2 if member.vault_random.randf() < 0.5 else 1
			result = "下一场战斗将额外出现 %d 只悬赏精英。" % member.vault_bounty_count
		"coins":
			for participant: CoopRunMember in team:
				participant.gold = mini(participant.gold + 1, 1000000)
			result = "全队每人获得 1 金币。"
		"puzzle":
			item = _pick_puzzle(member)
	PrimaryStatRewardRules.apply_to(member.stats, StringName(stat), amount)
	if key in ["dexterity", "speed", "strength", "luck", "cross", "puzzle"]:
		if item == null: result = "没有符合条件的联机装备。"
		else:
			var copy: Relic = member._copy(item) as Relic
			if copy == null: result = "装备无法载入。"
			else:
				member.vault_relics.append(copy)
				member.deliver_vault_relics()
				result = ("「%s」已寄存，背包腾出空间后自动领取。" if member.vault_relics.has(copy) else "已获得「%s」。") % item.relic_name
				if not CoopRelicPolicy.supports(item, member.preview): result += " 这件装备暂不能在联机穿戴。"
		if key == "cross": result += " 下一场战斗免疫负面状态。"
		if key != "puzzle": result = "基础属性奖励已生效。 " + result
	return result


static func _pick(member: CoopRunMember, tag: String, minimum: int = 1, maximum: int = 99, excluded: Dictionary = {}) -> Relic:
	var candidates: Array[Relic] = []
	var compatible: Array[Relic] = []
	for item: Relic in CoopJourneyCatalog.all_relics():
		if item.level < minimum or item.level > maximum or excluded.has(item.id) or not _has_tag(item, tag): continue
		candidates.append(item)
		if CoopRelicPolicy.supports(item, member.preview): compatible.append(item)
	if not compatible.is_empty(): candidates = compatible
	return candidates[member.vault_random.randi_range(0, candidates.size() - 1)] if not candidates.is_empty() else null


static func _pick_puzzle(member: CoopRunMember) -> Relic:
	var owned: Array[Slot] = member.equipment.equip_slots + member.inventory.slots
	var excluded: Dictionary = {}
	var frequency: Dictionary = {}
	for slot: Slot in owned:
		if slot == null or slot.item == null: continue
		excluded[slot.item.id] = true
		for tag: RelicTag in slot.item.tags:
			if tag != null: frequency[tag.tag_name] = int(frequency.get(tag.tag_name, 0)) + 1
	for item: Relic in member.vault_relics: excluded[item.id] = true
	var near: Array[String] = []
	var database: TagEffectDatabase = load("res://custom_resource/default_tag_effect_database.tres") as TagEffectDatabase
	for effect: TagEffect in database.default_selected_effects:
		if effect == null or effect.tag == null: continue
		var tag: String = effect.tag.tag_name
		var slots: Array[Slot] = member.equipment.equip_slots if effect.count_source == TagEffect.CountSource.EQUIPMENT_ONLY else owned
		var distinct: Dictionary = {}
		for slot: Slot in slots:
			if slot != null and slot.item != null and _has_tag(slot.item, tag): distinct[slot.item.id] = true
		if distinct.size() + 1 == effect.required_count and not near.has(tag): near.append(tag)
	while not near.is_empty():
		var index: int = member.vault_random.randi_range(0, near.size() - 1)
		var item: Relic = _pick(member, near[index], 1, 99, excluded)
		if item != null: return item
		near.remove_at(index)
	var most: int = 0
	for count: int in frequency.values(): most = maxi(most, count)
	var tied: Array[String] = []
	for tag: String in frequency:
		if frequency[tag] == most: tied.append(tag)
	tied.sort()
	while not tied.is_empty():
		var index: int = member.vault_random.randi_range(0, tied.size() - 1)
		var item: Relic = _pick(member, tied[index])
		if item != null: return item
		tied.remove_at(index)
	return null


static func _has_tag(item: Relic, tag: String) -> bool:
	for label: RelicTag in item.tags:
		if label != null and label.tag_name == tag: return true
	return false
