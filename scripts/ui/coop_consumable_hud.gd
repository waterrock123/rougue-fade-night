## 复用原 ConsumableContainer/StatusUI；数据只来自本机 peer 的权威快照。
class_name CoopConsumableHUD
extends VBoxContainer

signal requested(slot: int, revision: int)
signal aim_requested(slot: int, revision: int, pressed: bool)

const STATUS_SCENE: PackedScene = preload("res://scenes/ui/status_ui.tscn")
var blocked: bool = true
var relic_catalog: Dictionary = {}
var status_catalog: Dictionary = {}
var icon_catalog: Dictionary = {}
var revision: int = -1
var active: bool = false
var rows: Array[Dictionary] = []
var item_views: Dictionary = {}
var status_views: Dictionary = {}
var status_signatures: Dictionary = {}
var items: HBoxContainer
var statuses: HBoxContainer
var hint: Label


func _ready() -> void:
	items = HBoxContainer.new()
	add_child(items)
	hint = Label.new()
	hint.text = "未装备消耗品"
	hint.add_theme_font_size_override("font_size", 14)
	add_child(hint)
	statuses = HBoxContainer.new()
	add_child(statuses)


func bind_catalog(relics: Dictionary, status_data: Dictionary = {}, icons: Dictionary = {}) -> void:
	if relic_catalog == relics and status_catalog == status_data and icon_catalog == icons: return
	if relic_catalog != relics: _clear_items()
	relic_catalog = relics.duplicate()
	status_catalog = status_data.duplicate()
	icon_catalog = icons.duplicate()


func refresh(data: Dictionary) -> void:
	if not CoopConsumableRuntime.valid_snapshot(data): return
	revision = int(data.get("revision", -1))
	active = bool(data.get("active", false))
	rows.clear()
	for row: Dictionary in data.get("slots", []): rows.append(row)
	var present: Array[int] = []
	for row: Dictionary in rows:
		var slot: int = int(row.get("slot", -1))
		present.append(slot)
		_refresh_item(slot, row)
	for slot: int in item_views.keys():
		if present.has(slot): continue
		(item_views[slot]["button"] as Button).queue_free()
		item_views.erase(slot)
	hint.text = "未装备消耗品" if rows.is_empty() else "消耗品 · " + InputBindingDisplay.action_text(&"use_consumable")
	_refresh_statuses(data.get("statuses", []))


func _refresh_item(slot: int, row: Dictionary) -> void:
	var id: String = str(row.get("id", ""))
	if not item_views.has(slot): item_views[slot] = _make_item(slot)
	var entry: Dictionary = item_views[slot]
	var view: ConsumableContainer = entry["view"] as ConsumableContainer
	var source: Relic = relic_catalog.get(id) as Relic
	var signature: String = "%s:%s" % [id, row.get("upgraded", false)]
	if str(entry.get("signature", "")) != signature:
		var relic: Relic = source.duplicate(true) as Relic if source != null else null
		if relic != null and bool(row.get("upgraded", false)): relic.leveltip = Relic.LevelTip.LEVELUP
		view.set_relic(relic)
		entry["signature"] = signature
	view.set_cooldown_remaining(float(row.get("cooldown", 0.0)))
	var reason: String = str(row.get("unsupported", ""))
	var button: Button = entry["button"] as Button
	button.disabled = blocked or not active or source == null or not reason.is_empty() or float(row.get("cooldown", 0.0)) > 0.0
	button.tooltip_text = "本轮不支持：" + reason if not reason.is_empty() else ("" if source != null else "未注册物品：" + id)
	# 原容器接收悬停以创建RelicToolTip；未处理的点击继续冒泡到父按钮。
	view.mouse_filter = Control.MOUSE_FILTER_PASS


## 原单人容器没有独立场景，按其命名约定装配节点，继续使用原显示脚本。
func _make_item(slot: int) -> Dictionary:
	var button: Button = Button.new()
	button.custom_minimum_size = Vector2(80, 80)
	button.focus_mode = Control.FOCUS_NONE
	items.add_child(button)
	button.pressed.connect(func() -> void: _request(slot))
	button.button_down.connect(func() -> void:
		if aim_effect(slot) != null: aim_requested.emit(slot, revision, true))
	button.button_up.connect(func() -> void:
		if aim_effect(slot) != null: aim_requested.emit(slot, revision, false))
	var view: ConsumableContainer = ConsumableContainer.new()
	var panel: PanelContainer = PanelContainer.new()
	panel.name = "PanelContainer"
	view.add_child(panel)
	var icon: TextureRect = TextureRect.new()
	icon.name = "ConsumableTextureRect"
	icon.custom_minimum_size = Vector2(56, 56)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	panel.add_child(icon)
	button.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return {"button": button, "view": view}


func _request(slot: int) -> void:
	if blocked or not active or revision < 0: return
	if aim_effect(slot) != null: return
	for row: Dictionary in rows:
		if int(row.get("slot", -1)) != slot: continue
		if not str(row.get("unsupported", "")).is_empty() or float(row.get("cooldown", 0.0)) > 0.0: return
		requested.emit(slot, revision)
		return


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or blocked or event.is_echo(): return
	if not InputMap.has_action(&"use_consumable"): return
	if event.is_action_pressed(&"use_consumable") and not rows.is_empty():
		if aim_effect(int(rows.front().get("slot", -1))) != null: return
		_request(int(rows.front().get("slot", -1)))
		get_viewport().set_input_as_handled()


func aim_effect(slot: int) -> UseSpawnManifestEffect:
	for row: Dictionary in rows:
		if int(row["slot"]) != slot: continue
		var relic: Relic = relic_catalog.get(row["id"]) as Relic
		if relic == null: return null
		for effect: RelicEffect in relic.effects:
			if effect is UseSpawnManifestEffect and effect.has_aim_preview(): return effect
	return null


func _refresh_statuses(data: Array) -> void:
	var present: Array[String] = []
	for row: Dictionary in data:
		var id: String = str(row.get("id", ""))
		present.append(id)
		var view: StatusUI = status_views.get(id) as StatusUI
		if view == null:
			view = _make_status_view()
			status_views[id] = view
		_refresh_status_row(view, row)
	for id: String in status_views.keys():
		if present.has(id): continue
		(status_views[id] as Control).queue_free()
		status_views.erase(id)
		status_signatures.erase(id)


func _make_status_view() -> StatusUI:
	var view: StatusUI = STATUS_SCENE.instantiate() as StatusUI
	statuses.add_child(view)
	style_status(view)
	var fallback: Label = Label.new()
	fallback.name = "UnknownName"
	fallback.add_theme_font_size_override("font_size", 12)
	view.add_child(fallback)
	var data: StatusData = StatusData.new()
	view.setup(StatusInstance.new(data, null, null))
	return view


## 每个ID只创建一次展示实例；静态签名不变时只更新层数与剩余时间。
func _refresh_status_row(view: StatusUI, row: Dictionary) -> void:
	var id: String = row["id"]
	var source: StatusData = status_catalog.get(id) as StatusData
	var icon: Texture2D = icon_catalog.get(row["icon"]) as Texture2D
	if icon == null and source != null: icon = source.icon
	var signature: Array = [row["name"], row["desc"], row["icon"], icon.get_instance_id() if icon != null else 0]
	var instance: StatusInstance = view.status_instance
	instance.stacks = int(row["stacks"])
	instance.remaining_duration = float(row["duration"])
	if status_signatures.get(id, []) != signature:
		var data: StatusData = instance.status_data
		data.id = StringName(id)
		data.status_name = row["name"]
		data.desc = row["desc"]
		data.icon = icon
		view.status_icon.texture = icon
		var fallback: Label = view.get_node("UnknownName") as Label
		fallback.visible = icon == null
		fallback.text = data.status_name
		view.setup(instance)
		status_signatures[id] = signature
	else:
		view._refresh_display()


static func style_status(view: StatusUI) -> void:
	view.status_icon.custom_minimum_size = Vector2(28, 28)
	view.status_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.status_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	for label: Label in [view.stack_label, view.duration_label]:
		label.label_settings = null
		label.add_theme_font_size_override("font_size", 12)
	view.stack_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _clear_items() -> void:
	for entry: Dictionary in item_views.values(): (entry["button"] as Control).queue_free()
	item_views.clear()
