## 编辑器隔离运行真实战后资料与交易，不启动主场景、不写存档。
extends "res://scripts/utils/shared_ability_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var scope: Node = Node.new()
	root.add_child(scope)
	var script: Script = load("res://scripts/hub/coop_journey.gd")
	var journey: Node = script.new()
	scope.add_child(journey)
	journey.set("resource_cloner", _copy_resource)
	_check(journey.call("configure", [{"peer_id": 1, "character_id": "warrior", "name": "A"}, {"peer_id": 22, "character_id": "wizard", "name": "B"}], 12345), "资料初始化失败")
	_check_rewards(journey)
	_check_transactions(journey)
	_check_merge(journey)
	_check_barrier(journey)
	_check_round_resources(scope, journey)
	_check_next_loading()
	await _check_ui(scope, journey)
	_check_auto_return(scope)
	scope.free()
	resources.clear()
	print("双人战后闭环编辑器检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _copy_resource(value: Resource) -> Resource:
	return _executable_value(value.duplicate(true))


func _check_rewards(journey: Node) -> void:
	var flow: RefCounted = journey.get("flow")
	_check(flow.call("finish_battle", 11), "战后阶段没有开启")
	for member: RefCounted in journey.get("members").values(): member.call("enter_rewards")
	var first: RefCounted = journey.call("get_member", 1)
	var second: RefCounted = journey.call("get_member", 22)
	# 此用例继续验证属性奖励；技能奖励由独立成长检查覆盖。
	var reward_index: int = -1
	for index: int in range(first.get("rewards").size()):
		if PrimaryStatRewardRules.KEYS.has(first.get("rewards")[index]):
			reward_index = index
			break
	var key: String = first.get("rewards")[reward_index]
	var before: float = first.get("stats").get(key)
	var other_before: float = second.get("stats").get(key)
	var version: int = first.get("version")
	_check(first.get("rewards").size() == 5, "奖励不是五选一")
	var snapshot: Dictionary = journey.call("snapshot_for", 1)
	_check(CoopJourneySnapshot.valid(snapshot, [1, 22], 1), "真实奖励快照不合法")
	_check(journey.call("act", 1, 11, version, "reward", reward_index, -1) == "", "奖励领取失败")
	_check(first.get("stats").get(key) == before + 1 and second.get("stats").get(key) == other_before, "属性奖励串用了队友数据")
	_check(journey.call("act", 1, 11, version, "reward", 0, -1) != "", "重复领取没有被拒绝")
	_check(first.get("gold") == 6 and second.get("gold") == 0, "金币未独立发放")
	_check(flow.get("phases")[1] == "waiting" and not flow.call("can_edit", 1), "先选完只等待，不能提前购物")
	_check(journey.call("act", 1, 11, first.get("version"), "refresh", 0, -1) != "", "服务端拒绝等待阶段刷新")
	_check(CoopJourneySnapshot.valid(journey.call("snapshot_for", 1), [1, 22], 1), "等待队友快照合法")
	_check(journey.call("act", 22, 11, second.get("version"), "reward", 0, -1) == "", "队友无法独立选择奖励")
	_check(not flow.call("finish_battle", 11), "同一场战斗重复结算")


func _check_transactions(journey: Node) -> void:
	var first: RefCounted = journey.call("get_member", 1)
	var second: RefCounted = journey.call("get_member", 22)
	var slots: Array = first.get("shop").current_slot
	var index: int = -1
	for i: int in range(slots.size()):
		if slots[i].item != null and slots[i].item.price <= first.get("gold"):
			index = i
			break
	_check(index >= 0, "商店没有可购买的兼容装备")
	if index < 0: return
	var item_id: String = slots[index].item.id
	var price: int = slots[index].item.price
	var version: int = first.get("version")
	_check(journey.call("act", 1, 11, version, "buy", index, -1) == "", "购买失败")
	_check(first.get("gold") == 6 - price and second.get("gold") == 6, "交易金币串线")
	_check(journey.call("act", 1, 11, version, "buy", index, -1) != "", "重复购买没有拒绝")
	var bag: Array = first.get("inventory").slots
	var owned: int = -1
	for i: int in range(bag.size()):
		if bag[i].item != null and bag[i].item.id == item_id: owned = i
	_check(owned >= 0, "购买未真实入背包")
	if owned >= 0:
		_check(journey.call("act", 1, 11, first.get("version"), "equip", owned, 0) == "", "穿戴失败")
		_check(first.get("equipment").equip_slots[0].item.id == item_id, "装备没有进入独立装备栏")
		_check(journey.call("act", 1, 11, first.get("version"), "unequip", 0, -1) == "", "卸下失败")
	var packet: Dictionary = journey.call("snapshot_for", 1)
	_check(CoopJourneySnapshot.valid(packet, [1, 22], 1), "交易后快照不合法")
	packet["energy"] = NAN
	_check(not CoopJourneySnapshot.valid(packet, [1, 22], 1), "非法能量未拒绝")


func _check_barrier(journey: Node) -> void:
	var first: RefCounted = journey.call("get_member", 1)
	var second: RefCounted = journey.call("get_member", 22)
	_check(journey.call("act", 1, 11, first.get("version"), "ready", 1, -1) == "", "准备失败")
	_check(not journey.call("advance"), "单人准备就推进了关卡")
	var gold: int = first.get("gold")
	_check(journey.call("act", 1, 11, first.get("version"), "refresh", 0, -1) != "" and first.get("gold") == gold, "准备后仍能交易")
	_check(journey.call("act", 22, 11, second.get("version"), "ready", 1, -1) == "", "队友准备失败")
	_check(journey.get("flow").can_advance(), "双方准备未解除屏障")
	_check(journey.call("act", 1, 11, first.get("version"), "ready", 0, -1) == "", "无法取消准备")
	_check(not journey.get("flow").can_advance(), "取消准备后仍可推进")
	journey.call("act", 1, 11, first.get("version"), "ready", 1, -1)
	_check(journey.call("advance") and first.get("gold") == 0 and second.get("gold") == 0, "出发未正确推进或清空金币")
	_check(journey.call("act", 1, 11, first.get("version"), "buy", 0, -1) != "", "出发后旧交易继续执行")
	# 恢复战后快照以检查界面，不启动下一场战斗。
	journey.get("flow").finish_battle(12)
	for member: RefCounted in journey.get("members").values(): member.call("enter_rewards")


func _check_ui(scope: Node, journey: Node) -> void:
	var script: Script = load("res://scripts/ui/coop_intermission_panel.gd")
	var panel: Control = script.new()
	panel.set("keyword_database", _executable_value(load("res://custom_resource/default_keyword_database.tres")))
	panel.size = Vector2(1920, 1080)
	scope.add_child(panel)
	var session_script: Script = load("res://scripts/hub/coop_lobby_session.gd")
	var session_node: Node = session_script.new()
	scope.add_child(session_node)
	panel.set("session", session_node)
	panel.call("refresh", journey.call("snapshot_for", 1))
	await process_frame
	await process_frame
	_check(panel.get("rewards").get_child_count() == 5, "奖励界面未生成五个选项")
	_check(panel.get("ready_button").disabled, "未选择奖励就允许准备")
	_check(panel.get("next_button").disabled, "未准备完成允许下一关")
	_check(not panel.get("rewards").get_child(0).get_node("MarginContainer/VBoxContainer/NameLabel").text.is_empty(), "原奖励场景文字正确填充")
	_check(not panel.get("visual").shop_scene.visible, "奖励阶段不显示商店")
	var first: RefCounted = journey.call("get_member", 1)
	journey.call("act", 1, 12, first.get("version"), "reward", 0, -1)
	panel.call("refresh", journey.call("snapshot_for", 1))
	_check(panel.get("visual").status.text.contains("等待队友") and not panel.get("visual").shop_scene.visible, "先选完后停在等待页面")
	_check_skill_handoff(journey)
	for slot: Resource in first.get("shop").current_slot:
		if slot.item != null: panel.get("catalog")[slot.item.id] = slot.item
	panel.call("refresh", journey.call("snapshot_for", 1))
	await process_frame
	_check(panel.get("visual").shop_scene.visible and not panel.get("visual").reward_scene.visible, "全员选择后只显示原RestPeriod商店")
	_check(panel.get("visual").stock.get_child_count() == first.get("shop").slot_count, "原货架按本人实际商店格数展示")
	_check(panel.get("visual").status.get_parent().layer > panel.get("visual").shop_scene.get_node("UILayer").layer, "等待提示绘制在商店背景之上")
	_check_free_refresh_view(panel, journey, first)
	await process_frame
	var stock: Control = panel.get("visual").stock
	if stock.get_child_count() > 0:
		var price: Control = stock.get_child(0).get_node("SlotBackground/NumberLabel")
		_check(price.get_global_rect().position.y >= stock.get_parent().get_global_rect().position.y, "悬浮价格不被货架滚动区域裁切")
	for dimensions: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720)]:
		panel.size = dimensions
		await process_frame
		var host: Control = panel.get("visual").host
		_check(Rect2(Vector2.ZERO, dimensions).encloses(host.get_global_rect()), "原界面等比缩放适配窗口：%s" % dimensions)


func _check_free_refresh_view(panel: Control, journey: Node, member: RefCounted) -> void:
	var shop: Control = panel.get("visual").shop
	var button: Button = shop.get_node("VBoxContainer/MarginContainer/FunctionContainer/RefreshButton")
	var cost: Label = button.get_node("RefreshCost")
	var count: Label = button.get_node("CountLabel")
	member.call("add_shop_free_refreshes", 1)
	panel.call("refresh", journey.call("snapshot_for", 1))
	_check(cost.text == "0" and count.visible and count.text == "x1", "联机免费刷新价格与次数使用单机格式")
	var gold: int = member.get("gold")
	var result: String = journey.call("act", 1, 12, member.get("version"), "refresh", 0, -1)
	panel.call("refresh", journey.call("snapshot_for", 1))
	_check(result.is_empty() and member.get("gold") == gold and not count.visible and cost.text == str(member.call("refresh_price")), "使用最后一次后隐藏次数并恢复价格")


func _check_next_loading() -> void:
	var room: CoopLobbyState = CoopLobbyState.new()
	room.add_player(1, "A", "warrior")
	room.add_player(22, "B", "wizard")
	room.set_ready(1, true)
	room.set_ready(22, true)
	var host: CoopDepartureState = CoopDepartureState.new()
	var client: CoopDepartureState = CoopDepartureState.new()
	host.begin(room, 12345, 0)
	client.accept(host.payload, room, 0)
	host.acknowledge(1, 1)
	host.acknowledge(22, 1)
	host.activate(1)
	host.phase = CoopDepartureState.Phase.INTERMISSION
	client.phase = CoopDepartureState.Phase.INTERMISSION
	_check(host.begin_next(100), "无法创建下一关批次")
	_check(host.ticket == 2 and host.payload["round"] == 2, "下一关没有递增关卡和批次")
	_check(client.accept(host.payload, room, 100), "客户端不能从整备进入下一关加载")
	_check(not host.acknowledge(1, 1), "旧关加载回执误用于下一关")
	_check(not host.activate(2), "下一关未等待双方加载就开场")
	host.acknowledge(1, 2)
	host.acknowledge(22, 2)
	_check(host.activate(2), "双方加载后不能开始下一关")


func _merge_item() -> Resource:
	var script: Script = load("res://custom_resource/relic.gd")
	var effect_script: Script = load("res://relic_effect/add_stats_effect.gd")
	var item: Resource = script.new()
	var effect: Resource = effect_script.new()
	effect.set("add_stats", {"strength": 1})
	item.set("id", "coop_merge_test")
	item.set("relic_name", "merge test")
	item.get("effects").append(effect)
	return item


func _check_merge(journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 1)
	var script: Script = load("res://scripts/hub/coop_relic_merge.gd")
	var merge: RefCounted = script.new()
	var item: Resource = _merge_item()
	var bag: Array = member.get("inventory").slots
	var gear: Array = member.get("equipment").equip_slots
	for slot: Resource in bag + gear: slot.set("item", null)
	gear[0].item = _copy_resource(item)
	bag[0].item = _copy_resource(item)
	_check(merge.call("receive", member, _copy_resource(item)), "第三件装备无法入库参与合成")
	_check(gear[0].item.leveltip == 1 and bag[0].item == null and bag[1].item == null, "未正确消耗装备栏与背包的三件材料")
	_check(member.get("free_choices").size() == 1, "合成未生成免费三选一")
	if member.get("free_choices").is_empty(): return
	_check_fixed_choices(member)
	# 满背包时，外部新装备也能和两件已穿戴材料合成。
	for slot: Resource in bag:
		slot.item = _copy_resource(item)
		slot.item.leveltip = 1
	for slot: Resource in gear: slot.item = null
	gear[0].item = _copy_resource(item)
	gear[1].item = _copy_resource(item)
	_check(merge.call("receive", member, _copy_resource(item)) and gear[0].item.leveltip == 1 and gear[1].item == null, "满背包外部材料合成失败")
	for slot: Resource in bag: slot.item = null
	member.get("free_choices").clear()
	member.call("refresh_preview")


func _check_fixed_choices(member: RefCounted) -> void:
	var choices: Array = member.get("free_choices")
	var level: int = choices[0]["level"]
	var ids: Array = []
	for item: Resource in choices[0]["items"]:
		ids.append(item.id)
		_check(item.level == level and item.price == 0, "免费选项等阶或价格错误")
	member.get("shop").level += 1
	_check(choices[0]["level"] == level and choices[0]["items"][0].id == ids[0], "升级商店改变了已确定的奖励")
	member.get("shop").level -= 1
	var script: Script = load("res://scripts/hub/coop_rest_transactions.gd")
	var transactions: RefCounted = script.new()
	member.set("gold", 10)
	_check(transactions.call("apply", member, "freeze", 0, -1) == "" and choices[0]["frozen"][0], "免费选项表面冻结失败")
	_check(transactions.call("apply", member, "buy", 0, -1) == "" and choices.is_empty() and member.get("gold") == 10, "免费领取未正确消费一次机会")
	member.call("queue_merge_reward")
	var cost: int = member.get("shop_config").refresh_cost
	_check(transactions.call("apply", member, "refresh", 0, -1) == "" and choices.is_empty() and member.get("gold") == 10 - cost, "刷新未放弃机会并执行普通付费刷新")
	member.call("queue_merge_reward")
	member.call("leave_rest")
	_check(choices.is_empty(), "免费机会跨修整期残留")


func _check_round_resources(scope: Node, journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 1)
	member.get("skill_progression").call("acquire", "passive:002")
	member.call("refresh_preview")
	var actor_script: Script = load("res://scripts/hub/coop_authority_entity.gd")
	var actor: Node = actor_script.new()
	var body: CharacterBody2D = CharacterBody2D.new()
	scope.add_child(body)
	actor.call("configure", body, _copy_resource(member.get("stats")), true, Callable())
	scope.add_child(actor)
	member.call("restore_actor", actor)
	_check(actor.get("stats_controller").get_stat("strength") == member.get("preview").stats_controller.get_stat("strength"), "下一关未继承奖励及装备属性")
	actor.set("current_health", 12.0)
	actor.set("current_energy", 2.0)
	var consumable_script: Script = load("res://scripts/hub/coop_consumable_runtime.gd")
	var consumables: RefCounted = consumable_script.new()
	consumables.call("configure", actor, member.get("equipment"), true)
	var expected: float = minf(12.0 + actor.get("stats_controller").get_stat("constitution"), actor.get("max_health"))
	member.call("capture", actor, consumables)
	member.call("restore_actor", actor)
	_check(actor.get("current_health") == expected and actor.get("current_energy") == 2.0, "关卡交接丢失真实资源或重复回血")
	_check(actor.get("stats_controller").get_stat("strength") == member.get("preview").stats_controller.get_stat("strength"), "重复恢复同一实体不会复制被动控制器或叠加属性")


func _check_skill_handoff(journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 22)
	var other: RefCounted = journey.call("get_member", 1)
	var skills: RefCounted = member.get("skill_progression")
	member.set("rewards", ["active:shield_spell"] as Array[String])
	_check(journey.call("act", 22, 12, member.get("version"), "reward", 0, -1) == "", "技能奖励可由房主实际领取")
	_check(journey.get("flow").get("phases")[1] == "rest" and journey.get("flow").get("phases")[22] == "rest", "全员选完同时进入独立商店")
	_check(skills.get("owned").has("shield_spell") and not other.get("skill_progression").get("owned").has("shield_spell"), "取得主动不串到队友")
	_check(journey.call("act", 22, 12, member.get("version"), "skill_toggle", 1, -1) == "" and not skills.get("equipped").has("shield_spell"), "休整期可卸下携带")
	_check(journey.call("act", 22, 12, member.get("version"), "skill_toggle", 1, -1) == "", "休整期可重新携带")
	var members: Array = [{"peer_id": 1, "character_id": "warrior", "loadout": other.get("skill_progression").call("layout")}, {"peer_id": 22, "character_id": "wizard", "loadout": skills.call("layout")}]
	var layouts: Dictionary = CoopSkillCatalog.member_loadouts(members)
	var runtime: CoopSkillRuntime = CoopSkillRuntime.new()
	_check(runtime.begin([1, 22], layouts) and runtime.definition(22, 2).skill_id == &"shield_spell", "下一关运行时采用房主下发的实际携带表")
	_check(CoopJourneySnapshot.valid(journey.call("snapshot_for", 22), [1, 22], 22), "技能取得后的真实私有快照合法")
	journey.call("act", 22, 12, member.get("version"), "ready", 1, -1)
	_check(journey.call("act", 22, 12, member.get("version"), "skill_toggle", 1, -1) != "", "准备后不能改携带表")


func _check_auto_return(scope: Node) -> void:
	var session_script: Script = load("res://scripts/hub/coop_lobby_session.gd")
	var session: Node = session_script.new()
	scope.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	var roster: CoopLobbyState = session.get("state")
	roster.add_player(1, "A", "warrior")
	roster.add_player(22, "B", "wizard")
	roster.set_ready(1, true)
	roster.set_ready(22, true)
	var gate: CoopDepartureState = session.get("departure")
	gate.begin(roster, 42, 0)
	gate.phase = CoopDepartureState.Phase.INTERMISSION
	var script: Script = load("res://scripts/hub/coop_journey.gd")
	var journey: Node = script.new()
	journey.set("resource_cloner", _copy_resource)
	session.add_child(journey)
	session.set("journey", journey)
	journey.call("configure", gate.payload["players"], 42)
	journey.get("flow").finish_battle(1)
	for member: RefCounted in journey.get("members").values(): member.call("enter_rewards")
	var route: CoopRouteState = session.get("route")
	route.configure([1, 22], [{"id": 0, "row": 0, "column": 0, "position": Vector2.ZERO, "next": [4], "map": "grass_test"}, {"id": 4, "row": 1, "column": 0, "position": Vector2(320, 0), "next": [], "map": "grass_test"}] as Array[Dictionary])
	route.vote(1, 0, 0)
	route.vote(22, 0, 0)
	for id: int in [1, 22]:
		session.call("_accept_journey_action", id, 1, "reward", 0, journey.call("get_member", id).version, -1)
	_check_shop_sale(session, journey)
	session.call("_accept_journey_action", 1, 1, "ready", 1, journey.call("get_member", 1).version, -1)
	_check(gate.phase == CoopDepartureState.Phase.INTERMISSION, "一人结束修整不能强制离开")
	session.call("_accept_journey_action", 22, 1, "ready", 1, journey.call("get_member", 22).version, -1)
	_check(gate.phase == CoopDepartureState.Phase.ROUTE and gate.ticket == 2, "最后一人结束后自动返回共同地图，无需房主额外确认")


func _check_shop_sale(session: Node, journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 1)
	var item: Resource = _copy_resource(_merge_item())
	member.get("inventory").slots[0].item = item
	var before: int = member.get("gold")
	_check(session.call("_accept_bag_action", 1, 1, "sell", 0, member.get("version"), 0), "私人商店背包出售入口可用")
	_check(member.get("gold") == before + item.call("get_effective_sell_price") and member.get("inventory").slots[0].item == null, "出售正确入账且移除本人装备")
	session.get("departure").phase = CoopDepartureState.Phase.ROUTE
	_check(not session.call("_accept_bag_action", 1, 1, "sell", 0, member.get("version"), 0), "地图不能冒充商店出售")
	session.get("departure").phase = CoopDepartureState.Phase.INTERMISSION
