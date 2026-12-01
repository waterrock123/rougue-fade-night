## 验证真实楼层配置、阵容登记、跨层资料保留及13列流程。
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_floor_data()
	_check_roster_coverage()
	_check_duplicate_upgrade()
	for count: int in [2, 4]: _check_campaign(count)
	await _check_completion_ui()
	resources.clear()
	print("联机两层流程检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_completion_ui() -> void:
	var source: GDScript = GDScript.new()
	source.source_code = FileAccess.get_file_as_string("res://scripts/ui/coop_campaign_completion.gd").replace("class_name CoopCampaignCompletion", "@tool")
	_check(source.reload() == OK, "结算表现脚本编译")
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	root.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	session.get("state").add_player(1, "A", "warrior")
	session.get("state").add_player(22, "B", "wizard")
	var parent: Control = Control.new()
	parent.size = Vector2(1280, 720)
	root.add_child(parent)
	var panel: Control = source.new()
	panel.set("session", session)
	parent.add_child(panel)
	await process_frame
	await process_frame
	var column: Control = panel.get_child(0).get_node("CenterContainer/VBoxContainer")
	_check(column.get_global_rect().size.x <= 1280, "结算文本小窗口不溢出")
	_check(column.get_node("TitleLabel").text == "联机流程验证完成", "结算不冒充真实Boss通关")
	_check(column.get_node("SubtitleLabel").text.contains("不发放正式通关奖励"), "明确区分原阵容接入与正式通关奖励")
	parent.free()
	session.free()


func _check_roster_coverage() -> void:
	var seen: Dictionary = {}
	for floor_index: int in range(CoopCampaignRules.FLOORS.size()):
		for column: int in range(CoopCampaignRules.column_count(floor_index)):
			for resource: Resource in CoopCampaignRules.battle_pool(floor_index, column):
				if resource == null or int(resource.get("battle_tier")) != CoopCampaignRules.tier(floor_index, column): continue
				if float(resource.get("weight")) <= 0.0 or seen.has(resource.resource_path): continue
				seen[resource.resource_path] = true
				var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
				_check(schedule.configure(resource, 654321) and CoopEnemyCatalog.supports(schedule), "原阵容不回退预演：" + resource.resource_path)
	_check(seen.size() == 15, "当前两层共有15份不同的原战斗配置")


func _check_duplicate_upgrade() -> void:
	var progress: CoopSkillProgression = CoopSkillProgression.new()
	progress.configure("warrior")
	progress.passives.assign(["007", "002"])
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = 31
	var options: Array[String] = progress.options(12, random, 5)
	_check(not options.has("passive:007") and options.has("passive:008"), "已有钢铁之躯时不重复发放同名升级")
	_check(progress.acquire("passive:008"), "另一个有效升级分支仍可领取")


func _check_floor_data() -> void:
	for index: int in range(2):
		var rooms: Array[Dictionary] = CoopRouteBuilder.build(654321, index)
		_check(rooms == CoopRouteBuilder.build(654321, index), "同种子同楼层产生相同计划")
		var route: CoopRouteState = CoopRouteState.new()
		route.configure([1, 22], rooms, index)
		_check(CoopRouteState.valid(route.snapshot(), [1, 22]), "真实楼层路线快照合法")
		var last_row: int = 0
		for row: Dictionary in rooms:
			last_row = maxi(last_row, row["row"])
			var data: Resource = CoopCampaignRules.battle(index, row["row"], row["battle"])
			_check(data != null, "每个房间有合法的单人战斗配置")
			if row["boss"]: _check(int(data.get("battle_tier")) == 3, "终点战斗只取tier3")
		_check(last_row + 1 == 6 + index, "第一层六关、第二层七关")
		var bad: Dictionary = route.snapshot()
		bad["floor_index"] = 99
		_check(not CoopRouteState.valid(bad, [1, 22]), "拒绝伪造楼层")


func _check_campaign(count: int) -> void:
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	root.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	var room: CoopLobbyState = session.get("state")
	for index: int in range(count):
		var id: int = 1 if index == 0 else 20 + index
		room.add_player(id, "队员%d" % id, "warrior")
		room.set_ready(id, true)
	var gate: CoopDepartureState = session.get("departure")
	gate.begin(room, 654321, 0)
	gate.phase = CoopDepartureState.Phase.ROUTE
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	session.add_child(journey)
	journey.set("resource_cloner", _copy_resource)
	journey.call("configure", gate.payload["players"], 654321)
	session.set("journey", journey)
	var original: RefCounted = journey.call("get_member", 1)
	original.set("free_refresh_count", 3)
	var route: CoopRouteState = session.get("route")
	route.configure(room.players.keys(), CoopRouteBuilder.build(654321))
	for round_index: int in range(13):
		_check_round(session, journey, round_index)
		_check(journey.call("get_member", 1) == original and original.get("free_refresh_count") == 3, "跨关和跨楼层保留原玩家资料")
		if round_index == 5:
			_check(route.floor_index == 1 and gate.phase == CoopDepartureState.Phase.ROUTE and gate.ticket == 7, "第六关后进入第二层而非退出")
	_check(gate.phase == CoopDepartureState.Phase.COMPLETED and journey.get("flow").round_index == 14, "第十三关整备完成进入独立流程结算：人数%d 阶段%d 回合%d" % [count, gate.phase, journey.get("flow").round_index])
	_check(not session.call("start_next_battle"), "结算后不能重复推进")
	session.call("cancel_departure")
	_check(gate.phase == CoopDepartureState.Phase.LOBBY and session.get("journey") == null and not room.all_ready(), "返回等候室清理本次资料与准备状态")
	session.free()


func _check_round(session: Node, journey: Node, round_index: int) -> void:
	var gate: CoopDepartureState = session.get("departure")
	var route: CoopRouteState = session.get("route")
	var ids: Array = session.get("state").players.keys()
	_check(gate.phase == CoopDepartureState.Phase.ROUTE and not route.available.is_empty(), "下一关有共同路线")
	for id: int in ids: route.vote(id, route.available[0], route.step)
	var flow: RefCounted = journey.get("flow")
	_check(flow.call("finish_battle", gate.ticket), "新批次仅结算一次")
	for member: RefCounted in journey.get("members").values(): member.call("enter_rewards")
	gate.phase = CoopDepartureState.Phase.INTERMISSION
	for id: int in ids:
		var member: RefCounted = journey.call("get_member", id)
		_check(session.call("_accept_journey_action", id, gate.ticket, "reward", 0, member.get("version"), -1), "领取奖励成功：回合%d 玩家%d 选项%s" % [round_index, id, str(member.get("rewards"))])
	for id: int in ids:
		var member: RefCounted = journey.call("get_member", id)
		_check(session.call("_accept_journey_action", id, gate.ticket, "ready", 1, member.get("version"), -1), "结束修整成功：回合%d 玩家%d" % [round_index, id])
	_check(int(gate.payload.get("round", 1)) == mini(round_index + 2, 13), "回合序号跨层连续")
