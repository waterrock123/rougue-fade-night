class_name RewardArchiveView
extends RefCounted

const INK := Color("#28352a")
const MUTED_INK := Color("#505a49")
const RUST := Color("#884633")
const PAPER := Color("#fbf7e9")
const CHIP := Color("#e8e5d3")
const EDGE := Color("#948968")
const SPELL_SCENE := preload("res://scenes/ui/spell_ui.tscn")


static func apply_attributes(panel: Control) -> void:
	var frame := panel.get_node("Panel") as Panel
	frame.add_theme_stylebox_override("panel", style(PAPER, EDGE))
	var body := frame.get_node("MarginContainer/VBoxContainer")
	for path in ["Header/Title", "PrimaryTitle", "CombatTitle"]:
		(body.get_node(path) as Label).add_theme_color_override("font_color", RUST)
	(body.get_node("Header/Accent") as ColorRect).color = RUST
	var line := StyleBoxLine.new()
	line.color = EDGE
	(body.get_node("Divider") as HSeparator).add_theme_stylebox_override("separator", line)
	var cell_style := style(CHIP, Color.TRANSPARENT)
	for path in ["PrimaryGrid", "CombatGrid"]:
		for row in body.get_node(path).get_children():
			var cell := row.get_node("Panel") as Panel
			cell.add_theme_stylebox_override("panel", cell_style)
			var values := cell.get_node("MarginContainer/HBoxContainer")
			(values.get_node("NameLabel") as Label).add_theme_color_override("font_color", MUTED_INK)
			(values.get_node("DataLabel") as Label).add_theme_color_override("font_color", INK)


static func display_skills(grid: GridContainer, entries: Array[SkillEntry]) -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	var scroll := grid.get_parent() as ScrollContainer
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.scroll_vertical = 0
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "尚未习得"
		empty.add_theme_color_override("font_color", MUTED_INK)
		empty.add_theme_font_size_override("font_size", 18)
		grid.add_child(empty)
		return
	for entry in entries:
		if entry != null and entry.skill_data != null:
			_add_skill(grid, entry)


static func _add_skill(grid: GridContainer, entry: SkillEntry) -> void:
	var chip := SPELL_SCENE.instantiate() as SpellUI
	var background := chip.get_node("Panel") as Panel
	background.add_theme_stylebox_override("panel", style(CHIP, EDGE))
	grid.add_child(chip)
	chip.setup(entry)


static func style(fill: Color, rim: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = rim
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	return box
