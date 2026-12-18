## 原生界面几何、开局屏障与普攻声音回归；不启动主游戏，不读写存档。
extends "res://scripts/utils/coop_bag_parity_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["res://scripts/ui/coop_character_view.gd", "res://scripts/ui/coop_scene_visual.gd", "res://scripts/ui/coop_intermission_view.gd", "res://scripts/hub/coop_basic_sound_presenter.gd", "res://scripts/hub/coop_lobby_panel.gd"]:
		_check((load(path) as GDScript).reload() == OK, "生产脚本编译：" + path)
	for count: int in [2, 3, 4]: _check_opening(count)
	_check_basic_sounds()
	_check_bag_entry_layer()
	await _check_shared_views()
	_check_reward_character_previews()
	_check(checks >= 90, "专项必须完整执行，脚本中断不能算通过")
	resources.clear()
	print("联机原生UI与开局选择检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _parity_fixture(count: int = 4) -> Dictionary:
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	root.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	for index: int in range(count):
		var id: int = 1 if index == 0 else 21 + index
		session.get("state").add_player(id, str(id), ["warrior", "wizard", "scount"][index % 3])
		session.get("state").set_ready(id, true)
	_check(session.get("departure").begin(session.get("state"), 654321, 0), "实际出发名单与批次")
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	journey.set("resource_cloner", _copy_resource)
	session.add_child(journey)
	session.set("journey", journey)
	_check(journey.call("configure", session.get("departure").payload["players"], 654321), "创建各自独立资料")
	session.get("route").configure(session.get("state").players.keys(), CoopRouteBuilder.build(654321))
	return {"session": session, "journey": journey}


func _check_opening(count: int) -> void:
	var fixture: Dictionary = _parity_fixture(count)
	var session: Node = fixture["session"]
	var journey: Node = fixture["journey"]
	_check(journey.call("begin_starting", 1), "%d人开启开局选择" % count)
	session.get("departure").phase = CoopDepartureState.Phase.STARTING
	session.call("_publish_journey")
	_check_client_opening(session, journey)
	var position: int = 0
	for id: int in journey.get("members"):
		var member: RefCounted = journey.call("get_member", id)
		_check(member.skill_progression.owned.is_empty() and not member.rewards.is_empty(), "开局只有基础攻击，主动技能由玩家选择")
		for key: String in member.rewards: _check(key.begins_with("active:"), "开局不混入被动或属性选项")
		var version: int = member.version
		var stock_random: int = member.random.state
		_check(not session.call("_accept_journey_action", id, 1, "buy", 0, version, -1), "开局不能提前购物")
		_check(session.call("_accept_journey_action", id, 1, "reward", 0, version, -1), "各人领取自己的开局技能")
		_check(not session.call("_accept_journey_action", id, 1, "reward", 0, version, -1), "重复与旧版本选择被拒绝")
		_check(member.gold == 0 and member.rest_count == 0 and member.random.state == stock_random, "开局不发战后金币、不计休整次数、不抽商店")
		_check(member.skill_progression.owned.size() == 1 and member.skill_progression.equipped.size() == 1, "所选主动自动携带")
		position += 1
		_check(session.get("departure").phase == (CoopDepartureState.Phase.ROUTE if position == count else CoopDepartureState.Phase.STARTING), "最后一人选完才能进入路线")
	_check(not journey.get("opening") and not journey.get("flow").in_rest and journey.get("flow").round_index == 1, "开局结束不进入商店、不推进关卡")
	for row: Dictionary in session.get("departure").payload["players"]:
		_check(row["loadout"] == journey.call("get_member", row["peer_id"]).skill_progression.layout(), "下一阶段携带真实所选技能")
	session.free()


func _check_client_opening(session: Node, journey: Node) -> void:
	var method: String = _method_source("res://scripts/hub/coop_lobby_session.gd", "_journey_frame").replace("multiplayer.get_remote_sender_id()", "sender")
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends RefCounted\nenum Mode { HOSTING, CONNECTED }\nvar mode: Mode = Mode.CONNECTED\nvar sender: int = 1\nvar state: CoopLobbyState = CoopLobbyState.new()\nvar departure: CoopDepartureState = CoopDepartureState.new()\nvar journey_serial: int = 0\nvar journey_snapshot: Dictionary = {}\nsignal journey_changed(data: Dictionary)\nsignal departure_changed()\nfunc local_peer_id() -> int:\n\treturn 22\n" + method
	script.source_code += "\n\nfunc leave_room(_reason: String) -> void:\n\tdeparture.reset()\n"
	_check(script.reload() == OK, "客户端实际接收方法可隔离编译")
	if not script.can_instantiate(): return
	var client: RefCounted = script.new()
	client.state.apply_roster(session.get("state").roster_snapshot())
	var packet: Dictionary = journey.call("snapshot_for", 22)
	packet["header"] = session.get("departure").payload.duplicate(true)
	_check(CoopJourneySnapshot.valid(packet, session.get("state").players.keys(), 22), "开局私人快照合法")
	client.call("_journey_frame", packet)
	_check(client.departure.phase == CoopDepartureState.Phase.STARTING and client.journey_snapshot["opening"], "客户端从等候室正确进入开局选择")
	var serial: int = client.journey_serial
	client.call("_journey_frame", packet)
	_check(client.journey_serial == serial, "重放开局快照不重复切换阶段")


func _check_basic_sounds() -> void:
	var sound: RefCounted = (load("res://scripts/hub/coop_basic_sound_presenter.gd") as Script).new()
	var actor: Node2D = Node2D.new()
	root.add_child(actor)
	actor.position = Vector2(99, 42)
	var received: Array = []
	sound.set("sound_receiver", func(config: Resource, point: Vector2) -> void: received.append([config, point]))
	var state: CoopBasicAttackState = CoopBasicAttackState.new()
	state.start(1, "warrior_slash", 1, Vector2.RIGHT)
	sound.call("push", state.snapshot(), {1: actor})
	sound.call("push", state.snapshot(), {1: actor})
	_check(received.size() == 1 and received[0][1] == actor.position and not received[0][0].audio_streams.is_empty(), "同一斩击只播放一次原技能挥剑音效")
	state.actions[1]["impact"] = true
	sound.call("push", state.snapshot(), {1: actor})
	sound.call("push", state.snapshot(), {1: actor})
	_check(received.size() == 2 and received[0][0] != received[1][0], "命中后播放原命中音效且不重放挥剑声")
	state.start(1, "warrior_slash", 2, Vector2.RIGHT)
	sound.call("push", state.snapshot(), {1: actor})
	_check(received.size() == 3, "下一次斩击仍可播放")
	state.tick_visual(0.4)
	sound.call("push", state.snapshot(), {1: actor})
	_check(received.size() == 3, "过期攻击不补播声音")
	actor.free()
	sound.call("push", state.snapshot(), {1: actor})
	_check(received.size() == 3, "已释放角色不触发声音或强转")


func _check_shared_views() -> void:
	var fixture: Dictionary = _parity_fixture(2)
	var session: Node = fixture["session"]
	var journey: Node = fixture["journey"]
	session.get("departure").phase = CoopDepartureState.Phase.INTERMISSION
	journey.get("flow").finish_battle(1)
	for member: RefCounted in journey.get("members").values(): member.call("enter_rewards")
	session.call("_publish_journey")
	var parent: Control = Control.new()
	parent.size = Vector2(1920, 1080)
	root.add_child(parent)
	var panel: Control = (load("res://scripts/ui/coop_intermission_panel.gd") as Script).new()
	panel.set("catalog_provider", func() -> Array: return [])
	panel.set("keyword_database", _executable_value(load("res://custom_resource/default_keyword_database.tres")))
	parent.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.call("bind_session", session)
	await process_frame
	await process_frame
	_check_reward_summary(panel)
	for id: int in journey.get("members"):
		var member: RefCounted = journey.call("get_member", id)
		journey.call("act", id, 1, member.version, "reward", 0)
	for slot: Resource in journey.call("get_member", 1).shop.current_slot:
		if slot.item != null: panel.get("catalog")[slot.item.id] = slot.item
	session.call("_publish_journey")
	await process_frame
	await process_frame
	_check_shop_geometry(panel)
	_check_freeze_action(session, journey)
	await _check_native_layout(parent, session)
	for dimensions: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720)]:
		parent.size = dimensions
		await process_frame
		await process_frame
		var view: Control = panel.get("visual")
		_check(Rect2(Vector2.ZERO, dimensions).encloses(view.get("host").get_global_rect()), "整备视口等比适配：%s" % dimensions)
	parent.free()
	session.free()


func _check_freeze_action(session: Node, journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 1)
	var peer: RefCounted = journey.call("get_member", 22)
	var peer_version: int = peer.version
	_check(session.call("_accept_journey_action", 1, 1, "freeze_all", 0, member.version, -1), "原冻结按钮由房主原子冻结本人全部商品")
	for index: int in range(member.shop.slot_count):
		_check(member.shop.is_slot_frozen(index) == (member.shop.current_slot[index].item != null), "只冻结实际存在的商品")
	_check(session.call("_accept_journey_action", 1, 1, "freeze_all", 0, member.version, -1), "再次点击全体解冻")
	_check(not member.shop.frozen_slots.has(true) and peer.version == peer_version, "解冻不改队友商店")
	var data: Dictionary = journey.call("snapshot_for", 1)
	_check(data["upgrade_slots"] >= 0 and CoopJourneySnapshot.valid(data, [1, 22], 1), "升级货架增量来自配置并通过协议校验")


func _check_bag_entry_layer() -> void:
	var fixture: Dictionary = _parity_fixture(2)
	var session: Node = fixture["session"]
	session.get("departure").phase = CoopDepartureState.Phase.INTERMISSION
	var panel: Control = (load("res://scripts/hub/coop_departure_panel.gd") as Script).new()
	panel.set("session", session)
	panel.call("_setup_bag")
	var overlay: Control = (load("res://scripts/ui/coop_intermission_panel.gd") as Script).new()
	panel.add_child(overlay)
	panel.set("intermission", overlay)
	var button: Button = Button.new()
	panel.add_child(button)
	panel.set("return_button", button)
	var status: Label = Label.new()
	panel.add_child(status)
	panel.set("status", status)
	var host: Control = Control.new()
	var viewport: SubViewport = SubViewport.new()
	host.add_child(viewport)
	panel.add_child(host)
	panel.set("viewport", viewport)
	var world: Node = (load("res://scripts/hub/coop_departure_world.gd") as Script).new()
	panel.add_child(world)
	panel.set("world", world)
	var hud: Control = (load("res://scripts/ui/coop_battle_hud.gd") as Script).new()
	panel.add_child(hud)
	panel.set("hud", hud)
	panel.call("refresh")
	var bag_button: Button = panel.get("bag_button")
	_check(bag_button.text == "背包" and bag_button.get_theme_font_size("font_size") == 32, "背包入口直接提取单人原按钮美术设置")
	_check(bag_button.get_index() > overlay.get_index() and bag_button.mouse_filter == Control.MOUSE_FILTER_STOP, "修整期背包入口在整备面板上方并接收点击")
	panel.get("bag").hide()
	panel.call("refresh")
	_check(bag_button.visible and bag_button.get_index() > overlay.get_index(), "背包关闭后反复刷新仍保留入口")
	panel.free()
	session.free()


func _check_reward_summary(panel: Control) -> void:
	var view: Control = panel.get("visual")
	var scene: Control = view.get("reward_scene")
	var attributes: Control = scene.get_node("AttributesPanel")
	_check(attributes.visible and scene.get_node("SkillContainer").visible and scene.get_node("Label").visible, "保留原属性面板、技能区域及标题")
	var label: Label = attributes.get_node("Panel/MarginContainer/VBoxContainer/CombatGrid/PoiseDamageUI/Panel/MarginContainer/HBoxContainer/DataLabel")
	_check(label.text != "--" and label.text.ends_with("%"), "派生属性来自个人真实预览而非硬编码")
	var grid: GridContainer = scene.get_node("SkillContainer/HBoxContainer/ActiveSkill/GridContainer")
	_check(grid.get_child(0).get_script().resource_path == "res://scripts/level_up/spell_ui.gd" and grid.get_child(0).get("skill_entry") != null, "复用原SpellUI显示基础攻击及其tooltip入口")
	_check((scene.get_node("HBoxContainer2/RefreshButton") as Button).disabled, "刷新次数0时按钮禁用但仍显示")
	_check(attributes.get_global_rect().end.x < scene.get_node("SkillContainer").get_global_rect().position.x, "属性面板不与技能展示重叠")
	var preview: Control = scene.get_node("CharacterPreview")
	var preview_rect: Rect2 = preview.get_global_rect()
	_check(preview.visible and (preview.get_node("IdleSprite") as AnimatedSprite2D).is_playing(), "联机奖励展示本地角色的待机动作")
	_check(preview_rect.position.x >= attributes.get_global_rect().end.x and preview_rect.end.x <= grid.get_global_rect().position.x, "待机展示位于属性与主动技能之间")
	var refresh_rect: Rect2 = scene.get_node("HBoxContainer2").get_global_rect()
	var passive_rect: Rect2 = scene.get_node("SkillContainer/HBoxContainer/PassiveSkill/GridContainer").get_global_rect()
	var cards_rect: Rect2 = scene.get_node("MarginContainer/HBoxContainer").get_global_rect()
	var details_rect: Rect2 = scene.get_node("Panel/DetailPaper").get_global_rect()
	_check(refresh_rect.end.y <= scene.get_node("SkillsPaper").get_global_rect().position.y, "刷新条在已学技能上方")
	_check(refresh_rect.position.x >= passive_rect.position.x and refresh_rect.size.y <= 46.0, "刷新条紧凑靠右")
	_check(cards_rect.end.y < details_rect.position.y and details_rect.end.y <= 1080.0, "五张奖励与底部详情各自独立")
	_check((scene.get_node("Panel/TooltipLabel") as RichTextLabel).scroll_active, "完整奖励描述可滚动查看")


func _check_reward_character_previews() -> void:
	var scene: Control = CoopSceneVisual.create("res://scenes/ability/level_up_controller.tscn")
	var preview: Control = scene.get_node("CharacterPreview")
	var sprite: AnimatedSprite2D = preview.get_node("IdleSprite")
	for key: String in ["warrior", "scount", "wizard"]:
		var character: Resource = CoopLobbyRules.get_character(key)
		RewardCharacterPreview.apply(preview, character)
		_check(preview.visible and sprite.animation == &"idle" and sprite.is_playing(), "角色待机动画：" + key)
		_check(preview.get_node("CharacterName").text == character.get("character_name"), "展示当前角色的名字：" + key)
		_check(sprite.sprite_frames == character.get("visual_data").get("sprite_frames"), "复用角色原始动画资源：" + key)
	RewardCharacterPreview.apply(preview, null)
	_check(not preview.visible and not sprite.is_playing(), "缺少角色时安全隐藏待机展示")
	scene.free()


func _check_shop_geometry(panel: Control) -> void:
	var view: Control = panel.get("visual")
	var stock: HBoxContainer = view.get("stock")
	_check(stock.get_parent() == view.get("upgrade_button").get_parent() and stock.size_flags_vertical == Control.SIZE_SHRINK_END, "保留单人BuyContainer与原生底对齐规则")
	_check(stock.get_child(0).get_script().resource_path == "res://scripts/ui/coop_shop_card.gd" and stock.get_child(0).custom_minimum_size == Vector2(230, 230), "商品使用可执行适配器和原生230尺寸")
	_check(absf(stock.get_global_rect().end.y - view.get("upgrade_button").get_global_rect().end.y) < 2.0, "商品与升级商店按钮底边对齐")
	_check(view.get("upgrade_view").get_script().resource_path == "res://scripts/rest_period/shop_upgrade_button_view.gd", "升级按钮直接复用单人详情美术与显示脚本")
	_check(view.get("freeze_button").visible and not view.get("freeze_button").disabled, "保留原生冻结按钮")
	_check(stock.get_global_rect().position.x > view.get("upgrade_button").get_global_rect().position.x, "升级按钮仍在货架左侧")


func _method_source(path: String, method: String) -> String:
	var code: String = FileAccess.get_file_as_string(path)
	var start: int = code.find("func " + method + "(")
	var end: int = code.find("\n\n\n", start)
	return code.substr(start, end - start) if end >= 0 else code.substr(start)
