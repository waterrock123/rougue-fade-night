class_name RelicWarehousePanel
extends Control

signal closed

const SLOT_SCENE: PackedScene = preload("res://scenes/hub/relic_warehouse_slot.tscn")

enum SortMode {
	RECOVERY_ORDER,
	LEVEL_ASCENDING,
	LEVEL_DESCENDING,
	NAME,
	TAG,
}

@onready var slot_grid: GridContainer = %SlotGrid
@onready var equipment_detail: PictorialEquipmentBookDetail = %EquipmentDetail
@onready var empty_detail_label: Label = %EmptyDetailLabel
@onready var risk_panel: PanelContainer = %RiskPanel
@onready var risk_label: RichTextLabel = %RiskLabel
@onready var sale_price: Label = %SalePrice
@onready var carry_button: Button = %CarryButton
@onready var clear_button: Button = %ClearButton
@onready var discard_button: Button = %DiscardButton
@onready var close_button: Button = %CloseButton
@onready var capacity_label: Label = %CapacityLabel
@onready var sort_option: OptionButton = %SortOption
@onready var lock_button: Button = %LockButton

var slots_by_entry_id: Dictionary[String, Button] = {}
var selected_entry_id: String = ""
var pending_discard_entry_id: String = ""
var discard_dialog: ConfirmationDialog
var sort_mode: SortMode = SortMode.RECOVERY_ORDER
var relics_by_entry_id: Dictionary = {}
var carry_risk_style: StyleBoxFlat
var stable_carry_style: StyleBoxFlat


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	carry_risk_style = risk_panel.get_theme_stylebox("panel") as StyleBoxFlat
	stable_carry_style = carry_risk_style.duplicate() as StyleBoxFlat
	stable_carry_style.bg_color = Color("#e7ebd7")
	stable_carry_style.border_color = Color("#758360")
	carry_button.pressed.connect(_on_carry_pressed)
	clear_button.pressed.connect(_on_clear_pressed)
	discard_button.pressed.connect(_on_discard_pressed)
	lock_button.pressed.connect(_on_lock_pressed)
	close_button.pressed.connect(_close)
	_setup_sort_options()
	sort_option.item_selected.connect(_on_sort_selected)
	ProfileManager.relic_warehouse_changed.connect(_refresh)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		_close()


func _refresh() -> void:
	var carried_id: String = ProfileManager.get_selected_warehouse_entry_id()
	var entries: Array[Dictionary] = ProfileManager.get_warehouse_entries()
	var capacity: int = ProfileManager.get_relic_warehouse_capacity()
	relics_by_entry_id.clear()
	slots_by_entry_id.clear()
	for child in slot_grid.get_children():
		slot_grid.remove_child(child)
		child.queue_free()
	entries.sort_custom(_compare_entries)
	capacity_label.text = "容量 · %d / %d" % [entries.size(), capacity]
	var first_id := ""
	for entry: Dictionary in entries:
		var entry_id: String = str(entry.get("entry_id", ""))
		var relic := _get_relic_from_entry(entry)
		if relic == null:
			continue
		if first_id.is_empty():
			first_id = entry_id
		_add_equipment_slot(entry_id, relic, bool(entry.get("locked", false)), entry_id == carried_id)
	# Capacity belongs to the profile: the base warehouse shows eight cells, the upgrade shows sixteen.
	for index in range(slots_by_entry_id.size(), capacity):
		var empty_slot := SLOT_SCENE.instantiate() as Button
		empty_slot.disabled = true
		slot_grid.add_child(empty_slot)
	if not slots_by_entry_id.has(selected_entry_id):
		selected_entry_id = carried_id if slots_by_entry_id.has(carried_id) else first_id
	_select_entry(selected_entry_id)


func _add_equipment_slot(entry_id: String, relic: Relic, locked: bool, carried: bool) -> void:
	var slot := SLOT_SCENE.instantiate() as Button
	var icon := slot.get_node("Content/Icon") as TextureRect
	var item_name := slot.get_node("Content/ItemName") as Label
	var metadata := slot.get_node("Content/Metadata") as Label
	icon.texture = relic.icon
	item_name.text = relic.relic_name
	metadata.text = "Lv.%d" % relic.level
	if locked:
		metadata.text += " · 锁定"
	if carried:
		metadata.text += " · 已携带"
	slot.tooltip_text = "%s\n%s" % [relic.relic_name, metadata.text]
	slot_grid.add_child(slot)
	slots_by_entry_id[entry_id] = slot
	slot.pressed.connect(_select_entry.bind(entry_id))


func _select_entry(entry_id: String) -> void:
	selected_entry_id = entry_id
	for id: String in slots_by_entry_id:
		slots_by_entry_id[id].set_pressed_no_signal(id == entry_id)
	_show_relic(relics_by_entry_id.get(entry_id) as Relic)


func _show_relic(relic: Relic) -> void:
	var has_relic: bool = relic != null
	var is_locked: bool = has_relic and ProfileManager.is_warehouse_entry_locked(selected_entry_id)
	var carried_id: String = ProfileManager.get_selected_warehouse_entry_id()
	var is_carried := has_relic and selected_entry_id == carried_id
	carry_button.disabled = not has_relic or is_carried
	discard_button.disabled = not has_relic or is_locked
	lock_button.disabled = not has_relic
	lock_button.text = "解除锁定" if is_locked else "锁定装备"
	clear_button.disabled = carried_id.is_empty()
	empty_detail_label.visible = not has_relic
	risk_panel.visible = has_relic
	equipment_detail.setup(relic)
	sale_price.text = "装备详情 · 售价 %d 金币" % relic.get_effective_sell_price() if has_relic else "装备详情"
	if not has_relic:
		return
	_refresh_risk(relic, is_carried, is_locked)


func _refresh_risk(relic: Relic, is_carried: bool, is_locked: bool) -> void:
	var percent := roundi(ProfileManager.get_carry_penalty_rate(relic) * 100.0)
	risk_panel.add_theme_stylebox_override("panel", carry_risk_style if percent > 0 else stable_carry_style)
	risk_label.add_theme_color_override("default_color", Color("#713e29") if percent > 0 else Color("#354a31"))
	var state := "已放入大厅背包，下一次新冒险开始时转入局内背包。" if is_carried else "可选择携带到下一次新冒险。"
	if is_locked:
		state += " 装备已锁定，不可丢弃，也不会被剧情或自动消耗选中。"
	if percent > 0:
		risk_label.text = "[b]荒域阻力 · %d%%[/b]\n%s\n进入新冒险后，最大生命与最大能量各降低 %d%%，持续整局。途中出售或丢弃不会解除。" % [percent, state, percent]
	else:
		risk_label.text = "[b]稳定携带[/b]\n%s\n新冒险携带这件装备不会产生荒域阻力。" % state


func _on_carry_pressed() -> void:
	if selected_entry_id.is_empty():
		return
	ProfileManager.select_warehouse_entry(selected_entry_id)


func _on_clear_pressed() -> void:
	ProfileManager.select_warehouse_entry("")


func _on_lock_pressed() -> void:
	if selected_entry_id.is_empty():
		return
	var next_locked: bool = not ProfileManager.is_warehouse_entry_locked(selected_entry_id)
	ProfileManager.set_warehouse_entry_locked(selected_entry_id, next_locked)


func _on_discard_pressed() -> void:
	if selected_entry_id.is_empty() or ProfileManager.is_warehouse_entry_locked(selected_entry_id):
		return
	var relic: Relic = ProfileManager.get_warehouse_relic(selected_entry_id)
	if relic == null:
		return
	pending_discard_entry_id = selected_entry_id
	if discard_dialog == null:
		discard_dialog = ConfirmationDialog.new()
		discard_dialog.title = "丢弃仓库装备"
		discard_dialog.ok_button_text = "确认丢弃"
		discard_dialog.cancel_button_text = "保留装备"
		discard_dialog.exclusive = true
		discard_dialog.theme = theme
		add_child(discard_dialog)
		discard_dialog.confirmed.connect(_confirm_discard)
	discard_dialog.dialog_text = "确定永久丢弃“%s”吗？此操作无法撤销。" % relic.relic_name
	discard_dialog.popup_centered(Vector2i(520, 210))
	discard_dialog.get_cancel_button().grab_focus()


func _confirm_discard() -> void:
	if pending_discard_entry_id.is_empty():
		return
	ProfileManager.discard_warehouse_entry(pending_discard_entry_id)
	pending_discard_entry_id = ""


func _setup_sort_options() -> void:
	sort_option.clear()
	sort_option.add_item("获取顺序", SortMode.RECOVERY_ORDER)
	sort_option.add_item("等阶：低到高", SortMode.LEVEL_ASCENDING)
	sort_option.add_item("等阶：高到低", SortMode.LEVEL_DESCENDING)
	sort_option.add_item("名称", SortMode.NAME)
	sort_option.add_item("标签", SortMode.TAG)
	sort_option.select(0)


func _on_sort_selected(index: int) -> void:
	sort_mode = sort_option.get_item_id(index) as SortMode
	_refresh()


func _compare_entries(left: Dictionary, right: Dictionary) -> bool:
	var left_relic: Relic = _get_relic_from_entry(left)
	var right_relic: Relic = _get_relic_from_entry(right)
	if left_relic == null:
		return false
	if right_relic == null:
		return true
	match sort_mode:
		SortMode.LEVEL_ASCENDING:
			if left_relic.level != right_relic.level:
				return left_relic.level < right_relic.level
		SortMode.LEVEL_DESCENDING:
			if left_relic.level != right_relic.level:
				return left_relic.level > right_relic.level
		SortMode.NAME:
			return left_relic.relic_name.naturalnocasecmp_to(right_relic.relic_name) < 0
		SortMode.TAG:
			var left_tags: String = _get_tag_sort_key(left_relic)
			var right_tags: String = _get_tag_sort_key(right_relic)
			if left_tags != right_tags:
				return left_tags.naturalnocasecmp_to(right_tags) < 0
		_:
			return int(left.get("recovered_at", 0)) < int(right.get("recovered_at", 0))
	return left_relic.relic_name.naturalnocasecmp_to(right_relic.relic_name) < 0


func _get_relic_from_entry(entry: Dictionary) -> Relic:
	var entry_id: String = str(entry.get("entry_id", ""))
	var relic: Relic = relics_by_entry_id.get(entry_id) as Relic
	if relic == null:
		relic = ProfileManager.get_warehouse_relic(entry_id)
		if relic != null:
			relics_by_entry_id[entry_id] = relic
	return relic


func _get_tag_sort_key(relic: Relic) -> String:
	var tag_names: Array[String] = []
	for tag: RelicTag in relic.tags:
		if tag != null and not tag.tag_name.is_empty():
			tag_names.append(tag.tag_name)
	tag_names.sort()
	# 无标签装备排在有标签装备之后。
	return "~" if tag_names.is_empty() else "|".join(tag_names)


func _close() -> void:
	closed.emit()
	queue_free()
