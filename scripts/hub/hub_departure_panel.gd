class_name HubDeparturePanel
extends Window

signal confirmed
signal canceled
signal continue_requested

const JOURNAL_COMMANDS := preload("res://scenes/ui/parchment_command_theme.tres")

@onready var continue_button: Button = %Continue
@onready var cancel_button: Button = %Cancel
@onready var token_count_label: Label = %CountLabel
@onready var token_list: VBoxContainer = %TokenList
@onready var character_name_label: Label = %CharacterName
@onready var character_description: Label = %CharacterDescription
@onready var stats_section: VBoxContainer = %Stats
@onready var primary_grid: GridContainer = %PrimaryGrid
@onready var save_banner: PanelContainer = %SaveBanner
@onready var carried_relic_label: RichTextLabel = %CarriedRelicLabel

var token_buttons: Dictionary = {}
var updating_token_selection: bool = false


func _ready() -> void:
	for row: Control in primary_grid.get_children():
		TravelerPackStyle.apply_attribute_cell(row)
	(%Start as Button).pressed.connect(_start_adventure)
	continue_button.pressed.connect(_continue_adventure)
	cancel_button.pressed.connect(_cancel)
	(%Close as Button).pressed.connect(_cancel)
	close_requested.connect(_cancel)
	if not ProfileManager.equipped_tokens_changed.is_connected(_on_equipped_tokens_changed):
		ProfileManager.equipped_tokens_changed.connect(_on_equipped_tokens_changed)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel") and not event.is_echo():
		set_input_as_handled()
		_cancel()


func _cancel() -> void:
	hide()
	canceled.emit()


func _start_adventure() -> void:
	hide()
	confirmed.emit()


func _continue_adventure() -> void:
	if SaveManager.has_continue_save():
		hide()
		continue_requested.emit()


## 出发面板只负责展示与确认，创建 Run 的职责保留在大厅总控中。
func show_character(character: Character) -> void:
	var has_save := SaveManager.has_continue_save()
	continue_button.visible = has_save
	save_banner.visible = has_save
	character_name_label.text = character.character_name
	character_description.text = character.description
	_update_character_stats(character)
	_rebuild_token_list()
	_update_carried_relic_preview()
	popup_centered(Vector2i(940, 680))
	# 默认聚焦取消，避免开启入口的同一次按键被误当作出发确认。
	cancel_button.grab_focus()


func _update_carried_relic_preview() -> void:
	var relic: Relic = ProfileManager.get_selected_warehouse_relic()
	if relic == null:
		carried_relic_label.text = "[b]大厅背包[/b]：未携带仓库装备"
		return
	var rate: float = ProfileManager.get_carry_penalty_rate(relic)
	if rate <= 0.0:
		carried_relic_label.text = "[color=#37553c][b]大厅背包：%s　Lv.%d[/b][/color]\n稳定携带：不会产生荒域阻力。仅开始新冒险时转入背包；继续冒险不会消耗。" % [relic.relic_name, relic.level]
		return
	var percent: int = roundi(rate * 100.0)
	var risk_color: String = "#992e23" if rate >= 0.20 else "#85481e"
	carried_relic_label.text = "[color=%s][b]大厅背包：%s　Lv.%d　荒域阻力 %d%%[/b][/color]\n新冒险最大生命与最大能量降低 %d%%，持续整局且无法通过丢弃装备解除。继续冒险不会消耗该装备。" % [risk_color, relic.relic_name, relic.level, percent, percent]


## 出发预览展示角色初始属性，信物的具体增益单独列在右侧。
func _update_character_stats(character: Character) -> void:
	var stats: StatsData = character.start_stats
	stats_section.visible = stats != null
	for row: AttributeUI in primary_grid.get_children():
		row.show_base_stats(stats)


## 信物从局外档案读取，玩家的勾选会立即保存，方便下次出发沿用同一套构筑。
func _rebuild_token_list() -> void:
	if token_list == null:
		return
	updating_token_selection = true
	token_buttons.clear()
	for child: Node in token_list.get_children():
		token_list.remove_child(child)
		child.queue_free()

	var tokens: Array[ProfileModifierData] = ProfileManager.get_equippable_tokens()
	var equipped_ids: Array[StringName] = ProfileManager.get_equipped_token_ids()
	if tokens.is_empty():
		var empty_label := Label.new()
		empty_label.text = "尚未获得可携带的 NPC 信物。完成大厅剧情事件后，它们会收录在这里。"
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_label.add_theme_font_size_override("font_size", 18)
		token_list.add_child(empty_label)
	else:
		for token_data: ProfileModifierData in tokens:
			var check_button := _create_token_card(token_data)
			check_button.button_pressed = equipped_ids.has(token_data.modifier_id)
			token_list.add_child(check_button)
			token_buttons[token_data.modifier_id] = check_button
			check_button.toggled.connect(_on_token_toggled.bind(token_data.modifier_id))
	updating_token_selection = false
	_refresh_token_selection_state()


func _create_token_card(token_data: ProfileModifierData) -> CheckButton:
	var card := CheckButton.new()
	card.text = "%s\n%s" % [token_data.display_name, token_data.description]
	card.custom_minimum_size = Vector2(0.0, 70.0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.theme = JOURNAL_COMMANDS
	var hover := _token_card_frame(TravelerPackStyle.PAPER, TravelerPackStyle.ACCENT)
	var selected := _token_card_frame(TravelerPackStyle.SELECTED, TravelerPackStyle.ACCENT)
	card.add_theme_stylebox_override("normal", _token_card_frame(TravelerPackStyle.OCCUPIED, TravelerPackStyle.EDGE))
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", selected)
	card.add_theme_stylebox_override("hover_pressed", selected)
	card.add_theme_stylebox_override("disabled", _token_card_frame(TravelerPackStyle.WELL, TravelerPackStyle.EDGE))
	card.add_theme_stylebox_override("focus", JOURNAL_COMMANDS.get_stylebox("focus", "Button"))
	return card


func _token_card_frame(fill: Color, border: Color) -> StyleBoxFlat:
	var box := TravelerPackStyle.frame(fill, border).duplicate() as StyleBoxFlat
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	return box


func _on_token_toggled(_pressed: bool, _modifier_id: StringName) -> void:
	if updating_token_selection:
		return
	var selected_ids: Array[StringName] = []
	for raw_id: Variant in token_buttons.keys():
		var modifier_id: StringName = StringName(raw_id)
		var check_button: CheckButton = token_buttons[raw_id] as CheckButton
		if check_button != null and check_button.button_pressed:
			selected_ids.append(modifier_id)
	ProfileManager.set_equipped_token_ids(selected_ids)


## 选满三件后仅禁用未勾选项，仍允许玩家取消已携带的信物。
func _refresh_token_selection_state() -> void:
	var selected_count: int = 0
	for raw_id: Variant in token_buttons.keys():
		var check_button: CheckButton = token_buttons[raw_id] as CheckButton
		if check_button != null and check_button.button_pressed:
			selected_count += 1
	if token_count_label != null:
		token_count_label.text = "已携带：%d / %d" % [selected_count, ProfileManager.MAX_EQUIPPED_TOKENS]
	for raw_id: Variant in token_buttons.keys():
		var check_button: CheckButton = token_buttons[raw_id] as CheckButton
		if check_button != null:
			check_button.disabled = not check_button.button_pressed and selected_count >= ProfileManager.MAX_EQUIPPED_TOKENS


func _on_equipped_tokens_changed(_token_ids: Array[StringName]) -> void:
	_refresh_token_selection_state()
