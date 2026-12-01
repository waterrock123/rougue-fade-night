## 公共事件的实际路线入口、全队同选、唯一结算及返回路线，编辑器隔离验证。
extends "res://scripts/utils/coop_route_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_scripts()
	for name: String in ["coop_public_event_state", "coop_public_event_config", "coop_route_state", "coop_route_builder"]:
		var script: GDScript = load("res://scripts/hub/%s.gd" % name)
		_check(script.can_instantiate() if name == "coop_public_event_config" else script.reload() == OK, "公共事件编译：" + name)
	_check_generation()
	await _check_party_event(2, 0)
	await _check_party_event(4, 0)
	await _check_party_event(2, 1)
	_check(checks >= 50, "实际执行全部事件链路检查，不能将脚本中断视作成功")
	resources.clear()
	print("联机公共事件检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_generation() -> void:
	var builder: Script = load("res://scripts/hub/coop_route_builder.gd")
	var nodes: Array = builder.build(654321)
	_check(nodes == builder.build(654321), "事件分布随种子复现")
	var found: int = 0
	for row: Dictionary in nodes:
		if row.has("event"):
			found += 1
			_check(row["row"] > 0 and not row["boss"] and not row["next"].is_empty(), "事件不替换开局或Boss")
	_check(found > 0, "固定验收种子确实包含公共事件")
	var route: CoopRouteState = CoopRouteState.new()
	route.configure([1, 22], nodes)
	_check(CoopRouteState.valid(route.snapshot(), [1, 22]), "带事件的完整路线包合法")
	var invalid: Dictionary = route.snapshot()
	invalid["nodes"][0]["event"] = "res://arbitrary.tscn"
	_check(not CoopRouteState.valid(invalid, [1, 22]), "路线拒绝任意事件资源路径")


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
	route.find(room)["event"] = CoopPublicEventState.KEY
	for id: int in ids: _check(session.call("_accept_route_vote", id, 1, room, 1), "真实选房投票进入事件")
	_check(session.get("departure").phase == CoopDepartureState.Phase.EVENT, "未启动战斗加载，进入事件阶段")
	_check_missing_member(session)
	await _check_vote_buttons(scope, session, ids)
	_check_event_actions(session, ids, choice)
	await _check_event_ui(scope, session)
	_check_event_exit(session, ids)
	scope.free()


func _check_event_actions(session: Node, ids: Array, choice: int) -> void:
	var event: RefCounted = session.get("public_event")
	_check(not session.call("_accept_public_event", 99, 1, choice, 1), "陌生身份不能投票")
	_check(not session.call("_accept_public_event", 1, 0, choice, 1), "旧批次不能投票")
	_check(not session.call("_accept_public_event", 1, 1, 2, 1), "结算前不能直接确认离开")
	_check(session.call("_accept_public_event", 1, 1, choice, 1), "第一人选择仍待队友")
	_check(session.call("_accept_public_event", 22, 1, 1 - choice, 1), "允许不同票且不强行推进")
	_check(event.get("choice") == -1 and not event.get("rewarded"), "不同票不结算")
	_check(not session.call("_accept_public_event", 22, 1, choice, 1), "重放序号被拒绝")
	_check(session.call("_accept_public_event", 22, 1, choice, 2), "可改选为同一选项")
	for id: int in ids.slice(2): session.call("_accept_public_event", id, 1, choice, 1)
	_check(event.get("choice") == choice and event.get("rewarded"), "全队一致后唯一结算")
	for id: int in ids:
		var member: RefCounted = session.get("journey").call("get_member", id)
		_check(member.get("gold") == (6 if choice == 0 else 0), "各成员金币结果正确")
	_check(not session.call("_grant_public_event"), "结算端自身也拒绝重复发奖")
	_check(not session.call("_accept_public_event", 1, 1, choice, 20), "结果阶段不能再次选奖励")
	var packet: Dictionary = event.call("snapshot")
	_check(CoopPublicEventState.valid(packet, ids), "实际事件快照合法")
	packet["votes"][1] = 1 - choice
	_check(not CoopPublicEventState.valid(packet, ids), "拒绝伪造的非一致已结算包")


func _check_event_ui(scope: Node, session: Node) -> void:
	var panel: Control = (load("res://scripts/ui/coop_public_event_panel.gd") as Script).new()
	panel.set("session", session)
	scope.add_child(panel)
	await process_frame
	_check(panel.get("continue_button").visible and panel.get("status").text.contains("确认"), "结果界面显示全员确认提示")
	_check(not panel.get("buttons")[0].visible, "结果阶段不再显示奖励按钮")
	panel.free()


func _check_vote_buttons(scope: Node, session: Node, ids: Array) -> void:
	var panel: Control = (load("res://scripts/ui/coop_public_event_panel.gd") as Script).new()
	panel.set("session", session)
	scope.add_child(panel)
	await process_frame
	panel.get("buttons")[0].pressed.emit()
	_check(session.get("public_event").votes.get(1) == 0, "原金币按钮确实提交金币选项")
	panel.get("buttons")[1].pressed.emit()
	_check(session.get("public_event").votes.get(1) == 1 and session.get("public_event").serial == 3, "离开按钮只提交一次自身选项，不重复触发克隆信号")
	panel.free()
	var event: RefCounted = session.get("public_event")
	event.call("configure", ids, 1, session.get("route").committed)
	session.set("public_event_snapshot", event.call("snapshot"))


func _check_event_exit(session: Node, ids: Array) -> void:
	for id: int in ids.slice(0, ids.size() - 1):
		_check(session.call("_accept_public_event", id, 1, 2, 30), "确认结果")
	_check(session.get("departure").phase == CoopDepartureState.Phase.EVENT, "少一人确认仍停留事件")
	_check(not session.call("_accept_public_event", ids[0], 1, 2, 31), "重复确认不能代替队友")
	_check(session.call("_accept_public_event", ids.back(), 1, 2, 30), "最后确认推进")
	_check(session.get("departure").phase == CoopDepartureState.Phase.ROUTE and session.get("departure").ticket == 2, "返回同层下一列路线并提升批次")
	_check(session.get("route").step == 2 and not session.get("route").available.is_empty(), "事件只消耗一列，后续路线正常")
	_check(not session.call("_accept_public_event", ids.back(), 1, 2, 32), "离开后的旧确认不能再次推进")


func _check_missing_member(session: Node) -> void:
	var members: Dictionary = session.get("journey").get("members")
	var saved: Variant = members[22]
	var event: RefCounted = session.get("public_event")
	event.set("choice", 0)
	members[22] = null
	_check(not session.call("_grant_public_event"), "名单异常时拒绝全队结算")
	_check(members[1].gold == 0 and not event.get("rewarded"), "名单异常不留下半队奖励")
	members[22] = saved
	event.set("choice", -1)
