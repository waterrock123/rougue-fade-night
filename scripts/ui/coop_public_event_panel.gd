## 宝库卡片仅显示房主同步的占用与结算，不在客户端执行奖励。
class_name CoopPublicEventPanel
extends Control

var session: CoopLobbySession
var sequence: int = 0
var description: Label
var status: Label
var buttons: Array[Button] = []
var option_scroll: ScrollContainer
var continue_button: Button
var visual: Control
var config: CoopPublicEventConfig = preload("res://custom_resource/coop_public_event.tres")
var portraits: Dictionary = {}
var outcome: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visual = Control.new()
	add_child(visual)
	visual.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	visual.size = Vector2(1920, 1080)
	_setup_backdrop()
	description = Label.new()
	description.position = Vector2(118, 53)
	description.size.x = 1330.0
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_size_override("font_size", 31)
	description.add_theme_color_override("font_color", Color("#fff0ce"))
	description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.add_child(description)
	_setup_options()
	continue_button = Button.new()
	continue_button.position = Vector2(1470, 935)
	continue_button.size = Vector2(325, 72)
	continue_button.hide()
	continue_button.add_theme_font_size_override("font_size", 24)
	continue_button.add_theme_stylebox_override("normal", _style(Color("#493721"), Color("#d8a357")))
	continue_button.add_theme_stylebox_override("hover", _style(Color("#694723"), Color("#ffe1a0")))
	continue_button.pressed.connect(_send.bind(CoopPublicEventState.CONFIRM))
	visual.add_child(continue_button)
	status = Label.new()
	status.position = Vector2(118, 154)
	status.size.x = 1660.0
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_font_size_override("font_size", 23)
	status.add_theme_color_override("font_color", Color("#d9bd8d"))
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.add_child(status)
	outcome = _label(visual, "Outcome", Vector2(118, 930), 1310.0, 24)
	outcome.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outcome.add_theme_color_override("font_color", Color("#fff0ce"))
	_setup_exit()
	resized.connect(_fit)
	_fit()
	session.public_event_changed.connect(refresh)
	if not Engine.is_editor_hint(): AudioController.play_bg_music("event")
	refresh(session.public_event_snapshot)


func _setup_backdrop() -> void:
	var background: ColorRect = ColorRect.new()
	background.color = Color("#160f0d")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if config.background_path.is_empty() or not ResourceLoader.exists(config.background_path, "Texture2D"): return
	var art: TextureRect = TextureRect.new()
	art.texture = load(config.background_path) as Texture2D
	art.modulate.a = 0.29
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _setup_options() -> void:
	option_scroll = ScrollContainer.new()
	option_scroll.position = Vector2(118, 240)
	option_scroll.size = Vector2(1684, 661)
	option_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	option_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	visual.add_child(option_scroll)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 18)
	option_scroll.add_child(grid)
	for index: int in config.options.size():
		var option: Dictionary = config.options[index]
		var button: Button = Button.new()
		button.custom_minimum_size = Vector2(520, 202)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_stylebox_override("normal", _style(Color("#28211d"), Color("#997749")))
		button.add_theme_stylebox_override("hover", _style(Color("#3f3023"), Color("#f6cc7c")))
		button.add_theme_stylebox_override("pressed", _style(Color("#594322"), Color("#fff2bf")))
		button.add_theme_stylebox_override("disabled", _style(Color("#231e1b"), Color("#524637")))
		var icon: TextureRect = _texture(button, "Icon", Rect2(22, 18, 62, 62))
		icon.texture = load(option["icon"]) as Texture2D if ResourceLoader.exists(option["icon"], "Texture2D") else null
		var title_label: Label = _label(button, "Title", Vector2(102, 27), 335.0, 30)
		title_label.text = option["title"]
		var detail: Label = _label(button, "Detail", Vector2(24, 93), 472.0, 22)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.text = option["text"]
		var badge: Panel = Panel.new()
		badge.name = "Claim"
		badge.position = Vector2(445, 13)
		badge.size = Vector2(55, 55)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_theme_stylebox_override("panel", _style(Color("#372d21"), Color("#e1ab61"), 18))
		button.add_child(badge)
		_texture(badge, "Portrait", Rect2(4, 4, 47, 47))
		var initials: Label = _label(badge, "Initial", Vector2(3, 9), 49.0, 23)
		initials.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.hide()
		button.pressed.connect(_send.bind(index))
		grid.add_child(button)
		buttons.append(button)


func _style(fill: Color, edge: Color, radius: int = 5) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	return style


func _label(parent: Control, label_name: String, point: Vector2, width: float, font_size: int) -> Label:
	var label: Label = Label.new()
	label.name = label_name
	label.position = point
	label.size.x = width
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _texture(parent: Control, texture_name: String, rect: Rect2) -> TextureRect:
	var display: TextureRect = TextureRect.new()
	display.name = texture_name
	display.position = rect.position
	display.size = rect.size
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(display)
	return display


func _portrait(id: int) -> Texture2D:
	if not portraits.has(id):
		var character: Character = CoopLobbyRules.get_character(session.state.players[id]["character_id"]) as Character
		var texture: Texture2D
		if character != null and character.visual_data != null:
			var data: CharacterVisualData = character.visual_data
			texture = data.portrait
			if texture == null and data.sprite_frames != null and data.sprite_frames.has_animation(data.default_animation) and data.sprite_frames.get_frame_count(data.default_animation) > 0:
				texture = data.sprite_frames.get_frame_texture(data.default_animation, 0)
		if texture == null and character != null: texture = character.background as Texture2D
		portraits[id] = texture
	return portraits[id]


func _fit() -> void:
	var factor: float = maxf(minf(size.x / 1920.0, size.y / 1080.0), 0.01)
	visual.scale = Vector2.ONE * factor
	visual.position = (size - Vector2(1920, 1080) * factor) * 0.5


func _setup_exit() -> void:
	var button: Button = Button.new()
	button.text = "返回等候室" if session.mode == CoopLobbySession.Mode.HOSTING else "离开房间"
	button.position = Vector2(1610, 35)
	button.size = Vector2(250, 65)
	visual.add_child(button)
	button.pressed.connect(func() -> void:
		if session.mode == CoopLobbySession.Mode.HOSTING: session.cancel_departure()
		else: session.leave_room())


func _send(value: int) -> void:
	sequence += 1
	session.request_public_event(value, sequence)


func refresh(data: Dictionary) -> void:
	if data.is_empty(): return
	var resolved: bool = data["rewarded"]
	var claims: Dictionary = data["claims"]
	var local_id: int = session.local_peer_id()
	description.text = config.title + "\n" + config.description
	var lines: PackedStringArray = []
	var phase: String = "全员确认后返回地图" if resolved else "每人选一项 · 先选先占（%d/%d）" % [claims.size(), session.state.players.size()]
	for id: int in session.state.players:
		var choice: int = claims.get(id, -1)
		var choice_text: String = "未选择" if choice < 0 else str(config.options[choice]["title"])
		if resolved and data["ack"].has(id): choice_text += " ✓"
		var member_name: String = "你" if id == local_id else str(session.state.players[id]["name"])
		lines.append(member_name + "：" + choice_text)
	status.text = phase + "\n" + "   /   ".join(lines)
	for index: int in buttons.size():
		var button: Button = buttons[index]
		var owner_id: Variant = claims.find_key(index)
		var option: Dictionary = config.options[index]
		var badge: Panel = button.get_node("Claim") as Panel
		badge.visible = owner_id != null
		button.tooltip_text = option["text"]
		if owner_id != null:
			var portrait: Texture2D = _portrait(owner_id)
			(badge.get_node("Portrait") as TextureRect).texture = portrait
			var initials: Label = badge.get_node("Initial") as Label
			initials.visible = portrait == null
			initials.text = String(session.state.players[owner_id]["name"]).left(1)
			button.tooltip_text += "\n" + ("你已选择" if owner_id == local_id else "%s 已选择" % session.state.players[owner_id]["name"])
			button.add_theme_stylebox_override("disabled", _style(Color("#383025"), Color("#f0c476") if owner_id == local_id else Color("#9a774b")))
		button.disabled = resolved or owner_id != null or claims.has(local_id)
	outcome.text = data["results"].get(local_id, "") if resolved else ("已选定，等待队友挑选宝物。" if claims.has(local_id) else "向下滚动查看全部宝物。")
	continue_button.visible = resolved
	continue_button.disabled = data["ack"].has(local_id)
	continue_button.text = "已确认，等待队友" if continue_button.disabled else "确认并继续"
