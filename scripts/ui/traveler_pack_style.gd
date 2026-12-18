class_name TravelerPackStyle
extends RefCounted

const PAPER := Color("#faf3df")
const INK := Color("#28372b")
const MUTED := Color("#59654f")
const ACCENT := Color("#547149")
const EDGE := Color("#a99d7d")
const WELL := Color("#e4dbc4")
const OCCUPIED := Color("#f3ead3")
const SELECTED := Color("#dce7cd")
const LOCKED := Color("#c7bea8")
const SLOT_SIDE := 88.0
const ART_SIDE := 96.0
const CARRIED_SKILL_SIZE := Vector2(94, 94)
const RESERVE_SKILL_SIZE := Vector2(118, 118)
const SIDE_ROW_MIN_SLOTS := 4

static var frames: Dictionary[String, StyleBoxFlat] = {}


static func frame(fill: Color, border: Color, accent_width: int = 1) -> StyleBoxFlat:
	var key := "%s:%s:%d" % [fill.to_html(), border.to_html(), accent_width]
	if not frames.has(key):
		var box := StyleBoxFlat.new()
		box.bg_color = fill
		box.border_color = border
		box.set_border_width_all(1)
		box.border_width_bottom = accent_width
		box.set_corner_radius_all(5)
		frames[key] = box
	return frames[key]


static func apply_item_slot(slot: Button, occupied: bool, locked: bool, selected: bool = false) -> void:
	var fill := LOCKED if locked else (OCCUPIED if occupied else WELL)
	if selected:
		fill = SELECTED
	var normal := frame(fill, ACCENT if selected else EDGE, 3 if selected else 1)
	var hover := frame(fill, ACCENT, 2)
	(slot.get_node("SlotBackground") as ColorRect).color = Color.TRANSPARENT
	slot.add_theme_stylebox_override("normal", normal)
	slot.add_theme_stylebox_override("hover", hover)
	slot.add_theme_stylebox_override("pressed", hover)
	slot.add_theme_stylebox_override("disabled", normal)


static func apply_skill_tile(panel: Control, occupied: bool, fixed: bool = false) -> void:
	var fill := SELECTED if fixed else (OCCUPIED if occupied else WELL)
	panel.add_theme_stylebox_override("panel", frame(fill, ACCENT if fixed else EDGE, 3 if fixed else 1))


static func configure_loadout_tile(panel: PanelContainer, texture: Texture2D, number: int, fixed: bool, unavailable: bool) -> void:
	panel.custom_minimum_size = CARRIED_SKILL_SIZE if number > 0 else RESERVE_SKILL_SIZE
	(panel.get_node("Tile/IconTexture") as TextureRect).texture = texture
	(panel.get_node("Tile/Number") as Label).text = str(number) if number > 0 else ""
	(panel.get_node("Tile/LockedMark") as Label).visible = unavailable
	if unavailable:
		panel.add_theme_stylebox_override("panel", frame(LOCKED, EDGE))
	else:
		apply_skill_tile(panel, texture != null, fixed)


static func visible_side_slots(available_slots: int, owned_entries: int) -> int:
	return maxi(SIDE_ROW_MIN_SLOTS, maxi(available_slots, owned_entries))


static func fit_relic(relic: Control, slot_width: float) -> void:
	relic.scale = Vector2.ONE * clampf(slot_width - 8.0, 1.0, SLOT_SIDE - 8.0) / ART_SIDE


static func apply_attributes(panel: Control) -> void:
	var frame_panel := panel.get_node("Panel") as Panel
	frame_panel.add_theme_stylebox_override("panel", frame(PAPER, EDGE))
	var body := frame_panel.get_node("MarginContainer/VBoxContainer")
	_set_text_color(body.get_node("Header/Title"), INK)
	(body.get_node("PlayerHealthBar") as Control).hide()
	(body.get_node("PackVitals") as Control).show()
	_set_text_color(body.get_node("PrimaryTitle"), ACCENT)
	_set_text_color(body.get_node("CombatTitle"), ACCENT)
	(body.get_node("Header/Accent") as ColorRect).color = ACCENT
	var line := StyleBoxLine.new()
	line.color = EDGE
	(body.get_node("Divider") as HSeparator).add_theme_stylebox_override("separator", line)
	for grid_path in ["PrimaryGrid", "CombatGrid"]:
		for row in body.get_node(grid_path).get_children():
			apply_attribute_cell(row)


static func apply_attribute_cell(row: Control) -> void:
	var cell := row.get_node("Panel") as Panel
	cell.add_theme_stylebox_override("panel", frame(OCCUPIED, Color.TRANSPARENT))
	var labels := cell.get_node("MarginContainer/HBoxContainer")
	_set_text_color(labels.get_node("NameLabel"), MUTED)
	_set_text_color(labels.get_node("DataLabel"), INK)


static func _set_text_color(label: Label, color: Color) -> void:
	label.add_theme_color_override("font_color", color)


static func update_meter(meter: ProgressBar, caption: String, current: float, maximum: float) -> void:
	var limit := maxf(maximum, 0.0)
	var amount := clampf(current, 0.0, limit)
	meter.max_value = maxf(limit, 1.0)
	meter.value = amount
	(meter.get_node("Label") as Label).text = "%s %d / %d" % [caption, int(amount), int(limit)]
