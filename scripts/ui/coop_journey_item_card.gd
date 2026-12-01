## 仅展示已在本地资源库登记的装备，悬停继续使用原 RelicToolTip。
class_name CoopJourneyItemCard
extends Button

signal item_dropped(source: Dictionary, location: String, index: int)
var drag_context: Dictionary = {}
var editable: bool = false

var relic: Relic
var row: Dictionary
var caption: String = ""
var selected: bool = false


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	if has_node("SlotBackground"):
		_setup_native_slot()
		return
	var column: VBoxContainer = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 6
	column.offset_right = -6
	column.offset_top = 6
	var icon: TextureRect = TextureRect.new()
	icon.texture = relic.icon if relic != null else null
	icon.custom_minimum_size = Vector2(40, 40)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(icon)
	var label: Label = Label.new()
	label.text = relic.relic_name if relic != null else ("锁定格" if row.get("locked", false) else "空格")
	if relic == null and not str(row.get("id", "")).is_empty(): label.text = "未登记装备"
	label.add_theme_font_size_override("font_size", 15)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(label)
	var footer: Label = Label.new()
	footer.text = caption
	footer.add_theme_font_size_override("font_size", 14)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(footer)
	tooltip_text = " " if relic != null else ""
	modulate = Color(1.0, 0.84, 0.45) if selected else Color.WHITE


func _make_custom_tooltip(_text: String) -> Object:
	if relic == null: return null
	var panel: RelicToolTip = FloatText.RELIC_TOOL_TIP_PANEL.instantiate() as RelicToolTip
	panel.set_tool_tip(relic)
	return panel


func _setup_native_slot() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var background: ColorRect = get_node("SlotBackground") as ColorRect
	var locked: bool = row.get("locked", false)
	background.color = Color(0.24, 0.24, 0.26, 0.72) if locked else Color(0.674, 0.423, 0.271, 1.0)
	if relic != null: background.color = Color(0.402, 0.547, 0.371, 0.8)
	var disabled_icon: Control = get_node_or_null("SlotBackground/DisableIcon") as Control
	if disabled_icon != null: disabled_icon.visible = locked
	var icon: TextureRect = TextureRect.new()
	icon.texture = relic.icon if relic != null else null
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_node("SlotBackground/CenterContainer").add_child(icon)
	tooltip_text = " " if relic != null else ""
	modulate = Color(1.0, 0.84, 0.45) if selected else Color.WHITE


func _get_drag_data(_position: Vector2) -> Variant:
	if not editable or relic == null or drag_context.is_empty(): return null
	var icon: TextureRect = TextureRect.new()
	icon.texture = relic.icon
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	set_drag_preview(icon)
	var payload: Dictionary = drag_context.duplicate()
	payload["kind"] = "coop_item"
	return payload


func _can_drop_data(_position: Vector2, payload: Variant) -> bool:
	if not editable or not payload is Dictionary or drag_context.is_empty(): return false
	if payload.get("kind") != "coop_item" or payload.get("owner") != drag_context["owner"] or payload.get("version") != drag_context["version"]: return false
	if payload.get("location") not in ["inventory", "equipment"] or not payload.get("index") is int: return false
	return not (drag_context["location"] == "inventory" and row.get("locked", false))


func _drop_data(position: Vector2, payload: Variant) -> void:
	if _can_drop_data(position, payload): item_dropped.emit(payload, drag_context["location"], drag_context["index"])
