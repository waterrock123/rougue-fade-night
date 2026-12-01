## 建房/加入/准备界面与本地输入采集。网络规则交给LobbyNetwork，角色展示交给独立世界。
class_name CoopLobbyPanel
extends Control

signal closed()
var input_elapsed: float = 0.0
var refreshing: bool = false
var departure_panel: CoopDeparturePanel
var route_panel: CoopRoutePanel
var public_event_panel: CoopPublicEventPanel
var member_labels: Array[Label] = []
var completion_panel: Control
var starting_panel: CoopIntermissionPanel
const DEPARTURE_PANEL: PackedScene = preload("res://scenes/hub/coop_departure_panel.tscn")
@onready var nickname: LineEdit = %Nickname
@onready var address: LineEdit = %Address
@onready var port: SpinBox = %Port
@onready var characters: OptionButton = %Characters
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var leave_button: Button = %LeaveButton
@onready var ready_button: Button = %ReadyButton
@onready var start_button: Button = %StartButton
@onready var back_button: Button = %BackButton
@onready var notice: Label = %Notice
@onready var team_title: Label = %TeamTitle
@onready var team_status: Label = %TeamStatus
@onready var member_one: Label = %MemberOne
@onready var member_two: Label = %MemberTwo
@onready var world: CoopLobbyWorld = %LobbyWorld
@onready var world_viewport: SubViewport = %LobbyViewport
@onready var acceptance_menu: OptionButton = %AcceptancePreset
@onready var acceptance_banner: Label = %AcceptanceBanner


func _ready() -> void:
	world_viewport.world_2d = World2D.new()
	member_labels = [member_one, member_two]
	for index: int in range(2, CoopLobbyRules.MAX_PLAYERS):
		var label: Label = member_two.duplicate() as Label
		label.name = "Member%d" % (index + 1)
		member_two.get_parent().add_child(label)
		member_labels.append(label)
	_populate_characters()
	host_button.pressed.connect(_host)
	join_button.pressed.connect(_join)
	leave_button.pressed.connect(_leave)
	back_button.pressed.connect(_close)
	ready_button.toggled.connect(_ready_toggled)
	start_button.pressed.connect(_start)
	if OS.is_debug_build():
		acceptance_menu.add_item("普通共斗（不跳关）", 0)
		for id: int in CoopAcceptancePresets.PRESETS:
			acceptance_menu.add_item("验收 · " + CoopAcceptancePresets.title(id), id)
		acceptance_menu.item_selected.connect(_select_acceptance_preset)
	characters.item_selected.connect(_character_selected)
	LobbyNetwork.room_changed.connect(_refresh)
	LobbyNetwork.notice_changed.connect(_on_notice)
	LobbyNetwork.departure_changed.connect(_refresh_departure)
	world.bind_session(LobbyNetwork)
	_on_notice(LobbyNetwork.last_notice)
	_refresh({})
	_refresh_departure()


func configure(character: Character, ground_tiles: TileSet) -> void:
	if character != null:
		_select_character(str(character.get_character_id()))
	world.build_floor(ground_tiles)
	back_button.grab_focus()


func _populate_characters() -> void:
	characters.clear()
	for id: String in CoopLobbyRules.CHARACTER_PATHS.keys():
		var data: Character = CoopLobbyRules.get_character(id) as Character
		characters.add_item(data.character_name if data != null else id)
		characters.set_item_metadata(characters.item_count - 1, id)


func _chosen_character() -> String:
	return str(characters.get_item_metadata(characters.selected))


func _select_character(id: String) -> void:
	for index: int in range(characters.item_count):
		if str(characters.get_item_metadata(index)) == id:
			characters.select(index)
			return


func _host() -> void:
	LobbyNetwork.host_room(nickname.text, _chosen_character(), int(port.value))


func _join() -> void:
	LobbyNetwork.join_room(address.text, nickname.text, _chosen_character(), int(port.value))


func _leave() -> void:
	LobbyNetwork.leave_room()


func _ready_toggled(value: bool) -> void:
	if not refreshing:
		LobbyNetwork.set_ready(value)


func _start() -> void:
	LobbyNetwork.start_departure()
	start_button.release_focus()


func _select_acceptance_preset(index: int) -> void:
	LobbyNetwork.set_acceptance_preset(acceptance_menu.get_item_id(index))
	acceptance_menu.release_focus()


func _refresh_departure() -> void:
	var preset: int = int(LobbyNetwork.departure.payload.get("qa_preset", 0))
	acceptance_banner.visible = preset != 0
	acceptance_banner.text = "验收局 · %s · 不存档、不发奖" % CoopAcceptancePresets.title(preset)
	if _refresh_starting(): return
	if _refresh_public_event(): return
	if _refresh_completion(): return
	var departing: bool = LobbyNetwork.departure.phase != CoopDepartureState.Phase.LOBBY
	$Margin.visible = not departing
	var routing: bool = LobbyNetwork.departure.phase == CoopDepartureState.Phase.ROUTE
	if routing and is_instance_valid(departure_panel):
		remove_child(departure_panel)
		departure_panel.queue_free()
		departure_panel = null
	if routing and not is_instance_valid(route_panel):
		route_panel = CoopRoutePanel.new()
		route_panel.session = LobbyNetwork
		add_child(route_panel)
	elif not routing and is_instance_valid(route_panel):
		remove_child(route_panel)
		route_panel.queue_free()
		route_panel = null
	if routing:
		_refresh({})
		return
	if departing and is_instance_valid(departure_panel) and departure_panel.batch != LobbyNetwork.departure.ticket:
		remove_child(departure_panel)
		departure_panel.queue_free()
		departure_panel = null
	if departing and not is_instance_valid(departure_panel):
		departure_panel = DEPARTURE_PANEL.instantiate() as CoopDeparturePanel
		departure_panel.session = LobbyNetwork
		add_child(departure_panel)
	elif not departing and is_instance_valid(departure_panel):
		remove_child(departure_panel)
		departure_panel.queue_free()
		departure_panel = null
	_refresh({})


func _refresh_starting() -> bool:
	var active: bool = LobbyNetwork.departure.phase == CoopDepartureState.Phase.STARTING
	if not active:
		if is_instance_valid(starting_panel):
			remove_child(starting_panel)
			starting_panel.queue_free()
			starting_panel = null
		return false
	$Margin.hide()
	if not is_instance_valid(starting_panel):
		starting_panel = CoopIntermissionPanel.new()
		add_child(starting_panel)
		starting_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		starting_panel.bind_session(LobbyNetwork)
		var back: Button = Button.new()
		back.text = "返回等候室"
		starting_panel.add_child(back)
		back.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		back.offset_left = -220
		back.offset_right = -20
		back.offset_top = 24
		back.offset_bottom = 74
		back.pressed.connect(func() -> void:
			if LobbyNetwork.mode == CoopLobbySession.Mode.HOSTING: LobbyNetwork.cancel_departure()
			else: LobbyNetwork.leave_room())
	return true


func _refresh_public_event() -> bool:
	var active: bool = LobbyNetwork.departure.phase == CoopDepartureState.Phase.EVENT
	if not active:
		if is_instance_valid(public_event_panel):
			remove_child(public_event_panel)
			public_event_panel.queue_free()
			public_event_panel = null
		return false
	$Margin.hide()
	if is_instance_valid(route_panel):
		remove_child(route_panel)
		route_panel.queue_free()
		route_panel = null
	if is_instance_valid(departure_panel):
		remove_child(departure_panel)
		departure_panel.queue_free()
		departure_panel = null
	if not is_instance_valid(public_event_panel):
		public_event_panel = CoopPublicEventPanel.new()
		public_event_panel.session = LobbyNetwork
		add_child(public_event_panel)
	return true


func _refresh_completion() -> bool:
	if LobbyNetwork.departure.phase == CoopDepartureState.Phase.COMPLETED:
		if is_instance_valid(departure_panel):
			remove_child(departure_panel)
			departure_panel.queue_free()
			departure_panel = null
		if not is_instance_valid(completion_panel):
			completion_panel = CoopCampaignCompletion.new()
			completion_panel.session = LobbyNetwork
			add_child(completion_panel)
		return true
	if is_instance_valid(completion_panel):
		completion_panel.queue_free()
		completion_panel = null
	return false


func _character_selected(_index: int) -> void:
	if not refreshing and LobbyNetwork.is_in_room():
		LobbyNetwork.choose_character(_chosen_character())
	characters.release_focus()


func _refresh(_snapshot: Dictionary) -> void:
	refreshing = true
	var active: bool = LobbyNetwork.is_in_room()
	var offline: bool = LobbyNetwork.mode == CoopLobbySession.Mode.OFFLINE
	var local: Dictionary = LobbyNetwork.state.players.get(LobbyNetwork.local_peer_id(), {})
	var ready: bool = bool(local.get("ready", false))
	nickname.editable = offline
	address.editable = offline
	port.editable = offline
	host_button.disabled = not offline
	join_button.disabled = not offline
	leave_button.disabled = offline
	leave_button.text = "取消连接" if LobbyNetwork.mode == CoopLobbySession.Mode.JOINING else "离开房间"
	characters.disabled = not offline and (not active or ready)
	ready_button.disabled = not active
	ready_button.set_pressed_no_signal(ready)
	ready_button.text = "取消准备" if ready else "准备"
	start_button.visible = LobbyNetwork.mode == CoopLobbySession.Mode.HOSTING
	start_button.disabled = not LobbyNetwork.state.all_ready() or LobbyNetwork.departure.phase != CoopDepartureState.Phase.LOBBY
	acceptance_menu.visible = OS.is_debug_build() and start_button.visible and LobbyNetwork.departure.phase == CoopDepartureState.Phase.LOBBY
	if acceptance_menu.visible:
		acceptance_menu.select(acceptance_menu.get_item_index(LobbyNetwork.acceptance_preset))
	start_button.text = "开始验收局" if LobbyNetwork.acceptance_preset != 0 else "开始共斗"
	if not local.is_empty():
		_select_character(str(local["character_id"]))
	team_title.text = "队伍  %d / %d" % [LobbyNetwork.state.players.size(), CoopLobbyRules.MAX_PLAYERS]
	_refresh_members()
	team_status.text = "全员已准备完成，等待房主出发。" if LobbyNetwork.state.all_ready() else "2至4人共同出发，全员准备后可开始。"
	if active and not LobbyNetwork.combat_characters_ready():
		team_status.text = "角色尚未接入共斗，请取消准备后重新选择。"
	start_button.disabled = start_button.disabled or not LobbyNetwork.combat_characters_ready()
	refreshing = false


func _refresh_members() -> void:
	var labels: Array[Label] = member_labels
	var ids: Array = LobbyNetwork.state.players.keys()
	ids.sort()
	for index: int in range(labels.size()):
		var label: Label = labels[index]
		if index >= ids.size():
			label.text = "空席位\n等待队友加入"
			label.modulate = Color(0.6, 0.67, 0.75)
			continue
		var id: int = int(ids[index])
		var entry: Dictionary = LobbyNetwork.state.players[id]
		var data: Character = CoopLobbyRules.get_character(str(entry["character_id"])) as Character
		var role: String = "房主" if id == 1 else "队友"
		var own: String = " · 你" if id == LobbyNetwork.local_peer_id() else ""
		label.text = "%s%s · %s\n%s  |  %s" % [role, own, str(entry["name"]), data.character_name, "已准备" if entry["ready"] else "未准备"]
		label.modulate = Color(1, 0.86, 0.5) if entry["ready"] else Color.WHITE


func _on_notice(message: String) -> void:
	notice.text = message


func _physics_process(delta: float) -> void:
	if not LobbyNetwork.is_in_room() or LobbyNetwork.departure.phase != CoopDepartureState.Phase.LOBBY:
		input_elapsed = 0.0
		return
	input_elapsed += delta
	if input_elapsed < CoopLobbyRules.SYNC_SECONDS:
		return
	input_elapsed = 0.0
	var direction: Vector2 = Vector2.ZERO
	var focus: Control = get_viewport().gui_get_focus_owner()
	if get_window().has_focus() and not focus is LineEdit and not focus is TextEdit:
		direction = Input.get_vector(&"leftmove", &"rightmove", &"upmove", &"downmove")
	LobbyNetwork.submit_input(direction)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		if is_instance_valid(route_panel) and route_panel.bag.visible:
			route_panel.bag.hide()
			get_viewport().set_input_as_handled()
			return
		if is_instance_valid(departure_panel) and is_instance_valid(departure_panel.bag) and departure_panel.bag.visible:
			departure_panel.bag.hide()
			get_viewport().set_input_as_handled()
			return
		get_viewport().set_input_as_handled()
		if is_instance_valid(departure_panel):
			departure_panel._return()
		else:
			_close()


func _close() -> void:
	LobbyNetwork.leave_room()
	closed.emit()
	queue_free()


func _exit_tree() -> void:
	if LobbyNetwork.room_changed.is_connected(_refresh):
		LobbyNetwork.room_changed.disconnect(_refresh)
	if LobbyNetwork.notice_changed.is_connected(_on_notice):
		LobbyNetwork.notice_changed.disconnect(_on_notice)
	if LobbyNetwork.departure_changed.is_connected(_refresh_departure):
		LobbyNetwork.departure_changed.disconnect(_refresh_departure)
	LobbyNetwork.leave_room()
