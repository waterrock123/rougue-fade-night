## 复用原宝藏房视觉；只发送本人的选项意图，绝不执行单人事件脚本。
class_name CoopPublicEventPanel
extends Control

var session: CoopLobbySession
var sequence: int = 0
var description: Label
var status: Label
var buttons: Array[Button] = []
var continue_button: Button
var visual: Control
var config: CoopPublicEventConfig = preload("res://custom_resource/coop_public_event.tres")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visual = CoopSceneVisual.create(config.visual_scene)
	add_child(visual)
	visual.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	visual.size = Vector2(1920, 1080)
	description = visual.get_node("DescLabel") as Label
	for name: String in ["EquipButton", "AllButton"]: (visual.get_node(name) as Control).hide()
	var gold: Button = visual.get_node("GoldButton") as Button
	gold.mouse_filter = Control.MOUSE_FILTER_STOP
	(gold.get_node("DescLabel") as Label).text = "取走金币"
	(gold.get_node("DetailLabel") as RichTextLabel).text = "全队每人获得%d金币" % config.gold_reward
	gold.pressed.connect(_send.bind(0))
	buttons.append(gold)
	var skip: Button = gold.duplicate() as Button
	visual.add_child(skip)
	skip.position = gold.position + Vector2(0, 150)
	(skip.get_node("DescLabel") as Label).text = "直接离开"
	(skip.get_node("DetailLabel") as RichTextLabel).text = "不领取奖励，继续旅程"
	# 清除复制按钮继承的信号，两个按钮只提交各自选项。
	for link: Dictionary in skip.pressed.get_connections(): skip.pressed.disconnect(link["callable"])
	skip.pressed.connect(_send.bind(1))
	buttons.append(skip)
	continue_button = visual.get_node("LeaveButton") as Button
	continue_button.mouse_filter = Control.MOUSE_FILTER_STOP
	continue_button.pressed.connect(_send.bind(2))
	status = Label.new()
	status.position = Vector2(60, 90)
	status.add_theme_font_size_override("font_size", 24)
	visual.add_child(status)
	_setup_exit()
	resized.connect(_fit)
	_fit()
	session.public_event_changed.connect(refresh)
	if not Engine.is_editor_hint(): AudioController.play_bg_music("event")
	refresh(session.public_event_snapshot)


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
	var resolved: bool = int(data["choice"]) >= 0
	description.text = config.title + "\n" + config.description
	if resolved: description.text = "全队每人获得%d金币。" % config.gold_reward if data["choice"] == 0 else "全队选择离开，继续旅程。"
	var lines: PackedStringArray = []
	for id: int in session.state.players:
		var choice: int = int(data["votes"].get(id, -1))
		var text: String = "未选择" if choice < 0 else ("取走金币" if choice == 0 else "直接离开")
		if resolved: text = "已确认" if data["ack"].has(id) else "等待确认"
		lines.append(str(session.state.players[id]["name"]) + "：" + text)
	status.text = ("全员确认后返回地图\n" if resolved else "全队必须选择相同选项，可改选\n") + "  ".join(lines)
	for button: Button in buttons: button.visible = not resolved
	continue_button.visible = resolved
	continue_button.text = "确认并继续"
	continue_button.disabled = data["ack"].has(session.local_peer_id())
