## 路线一致选择、地图复用、私人背包和阶段校验；仅编辑器隔离运行，不启动主场景。
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_scripts()
	_check_routes()
	_check_map_vote_adapter()
	_check_route_coordinator()
	await _check_private_bag()
	resources.clear()
	print("共斗路线与背包编辑器检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_scripts() -> void:
	for path: String in ["res://scripts/hub/coop_lobby_session.gd", "res://scripts/hub/coop_journey.gd", "res://scripts/ui/coop_route_panel.gd", "res://scripts/ui/coop_bag_panel.gd", "res://scripts/hub/coop_departure_panel.gd", "res://scripts/hub/coop_lobby_panel.gd", "res://scenes/map/map.gd"]:
		var script: GDScript = load(path)
		_check(script != null and script.reload() == OK, "生产脚本编译：" + path)


func _check_routes() -> void:
	var builder: Script = load("res://scripts/hub/coop_route_builder.gd")
	var rng: Node = root.get_node_or_null("RunRng")
	var before: Dictionary = rng.call("get_save_data") if rng != null else {}
	var nodes: Array[Dictionary] = builder.build(654321)
	_check(nodes == builder.build(654321), "同种子生成同一路线与地图分配")
	_check(before == rng.call("get_save_data") if rng != null else not nodes.is_empty(), "独立随机流不依赖或推进单人随机实例")
	var route: CoopRouteState = CoopRouteState.new()
	route.configure([1, 22], nodes)
	_check(CoopRouteState.valid(route.snapshot(), [1, 22]), "完整路线基础数据合法")
	var first: int = route.available[0]
	var second: int = route.available[1]
	_check(not route.vote(99, first, 0) and not route.vote(1, 127, 0), "陌生玩家/不可达节点不能选择")
	_check(route.vote(1, first, 0) and route.committed == -1, "一人不能独自推进")
	_check(route.vote(22, second, 0) and route.committed == -1, "意见不同不随机、不强制出发")
	_check(route.vote(1, second, 0) and route.committed == second, "允许改选，两人同意才提交")
	_check(not route.vote(22, first, 0), "提交后禁止二次选择")
	_check(route.next() and route.step == 1 and route.votes.is_empty(), "完成后仅解锁相邻房间并清票")
	_check(not route.vote(1, first, 0), "上一轮迟到投票无效")
	var bad: Dictionary = route.snapshot()
	bad["nodes"][0]["map"] = "res://bad.tscn"
	_check(not CoopRouteState.valid(bad, [1, 22]), "不接受网络指定资源路径")
	var count: int = 1
	while not route.available.is_empty():
		var target: int = route.available[0]
		route.vote(1, target, route.step)
		route.vote(22, target, route.step)
		count += 1
		if not route.next(): break
	_check(count == 6, "六列路线可以走到终点")


func _check_private_bag() -> void:
	var scope: Node = Node.new()
	root.add_child(scope)
	var script: Script = load("res://scripts/hub/coop_lobby_session.gd")
	var session: Node = script.new()
	scope.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	session.get("state").add_player(1, "A", "warrior")
	session.get("state").add_player(22, "B", "wizard")
	session.get("state").set_ready(1, true)
	session.get("state").set_ready(22, true)
	session.get("departure").begin(session.get("state"), 1234, 0)
	var journey_script: Script = load("res://scripts/hub/coop_journey.gd")
	var journey: Node = journey_script.new()
	session.add_child(journey)
	session.set("journey", journey)
	# 预览使用可执行的深复制资源，保持与既有战后测试相同的编辑器隔离边界。
	journey.set("resource_cloner", _copy_resource)
	_check(journey.call("configure", session.get("departure").payload["players"], 1234), "建立双方独立局内资料")
	session.get("departure").phase = CoopDepartureState.Phase.ROUTE
	session.call("request_bag")
	var data: Dictionary = session.get("bag_snapshot")
	_check(CoopBagSnapshot.valid(data, 1, 1), "房主私人背包快照合法")
	_check(not CoopBagSnapshot.valid(data, 22, 1), "不能把一人的背包当成另一人的")
	_check(not data["locked"], "路线阶段允许整理")
	var version: int = data["version"]
	_check(session.call("_accept_bag_action", 1, 1, "skill_toggle", 0, version, -1), "房主验证后切换本人携带")
	_check(not session.call("_accept_bag_action", 1, 1, "skill_toggle", 0, version, -1), "重复版本不能重复编辑")
	session.get("departure").phase = CoopDepartureState.Phase.ACTIVE
	version = journey.call("get_member", 1).version
	_check(not session.call("_accept_bag_action", 1, 1, "skill_toggle", 0, version, -1), "战斗中服务器也禁止整理")
	_check(journey.call("get_member", 22).skill_progression.equipped.size() == 1, "操作不改变队友技能")
	await _check_bag_ui(scope, session)
	await process_frame
	scope.free()


func _check_map_vote_adapter() -> void:
	var script: Script = load("res://scenes/map/map.gd")
	var map: Node = script.new()
	map.set("external_selection", true)
	var requests: Array = []
	map.connect("room_vote_requested", func(room: Resource) -> void: requests.append(room))
	var room: Room = Room.new()
	map.call("_on_map_room_clicked", room)
	_check(requests == [room] and map.get("last_room") == null and map.get("floors_climbed") == 0, "复用Map点击只投票，不本地推进")
	map.free()


func _check_route_coordinator() -> void:
	# 提取生产接收函数，仅把RPC发送替换成记录；身份、批次、选房和加载逻辑保持原样。
	var source: String = FileAccess.get_file_as_string("res://scripts/hub/coop_lobby_session.gd")
	var start: int = source.find("func _accept_route_vote(")
	var finish: int = source.find("\n\nfunc _publish_route", start)
	var code: String = source.substr(start, finish - start).replace("if not multiplayer.get_peers().is_empty(): _begin_departure.rpc(departure.payload)", "_capture(departure.payload)")
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends Node\nenum Mode { HOSTING, CONNECTED }\nvar mode: Mode = Mode.HOSTING\nvar journey: Node\nvar state: CoopLobbyState = CoopLobbyState.new()\nvar departure: CoopDepartureState = CoopDepartureState.new()\nvar route: CoopRouteState = CoopRouteState.new()\nvar launched: Dictionary = {}\nvar publishes: int = 0\nsignal departure_changed\nfunc _publish_route() -> void:\n\tpublishes += 1\nfunc _prepare_map_motion() -> void:\n\tpass\nfunc _capture(data: Dictionary) -> void:\n\tlaunched = data.duplicate(true)\n" + code
	_check(script.reload() == OK, "实际选房权威接收函数可独立编译")
	var host: Node = script.new()
	var room: CoopLobbyState = host.get("state")
	room.add_player(1, "A", "warrior")
	room.add_player(22, "B", "wizard")
	room.set_ready(1, true)
	room.set_ready(22, true)
	var departure: CoopDepartureState = host.get("departure")
	departure.begin(room, 654321, 0)
	departure.phase = CoopDepartureState.Phase.ROUTE
	var builder: Script = load("res://scripts/hub/coop_route_builder.gd")
	var route: CoopRouteState = host.get("route")
	route.configure([1, 22], builder.build(654321))
	var target: int = route.available[0]
	_check(not host.call("_accept_route_vote", 99, 1, target, 0) and not host.call("_accept_route_vote", 1, 0, target, 0), "生产接收器拒绝伪造身份和旧批次")
	_check(host.call("_accept_route_vote", 1, 1, target, 0) and departure.phase == CoopDepartureState.Phase.ROUTE, "首票仍停留共同地图")
	_check(host.call("_accept_route_vote", 22, 1, target, 0) and departure.phase == CoopDepartureState.Phase.LOADING, "一致选房才进入加载屏障")
	_check(host.get("launched")["map_id"] == route.find(target)["map"] and host.get("launched")["room_id"] == target, "加载数据来自房主选中的房间")
	_check(not host.call("_accept_route_vote", 22, 1, target, 0), "重复票不能重复加载")
	var client: CoopDepartureState = CoopDepartureState.new()
	client.phase = CoopDepartureState.Phase.ROUTE
	client.ticket = 1
	client.payload = departure.payload.duplicate(true)
	_check(client.accept_route_loading(host.get("launched"), room, 1), "客户端从共同地图进入同批房间加载")
	host.free()


func _check_bag_ui(scope: Node, session: Node) -> void:
	var parent: Control = Control.new()
	parent.size = Vector2(1920, 1080)
	scope.add_child(parent)
	var script: Script = load("res://scripts/ui/coop_bag_panel.gd")
	var panel: Control = script.new()
	panel.set("session", session)
	panel.set("catalog_provider", func() -> Array: return [])
	panel.set("keyword_database", _executable_value(load("res://custom_resource/default_keyword_database.tres")))
	parent.add_child(panel)
	panel.call("open")
	await process_frame
	await process_frame
	_check(panel.get("grid").get_child_count() == session.get("bag_snapshot")["inventory"].size(), "复用PackageUI生成本人全部背包格")
	_check(panel.get("equipment").get_child_count() == session.get("bag_snapshot")["equipment"].size(), "穿戴区来自本人装备快照")
	_check(not paused, "打开背包不会暂停队友")
	for dimensions: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720)]:
		parent.size = dimensions
		await process_frame
		await process_frame
		_check(Rect2(Vector2.ZERO, dimensions).encloses(panel.get("column").get_global_rect()), "背包布局不超出窗口：%s" % dimensions)
	parent.free()
