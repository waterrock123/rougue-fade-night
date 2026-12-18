## 等候室传输层：名单可靠同步，输入与位移独立通道；客户端不能指定其他玩家身份或坐标。
## @tool用于编辑器内真实回环测试；离线时不创建端口、不读写任何存档。
@tool
class_name CoopLobbySession
extends Node

const PUBLIC_EVENT_CONFIG: CoopPublicEventConfig = preload("res://custom_resource/coop_public_event.tres")
const VAULT_REWARDS_PATH: String = "res://scripts/hub/coop_vault_rewards.gd"

signal room_changed(snapshot: Dictionary)
signal motion_changed(entries: Array)
signal notice_changed(message: String)
signal departure_changed()
signal map_motion_changed(entries: Array)
signal combat_action_requested(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2)
signal combat_snapshot_received(data: Dictionary)
signal ability_cue_received(data: Dictionary)
signal consumable_requested(id: int, slot: int, revision: int, aim: Vector2)
signal rescue_requested(id: int, held: bool, sequence: int)
var rescue_sequence: int = 0
signal journey_changed(data: Dictionary)
var journey: Node
var journey_snapshot: Dictionary = {}
var journey_serial: int = 0
signal route_changed(data: Dictionary)
signal public_event_changed(data: Dictionary)
var public_event: CoopPublicEventState
var public_event_snapshot: Dictionary = {}
var event_received_serial: int = 0
var route: CoopRouteState = CoopRouteState.new()
var route_snapshot: Dictionary = {}
var route_serial: int = 0
signal bag_changed(data: Dictionary)
var bag_snapshot: Dictionary = {}
var bag_send_serial: int = 0
var bag_received_serial: int = 0
var battle_runtime: Node
var cue_ticket: int = -1
var received_cue_serial: int = 0

enum Mode { OFFLINE, HOSTING, JOINING, CONNECTED }
var mode: Mode = Mode.OFFLINE
var state: CoopLobbyState = CoopLobbyState.new()
var peer: ENetMultiplayerPeer
var last_notice: String = "创建房间，或输入房主地址加入。"
var room_port: int = CoopLobbyRules.DEFAULT_PORT
var pending_name: String = "旅人"
var pending_character: String = "warrior"
var join_deadline_ms: int = 0
var pending_registrations: Dictionary = {}
var send_elapsed: float = 0.0
var input_sequence: int = 0
var motion_tick: int = 0
var received_motion_tick: int = 0
var departure: CoopDepartureState = CoopDepartureState.new()
var map_motion: CoopMapMotionState = CoopMapMotionState.new()
var map_input_sequence: int = 0
var action_sequences: Dictionary = {}
var combat_received_tick: int = 0
var acceptance_preset: int = 0


func host_room(display_name: String, character_id: String, port: int, bind_address: String = "*") -> Error:
	if mode != Mode.OFFLINE:
		return ERR_ALREADY_IN_USE
	if not CoopLobbyRules.valid_port(port) or not CoopLobbyRules.valid_character(character_id):
		return ERR_INVALID_PARAMETER
	_bind_transport_signals()
	var candidate: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	candidate.set_bind_ip(bind_address)
	var error: Error = candidate.create_server(port, CoopLobbyRules.MAX_PLAYERS - 1, 2)
	if error != OK:
		candidate.close()
		_notice("创建失败：%s。请检查端口是否被占用。" % error_string(error))
		return error
	peer = candidate
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOSTING
	room_port = port
	state.add_player(1, display_name, character_id)
	_notice("房间已创建，支持2至4人，全员准备后可出发。端口：%d" % port)
	_publish_roster()
	return OK


func join_room(address: String, display_name: String, character_id: String, port: int) -> Error:
	if mode != Mode.OFFLINE:
		return ERR_ALREADY_IN_USE
	if address.strip_edges().is_empty() or address.length() > 253 or not CoopLobbyRules.valid_port(port) or not CoopLobbyRules.valid_character(character_id):
		_notice("请输入有效的地址、端口和角色。")
		return ERR_INVALID_PARAMETER
	_bind_transport_signals()
	var candidate: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var error: Error = candidate.create_client(address.strip_edges(), port, 2)
	if error != OK:
		candidate.close()
		_notice("无法发起连接：%s" % error_string(error))
		return error
	peer = candidate
	multiplayer.multiplayer_peer = peer
	mode = Mode.JOINING
	room_port = port
	pending_name = CoopLobbyRules.clean_name(display_name)
	pending_character = character_id
	join_deadline_ms = Time.get_ticks_msec() + 10000
	_notice("正在连接房主，可点击取消连接。")
	room_changed.emit({})
	return OK


func leave_room(message: String = "已离开房间，可以重新创建或加入。") -> void:
	_clear_journey()
	cue_ticket = -1
	received_cue_serial = 0
	# 只关闭自己持有的连接，不能影响将来由其他系统管理的MultiplayerPeer。
	if peer != null:
		if is_inside_tree() and multiplayer.multiplayer_peer == peer:
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		peer.close()
	peer = null
	mode = Mode.OFFLINE
	acceptance_preset = 0
	state.clear()
	departure.reset()
	action_sequences.clear()
	combat_received_tick = 0
	map_motion.reset()
	map_input_sequence = 0
	pending_registrations.clear()
	join_deadline_ms = 0
	send_elapsed = 0.0
	input_sequence = 0
	motion_tick = 0
	received_motion_tick = 0
	_notice(message)
	room_changed.emit({})
	motion_changed.emit([])
	departure_changed.emit()


func is_in_room() -> bool:
	return mode == Mode.HOSTING or mode == Mode.CONNECTED


func local_peer_id() -> int:
	return multiplayer.get_unique_id() if is_in_room() else 0


func choose_character(character_id: String) -> void:
	if departure.phase != CoopDepartureState.Phase.LOBBY or not CoopLobbyRules.valid_character(character_id):
		return
	if mode == Mode.HOSTING and state.choose_character(1, character_id):
		_publish_roster()
	elif mode == Mode.CONNECTED:
		_request_character.rpc_id(1, character_id)


func set_ready(ready: bool) -> void:
	if departure.phase != CoopDepartureState.Phase.LOBBY:
		return
	if mode == Mode.HOSTING and state.set_ready(1, ready):
		_publish_roster()
	elif mode == Mode.CONNECTED:
		_request_ready.rpc_id(1, ready)


func submit_input(direction: Vector2) -> void:
	if departure.phase != CoopDepartureState.Phase.LOBBY or not is_in_room() or not direction.is_finite():
		return
	input_sequence += 1
	if mode == Mode.HOSTING:
		state.accept_input(1, direction, input_sequence, Time.get_ticks_msec())
	else:
		_request_input.rpc_id(1, direction, input_sequence)


func _bind_transport_signals() -> void:
	if multiplayer.peer_connected.is_connected(_peer_connected):
		return
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	multiplayer.connected_to_server.connect(_connected_to_server)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_server_disconnected)
	if multiplayer is SceneMultiplayer:
		(multiplayer as SceneMultiplayer).allow_object_decoding = false


func _physics_process(delta: float) -> void:
	if mode == Mode.JOINING and Time.get_ticks_msec() >= join_deadline_ms:
		leave_room("连接超时。请检查房主地址、端口、防火墙及房间是否已满。")
	if mode == Mode.CONNECTED and departure.is_expired(Time.get_ticks_msec()):
		leave_room("等待共同开场超时，已安全退出房间。")
	if mode != Mode.HOSTING:
		return
	_expire_registrations()
	if departure.is_expired(Time.get_ticks_msec()):
		cancel_departure("地图加载超时，全队返回等候室，请重新准备。")
	if departure.phase != CoopDepartureState.Phase.LOBBY:
		return
	state.advance(delta, Time.get_ticks_msec())
	send_elapsed += delta
	if send_elapsed >= CoopLobbyRules.SYNC_SECONDS:
		send_elapsed = 0.0
		motion_tick += 1
		var entries: Array = state.motion_snapshot()
		motion_changed.emit(entries)
		if not multiplayer.get_peers().is_empty():
			_receive_motion.rpc(entries, motion_tick)


func _expire_registrations() -> void:
	for id: int in pending_registrations.keys():
		if Time.get_ticks_msec() >= int(pending_registrations[id]):
			pending_registrations.erase(id)
			if peer != null and multiplayer.get_peers().has(id):
				peer.disconnect_peer(id)


func _peer_connected(id: int) -> void:
	if mode == Mode.HOSTING:
		pending_registrations[id] = Time.get_ticks_msec() + 5000


func _peer_disconnected(id: int) -> void:
	if mode != Mode.HOSTING:
		return
	pending_registrations.erase(id)
	state.remove_player(id)
	if departure.phase != CoopDepartureState.Phase.LOBBY:
		cancel_departure("队友已离开，已取消本次出发。")
	_notice("队友已离开，等待新的队友加入。")
	_publish_roster()


func _connected_to_server() -> void:
	if mode == Mode.JOINING:
		_register_player.rpc_id(1, pending_name, pending_character, CoopLobbyRules.PROTOCOL)


func _connection_failed() -> void:
	if mode == Mode.JOINING:
		leave_room("加入失败。请确认房主在线、地址正确且房间未满。")


func _server_disconnected() -> void:
	if mode in [Mode.JOINING, Mode.CONNECTED]:
		leave_room("房主已离开或连接中断。已安全退出等候室。")


func _publish_roster() -> void:
	var snapshot: Dictionary = state.roster_snapshot()
	room_changed.emit(snapshot)
	if not multiplayer.get_peers().is_empty():
		_receive_roster.rpc(snapshot)


@rpc("any_peer", "call_remote", "reliable", 0)
func _register_player(display_name: String, character_id: String, protocol: int) -> void:
	if mode != Mode.HOSTING:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not pending_registrations.has(sender) or not multiplayer.get_peers().has(sender):
		return
	if departure.phase != CoopDepartureState.Phase.LOBBY or protocol != CoopLobbyRules.PROTOCOL or not CoopLobbyRules.valid_character(character_id) or display_name.length() > 80:
		_registration_rejected.rpc_id(sender, "角色数据或联机协议不一致，请使用相同版本。")
		return
	if not state.add_player(sender, display_name, character_id):
		_registration_rejected.rpc_id(sender, "房间已满或玩家已登记。")
		return
	pending_registrations.erase(sender)
	_notice("队友已加入，可以选择角色并准备。")
	_publish_roster()


@rpc("authority", "call_remote", "reliable", 0)
func _registration_rejected(message: String) -> void:
	if mode == Mode.JOINING and multiplayer.get_remote_sender_id() == 1:
		leave_room(message.left(120))


@rpc("authority", "call_remote", "reliable", 0)
func _receive_roster(snapshot: Dictionary) -> void:
	if mode not in [Mode.JOINING, Mode.CONNECTED] or multiplayer.get_remote_sender_id() != 1:
		return
	if not state.apply_roster(snapshot) or not state.players.has(multiplayer.get_unique_id()):
		return
	mode = Mode.CONNECTED
	join_deadline_ms = 0
	_notice("已加入多人等候室（最多4人）。")
	room_changed.emit(state.roster_snapshot())


@rpc("any_peer", "call_remote", "reliable", 0)
func _request_character(character_id: String) -> void:
	if mode == Mode.HOSTING and departure.phase == CoopDepartureState.Phase.LOBBY and state.choose_character(multiplayer.get_remote_sender_id(), character_id):
		_publish_roster()


@rpc("any_peer", "call_remote", "reliable", 0)
func _request_ready(ready: bool) -> void:
	if mode == Mode.HOSTING and departure.phase == CoopDepartureState.Phase.LOBBY and state.set_ready(multiplayer.get_remote_sender_id(), ready):
		_publish_roster()


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _request_input(direction: Vector2, sequence: int) -> void:
	if mode == Mode.HOSTING and departure.phase == CoopDepartureState.Phase.LOBBY:
		state.accept_input(multiplayer.get_remote_sender_id(), direction, sequence, Time.get_ticks_msec())


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_motion(entries: Array, tick: int) -> void:
	if departure.phase != CoopDepartureState.Phase.LOBBY or mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1 or tick <= received_motion_tick:
		return
	if state.apply_motion(entries):
		received_motion_tick = tick
		motion_changed.emit(entries)


func _notice(message: String) -> void:
	last_notice = message
	notice_changed.emit(message)


func set_acceptance_preset(id: int) -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.LOBBY or not CoopAcceptancePresets.allowed(id): return false
	acceptance_preset = id
	room_changed.emit(state.roster_snapshot())
	return true


## 房主生成一次出发数据；验收使用固定种子，普通出发使用独立时间值。
func start_departure() -> bool:
	if mode != Mode.HOSTING or not pending_registrations.is_empty():
		return false
	if not combat_characters_ready():
		_notice("请选择已支持的角色后再出发。")
		return false
	if not CoopAcceptancePresets.allowed(acceptance_preset): return false
	var seed_value: int = CoopAcceptancePresets.SEED if acceptance_preset != 0 else Time.get_ticks_usec()
	if not departure.begin(state, seed_value, Time.get_ticks_msec()):
		return false
	var floor_number: int = CoopAcceptancePresets.floor_index(acceptance_preset)
	if acceptance_preset != 0:
		departure.payload["qa_preset"] = acceptance_preset
		departure.payload["floor_index"] = floor_number
	if not _initialize_journey():
		_return_to_lobby("联机资料初始化失败")
		return false
	_stop_lobby_input()
	var builder: Script = load("res://scripts/hub/coop_route_builder.gd")
	action_sequences.clear()
	route.configure(state.players.keys(), builder.build(seed_value, floor_number), floor_number)
	if acceptance_preset != 0 and not CoopAcceptancePresets.commit_checkpoint(route, acceptance_preset):
		_return_to_lobby("联机验收起点不可用，请检查原战斗配置。")
		return false
	if not journey.call("begin_starting", departure.ticket):
		_return_to_lobby("开局技能选项初始化失败")
		return false
	departure.phase = CoopDepartureState.Phase.STARTING
	_publish_journey()
	departure_changed.emit()
	return true


func report_map_loaded(batch: int, success: bool) -> void:
	if departure.phase != CoopDepartureState.Phase.LOADING or batch != departure.ticket:
		return
	if mode == Mode.HOSTING:
		_accept_map_loaded(1, batch, success)
	elif mode == Mode.CONNECTED:
		if success:
			departure.acknowledge(local_peer_id(), batch)
		_map_loaded.rpc_id(1, batch, success)


func _accept_map_loaded(sender: int, batch: int, success: bool) -> void:
	if departure.phase != CoopDepartureState.Phase.LOADING or batch != departure.ticket or not state.players.has(sender):
		return
	if not success:
		cancel_departure("地图或角色加载失败，全队返回等候室。请确认所有玩家游戏版本一致。")
		return
	if not departure.acknowledge(sender, batch):
		return
	if departure.activate(batch):
		_activate_departure.rpc(batch)
	departure_changed.emit()


func cancel_departure(message: String = "房主已结束本次共斗，全队返回等候室。") -> void:
	if mode != Mode.HOSTING or departure.phase == CoopDepartureState.Phase.LOBBY:
		return
	_cancel_departure.rpc(departure.ticket, message)
	_return_to_lobby(message)
	_publish_roster()


func _return_to_lobby(message: String) -> void:
	_clear_journey()
	action_sequences.clear()
	combat_received_tick = 0
	map_motion.reset()
	map_input_sequence = 0
	departure.cancel()
	for id: int in state.players.keys():
		state.set_ready(id, false)
	_stop_lobby_input()
	_notice(message)
	departure_changed.emit()


func _stop_lobby_input() -> void:
	for entry: Dictionary in state.inputs.values():
		entry["direction"] = Vector2.ZERO
	for entry: Dictionary in state.players.values():
		entry["movement"] = Vector2.ZERO


func _clear_journey() -> void:
	public_event = null
	public_event_snapshot.clear()
	event_received_serial = 0
	if is_instance_valid(journey): journey.queue_free()
	journey = null
	journey_snapshot.clear()
	journey_serial = 0
	route_snapshot.clear()
	route_serial = 0
	route = CoopRouteState.new()
	bag_snapshot.clear()
	bag_send_serial = 0
	bag_received_serial = 0
	battle_runtime = null


func request_bag() -> void:
	if mode == Mode.HOSTING: _send_bag(1)
	elif mode == Mode.CONNECTED: _bag_request.rpc_id(1, departure.ticket)


@rpc("any_peer", "call_remote", "reliable", 0)
func _bag_request(ticket: int) -> void:
	if mode == Mode.HOSTING and ticket == departure.ticket: _send_bag(multiplayer.get_remote_sender_id())


func _bag_locked(id: int) -> bool:
	if departure.phase == CoopDepartureState.Phase.ROUTE: return false
	return departure.phase != CoopDepartureState.Phase.INTERMISSION or not journey.get("flow").can_edit(id)


func _send_bag(id: int, message: String = "") -> void:
	if not state.players.has(id) or not is_instance_valid(journey) or departure.phase == CoopDepartureState.Phase.LOBBY: return
	var runtime: Node = battle_runtime if departure.phase == CoopDepartureState.Phase.ACTIVE and is_instance_valid(battle_runtime) else null
	var data: Dictionary = journey.call("bag_for", id, _bag_locked(id), runtime)
	bag_send_serial += 1
	data.merge({"serial": bag_send_serial, "ticket": departure.ticket, "peer": id, "message": message.left(160)})
	data["can_sell"] = departure.phase == CoopDepartureState.Phase.INTERMISSION and not data["locked"]
	if id == 1:
		bag_snapshot = data
		bag_changed.emit(data)
	elif multiplayer.get_peers().has(id): _bag_frame.rpc_id(id, data)


@rpc("authority", "call_remote", "reliable", 0)
func _bag_frame(data: Dictionary) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1: return
	if not CoopBagSnapshot.valid(data, local_peer_id(), departure.ticket) or data["serial"] <= bag_received_serial: return
	bag_received_serial = data["serial"]
	bag_snapshot = data.duplicate(true)
	bag_changed.emit(bag_snapshot)


func request_bag_action(operation: String, index: int, version: int, other: int = -1) -> void:
	if mode == Mode.HOSTING: _accept_bag_action(1, departure.ticket, operation, index, version, other)
	elif mode == Mode.CONNECTED: _bag_action.rpc_id(1, departure.ticket, operation, index, version, other)


@rpc("any_peer", "call_remote", "reliable", 0)
func _bag_action(ticket: int, operation: String, index: int, version: int, other: int) -> void:
	_accept_bag_action(multiplayer.get_remote_sender_id(), ticket, operation, index, version, other)


func _accept_bag_action(id: int, ticket: int, operation: String, index: int, version: int, other: int) -> bool:
	if mode != Mode.HOSTING or not state.players.has(id) or ticket != departure.ticket or not is_instance_valid(journey): return false
	if index < -1 or index > 128 or other < -1 or other > 128 or version < 1: return false
	var message: String = "处于战斗中或已准备，无法整理装备"
	if not _bag_locked(id):
		if operation == "sell" and departure.phase == CoopDepartureState.Phase.INTERMISSION:
			message = journey.call("act", id, ticket, version, operation, index, other)
		else: message = journey.call("edit_bag", id, version, operation, index, other)
	_send_bag(id, message)
	if departure.phase == CoopDepartureState.Phase.INTERMISSION: _publish_journey()
	return message.is_empty()


func _initialize_journey() -> bool:
	_clear_journey()
	var script: Script = load("res://scripts/hub/coop_journey.gd") as Script
	journey = script.new()
	add_child(journey)
	return bool(journey.call("configure", departure.payload["players"], int(departure.payload["seed"])))


func enter_intermission(runtime: Node) -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ACTIVE or not is_instance_valid(journey): return false
	if not journey.call("finish_battle", departure.ticket, runtime): return false
	departure.phase = CoopDepartureState.Phase.INTERMISSION
	_publish_journey()
	departure_changed.emit()
	return true


func request_journey_action(operation: String, index: int, version: int, other: int = -1) -> void:
	if departure.phase not in [CoopDepartureState.Phase.INTERMISSION, CoopDepartureState.Phase.STARTING]: return
	if mode == Mode.HOSTING:
		_accept_journey_action(1, departure.ticket, operation, index, version, other)
	elif mode == Mode.CONNECTED:
		_journey_action.rpc_id(1, departure.ticket, operation, index, version, other)


@rpc("any_peer", "call_remote", "reliable", 0)
func _journey_action(ticket: int, operation: String, index: int, version: int, other: int) -> void:
	_accept_journey_action(multiplayer.get_remote_sender_id(), ticket, operation, index, version, other)


func _accept_journey_action(sender: int, ticket: int, operation: String, index: int, version: int, other: int) -> bool:
	if mode != Mode.HOSTING or departure.phase not in [CoopDepartureState.Phase.INTERMISSION, CoopDepartureState.Phase.STARTING] or ticket != departure.ticket or not state.players.has(sender) or not is_instance_valid(journey): return false
	var shared: bool = operation in ["shared_put", "shared_take"]
	if not CoopJourneySnapshot.OPERATIONS.has(operation) or not CoopJourneySnapshot.integer(version, 1, 2147483647) or index < -1 or index > 128 or other < -1 or other > (2147483647 if shared else 128): return false
	var reason: String = journey.call("act", sender, ticket, version, operation, index, other)
	_publish_journey(sender, reason)
	if shared:
		for peer: int in state.players: _send_bag(peer, reason if peer == sender else "")
	if reason.is_empty() and departure.phase == CoopDepartureState.Phase.STARTING:
		_finish_starting_selection()
		return true
	if reason.is_empty() and operation == "ready" and journey.get("flow").can_advance(): start_next_battle()
	return reason.is_empty()


## 开局屏障不经过商店，也不推进战斗轮数；全员选择后才开放路线投票。
func _finish_starting_selection() -> void:
	if not journey.call("finish_starting"): return
	for member: Dictionary in departure.payload["players"]:
		member["loadout"] = journey.call("get_member", int(member["peer_id"])).skill_progression.layout()
	departure.phase = CoopDepartureState.Phase.ROUTE
	_publish_route()
	if int(departure.payload.get("qa_preset", 0)) != 0:
		_launch_route_battle()
		return
	departure_changed.emit()


## 每个连接只收到自己的货架和库存；队友仅广播阶段与准备状态。
func _publish_journey(requester: int = -1, reason: String = "") -> void:
	for id: int in state.players:
		var data: Dictionary = journey.call("snapshot_for", id, reason if requester == id else "")
		if data.get("opening", false): data["header"] = departure.payload.duplicate(true)
		if id == 1:
			journey_snapshot = data
			journey_changed.emit(data)
		elif multiplayer.get_peers().has(id):
			_journey_frame.rpc_id(id, data)


@rpc("authority", "call_remote", "reliable", 0)
func _journey_frame(data: Dictionary) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1 or departure.phase not in [CoopDepartureState.Phase.LOBBY, CoopDepartureState.Phase.STARTING, CoopDepartureState.Phase.ACTIVE, CoopDepartureState.Phase.INTERMISSION]: return
	if data.get("opening", false) != (departure.phase in [CoopDepartureState.Phase.LOBBY, CoopDepartureState.Phase.STARTING]): return
	if not CoopJourneySnapshot.valid(data, state.players.keys(), local_peer_id()) or int(data["serial"]) <= journey_serial: return
	if departure.phase == CoopDepartureState.Phase.LOBBY:
		var header: Variant = data.get("header")
		if not header is Dictionary: return
		if not OS.is_debug_build() and header.get("qa_preset", 0) != 0:
			leave_room("联机验收局需要开发构建。")
			return
		if not departure.accept(header, state, Time.get_ticks_msec()): return
	if int(data["ticket"]) != departure.ticket: return
	journey_serial = int(data["serial"])
	journey_snapshot = data.duplicate(true)
	var next_phase: CoopDepartureState.Phase = CoopDepartureState.Phase.STARTING if data.get("opening", false) else CoopDepartureState.Phase.INTERMISSION
	var changed_phase: bool = departure.phase != next_phase
	departure.phase = next_phase
	journey_changed.emit(journey_snapshot)
	if changed_phase: departure_changed.emit()


func start_next_battle() -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.INTERMISSION or not is_instance_valid(journey): return false
	if route.committed < 0 or route.find(route.committed).is_empty(): return false
	if not journey.get("flow").can_advance(): return false
	if not journey.call("advance"):
		cancel_departure("下一关资料交接失败，已返回等候室")
		return false
	for member: Dictionary in departure.payload["players"]:
		member["loadout"] = journey.call("get_member", int(member["peer_id"])).skill_progression.layout()
	if not route.next():
		var next_floor: int = route.floor_index + 1
		if next_floor >= CoopCampaignRules.FLOORS.size():
			departure.phase = CoopDepartureState.Phase.COMPLETED
			if not multiplayer.get_peers().is_empty(): _campaign_completed.rpc(departure.ticket)
			departure_changed.emit()
			return true
		var builder: Script = load("res://scripts/hub/coop_route_builder.gd")
		route.configure(state.players.keys(), builder.build(int(departure.payload["seed"]), next_floor), next_floor)
		departure.payload["floor_index"] = next_floor
		# 新楼层尚未选房，不能沿用上一层Boss的战斗索引和房间号。
		departure.payload.erase("battle_index")
		departure.payload.erase("room_id")
	departure.ticket += 1
	departure.payload["ticket"] = departure.ticket
	departure.payload["round"] = int(departure.payload.get("round", 1)) + 1
	departure.phase = CoopDepartureState.Phase.ROUTE
	journey_snapshot.clear()
	journey_serial = 0
	_publish_route()
	departure_changed.emit()
	return true


@rpc("authority", "call_remote", "reliable", 0)
func _campaign_completed(batch: int) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1 or batch != departure.ticket: return
	if departure.phase != CoopDepartureState.Phase.INTERMISSION: return
	if int(route_snapshot.get("floor_index", 0)) != CoopCampaignRules.FLOORS.size() - 1: return
	var selected: int = int(route_snapshot.get("committed", -1))
	var terminal: bool = false
	for row: Dictionary in route_snapshot.get("nodes", []):
		if row["id"] == selected: terminal = row["next"].is_empty()
	if not terminal: return
	departure.phase = CoopDepartureState.Phase.COMPLETED
	departure_changed.emit()


@rpc("authority", "call_remote", "reliable", 0)
func _begin_departure(data: Dictionary) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1:
		return
	var accepted: bool = departure.accept_route_loading(data, state, Time.get_ticks_msec()) if departure.phase == CoopDepartureState.Phase.ROUTE else departure.accept(data, state, Time.get_ticks_msec())
	if not accepted:
		leave_room("出发数据不一致，已退出房间。请使用相同版本重新加入。")
		return
	_prepare_map_motion()
	_stop_lobby_input()
	departure_changed.emit()


func request_route_vote(room: int, step: int) -> void:
	if departure.phase != CoopDepartureState.Phase.ROUTE: return
	if mode == Mode.HOSTING: _accept_route_vote(1, departure.ticket, room, step)
	elif mode == Mode.CONNECTED: _route_vote.rpc_id(1, departure.ticket, room, step)


@rpc("any_peer", "call_remote", "reliable", 0)
func _route_vote(ticket: int, room: int, step: int) -> void:
	_accept_route_vote(multiplayer.get_remote_sender_id(), ticket, room, step)


func _accept_route_vote(sender: int, ticket: int, room: int, step: int) -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ROUTE or ticket != departure.ticket: return false
	if not state.players.has(sender) or not route.vote(sender, room, step): return false
	_publish_route()
	if route.committed >= 0:
		if route.find(route.committed).has("event"):
			call("_begin_public_event")
			return true
		_launch_route_battle()
	return true


func _launch_route_battle() -> void:
	var room: Dictionary = route.find(route.committed)
	# Freeze the real loadouts even when the committed room is a QA checkpoint.
	if is_instance_valid(journey):
		for member: Dictionary in departure.payload["players"]:
			member["loadout"] = journey.call("get_member", int(member["peer_id"])).skill_progression.layout()
	departure.payload["map_id"] = room["map"]
	departure.payload["room_id"] = route.committed
	departure.payload["floor_index"] = route.floor_index
	if room.has("battle"):
		departure.payload["battle_index"] = room["battle"]
	else:
		departure.payload.erase("battle_index")
	departure._start_loading(Time.get_ticks_msec())
	_prepare_map_motion()
	if not multiplayer.get_peers().is_empty(): _begin_departure.rpc(departure.payload)
	departure_changed.emit()


func _publish_route() -> void:
	route_serial += 1
	route_snapshot = route.snapshot()
	route_changed.emit(route_snapshot)
	if not multiplayer.get_peers().is_empty(): _route_frame.rpc(route_snapshot, departure.payload, route_serial)


func _begin_public_event() -> void:
	if not PUBLIC_EVENT_CONFIG.has_valid_options():
		cancel_departure("事件选项配置异常，已返回等候室")
		return
	public_event = CoopPublicEventState.new()
	public_event.configure(state.players.keys(), departure.ticket, route.committed, PUBLIC_EVENT_CONFIG.options.size())
	departure.phase = CoopDepartureState.Phase.EVENT
	_publish_public_event()
	departure_changed.emit()


func request_public_event(value: int, sequence: int) -> void:
	if departure.phase != CoopDepartureState.Phase.EVENT: return
	if mode == Mode.HOSTING: _accept_public_event(1, departure.ticket, value, sequence)
	elif mode == Mode.CONNECTED: _public_event_action.rpc_id(1, departure.ticket, value, sequence)


@rpc("any_peer", "call_remote", "reliable", 0)
func _public_event_action(ticket: int, value: int, sequence: int) -> void:
	_accept_public_event(multiplayer.get_remote_sender_id(), ticket, value, sequence)


func _accept_public_event(sender: int, ticket: int, value: int, sequence: int) -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.EVENT or public_event == null or ticket != departure.ticket: return false
	if not public_event.accept(sender, value, sequence): return false
	if public_event.all_claimed() and not public_event.rewarded:
		if not _grant_public_event():
			cancel_departure("事件资料异常，未发放奖励，已返回等候室")
			return false
	_publish_public_event()
	if public_event.complete(): _finish_public_event()
	return true


## 全员资料检查完成后才结算，结果与确认阶段不允许再发一次奖励。
func _grant_public_event() -> bool:
	if public_event == null or public_event.rewarded or not public_event.all_claimed(): return false
	if not PUBLIC_EVENT_CONFIG.has_valid_options() or PUBLIC_EVENT_CONFIG.options.size() != public_event.option_count: return false
	if not is_instance_valid(journey) or journey.get("members").size() != state.players.size(): return false
	if public_event.ids.size() != state.players.size(): return false
	var rules: Script = load(VAULT_REWARDS_PATH) as Script
	var team: Array = []
	for id: int in state.players:
		if not public_event.claims.has(id): return false
		var member: Variant = journey.call("get_member", id)
		if not is_instance_valid(member) or not is_instance_valid(member.preview) or member.stats == null: return false
		if PUBLIC_EVENT_CONFIG.options[public_event.claims[id]]["id"] not in rules.IDS: return false
		team.append(member)
	for id: int in state.players:
		var member: Variant = journey.call("get_member", id)
		var key: String = PUBLIC_EVENT_CONFIG.options[public_event.claims[id]]["id"]
		var result: String = rules.grant(key, member, team)
		public_event.results[id] = result.left(240)
		member.refresh_preview()
		member.version += 1
	public_event.rewarded = true
	return true


func _publish_public_event() -> void:
	public_event_snapshot = public_event.snapshot()
	public_event_changed.emit(public_event_snapshot)
	if not multiplayer.get_peers().is_empty(): _public_event_frame.rpc(public_event_snapshot)


@rpc("authority", "call_remote", "reliable", 0)
func _public_event_frame(data: Dictionary) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1: return
	if departure.phase not in [CoopDepartureState.Phase.ROUTE, CoopDepartureState.Phase.EVENT]: return
	if not CoopPublicEventState.valid(data, state.players.keys(), PUBLIC_EVENT_CONFIG.options.size()) or data["ticket"] != departure.ticket: return
	if data["room"] != route_snapshot.get("committed", -1): return
	var known: bool = false
	for row: Dictionary in route_snapshot.get("nodes", []):
		if row["id"] == data["room"]: known = row.get("event") == CoopPublicEventState.KEY
	if not known: return
	if public_event_snapshot.get("ticket") != data["ticket"]: event_received_serial = 0
	if data["serial"] <= event_received_serial: return
	event_received_serial = data["serial"]
	public_event_snapshot = data.duplicate(true)
	var entering: bool = departure.phase != CoopDepartureState.Phase.EVENT
	departure.phase = CoopDepartureState.Phase.EVENT
	public_event_changed.emit(public_event_snapshot)
	if entering: departure_changed.emit()


func _finish_public_event() -> void:
	if departure.phase != CoopDepartureState.Phase.EVENT or public_event == null or not public_event.complete(): return
	if not route.next():
		cancel_departure("事件后路线不存在，已返回等候室")
		return
	departure.ticket += 1
	departure.payload["ticket"] = departure.ticket
	departure.payload["round"] = int(departure.payload.get("round", 1)) + 1
	departure.payload.erase("battle_index")
	departure.payload.erase("room_id")
	departure.phase = CoopDepartureState.Phase.ROUTE
	_publish_route()
	departure_changed.emit()


@rpc("authority", "call_remote", "reliable", 0)
func _route_frame(data: Dictionary, header: Dictionary, serial: int) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1: return
	if departure.phase not in [CoopDepartureState.Phase.LOBBY, CoopDepartureState.Phase.STARTING, CoopDepartureState.Phase.INTERMISSION, CoopDepartureState.Phase.ROUTE, CoopDepartureState.Phase.EVENT]: return
	if serial <= route_serial or not departure.valid_payload(header, state) or not CoopRouteState.valid(data, state.players.keys()): return
	if data.get("floor_index", 0) != header.get("floor_index", 0): return
	if int(header["ticket"]) < departure.ticket: return
	if not departure.payload.is_empty() and header.get("qa_preset", 0) != departure.payload.get("qa_preset", 0): return
	if departure.phase == CoopDepartureState.Phase.ROUTE and int(header["ticket"]) != departure.ticket: return
	route_serial = serial
	route_snapshot = data.duplicate(true)
	departure.payload = header.duplicate(true)
	departure.ticket = int(header["ticket"])
	departure.phase = CoopDepartureState.Phase.ROUTE
	route_changed.emit(route_snapshot)
	departure_changed.emit()


@rpc("any_peer", "call_remote", "reliable", 0)
func _map_loaded(batch: int, success: bool) -> void:
	if mode == Mode.HOSTING:
		_accept_map_loaded(multiplayer.get_remote_sender_id(), batch, success)


@rpc("authority", "call_remote", "reliable", 0)
func _activate_departure(batch: int) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1:
		return
	if departure.phase != CoopDepartureState.Phase.LOADING or batch != departure.ticket:
		return
	if not departure.loaded.has(local_peer_id()):
		return
	# 开场只接受房主决定；本地地图就绪已由界面回执，不推测另一端的完成时刻。
	departure.phase = CoopDepartureState.Phase.ACTIVE
	departure.deadline_ms = 0
	departure_changed.emit()


@rpc("authority", "call_remote", "reliable", 0)
func _cancel_departure(batch: int, message: String) -> void:
	if mode == Mode.CONNECTED and multiplayer.get_remote_sender_id() == 1 and batch == departure.ticket:
		_return_to_lobby(message.left(160))


func _prepare_map_motion() -> void:
	rescue_sequence = 0
	journey_snapshot.clear()
	journey_serial = 0
	action_sequences.clear()
	combat_received_tick = 0
	map_motion.configure(departure.ticket, departure.payload["players"])
	map_input_sequence = 0


func submit_map_input(direction: Vector2) -> void:
	if not is_in_room() or departure.phase != CoopDepartureState.Phase.ACTIVE or not direction.is_finite():
		return
	map_input_sequence += 1
	if mode == Mode.HOSTING:
		map_motion.accept_input(1, departure.ticket, direction, map_input_sequence, Time.get_ticks_msec())
	else:
		_request_map_input.rpc_id(1, departure.ticket, direction, map_input_sequence)


func publish_map_motion(entries: Array) -> void:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ACTIVE:
		return
	map_motion.send_tick += 1
	if not multiplayer.get_peers().is_empty():
		_receive_map_motion.rpc(entries, departure.ticket, map_motion.send_tick)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _request_map_input(batch: int, direction: Vector2, sequence: int) -> void:
	if mode == Mode.HOSTING and departure.phase == CoopDepartureState.Phase.ACTIVE:
		map_motion.accept_input(multiplayer.get_remote_sender_id(), batch, direction, sequence, Time.get_ticks_msec())


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_map_motion(entries: Array, batch: int, tick: int) -> void:
	if mode != Mode.CONNECTED or departure.phase != CoopDepartureState.Phase.ACTIVE or multiplayer.get_remote_sender_id() != 1:
		return
	if map_motion.accept_snapshot(entries, batch, tick):
		map_motion_changed.emit(entries)


func _exit_tree() -> void:
	leave_room()


func combat_characters_ready() -> bool:
	if not CoopLobbyRules.valid_party_size(state.players.size()):
		return false
	for entry: Dictionary in state.players.values():
		if CoopSkillCatalog.character_loadout(str(entry["character_id"])).is_empty():
			return false
	return true


func request_combat_attack(aim: Vector2) -> void:
	request_combat_action(CoopSkillCatalog.BASIC_SLOT, aim)


func request_rescue(held: bool) -> void:
	if not is_in_room() or departure.phase != CoopDepartureState.Phase.ACTIVE: return
	rescue_sequence += 1
	if mode == Mode.HOSTING: _accept_rescue(1, departure.ticket, held, rescue_sequence)
	else: _rescue_input.rpc_id(1, departure.ticket, held, rescue_sequence)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rescue_input(batch: int, held: bool, sequence: int) -> void:
	_accept_rescue(multiplayer.get_remote_sender_id(), batch, held, sequence)


func _accept_rescue(sender: int, batch: int, held: bool, sequence: int) -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ACTIVE or batch != departure.ticket or not state.players.has(sender): return false
	if sequence < 0 or sequence > 2147483647: return false
	rescue_requested.emit(sender, held, sequence)
	return true


func request_consumable(slot: int, revision: int, aim: Vector2) -> void:
	if mode == Mode.HOSTING:
		_accept_consumable(1, departure.ticket, slot, revision, aim)
	elif mode == Mode.CONNECTED:
		_use_consumable.rpc_id(1, departure.ticket, slot, revision, aim)


@rpc("any_peer", "call_remote", "reliable", 0)
func _use_consumable(batch: int, slot: int, revision: int, aim: Vector2) -> void:
	_accept_consumable(multiplayer.get_remote_sender_id(), batch, slot, revision, aim)


func _accept_consumable(sender: int, batch: int, slot: int, revision: int, aim: Vector2) -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ACTIVE or batch != departure.ticket or not state.players.has(sender): return false
	if slot < 0 or slot > 99 or revision < 0 or revision > 2147483647 or not CoopCombatState._point_valid(aim): return false
	consumable_requested.emit(sender, slot, revision, aim)
	return true


func request_combat_skill(aim: Vector2, movement: Vector2) -> void:
	request_combat_action(CoopSkillCatalog.ACTIVE_SLOT, aim, movement)


## 统一输入协议：槽位0保持普攻有序不可靠通道，其余槽位可靠发送；不传技能ID或资源路径。
func request_combat_action(slot: int, aim: Vector2, movement: Vector2 = Vector2.ZERO) -> void:
	if not is_in_room() or departure.phase != CoopDepartureState.Phase.ACTIVE or not CoopSkillCatalog.valid_input(slot, 0, aim, movement):
		return
	var sequence: int = int(action_sequences.get(slot, 0)) + 1
	action_sequences[slot] = sequence
	if mode == Mode.HOSTING:
		_accept_combat_action(1, departure.ticket, slot, sequence, aim, movement)
	elif mode == Mode.CONNECTED:
		if slot == CoopSkillCatalog.BASIC_SLOT:
			_combat_action_fast.rpc_id(1, departure.ticket, slot, sequence, aim, movement)
		else:
			_combat_action.rpc_id(1, departure.ticket, slot, sequence, aim, movement)


@rpc("any_peer", "call_remote", "reliable", 0)
func _combat_action(batch: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> void:
	if slot != CoopSkillCatalog.BASIC_SLOT:
		_accept_combat_action(multiplayer.get_remote_sender_id(), batch, slot, sequence, aim, movement)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _combat_action_fast(batch: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> void:
	if slot == CoopSkillCatalog.BASIC_SLOT:
		_accept_combat_action(multiplayer.get_remote_sender_id(), batch, slot, sequence, aim, movement)


func _accept_combat_action(sender: int, batch: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ACTIVE or batch != departure.ticket or not state.players.has(sender):
		return false
	if not CoopSkillCatalog.valid_input(slot, sequence, aim, movement):
		return false
	combat_action_requested.emit(sender, slot, sequence, aim, movement)
	return true


func send_combat_snapshot(data: Dictionary, tick: int, final: bool) -> void:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ACTIVE:
		return
	if final:
		_combat_final.rpc(data, departure.ticket, tick)
	else:
		_combat_frame.rpc(data, departure.ticket, tick)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _combat_frame(data: Dictionary, batch: int, tick: int) -> void:
	_receive_combat(data, batch, tick)


@rpc("authority", "call_remote", "reliable", 0)
func _combat_final(data: Dictionary, batch: int, tick: int) -> void:
	_receive_combat(data, batch, tick)


func _receive_combat(data: Dictionary, batch: int, tick: int) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1 or departure.phase != CoopDepartureState.Phase.ACTIVE:
		return
	var layouts: Dictionary = CoopSkillCatalog.member_loadouts(departure.payload.get("players", []))
	if batch != departure.ticket or tick <= combat_received_tick or not data.has("skills") or not data.has("attacks") or not data.has("area") or not CoopCombatState.valid_snapshot(data, state.players.keys(), layouts):
		return
	combat_received_tick = tick
	combat_snapshot_received.emit(data)


func broadcast_ability_cue(data: Dictionary) -> void:
	if mode != Mode.HOSTING or departure.phase != CoopDepartureState.Phase.ACTIVE: return
	if not AbilityCueRules.valid(data, state.players.keys()): return
	ability_cue_received.emit(data)
	_ability_cue.rpc(data, departure.ticket)


@rpc("authority", "call_remote", "reliable", 0)
func _ability_cue(data: Dictionary, batch: int) -> void:
	if mode != Mode.CONNECTED or multiplayer.get_remote_sender_id() != 1: return
	if departure.phase != CoopDepartureState.Phase.ACTIVE or batch != departure.ticket: return
	if not AbilityCueRules.valid(data, state.players.keys()): return
	if cue_ticket != batch:
		cue_ticket = batch
		received_cue_serial = 0
	if int(data["serial"]) <= received_cue_serial: return
	received_cue_serial = int(data["serial"])
	ability_cue_received.emit(data)
