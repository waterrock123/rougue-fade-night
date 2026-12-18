## 公共事件的实际路线入口、独占选项、个人结算及返回路线，编辑器隔离验证。
extends "res://scripts/utils/coop_route_editor_check.gd"

const EVENT_CONFIG: CoopPublicEventConfig = preload("res://custom_resource/coop_public_event.tres")
const CONFIRM: int = CoopPublicEventState.CONFIRM


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_scripts()
	for name: String in ["coop_public_event_state", "coop_public_event_config", "coop_route_state", "coop_route_builder"]:
		var script: GDScript = load("res://scripts/hub/%s.gd" % name)
		_check(script.can_instantiate() if name == "coop_public_event_config" else script.reload() == OK, "公共事件编译：" + name)
	_check_generation()
	_check_option_config()
	_check_character_portraits()
	_prepare_reward_catalog()
	await _check_party_event(2, 0)
	await _check_party_event(4, 0)
	await _check_party_event(2, EVENT_CONFIG.options.size() - 1)
	_check_optional_bounty()
	var catalog: Script = load("res://scripts/hub/coop_journey_catalog.gd")
	catalog.cached.clear()
	catalog.initialized = false
	_check(checks >= 90, "实际执行全部事件链路检查，不能将脚本中断视作成功")
	resources.clear()
	print("联机公共事件检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_generation() -> void:
	var builder: Script = load("res://scripts/hub/coop_route_builder.gd")
	var nodes: Array = builder.build(654321)
	_check(nodes == builder.build(654321), "事件分布随种子复现")
	for floor_index: int in CoopCampaignRules.FLOORS.size():
		var columns: Dictionary = {}
		for row: Dictionary in builder.build(654321, floor_index):
			if row.has("event"): columns[row["row"]] = true
			_check(row.has("event") == (row["row"] in [1, 4]), "唯有第二和第五列是宝库")
		_check(columns.size() == 2, "每层固定有两个宝库节点列")
	var route: CoopRouteState = CoopRouteState.new()
	route.configure([1, 22], nodes)
	_check(CoopRouteState.valid(route.snapshot(), [1, 22]), "带事件的完整路线包合法")
	var invalid: Dictionary = route.snapshot()
	invalid["nodes"][0]["event"] = "res://arbitrary.tscn"
	_check(not CoopRouteState.valid(invalid, [1, 22]), "路线拒绝任意事件资源路径")


func _check_option_config() -> void:
	_check(EVENT_CONFIG.has_valid_options(), "配置包含足够四人独占的选项")
	var sample: CoopPublicEventConfig = EVENT_CONFIG.duplicate(true)
	sample.options.resize(3)
	_check(not sample.has_valid_options(), "拒绝选项少于四人的配置")
	sample.options = EVENT_CONFIG.options.duplicate(true)
	sample.options[0]["id"] = sample.options[1]["id"]
	_check(not sample.has_valid_options(), "拒绝重复奖励键")
	_check(EVENT_CONFIG.options.size() == 11, "宝库包含全部11件宝物")
	for option: Dictionary in EVENT_CONFIG.options:
		_check(ResourceLoader.exists(option["icon"], "Texture2D"), "选项图标可加载：" + str(option["title"]))
	var expanded: CoopPublicEventState = CoopPublicEventState.new()
	var limit: int = CoopPublicEventState.MAX_OPTIONS
	expanded.configure([1, 22], 1, 4, limit)
	_check(expanded.accept(1, limit - 1, 1) and not expanded.accept(22, limit, 1), "扩展选项编号亦有明确边界")
	_check(CoopPublicEventState.valid(expanded.snapshot(), [1, 22], limit), "支持扩展选项的快照")


func _check_character_portraits() -> void:
	for key: String in ["warrior", "scount", "wizard"]:
		var character: Resource = CoopLobbyRules.get_character(key)
		var portrait: Texture2D = character.visual_data.portrait if character != null and character.visual_data != null else null
		_check(portrait != null and portrait.resource_path == "res://character_resource/%s/portrait.png" % key and portrait.get_size() == Vector2(96, 96), "角色视觉资源绑定独立的 96×96 头像：" + key)


func _check_party_event(count: int, choice: int) -> void:
	var scope: Node = Node.new()
	root.add_child(scope)
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	scope.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	var roster: Array = []
	var ids: Array = [1, 22, 23, 24].slice(0, count)
	for id: int in ids:
		session.get("state").add_player(id, str(id), "warrior")
		session.get("state").set_ready(id, true)
		roster.append({"peer_id": id, "name": str(id), "character_id": "warrior"})
	session.get("departure").begin(session.get("state"), 654321, 0)
	session.get("departure").phase = CoopDepartureState.Phase.ROUTE
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	session.add_child(journey)
	session.set("journey", journey)
	journey.set("resource_cloner", _copy_resource)
	_check(journey.call("configure", roster, 654321), "建立事件私有资料：%d人" % count)
	var route: CoopRouteState = session.get("route")
	route.configure(ids, (load("res://scripts/hub/coop_route_builder.gd") as Script).build(654321))
	for id: int in ids: route.vote(id, route.available[0], 0)
	route.next()
	var room: int = route.available[0]
	for id: int in ids: _check(session.call("_accept_route_vote", id, 1, room, 1), "真实选房投票进入事件")
	_check(session.get("departure").phase == CoopDepartureState.Phase.EVENT, "未启动战斗加载，进入事件阶段")
	_check_missing_member(session)
	await _check_event_actions(scope, session, ids, choice)
	_check_event_exit(session, ids)
	if count == 4: _check_reward_rules(journey, ids)
	scope.free()


func _prepare_reward_catalog() -> void:
	var catalog: Script = load("res://scripts/hub/coop_journey_catalog.gd")
	for path: String in ["level_1/057_劣质治疗药水", "level_2/034_跑鞋", "level_2/022_长矛", "level_3/060_女祭司", "level_1/056_废弃金属", "level_1/037_鲜艳蔬菜"]:
		catalog.cached.append(_copy_resource(load("res://relics/%s.tres" % path)))
	catalog.initialized = true


func _check_event_actions(scope: Node, session: Node, ids: Array, choice: int) -> void:
	var event: CoopPublicEventState = session.get("public_event")
	var host: Variant = session.get("journey").call("get_member", 1)
	var guest: Variant = session.get("journey").call("get_member", 22)
	var base_speed: float = guest.stats.speed
	var host_stat: String = "dexterity" if choice == 0 else "constitution"
	var original: float = host.stats.get(host_stat)
	var option_count: int = EVENT_CONFIG.options.size()
	_check(not session.call("_accept_public_event", 99, 1, choice, 1), "陌生身份不能选择")
	_check(not session.call("_accept_public_event", 1, 0, choice, 1), "旧批次不能选择")
	_check(not session.call("_accept_public_event", 1, 1, CONFIRM, 1), "结算前不能直接确认离开")
	_check(not session.call("_accept_public_event", 1, 1, option_count, 1), "拒绝不存在的选项")
	var panel: Control = (load("res://scripts/ui/coop_public_event_panel.gd") as Script).new()
	panel.set("session", session)
	scope.add_child(panel)
	await process_frame
	var buttons: Array[Button] = panel.get("buttons")
	_check(buttons.size() == option_count and not buttons[1].disabled, "事件为每个配置选项创建可选按钮")
	_check(session.call("_accept_public_event", 22, 1, 1, 1), "第一人成功占用，仍待队友")
	_check(not event.rewarded and session.get("journey").call("get_member", 22).gold == 0, "队伍未选完时不提前发奖")
	_check(buttons[1].disabled and buttons[1].tooltip_text.contains("22 已选择") and not buttons[choice].disabled, "其他玩家的占用可见且不阻止未占用选项")
	var portrait: Texture2D = buttons[1].get_node("Claim/Portrait").texture
	_check(buttons[1].get_node("Claim").visible and portrait == guest.character.visual_data.portrait and portrait != null, "占用卡右上角使用认领玩家的专用头像")
	_check(not session.call("_accept_public_event", 1, 1, 1, 1) and not event.claims.has(1), "竞争同一项失败不会消耗当事人的选择机会")
	_check(not session.call("_accept_public_event", 22, 1, 2, 1), "同玩家重放被拒绝")
	_check(not session.call("_accept_public_event", 22, 1, 2, 2), "成功选过的人也不能用新序号改选")
	_check(CoopPublicEventState.valid(event.snapshot(), ids, option_count), "部分占用快照合法")
	buttons[choice].pressed.emit()
	_check(event.claims.get(1) == choice and event.serial == 3, "按钮提交自己的选项且只提交一次")
	_check(buttons[choice].disabled and buttons[choice].tooltip_text.contains("你已选择") and buttons[2].disabled, "自己选完只能等待，其他按钮全部禁用")
	if ids.size() == 4:
		_check(not event.rewarded and panel.get("option_scroll").visible, "四人中只有两人选择时继续显示选项")
		_check(session.call("_accept_public_event", 23, 1, 2, 1), "第三名玩家可以领取另一项")
		_check(option_count - event.claims.size() >= 2, "第四名玩家仍有至少两个未占用选项")
		_check(session.call("_accept_public_event", 24, 1, 8, 1), "第四名玩家可以领取金币袋")
	_check(event.all_claimed() and event.rewarded, "全员不同选择后立即个人结算")
	_check(guest.stats.speed == base_speed + 2 and host.stats.get(host_stat) == original + 2, "基础属性只写给各自受益者")
	_check(event.results[22].contains("跑鞋"), "迅疾之靴抽中正确标签和高一阶装备")
	_check(guest.gold == (1 if ids.size() == 4 else 0), "金币袋给全队各一金币，其他选择不发金币")
	if ids.size() == 4:
		_check(session.get("journey").call("get_member", 23).level_up_reward_refresh_count == 3, "洗髓药增加三次刷新")
	_check(not session.call("_grant_public_event"), "结算端自身拒绝重复发奖")
	_check(not session.call("_accept_public_event", 1, 1, choice, 20), "结果阶段不能再次选择")
	var packet: Dictionary = event.snapshot()
	_check(CoopPublicEventState.valid(packet, ids, option_count), "实际结算快照合法")
	_check(CoopPublicEventState.valid(bytes_to_var(var_to_bytes(packet)), ids, option_count), "占用快照经过序列化仍能验证")
	_check(not CoopPublicEventState.valid(packet, ids, option_count + 1), "拒绝不同配置数量的客户端快照")
	packet["claims"][1] = 1
	_check(not CoopPublicEventState.valid(packet, ids, option_count), "拒绝多人占用同一个选项的快照")
	packet = event.snapshot()
	packet["claims"][1] = option_count
	_check(not CoopPublicEventState.valid(packet, ids, option_count), "拒绝越界占用编号的快照")
	_check(panel.get("continue_button").visible and panel.get("status").text.contains("全员确认"), "结果界面显示全员确认提示")
	_check(not panel.get("outcome").text.is_empty() and panel.get("option_scroll").visible, "结果显示个人奖励，同时保留占用卡片")
	panel.free()


func _check_event_exit(session: Node, ids: Array) -> void:
	for id: int in ids.slice(0, ids.size() - 1):
		_check(session.call("_accept_public_event", id, 1, CONFIRM, 30), "确认结果")
	_check(session.get("departure").phase == CoopDepartureState.Phase.EVENT, "少一人确认仍停留事件")
	_check(not session.call("_accept_public_event", ids[0], 1, CONFIRM, 31), "重复确认不能代替队友")
	_check(session.call("_accept_public_event", ids.back(), 1, CONFIRM, 30), "最后确认推进")
	_check(session.get("departure").phase == CoopDepartureState.Phase.ROUTE and session.get("departure").ticket == 2, "返回同层下一列路线并提升批次")
	_check(session.get("route").step == 2 and not session.get("route").available.is_empty(), "事件只消耗一列，后续路线正常")
	_check(not session.call("_accept_public_event", ids.back(), 1, CONFIRM, 32), "离开后的旧确认不能再次推进")


func _check_missing_member(session: Node) -> void:
	var members: Dictionary = session.get("journey").get("members")
	var saved: Variant = members[22]
	var event: CoopPublicEventState = session.get("public_event")
	for index: int in event.ids.size(): event.accept(event.ids[index], index, 1)
	members[22] = null
	_check(not session.call("_grant_public_event"), "名单异常时拒绝全队结算")
	_check(members[1].gold == 0 and not event.rewarded, "名单异常不留下半队奖励")
	members[22] = saved
	event.configure(event.ids, event.ticket, event.room, event.option_count)


func _check_reward_rules(journey: Node, ids: Array) -> void:
	var rules: Script = load("res://scripts/hub/coop_vault_rewards.gd")
	var member: Variant = journey.call("get_member", ids[0])
	var puzzle_member: Variant = journey.call("get_member", ids[3])
	var team: Array = journey.get("members").values()
	for slot: Resource in puzzle_member.inventory.slots + puzzle_member.equipment.equip_slots: slot.item = null
	puzzle_member.inventory.slots[0].item = _copy_resource(load("res://relics/level_1/056_废弃金属.tres"))
	var picked: Resource = rules._pick_puzzle(puzzle_member)
	_check(picked != null and picked.id == "037", "七巧板优先补齐原料套装，不返回已拥有的废弃金属")
	puzzle_member.inventory.slots[0].item = _copy_resource(load("res://relics/level_2/034_跑鞋.tres"))
	picked = rules._pick_puzzle(puzzle_member)
	_check(picked != null and picked.id == "034", "没有差一套装时回退到持有最多的标签")
	var old_luck: float = member.stats.luck
	var old_gold: int = member.gold
	member.health = 1.0
	rules.grant("compound", member, team)
	_check(member.health == member.preview.get_runtime_max_health() and member.vault_all_stats, "化合物回满并排队下一战增益")
	rules.grant("cross", member, team)
	_check(member.vault_immunity, "十字护符排队下一战免疫")
	rules.grant("bounty", member, team)
	_check(member.vault_bounty_count in [1, 2], "悬赏固定出现一至两只")
	rules.grant("cornucopia", member, team)
	for index: int in 3: member.grant_vault_rest_gold()
	_check(member.gold == old_gold + 4 and member.vault_rest_gold_remaining == 0, "聚宝盆立刻+2，之后只发两次")
	_check(not rules.grant("puzzle", member, team).is_empty(), "七巧板正常完成结算")
	rules.grant("luck", member, team)
	_check(member.stats.luck == old_luck + 2, "开光神石永久写基础幸运")
	var old_strength: float = member.stats.strength
	var reward: String = rules.grant("strength", member, team)
	_check(member.stats.strength == old_strength + 2, "屠魔刀永久写基础力量")
	_check(reward.contains("长矛"), "屠魔刀按标签和等阶发装备")
	var body: CharacterBody2D = CharacterBody2D.new()
	journey.add_child(body)
	var actor: Variant = (load("res://scripts/hub/coop_authority_entity.gd") as Script).new()
	actor.configure(body, _copy_resource(member.stats), true, Callable())
	journey.add_child(actor)
	member.restore_actor(actor)
	_check(actor.stats_controller.get_stat("strength") >= member.stats.strength + 2 and not member.vault_all_stats, "下场增益只写战斗修饰器")
	_check(actor.status_controller.negative_status_immune and not member.vault_immunity, "免疫只进入下一场战斗")
	var poison: Resource = _copy_resource(load("res://status/poison.tres"))
	_check(actor.status_controller.add_status(poison, null, &"vault_test", 1) == null and not actor.status_controller.has_status(poison.id), "十字护符拒绝新增负面状态")
	actor.free()


func _check_optional_bounty() -> void:
	var battle: CoopCombatState = CoopCombatState.new()
	battle.begin([1, 22])
	_check(battle.begin_waves({"total": 1, "pending": 1, "count": 1, "wave": 1, "preview": false}), "建立普通波次")
	_check(battle.register_enemy(0, 20.0) and battle.register_enemy(1, 100.0, true), "正规敌人与额外精英同场")
	battle.bounty_enemies[1] = true
	battle.apply_damage(false, 0, 20.0)
	_check(battle.result == "胜利" and battle.enemies[1] == 100.0, "悬赏不影响胜利")
