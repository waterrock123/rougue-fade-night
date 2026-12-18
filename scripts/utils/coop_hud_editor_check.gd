## 共斗HUD编辑器隔离检查：角色ID绑定、单人信号隔离、冷却显示和两种窗口布局。
extends "res://scripts/utils/coop_combat_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_check_combat()
	_check_packets()
	_check_cooldown_packets()
	_check_aim_conversion()
	_check_downed_animation()
	_check_departure_session()
	_check_departure_assets()
	_check_static_map()
	await _check_hud()
	await _check_physics_movement()
	await _check_network()
	print("共斗HUD与战斗回归编辑器检查：%d项，失败%d项；未启动完整游戏、未访问存档，完整双窗口需实测。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_cooldown_packets() -> void:
	var packet: Dictionary = _packet()
	packet["cooldowns"] = {1: 0.15, 22: 0.0}
	_check(CoopCombatState.valid_snapshot(packet, [1, 22]), "房主冷却可以同步给显示层")
	packet["cooldowns"][22] = INF
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22]), "拒绝非法冷却")
	packet["cooldowns"] = {1: 0.0}
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22]), "拒绝缺少队友的冷却字段")


func _check_hud() -> void:
	var script: GDScript = GDScript.new()
	script.source_code = FileAccess.get_file_as_string("res://scripts/ui/coop_battle_hud.gd").replace("class_name CoopBattleHUD", "@tool")
	_check(script.reload() == OK, "实际HUD脚本可隔离编译")
	if not script.can_instantiate():
		return
	var scene: PackedScene = load("res://scenes/ui/coop_battle_hud.tscn") as PackedScene
	var hud: Control = scene.instantiate() as Control
	hud.set_script(script)
	# 本套只验证几何/数值；可执行关键词资源由新的parity检查覆盖。
	hud.set("keyword_database", null)
	var parent: Control = Control.new()
	parent.size = Vector2(1920, 1080)
	root.add_child(parent)
	var main_tree: SceneTree = Engine.get_main_loop() as SceneTree
	var bus: Node = main_tree.root.get_node_or_null("EventBus")
	var before: int = bus.get_signal_connection_list("player_health_changed").size() if bus != null else 0
	parent.add_child(hud)
	await process_frame
	await process_frame
	if bus != null:
		_check(bus.get_signal_connection_list("player_health_changed").size() == before, "复用单人血条外观不会连接全局玩家血量")
	var local_bar: TextureProgressBar = hud.get("local_bar")
	var team_bar: TextureProgressBar = hud.get("team_bar")
	_check(local_bar.get_script() == null and team_bar.get_script() == null, "血条入树前解除单人绑定")
	var attack: TextureButton = hud.get("attack")
	_check(attack.get_script() == null and attack.get_signal_connection_list("pressed").is_empty(), "技能按钮不会调用单人全局施法")
	_check(attack.shortcut == null and attack.mouse_filter == Control.MOUSE_FILTER_STOP, "技能点击走本地命令信号，不携带单人快捷键")
	_check(attack.get_signal_connection_list("button_down").size() == 1 and attack.get_signal_connection_list("button_up").size() == 1, "技能按下与松开各只有一个命令出口")
	var warrior: Resource = CoopLobbyRules.get_character("warrior")
	_check(warrior != null and warrior.background is Texture2D and warrior.background.resource_path.ends_with("战狂背景.png"), "战狂选人使用原始背景纹理")
	_check_hud_values(hud, local_bar, team_bar, attack)
	_check_extra_skill_slots(hud)
	_check(str(hud.call("action_label", &"ability_1")) == (attack.get_node("KeybindLabel") as Label).text, "技能栏按键来自当前InputMap，不硬编码左键或数字键")
	_check(hud.call("action_label", &"__missing_coop_hud_action__") == "未绑定", "不存在的按键功能安全显示未绑定")
	for size: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720)]:
		parent.size = size
		await process_frame
		await process_frame
		_check_hud_layout(hud, size)
	parent.free()
	if is_instance_valid(bus):
		_check(bus.get_signal_connection_list("player_health_changed").size() == before, "HUD关闭不残留全局监听")


func _check_hud_values(hud: Control, local_bar: TextureProgressBar, team_bar: TextureProgressBar, attack: TextureButton) -> void:
	var members: Dictionary = {1: {"name": "房主"}, 22: {"name": "队友"}}
	hud.call("bind_maximums", {1: 60.0, 22: 48.0}, {1: 30.0, 22: 30.0})
	hud.call("refresh_data", {1: 30.0, 22: 12.0}, {0: 25.0, 1: 0.0, 2: 25.0}, {1: 0.0, 22: 0.15}, "", 22, members)
	_check((local_bar.get_node("Label") as Label).text == "12/48", "客户端本机HUD读取显式绑定的客户端生命上限")
	_check((team_bar.get_node("Label") as Label).text == "30/60", "队友血条独立读取房主生命上限")
	_check((hud.get_node("%LocalName") as Label).text == "队友 · 你", "本机名字按peerID展示")
	_check(is_equal_approx((attack.get_node("TextureProgressBar") as TextureProgressBar).value, 0.15), "本机冷却读取自己的房主数据")
	_check(attack.get_node("TextureProgressBar").visible and attack.get_node("CooldownLabel").visible, "冷却扇区和居中数字同时可见")
	_check((hud.get_node("%Goal") as Label).text.contains("2 / 3"), "目标显示存活敌人数")
	_check(not (hud.get_node("%InfoPanel") as Control).visible, "测试说明默认收起")
	var button: Button = hud.get_node("%HelpButton") as Button
	button.button_pressed = true
	_check((hud.get_node("%InfoPanel") as Control).visible, "说明按钮可以打开说明")
	button.button_pressed = false
	hud.call("refresh_data", {1: 30.0, 22: 0.0}, {}, {1: 0.0, 22: 0.0}, "", 22, members)
	_check((hud.get_node("%DownedNotice") as Control).visible, "本机倒地显示等待队友提示")
	_check((attack.get_node("CooldownLabel") as Label).text == "不可用", "倒地不能伪装技能仍可用")
	hud.call("refresh_data", {1: 0.0, 22: 30.0}, {}, {1: 0.0, 22: 0.0}, "", 22, members)
	_check((hud.get_node("%TeamState") as Label).text == "已倒地" and not (hud.get_node("%DownedNotice") as Control).visible, "队友倒地不会显示成本机倒地")
	hud.call("refresh_data", {1: 0.0, 22: 0.0}, {}, {1: 0.0, 22: 0.0}, "失败", 22, members)
	_check((hud.get_node("%ResultPanel") as Control).visible and not (hud.get_node("%DownedNotice") as Control).visible, "结算覆盖等待提示")
	hud.call("refresh_data", {1: 30.0, 22: 30.0}, {}, {1: 0.0, 22: 0.0}, "", 1, members)
	_check(not (hud.get_node("%ResultPanel") as Control).visible and (local_bar.get_node("Label") as Label).text == "30/60", "重进后不残留上次结算和生命")
	_check(not attack.get_node("TextureProgressBar").visible, "就绪时不显示冷却遮罩")


## 读取实际贴图能量条数字，不依赖被隐藏的占位ProgressBar取值范围。
func _hud_energy_text(hud: Control) -> String:
	var bar: TextureProgressBar = hud.get("local_energy") as TextureProgressBar
	return (bar.get_node("Label") as Label).text


func _check_hud_layout(hud: Control, size: Vector2) -> void:
	var bounds: Rect2 = Rect2(Vector2.ZERO, size)
	for path: String in ["LocalCard", "TeamCard", "GoalPanel", "AttackHost", "HelpButton"]:
		var control: Control = hud.get_node(NodePath(path)) as Control
		_check(bounds.encloses(control.get_rect()), "布局不超出%s：%s" % [size, path])
	_check(not (hud.get_node("LocalCard") as Control).get_rect().intersects((hud.get_node("GoalPanel") as Control).get_rect()), "本机面板和目标不重叠")
	_check(not (hud.get_node("TeamCard") as Control).get_rect().intersects((hud.get_node("LocalCard") as Control).get_rect()), "队友面板和本机面板不重叠")
	for row: Dictionary in hud.get("extra_slots").values():
		var host: Control = row["host"]
		_check(bounds.encloses(host.get_rect()), "额外主动技能栏位在窗口内：%s" % size)
		_check(is_equal_approx(host.get_rect().position.y, (hud.get_node("%SkillHost") as Control).get_rect().position.y), "新增栏位与原技能槽底部对齐")


func _check_extra_skill_slots(hud: Control) -> void:
	var runtime: CoopSkillRuntime = CoopSkillRuntime.new()
	runtime.begin([1], {1: {0: &"magic_missiles", 1: &"fireball", 2: &"shield_spell", 3: &"haste_spell"}})
	hud.call("refresh_loadout", runtime.snapshot(), 1, false)
	var rows: Dictionary = hud.get("extra_slots")
	_check(rows[2]["host"].visible and rows[3]["host"].visible and rows[4]["host"].visible and not rows[5]["host"].visible, "常规五格固定，未使用的扩展格隐藏")
	var button: TextureButton = rows[2]["button"]
	_check((button.get_node("KeybindLabel") as Label).text == str(hud.call("action_label", &"ability_3")), "额外技能使用对应槽的InputMap按键")
	_check(button.get_meta("skill_id") == &"shield_spell" and rows[2]["title"].text == "护盾术", "额外技能图标及名称使用实际配置")
	_check(hud.call("blocks_pointer", rows[2]["host"].get_global_rect().get_center()), "额外槽位不会穿透鼠标点击到战场")
	runtime.begin([1], {1: {0: &"magic_missiles"}})
	hud.call("refresh_loadout", runtime.snapshot(), 1, false)
	_check(rows[2]["host"].visible and rows[2]["button"].disabled and not rows[2]["button"].get_node("MarginContainer/TextureRect").visible, "卸下后保留不可点击的空槽外观")
