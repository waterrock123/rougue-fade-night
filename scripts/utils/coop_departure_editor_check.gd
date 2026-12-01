## 编辑器隔离校验出发屏障、实际会话方法、场景绑定与静态地图提取，不启动游戏或读写存档。
extends "res://scripts/utils/coop_lobby_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_check_state()
	_check_input()
	_check_snapshots()
	_check_session_cleanup()
	_check_scenes()
	_check_departure_barrier()
	_check_departure_validation()
	_check_departure_session()
	_check_departure_assets()
	_check_static_map()
	await _check_loading_panel()
	await _check_network()
	print("共同出发与等候室编辑器检查：%d项，失败%d项；未启动游戏、未读写存档；高层RPC仍需双窗口实测。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _ready_pair() -> CoopLobbyState:
	var room: CoopLobbyState = _pair()
	room.choose_character(1, "scount")
	room.set_ready(1, true)
	room.set_ready(22, true)
	return room


func _check_departure_barrier() -> void:
	var gate: CoopDepartureState = CoopDepartureState.new()
	_check(not gate.begin(_pair(), 123, 100), "未准备不能出发")
	_check(gate.begin(_ready_pair(), 654321, 100), "双方准备后生成批次")
	_check(gate.payload["seed"] == 654321 and gate.payload["map_id"] == "grass_test", "地图与种子固定在出发瞬间")
	_check(not gate.begin(_ready_pair(), 8, 200), "重复开始不会改写正在加载的批次")
	_check(not gate.acknowledge(99, 1) and not gate.acknowledge(1, 2), "拒绝陌生人和错误批次回执")
	_check(gate.acknowledge(1, 1), "接受房主加载回执")
	_check(not gate.acknowledge(1, 1), "重复回执不计人数")
	_check(not gate.activate(1), "只有一人完成不能开场")
	_check(not gate.is_expired(30099) and gate.is_expired(30100), "加载超时边界")
	_check(gate.acknowledge(22, 1) and gate.activate(1), "双方加载完毕才开场")
	_check(not gate.is_expired(999999), "开场后取消加载超时")
	_check(not gate.activate(1), "开场幂等")
	gate.cancel()
	_check(gate.phase == CoopDepartureState.Phase.LOBBY and gate.payload.is_empty(), "中止释放出发数据")
	_check(gate.begin(_ready_pair(), 99, 40000) and gate.ticket == 2, "重试使用递增批次")
	_check(not gate.acknowledge(22, 1) and gate.loaded.is_empty(), "旧回执不能开启新地图")
	gate.reset()
	_check(gate.ticket == 0 and gate.loaded.is_empty(), "离开房间重置批次与回执")


func _check_departure_validation() -> void:
	var host: CoopDepartureState = CoopDepartureState.new()
	var room: CoopLobbyState = _ready_pair()
	host.begin(room, 8765, 0)
	var client: CoopDepartureState = CoopDepartureState.new()
	_check(client.accept(host.payload, room, 12), "客户端接受房主的角色、种子和地图")
	_check(client.payload == host.payload, "双方出发信息完全一致")
	client.cancel()
	_check(not client.accept(host.payload, room, 14), "拒绝同批次重放")
	for key: String in ["protocol", "map_id", "ticket", "seed", "players"]:
		var invalid: Dictionary = host.payload.duplicate(true)
		invalid[key] = "res://project.godot"
		_check(not host.valid_payload(invalid, room), "拒绝不合法出发字段：" + key)
	var bad: Dictionary = host.payload.duplicate(true)
	bad["players"][1]["character_id"] = "wizard"
	_check(not host.valid_payload(bad, room), "不能擅自改变队友角色")
	bad = host.payload.duplicate(true)
	bad["players"][1]["peer_id"] = 1
	_check(not host.valid_payload(bad, room), "拒绝重复成员身份")
	bad = host.payload.duplicate(true)
	bad["players"].pop_back()
	_check(not host.valid_payload(bad, room), "不能少载一位成员")
	for key: String in ["character_id", "name", "peer_id"]:
		bad = host.payload.duplicate(true)
		bad["players"][1][key] = 999 if key != "peer_id" else "bad"
		_check(not host.valid_payload(bad, room), "成员字段先检查类型：" + key)
	var unready: CoopLobbyState = _pair()
	client.reset()
	_check(not client.accept(host.payload, unready, 0), "未准备的客户端拒绝出发")
	var round_trip: Variant = bytes_to_var(var_to_bytes(host.payload))
	_check(round_trip is Dictionary and host.valid_payload(round_trip, room), "出发数据基础类型序列化往返有效")


func _source(path: String, method: String) -> String:
	var source: String = FileAccess.get_file_as_string(path).replace("\r\n", "\n")
	var start: int = source.find("func " + method + "(")
	if start < 0:
		_check(false, "缺少生产方法：" + method)
		return ""
	var end: int = source.find("\n\n", start)
	return source.substr(start) if end < 0 else source.substr(start, end - start)


func _session_fixture() -> GDScript:
	var code: String = "@tool\nextends Node\nenum Mode { OFFLINE, HOSTING, JOINING, CONNECTED }\nvar mode: Mode = Mode.HOSTING\nvar departure: CoopDepartureState = CoopDepartureState.new()\nvar state: CoopLobbyState = CoopLobbyState.new()\nvar pending_registrations: Dictionary = {}\nvar messages: Array = []\nsignal departure_changed()\nfunc local_peer_id() -> int:\n\treturn 22\nfunc _notice(message: String) -> void:\n\tmessages.append(message)\nfunc _publish_roster() -> void:\n\tmessages.append(\"roster\")\nfunc _send_begin(data: Dictionary) -> void:\n\tmessages.append(data.duplicate(true))\nfunc _send_active(batch: int) -> void:\n\tmessages.append(batch)\nfunc _send_cancel(_batch: int, _message: String) -> void:\n\tpass\nfunc _send_loaded(_host: int, _batch: int, _success: bool) -> void:\n\tpass\n"
	code += "\nvar map_motion: CoopMapMotionState = CoopMapMotionState.new()\nvar map_input_sequence: int = 0\n"
	code += "\nvar combat_received_tick: int = 0\nvar rescue_sequence: int = 0\n"
	code += "\nvar action_sequences: Dictionary = {}\n"
	code += "\nvar acceptance_preset: int = 0\n"
	code += "\nvar route: CoopRouteState = CoopRouteState.new()\nfunc _publish_route() -> void:\n\tmessages.append(route.snapshot())\n"
	# 此夹具只测会话加载屏障；真实资料/交易已由coop_journey_editor_check执行。
	code += "\nvar journey_snapshot: Dictionary = {}\nvar journey_serial: int = 0\nfunc _initialize_journey() -> bool:\n\treturn true\nfunc _clear_journey() -> void:\n\tjourney_snapshot.clear()\n\tjourney_serial = 0\n"
	code += "\nclass OpeningJourney extends RefCounted:\n\tfunc begin_starting(_ticket: int) -> bool:\n\t\treturn true\nvar journey: RefCounted = OpeningJourney.new()\nfunc _publish_journey() -> void:\n\tmessages.append(\"opening\")\n"
	for method: String in ["start_departure", "report_map_loaded", "_accept_map_loaded", "cancel_departure", "_return_to_lobby", "_stop_lobby_input", "_prepare_map_motion", "combat_characters_ready"]:
		code += _source("res://scripts/hub/coop_lobby_session.gd", method) + "\n\n"
	code = code.replace("_begin_departure.rpc", "_send_begin").replace("_activate_departure.rpc", "_send_active")
	code = code.replace("_cancel_departure.rpc", "_send_cancel").replace("_map_loaded.rpc_id", "_send_loaded")
	var script: GDScript = GDScript.new()
	script.source_code = code
	_check(script.reload() == OK, "实际会话方法可隔离编译")
	return script


func _check_departure_session() -> void:
	var script: GDScript = _session_fixture()
	if not script.can_instantiate():
		return
	var session: Node = script.new()
	session.set("state", _ready_pair())
	session.set("mode", CoopLobbySession.Mode.CONNECTED)
	_check(not session.call("start_departure"), "客户端不能发起开始")
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	session.get("pending_registrations")[33] = 100
	_check(not session.call("start_departure"), "登记未完成时禁止出发")
	session.get("pending_registrations").clear()
	_check(session.call("start_departure"), "房主开始发送固定出发数据")
	var gate: CoopDepartureState = session.get("departure")
	_check(not session.call("start_departure") and gate.ticket == 1, "按钮重复点击不重复创建批次")
	_check(gate.phase == CoopDepartureState.Phase.STARTING, "开始后先进入开局主动技能选择")
	gate._start_loading(0)
	session.call("report_map_loaded", 1, true)
	_check(gate.phase == CoopDepartureState.Phase.LOADING, "本机完成仍等待另一端")
	session.call("_accept_map_loaded", 99, 1, false)
	_check(gate.phase == CoopDepartureState.Phase.LOADING, "陌生人不能报告失败中止房间")
	session.call("_accept_map_loaded", 22, 1, true)
	_check(gate.phase == CoopDepartureState.Phase.ACTIVE, "真实会话屏障只在全部回执后开启")
	session.call("cancel_departure")
	var room: CoopLobbyState = session.get("state")
	_check(not room.all_ready() and gate.phase == CoopDepartureState.Phase.LOBBY, "返回等候室清除双方准备")
	room.set_ready(1, true)
	room.set_ready(22, true)
	session.call("start_departure")
	gate._start_loading(0)
	session.call("_accept_map_loaded", 22, 1, false)
	_check(gate.phase == CoopDepartureState.Phase.LOADING and gate.ticket == 2, "上一轮失败消息不影响重试")
	session.call("_accept_map_loaded", 22, 2, false)
	_check(gate.phase == CoopDepartureState.Phase.LOBBY and not room.all_ready(), "一端加载失败双方回等候室")
	session.free()


func _check_departure_assets() -> void:
	var scene: PackedScene = load("res://scenes/hub/coop_departure_panel.tscn") as PackedScene
	_check(scene != null and scene.can_instantiate(), "共同出发界面可实例化")
	if scene == null:
		return
	var panel: Node = scene.instantiate()
	for id: String in ["LoadingStatus", "MapDetails", "ReturnButton", "TestViewport", "TestWorld"]:
		_check(panel.get_node_or_null(NodePath("%" + id)) != null, "加载界面节点：" + id)
	panel.free()
	var lobby: Node = (load("res://scenes/hub/coop_lobby_panel.tscn") as PackedScene).instantiate()
	_check(lobby.get_node_or_null("%StartButton") is Button, "等候室存在房主开始按钮")
	lobby.free()
	for path: String in ["res://scripts/hub/coop_departure_panel.gd", "res://scripts/hub/coop_departure_world.gd"]:
		var code: String = FileAccess.get_file_as_string(path)
		_check(not code.contains("SaveManager") and not code.contains("RunStats") and not code.contains("RunRng"), "出发验证不接单人数据：" + path)
	_check(_source("res://scripts/hub/coop_lobby_session.gd", "_request_input").contains("Phase.LOBBY"), "测试阶段不继续等候室矩形移动")
	_check(_source("res://scripts/hub/coop_lobby_session.gd", "_request_ready").contains("Phase.LOBBY"), "远端不能在加载期间改准备")
	_check(_source("res://scripts/hub/coop_lobby_session.gd", "_peer_disconnected").contains("cancel_departure"), "离开成员会中止出发")


func _check_static_map() -> void:
	var scene: PackedScene = load(CoopDepartureState.MAP_PATH) as PackedScene
	_check(scene != null, "白名单测试模板存在")
	if scene == null:
		return
	var script: GDScript = GDScript.new()
	var world_source: String = FileAccess.get_file_as_string("res://scripts/hub/coop_departure_world.gd").replace("class_name CoopDepartureWorld", "@tool")
	world_source = world_source.replace("combat.setup(self)", "pass # 隔离地图提取，不创建战斗编排")
	world_source = world_source.replace(_source("res://scripts/hub/coop_departure_world.gd", "_build_members"), "func _build_members(_members: Array, _local: int, spawn: Vector2) -> bool:\n\tcaptured_spawn = spawn\n\treturn true\n")
	script.source_code = world_source + "\nvar captured_spawn: Vector2\n"
	_check(script.reload() == OK, "生产静态地图提取方法可编译")
	if not script.can_instantiate():
		return
	var world: Node2D = script.new()
	_check(world.call("build_map", scene, [], 1), "只提取静态层即可完成地图准备")
	_check(world.get_node_or_null("GroundLayer") is TileMapLayer, "地图保留草地图层")
	_check(world.get("captured_spawn") == Vector2(521, 69), "双方使用模板同一出生锚点")
	_check(world.call("_spawn_is_on_ground", Vector2(521, 69)), "出生锚点存在真实地面")
	_check(not world.call("_spawn_is_on_ground", Vector2(1000000, 1000000)), "出生候选不能跳到地图围栏外")
	world.set("playable_cells", {Vector2i.ZERO: true})
	_check(not world.call("_spawn_is_on_ground", Vector2(521, 69)), "有场内遮罩时也必须满足遮罩")
	world.set("playable_cells", {})
	for child: Node in world.get_children():
		var spawn_points: bool = child is Node2D and child.name == &"SpawnPoints"
		_check((child is TileMapLayer or child is StaticBody2D or spawn_points) and child.get_script() == null, "仅保留静态图层、边界与无脚本出生点")
		if spawn_points:
			for marker: Node in child.find_children("*", "", true, false):
				_check(marker is Node2D and not marker is CollisionObject2D and marker.get_script() == null, "出生标记不携带单人战斗脚本和碰撞业务")
		if child is TileMapLayer:
			_check(child.collision_enabled == (child.name == &"ObstacleLayer") and not child.navigation_enabled, "只对障碍启用物理碰撞，不启用导航")
	world.free()


func _check_transport_packets() -> void:
	await super._check_transport_packets()
	var room: CoopLobbyState = CoopLobbyState.new()
	var guest_id: int = client_peer.get_unique_id()
	room.add_player(1, "房主", "warrior")
	room.add_player(guest_id, "队友", "wizard")
	room.set_ready(1, true)
	room.set_ready(guest_id, true)
	var host_gate: CoopDepartureState = CoopDepartureState.new()
	host_gate.begin(room, 123456, Time.get_ticks_msec())
	server_peer.set_target_peer(guest_id)
	server_peer.transfer_channel = 0
	server_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	_check(server_peer.put_packet(var_to_bytes(host_gate.payload)) == OK, "可靠通道发送出发信息")
	var arrived: bool = await _wait_until(func() -> bool: return client_peer.get_available_packet_count() > 0, 2.0)
	_check(arrived, "另一端收到固定地图与角色信息")
	if not arrived:
		return
	var client_gate: CoopDepartureState = CoopDepartureState.new()
	var decoded: Variant = bytes_to_var(client_peer.get_packet())
	_check(decoded is Dictionary and client_gate.accept(decoded, room, Time.get_ticks_msec()), "网络往返后出发数据仍通过校验")
	host_gate.acknowledge(1, host_gate.ticket)
	_check(not host_gate.activate(host_gate.ticket), "网络回执到达前不开放测试地图")
	client_peer.transfer_channel = 0
	client_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	_check(client_peer.put_packet(var_to_bytes({"ticket": client_gate.ticket, "success": true})) == OK, "可靠通道发送加载回执")
	arrived = await _wait_until(func() -> bool: return server_peer.get_available_packet_count() > 0, 2.0)
	_check(arrived, "房主收到另一端加载回执")
	if arrived:
		var sender: int = server_peer.get_packet_peer()
		var reply: Dictionary = bytes_to_var(server_peer.get_packet())
		_check(host_gate.acknowledge(sender, int(reply["ticket"])), "回执使用真实发送者身份")
		_check(host_gate.activate(host_gate.ticket), "实际底层回环后全员就绪才开场")


func _check_loading_panel() -> void:
	var script: GDScript = GDScript.new()
	var code: String = "@tool\nextends Control\nvar session: Node\nvar batch: int = 1\nvar loading: bool = false\nvar map_ready: bool = false\nvar status: Label = Label.new()\nvar return_button: Button = Button.new()\nvar world: Node\n"
	code += "\nvar hud: Control\n"
	code += "var map_path: String = CoopDepartureState.MAP_PATH\nvar audio_listener: AudioListener2D\n"
	code += "var viewport: SubViewport = SubViewport.new()\nvar intermission: CoopIntermissionPanel\nvar INTERMISSION_SCENE: PackedScene\nvar bag_button: Button\nvar bag: Variant\n"
	code += "func _cancel_preview() -> void:\n\tpass\n\n"
	for method: String in ["_begin_loading", "_process", "refresh"]:
		code += _source("res://scripts/hub/coop_departure_panel.gd", method) + "\n\n"
	script.source_code = code
	_check(script.reload() == OK, "实际异步加载界面方法可隔离编译")
	var world_script: GDScript = GDScript.new()
	world_script.source_code = "@tool\nextends Node\nvar members_seen: Array = []\nvar avatars: Dictionary = {}\nvar combat: Node\nvar loaded_path: String\nfunc build_map(scene: PackedScene, members: Array, _id: int) -> bool:\n\tmembers_seen = members.duplicate(true)\n\tloaded_path = scene.resource_path\n\treturn true\nfunc finish_loading() -> bool:\n\treturn true\n"
	_check(world_script.reload() == OK, "隔离地图展示端编译成功")
	if not script.can_instantiate() or not world_script.can_instantiate():
		return
	for map_id: String in ["grass_test", "frost_boss"]:
		await _check_loading_map(script, world_script, map_id)


func _check_loading_map(script: GDScript, world_script: GDScript, map_id: String) -> void:
	var session: Node = _session_fixture().new()
	session.set("state", _ready_pair())
	var gate: CoopDepartureState = session.get("departure")
	gate.begin(session.get("state"), 314159, Time.get_ticks_msec())
	gate.payload["map_id"] = map_id
	session.set("mode", CoopLobbySession.Mode.CONNECTED)
	var panel: Control = script.new()
	var world: Node = world_script.new()
	panel.set("session", session)
	panel.set("world", world)
	panel.set("map_path", CoopRouteState.MAPS[map_id])
	var viewport_parent: Control = Control.new()
	panel.add_child(viewport_parent)
	viewport_parent.add_child(panel.get("viewport"))
	root.add_child(panel)
	panel.set_process(false)
	panel.call("_begin_loading")
	var deadline: int = Time.get_ticks_msec() + 5000
	while panel.get("loading") and Time.get_ticks_msec() < deadline:
		await panel.call("_process", 0.0)
		await process_frame
	_check(panel.get("map_ready") and gate.loaded.has(22), "实际加载完成、展示构建后才发出本机回执")
	_check(gate.phase == CoopDepartureState.Phase.LOADING, "界面不能自行跳过房主开场屏障")
	_check(world.get("members_seen") == gate.payload["players"], "展示端使用本批次双方角色而非大厅默认角色")
	_check(world.get("loaded_path") == CoopRouteState.MAPS[map_id], "加载实际选中地图：" + map_id)
	panel.get("status").free()
	panel.get("return_button").free()
	panel.free()
	world.free()
	session.free()
