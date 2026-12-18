## 每端独立地图视口，复用单人Map/MapRoom；点击只提交投票，不在客户端推进路线。
class_name CoopRoutePanel
extends Control

var session: CoopLobbySession
var map_view: Map
var viewport: SubViewport
var info: Label
var rendered: bool = false
var rooms: Dictionary = {}
var bag: CoopBagPanel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var host: SubViewportContainer = SubViewportContainer.new()
	host.stretch = true
	add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport = SubViewport.new()
	viewport.physics_object_picking = true
	viewport.size = Vector2i(size).max(Vector2i.ONE)
	viewport.world_2d = World2D.new()
	host.add_child(viewport)
	map_view = (load("res://scenes/map/map.tscn") as PackedScene).instantiate() as Map
	map_view.external_selection = true
	viewport.add_child(map_view)
	map_view.room_vote_requested.connect(func(room: Room) -> void: session.request_route_vote(room.row * 4 + room.column, int(session.route_snapshot["step"])))
	_build_header()
	session.route_changed.connect(refresh)
	refresh(session.route_snapshot)


func _build_header() -> void:
	var bar: HBoxContainer = HBoxContainer.new()
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 24
	bar.offset_right = -24
	bar.offset_top = 20
	bar.offset_bottom = 92
	info = Label.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 24)
	bar.add_child(info)
	var button: Button = Button.new()
	button.text = "我的背包"
	bar.add_child(button)
	bag = CoopBagPanel.new()
	bag.session = session
	add_child(bag)
	bag.visibility_changed.connect(func() -> void: refresh(session.route_snapshot))
	button.pressed.connect(bag.open)
	var exit_button: Button = Button.new()
	exit_button.text = "返回等候室" if session.mode == CoopLobbySession.Mode.HOSTING else "离开房间"
	bar.add_child(exit_button)
	exit_button.pressed.connect(func() -> void:
		if session.mode == CoopLobbySession.Mode.HOSTING: session.cancel_departure()
		else: session.leave_room())
	move_child(bag, get_child_count() - 1)


func refresh(data: Dictionary) -> void:
	if data.is_empty(): return
	if not rendered: _build_map(data)
	var votes: Dictionary = data["votes"]
	var floor_index: int = data.get("floor_index", 0)
	info.text = "%s · %d人 · 第%d/%d关（全员同选后进入）" % [CoopCampaignRules.floor_name(floor_index), session.state.players.size(), int(data["step"]) + 1, CoopCampaignRules.column_count(floor_index)]
	for icon: MapRoom in map_view.rooms.get_children():
		var key: int = icon.room.row * 4 + icon.room.column
		icon.room.selected = data["visited"].has(key)
		icon.available = data["available"].has(key) and data["committed"] < 0 and not bag.visible
		var label: Label = icon.get_node("Votes") as Label
		label.text = ""
		for peer: int in votes:
			if int(votes[peer]) == key: label.text += str(session.state.players[peer]["name"]) + " ✓\n"
		if icon.room.selected: icon.show_selected()


func _build_map(data: Dictionary) -> void:
	map_view.apply_route_background(CoopCampaignRules.floor_config(int(data.get("floor_index", 0))) as RunFloorConfig)
	var floors: Array[Array] = []
	for row: Dictionary in data["nodes"]:
		while floors.size() <= int(row["row"]): floors.append([])
		var room: Room = Room.new()
		room.row = row["row"]
		room.column = row["column"]
		room.position = row["position"]
		room.type = Room.Type.BOSS if row.get("boss", false) else Room.Type.MONSTER
		if row.has("event"): room.type = Room.Type.TREASURE
		rooms[row["id"]] = room
		floors[room.row].append(room)
	for row: Dictionary in data["nodes"]:
		for target: int in row["next"]: (rooms[row["id"]] as Room).next_rooms.append(rooms[target])
	map_view.map_data = floors
	map_view.create_map()
	map_view.show_map()
	map_view.condition_ui_layer.hide()
	for icon: MapRoom in map_view.rooms.get_children():
		if icon.room.type == Room.Type.TREASURE:
			var title: Label = Label.new()
			title.position = Vector2(-80, -55)
			title.size.x = 160.0
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			title.text = "公共宝库"
			title.add_theme_font_size_override("font_size", 24)
			title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.48))
			title.add_theme_constant_override("outline_size", 6)
			title.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon.add_child(title)
		var label: Label = Label.new()
		label.name = "Votes"
		label.position = Vector2(-75, 45)
		label.add_theme_font_size_override("font_size", 22)
		label.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
		icon.add_child(label)
	rendered = true


func _process(_delta: float) -> void:
	if is_instance_valid(viewport) and viewport.size != Vector2i(size).max(Vector2i.ONE):
		viewport.size = Vector2i(size).max(Vector2i.ONE)
		if rendered: map_view._center_map_visuals()


func _exit_tree() -> void:
	if is_instance_valid(session) and session.route_changed.is_connected(refresh): session.route_changed.disconnect(refresh)
