## 共斗地图移动的编辑器隔离检查；不运行大厅/PlayScene，不访问真实存档，不测试高层RPC。
extends "res://scripts/utils/coop_departure_editor_check.gd"

const PLAYER_SOURCE: String = "res://scripts/hub/coop_map_player.gd"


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
	_check_map_inputs()
	_check_map_snapshots()
	_check_map_player_scene()
	_check_map_lifecycle()
	await _check_physics_movement()
	await _check_network()
	print("双人地图移动与共同出发编辑器检查：%d项，失败%d项；仅隔离物理和底层本机回环，未启动游戏、未访问存档；完整双窗口仍需实测。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _motion_model() -> CoopMapMotionState:
	var model: CoopMapMotionState = CoopMapMotionState.new()
	model.configure(3, [{"peer_id": 1}, {"peer_id": 22}])
	return model


func _check_map_inputs() -> void:
	var model: CoopMapMotionState = _motion_model()
	_check(not model.accept_input(99, 3, Vector2.RIGHT, 1, 1000), "地图拒绝未登记身份")
	_check(not model.accept_input(22, 2, Vector2.RIGHT, 1, 1000), "上一张地图的输入不能控制本轮")
	_check(not model.accept_input(22, 3, Vector2(NAN, 0), 1, 1000), "地图输入拒绝NaN")
	_check(not model.accept_input(22, 3, Vector2(INF, 0), 1, 1000), "地图输入拒绝无限大")
	_check(not model.accept_input(22, 3, Vector2.RIGHT, -1, 1000), "地图输入序号不能为负")
	_check(model.accept_input(22, 3, Vector2(1000, 1000), 1, 1000), "大方向向量可接收但会归一化")
	_check(is_equal_approx(model.get_direction(22, 1000).length(), 1.0), "客户端不能通过大方向向量提高移速")
	_check(not model.accept_input(22, 3, Vector2.LEFT, 1, 1001), "重复输入不能覆盖新输入")
	_check(model.get_direction(22, 1350) != Vector2.ZERO and model.get_direction(22, 1351) == Vector2.ZERO, "丢失输入超过350毫秒自动停步")
	_check(model.accept_input(22, 3, Vector2.ZERO, 2, 1400) and model.get_direction(22, 1401) == Vector2.ZERO, "松键与失焦的零输入立即停步")
	model.reset()
	_check(model.inputs.is_empty() and model.ticket == 0, "退出后清空地图输入")
	_check(not model.accept_input(22, 3, Vector2.RIGHT, 3, 1500), "退出后延迟输入无效")


func _entries() -> Array:
	return [{"peer_id": 1, "position": Vector2(520, 69), "velocity": Vector2(100, 0), "facing": 1}, {"peer_id": 22, "position": Vector2(550, 69), "velocity": Vector2.ZERO, "facing": -1}]


func _check_map_snapshots() -> void:
	var model: CoopMapMotionState = _motion_model()
	_check(model.accept_snapshot(_entries(), 3, 1), "地图坐标超出等候室范围仍然有效")
	_check(not model.accept_snapshot(_entries(), 3, 1), "旧帧不能覆盖较新位置")
	_check(not model.accept_snapshot(_entries(), 2, 2), "旧批次快照无效")
	for field: String in ["peer_id", "position", "velocity", "facing"]:
		var malformed: Array = _entries()
		malformed[1][field] = "wrong"
		_check(not model.accept_snapshot(malformed, 3, 2), "地图快照校验字段：" + field)
	var invalid: Array = _entries()
	invalid[1]["position"] = Vector2(NAN, 0)
	_check(not model.accept_snapshot(invalid, 3, 2), "地图快照拒绝NaN坐标")
	invalid = _entries()
	invalid[1]["velocity"] = Vector2(10000, 0)
	_check(not model.accept_snapshot(invalid, 3, 2), "地图快照拒绝超速")
	invalid = _entries()
	invalid[1]["peer_id"] = 1
	_check(not model.accept_snapshot(invalid, 3, 2), "地图快照拒绝重复成员")
	_check(not model.accept_snapshot([_entries()[0]], 3, 2), "缺少队友的半包不污染位置")
	_check(model.received_tick == 1 and model.accept_snapshot(_entries(), 3, 2), "拒绝坏包后同一新帧仍可正确应用")


func _check_map_player_scene() -> void:
	var scene: PackedScene = load("res://scenes/hub/coop_map_player.tscn") as PackedScene
	_check(scene != null and scene.can_instantiate(), "地图角色场景可实例化")
	if scene == null:
		return
	var actor: Node = scene.instantiate()
	_check(actor is CharacterBody2D, "地图角色使用CharacterBody2D")
	_check(actor.get("collision_layer") == 2 and actor.get("collision_mask") == 1, "角色只撞地图，不互相卡住")
	for path: String in ["AnimatedSprite2D", "BodyCollisionShape2D", "Camera2D", "NameLabel"]:
		_check(actor.get_node_or_null(NodePath(path)) != null, "地图角色节点：" + path)
	var collider: CollisionShape2D = actor.get_node("BodyCollisionShape2D") as CollisionShape2D
	var player: Node = (load("res://scenes/player.tscn") as PackedScene).instantiate()
	var original: CollisionShape2D = player.get_node("BodyCollisionShape2D") as CollisionShape2D
	_check(collider.position == original.position and collider.shape.get_rect() == original.shape.get_rect(), "身体碰撞尺寸与正式玩家保持一致")
	_check(actor.get_node_or_null("AbilityController") == null and not actor.is_in_group("player"), "测试角色不带单人战斗链与全局玩家组")
	_check(_source(PLAYER_SOURCE, "_physics_process").contains("pass"), "远端角色不会自行读取本机移动按键")
	_check(_source(PLAYER_SOURCE, "_process").contains("render_position") and _source(PLAYER_SOURCE, "_process").contains("test_move"), "显示平滑独立于权威位置并检查墙角")
	actor.free()
	player.free()


func _check_map_lifecycle() -> void:
	var session: CoopLobbySession = CoopLobbySession.new()
	session.departure.begin(_ready_pair(), 123, 0)
	session._prepare_map_motion()
	_check(session.map_motion.inputs.size() == 2 and session.map_motion.ticket == session.departure.ticket, "出发按当前批次建立双方输入槽")
	session.map_motion.accept_input(22, 1, Vector2.RIGHT, 1, 100)
	session._return_to_lobby("测试结束")
	_check(session.map_motion.inputs.is_empty() and session.map_input_sequence == 0, "返回等候室清空地图输入和序号")
	session.departure.begin(_ready_pair(), 456, 0)
	session._prepare_map_motion()
	_check(not session.map_motion.accept_input(22, 1, Vector2.RIGHT, 9, 200), "重试不会复用上次地图的输入")
	session.leave_room()
	_check(session.map_motion.ticket == 0, "断线/退出会清空地图模型")
	var source: String = FileAccess.get_file_as_string("res://scripts/hub/coop_lobby_session.gd")
	_check(source.contains("func _request_map_input(batch: int, direction: Vector2, sequence: int)"), "客户端接口不接受坐标、移速或delta")
	_check(_source("res://scripts/hub/coop_lobby_session.gd", "_request_map_input").contains("get_remote_sender_id"), "地图输入使用真实发送者身份")
	_check(_source("res://scripts/hub/coop_departure_panel.gd", "_physics_process").contains("has_focus"), "失焦停止发送移动方向")
	session.free()


func _physics_actor_script() -> GDScript:
	var source: String = "@tool\nextends CharacterBody2D\nvar is_authority_body: bool = true\nvar move_speed: float = CoopMapMotionState.MOVE_SPEED\nvar peer_id: int = 1\nvar facing: int = 1\nvar render_position: Vector2\nvar last_pose_ms: int = 0\n"
	source += "\nvar downed: bool = false\n"
	for method: String in ["step_authority", "motion_snapshot", "apply_authority_pose"]:
		source += _source(PLAYER_SOURCE, method) + "\n\n"
	var script: GDScript = GDScript.new()
	script.source_code = source
	_check(script.reload() == OK, "实际物理移动与位置应用方法可隔离编译")
	return script


func _render_actor_script() -> GDScript:
	var script: GDScript = GDScript.new()
	var source: String = _physics_actor_script().source_code
	source += "\nvar configured: bool = true\nvar is_local_player: bool = true\nvar visual_origin: Vector2 = Vector2(2, 3)\nvar label_origin: Vector2 = Vector2(-80, -34)\nvar character: Character\nvar animated_sprite: AnimatedSprite2D = AnimatedSprite2D.new()\nvar name_label: Label = Label.new()\nvar camera: Camera2D = Camera2D.new()\nfunc _update_animation(_value: Vector2) -> void:\n\tpass\n"
	source += "\nvar downed_animation: StringName = &\"\"\nvar downed_elapsed: float = 0.0\nvar control_animation_paused: bool = false\n"
	for method: String in ["_process", "_update_visual_offset", "_update_character_animation", "_update_downed_animation"]:
		source += _source(PLAYER_SOURCE, method) + "\n\n"
	script.source_code = source
	_check(script.reload() == OK, "实际平滑显示方法可隔离编译")
	return script


func _make_physics_actor(script: GDScript) -> CharacterBody2D:
	var actor: CharacterBody2D = script.new()
	actor.collision_layer = 2
	actor.collision_mask = 1
	var collider: CollisionShape2D = CollisionShape2D.new()
	var body: CapsuleShape2D = CapsuleShape2D.new()
	body.radius = 3
	body.height = 12
	collider.shape = body
	collider.position = Vector2(-1, 2)
	actor.add_child(collider)
	return actor


func _physics_world() -> SubViewport:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(320, 240)
	viewport.world_2d = World2D.new()
	root.add_child(viewport)
	PhysicsServer2D.space_set_active(viewport.world_2d.space, true)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = Vector2(60, 0)
	wall.collision_layer = 1
	wall.collision_mask = 0
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(12, 400)
	collider.shape = shape
	wall.add_child(collider)
	viewport.add_child(wall)
	return viewport


func _check_physics_movement() -> void:
	var script: GDScript = _physics_actor_script()
	if not script.can_instantiate():
		return
	var viewport: SubViewport = _physics_world()
	var first: CharacterBody2D = _make_physics_actor(script)
	var second: CharacterBody2D = _make_physics_actor(script)
	second.set("peer_id", 22)
	viewport.add_child(first)
	viewport.add_child(second)
	await physics_frame
	await physics_frame
	for frame: int in range(90):
		first.call("step_authority", Vector2.RIGHT, 1.0 / 60.0)
		second.call("step_authority", Vector2.RIGHT, 1.0 / 60.0)
		await physics_frame
	_check(first.position.x > 45.0 and first.position.x < 52.5, "真实CharacterBody2D移动被墙体挡住")
	_check(first.position.distance_to(second.position) < 0.01, "玩家之间不互相阻挡，可以经过同一位置")
	for frame: int in range(60):
		first.call("step_authority", Vector2(1, -1).normalized(), 1.0 / 60.0)
		await physics_frame
	_check(first.position.x < 52.5 and first.position.y < -50.0, "贴墙斜向移动会沿墙滑动，不穿墙")
	var client: CharacterBody2D = _make_physics_actor(script)
	client.set("is_authority_body", false)
	viewport.add_child(client)
	client.call("step_authority", Vector2.RIGHT, 0.05)
	_check(client.position == Vector2.ZERO, "客户端不能自行执行权威移动")
	var snapshot: Dictionary = first.call("motion_snapshot")
	client.call("apply_authority_pose", snapshot)
	_check(client.position == first.position and client.velocity == first.velocity, "客户端只应用房主实际碰撞后的结果")
	_check_render_smoothing(viewport)
	viewport.free()


func _check_render_smoothing(viewport: SubViewport) -> void:
	var script: GDScript = _render_actor_script()
	if not script.can_instantiate():
		return
	var parent: Node2D = Node2D.new()
	viewport.add_child(parent)
	var actor: CharacterBody2D = _make_physics_actor(script)
	actor.set("is_authority_body", false)
	actor.add_child(actor.get("animated_sprite"))
	actor.add_child(actor.get("name_label"))
	actor.add_child(actor.get("camera"))
	parent.add_child(actor)
	actor.set_process(false)
	actor.call("apply_authority_pose", {"position": Vector2(20, 0), "velocity": Vector2(100, 0), "facing": 1})
	actor.call("_process", 1.0 / 60.0)
	var rendered: Vector2 = actor.get("render_position")
	_check(actor.position == Vector2(20, 0) and rendered.x > 0 and rendered.x < 20, "平滑只改变显示，不覆盖房主位置")
	var camera: Camera2D = actor.get("camera")
	_check(camera.position + actor.position == rendered, "本机镜头跟随同一平滑位置，避免相机与角色错位")
	var sprite: AnimatedSprite2D = actor.get("animated_sprite")
	_check(sprite.position == Vector2(2, 3) + rendered - actor.position, "角色外观偏移不被平滑覆盖")
	actor.set("last_pose_ms", Time.get_ticks_msec() - 1000)
	actor.call("_process", 1.0 / 60.0)
	_check(actor.velocity == Vector2.ZERO, "长时间没有新位置包时不持续播放行走反馈")
	actor.set("configured", false)
	actor.call("_process", 1.0 / 60.0)
	parent.free()


func _check_transport_packets() -> void:
	await super._check_transport_packets()
	var model: CoopMapMotionState = CoopMapMotionState.new()
	var guest: int = client_peer.get_unique_id()
	model.configure(7, [{"peer_id": 1}, {"peer_id": guest}])
	client_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	client_peer.transfer_channel = 1
	_check(client_peer.put_packet(var_to_bytes({"ticket": 7, "direction": Vector2(10, 0), "sequence": 1})) == OK, "独立通道发送地图方向输入")
	var arrived: bool = await _wait_until(func() -> bool: return server_peer.get_available_packet_count() > 0, 2.0)
	_check(arrived, "房主实际收到地图输入")
	if not arrived:
		return
	var sender: int = server_peer.get_packet_peer()
	var input: Dictionary = bytes_to_var(server_peer.get_packet())
	_check(model.accept_input(sender, int(input["ticket"]), input["direction"], int(input["sequence"]), 1000), "网络输入按真实身份与批次接收")
	_check(model.get_direction(guest, 1001) == Vector2.RIGHT, "网络大向量不会增加移速")
	var poses: Array = _entries()
	poses[1]["peer_id"] = guest
	server_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	server_peer.transfer_channel = 1
	_check(server_peer.put_packet(var_to_bytes(poses)) == OK, "独立通道发送地图碰撞结果快照")
	arrived = await _wait_until(func() -> bool: return client_peer.get_available_packet_count() > 0, 2.0)
	_check(arrived, "客户端实际收到地图位置快照")
	if arrived:
		var entries: Variant = bytes_to_var(client_peer.get_packet())
		_check(entries is Array and model.accept_snapshot(entries, 7, 1), "地图范围的位置经过底层网络往返仍可校验")
