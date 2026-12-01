## 多人名单、阶段屏障及原HUD隔离校验，不运行主游戏或访问存档。
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for count: int in [2, 3, 4]: _check_party(count)
	await _check_four_hud()
	await _check_four_transport()
	resources.clear()
	print("2至4人共斗编辑器检查：%d项，失败%d项；完整多窗口仍需实测。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_party(count: int) -> void:
	var room: CoopLobbyState = CoopLobbyState.new()
	var roster: Array = []
	for index: int in range(count):
		var id: int = 1 if index == 0 else 20 + index
		_check(room.add_player(id, "队员%d" % id, "warrior"), "成员加入")
		room.set_ready(id, true)
		roster.append({"peer_id": id, "name": "队员%d" % id, "character_id": "warrior"})
	_check(room.all_ready(), "%d人未满四席也能准备完成" % count)
	var gate: CoopDepartureState = CoopDepartureState.new()
	_check(gate.begin(room, 3241, 0) and gate.valid_payload(gate.payload, room), "实际名单出发数据合法")
	for index: int in range(count - 1): gate.acknowledge(roster[index]["peer_id"], gate.ticket)
	_check(not gate.activate(gate.ticket), "少一人加载不能开场")
	gate.acknowledge(roster.back()["peer_id"], gate.ticket)
	_check(gate.activate(gate.ticket), "全员加载才能开场")
	var replica: CoopLobbyState = CoopLobbyState.new()
	_check(replica.apply_roster(room.roster_snapshot()) and replica.players.size() == count, "名单完整同步")
	var positions: Array = []
	for entry: Dictionary in room.players.values(): positions.append(entry["position"])
	var unique: Dictionary = {}
	for point: Vector2 in positions: unique[point] = true
	_check(unique.size() == count, "等候室出生位置互不重叠")
	_check_journey_party(roster)
	var model: CoopCombatState = CoopCombatState.new()
	model.begin(room.players.keys())
	for index: int in range(count - 1): model.apply_damage(true, roster[index]["peer_id"], 999.0)
	_check(model.result.is_empty(), "仍有人存活不判定团灭")
	model.apply_damage(true, roster.back()["peer_id"], 999.0)
	_check(model.result == "失败", "最后一人倒地才团灭")
	model.close_execution()


func _check_journey_party(roster: Array) -> void:
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	journey.set("resource_cloner", _copy_resource)
	root.add_child(journey)
	_check(journey.call("configure", roster, 3241), "每位玩家独立建立构筑")
	var flow: RefCounted = journey.get("flow")
	flow.call("finish_battle", 1)
	for member: RefCounted in journey.get("members").values(): member.call("enter_rewards")
	for index: int in range(roster.size()):
		var id: int = roster[index]["peer_id"]
		var member: RefCounted = journey.call("get_member", id)
		_check(journey.call("act", id, 1, member.get("version"), "reward", 0) == "", "独立领取奖励")
		if index < roster.size() - 1: _check(not flow.call("can_edit", id), "有人未选完时禁止提前购物")
	for index: int in range(roster.size()):
		var id: int = roster[index]["peer_id"]
		var member: RefCounted = journey.call("get_member", id)
		_check(CoopJourneySnapshot.valid(journey.call("snapshot_for", id), journey.get("members").keys(), id), "私人快照按全队名单校验")
		journey.call("act", id, 1, member.get("version"), "ready", 1)
		if index < roster.size() - 1: _check(not flow.call("can_advance"), "有人未结束整备时禁止推进")
	_check(journey.call("advance"), "全员整备后可以继续")
	var route: CoopRouteState = CoopRouteState.new()
	route.configure(journey.get("members").keys(), CoopRouteBuilder.build(3241))
	for index: int in range(roster.size()):
		route.vote(roster[index]["peer_id"], route.available[0], 0)
		if index < roster.size() - 1: _check(route.committed == -1, "少一人投票不能提交路线")
	_check(route.committed >= 0 and CoopRouteState.valid(route.snapshot(), journey.get("members").keys()), "全员同选提交合法路线")
	journey.free()


func _check_four_hud() -> void:
	var script: GDScript = GDScript.new()
	script.source_code = FileAccess.get_file_as_string("res://scripts/ui/coop_battle_hud.gd").replace("class_name CoopBattleHUD", "@tool")
	_check(script.reload() == OK, "多人HUD编译")
	var hud: Control = (load("res://scenes/ui/coop_battle_hud.tscn") as PackedScene).instantiate()
	hud.set_script(script)
	hud.set("keyword_database", null)
	var parent: Control = Control.new()
	parent.size = Vector2(1920, 1080)
	root.add_child(parent)
	parent.add_child(hud)
	await process_frame
	var members: Dictionary = {1: {"name": "A"}, 21: {"name": "B"}, 22: {"name": "C"}, 23: {"name": "D"}}
	var health: Dictionary = {1: 11.0, 21: 21.0, 22: 0.0, 23: 31.0}
	var maximum: Dictionary = {1: 40.0, 21: 40.0, 22: 40.0, 23: 40.0}
	hud.call("bind_maximums", maximum, maximum)
	hud.call("refresh_data", health, {0: 25.0}, {}, "", 21, members)
	hud.call("_refresh_team_energy", {"energy": {1: 3.0, 21: 4.0, 22: 5.0, 23: 6.0}}, 21)
	var cards: Array = hud.get("team_cards")
	_check(cards.size() == 2 and cards[0]["card"].visible and cards[1]["card"].visible, "三名队友都有卡片")
	_check(cards[0]["name"].text.begins_with("C") and cards[1]["name"].text.begins_with("D"), "客户端队友身份正确")
	_check(cards[0]["state"].text == "已倒地" and cards[1]["state"].text == "战斗中", "队友倒地状态独立")
	_check(cards[0]["energy"].get_node("Label").text == "5/40" and cards[1]["energy"].get_node("Label").text == "6/40", "队友能量独立")
	_check(cards[1]["card"].get_rect().end.y < (hud.get_node("%ConsumableHost") as Control).position.y, "队友区不覆盖消耗品")
	parent.size = Vector2(1280, 720)
	await process_frame
	hud.call("refresh_data", health, {0: 25.0}, {}, "", 21, members)
	_check(cards[1]["card"].position.y + cards[1]["card"].size.y * cards[1]["card"].scale.y < 566.0, "小窗口队友区不覆盖技能栏")
	_check((hud.get_node("%ConsumableHost") as Control).position.x >= 350.0, "小窗口消耗品与队友区错开")
	parent.free()


func _check_four_transport() -> void:
	var host: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	host.set_bind_ip("127.0.0.1")
	var opened: bool = host.create_server(28974, 3, 2) == OK
	_check(opened, "四人底层传输绑定本机测试端口")
	if not opened: return
	var clients: Array[ENetMultiplayerPeer] = []
	for index: int in range(3):
		var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
		_check(peer.create_client("127.0.0.1", 28974, 2) == OK, "建立客户端%d" % index)
		clients.append(peer)
	var received: Dictionary = {}
	var sent: Dictionary = {}
	var deadline: int = Time.get_ticks_msec() + 5000
	while received.size() < 3 and Time.get_ticks_msec() < deadline:
		host.poll()
		for peer: ENetMultiplayerPeer in clients:
			peer.poll()
			if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not sent.has(peer.get_unique_id()):
				peer.set_target_peer(1)
				peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
				peer.put_packet(var_to_bytes(peer.get_unique_id()))
				sent[peer.get_unique_id()] = true
		while host.get_available_packet_count() > 0:
			var sender: int = host.get_packet_peer()
			var claimed: Variant = bytes_to_var(host.get_packet())
			_check(claimed == sender, "三个客户端传输身份不会混用")
			received[sender] = true
		await process_frame
	_check(received.size() == 3, "房主和三客户端完成实际本机握手及可靠传输")
	for peer: ENetMultiplayerPeer in clients: peer.close()
	host.close()
