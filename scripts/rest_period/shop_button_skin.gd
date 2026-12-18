class_name ShopButtonSkin
extends RefCounted

enum Icon { DEBUG, MAP, BAG, PAUSE, LEAVE, FREEZE, REFRESH }

const ICON_ATLAS_PATH := "res://assets/商人立绘/shop_controls.svg"
const STYLE_STATES: Array[StringName] = [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]
const COLOR_STATES: Array[StringName] = [&"font_color", &"font_hover_color", &"font_hover_pressed_color", &"font_pressed_color", &"font_focus_color", &"font_disabled_color", &"icon_normal_color", &"icon_hover_color", &"icon_pressed_color", &"icon_focus_color", &"icon_disabled_color"]
const ACTIVE_META := &"shop_button_skin"
const FROZEN_META := &"shop_freeze_appearance"


static func apply(button: Button, glyph: Icon, iced: bool = false) -> void:
	if button == null:
		return
	if not button.has_meta(ACTIVE_META):
		button.set_meta(ACTIVE_META, true)
		var icon := AtlasTexture.new()
		icon.atlas = load(ICON_ATLAS_PATH) as Texture2D
		icon.region = Rect2(glyph * 32, 0, 32, 32)
		icon.filter_clip = true
		button.icon = icon
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 27)
		button.add_theme_constant_override("h_separation", 8)
	var finish: int = 1 if glyph == Icon.LEAVE else (2 if iced else 0)
	_set_palette(button, finish, glyph == Icon.FREEZE)


static func restore(button: Button) -> void:
	if button == null or not button.has_meta(ACTIVE_META):
		return
	button.remove_meta(ACTIVE_META)
	button.icon = null
	button.expand_icon = false
	button.remove_theme_constant_override("icon_max_width")
	button.remove_theme_constant_override("h_separation")
	for key in STYLE_STATES:
		button.remove_theme_stylebox_override(key)
	for key in COLOR_STATES:
		button.remove_theme_color_override(key)


static func set_freeze_state(button: Button, frozen: bool) -> void:
	button.text = "解冻" if frozen else "冻结"
	if button.has_meta(FROZEN_META) and button.get_meta(FROZEN_META) == frozen:
		return
	button.set_meta(FROZEN_META, frozen)
	apply(button, Icon.FREEZE, frozen)


static func _set_palette(button: Button, finish: int, cold_icon: bool) -> void:
	var body: Color = [Color("#35251b"), Color("#d7a557"), Color("#2b3a47")][finish]
	var edge: Color = [Color("#be8e59"), Color("#ffe0a2"), Color("#a7d2e6")][finish]
	var text_color: Color = [Color("#f8e0c4"), Color("#29190c"), Color("#ebf8ff")][finish]
	var icon_color: Color = [Color("#e5b477"), Color("#62401e"), Color("#bce6f7")][finish]
	if cold_icon:
		icon_color = Color("#bce6f7")
	button.add_theme_stylebox_override("normal", _box(body, edge))
	button.add_theme_stylebox_override("hover", _box(body.lightened(0.12), edge.lightened(0.20)))
	button.add_theme_stylebox_override("pressed", _box(body.darkened(0.17), edge))
	button.add_theme_stylebox_override("hover_pressed", _box(body.darkened(0.08), edge))
	button.add_theme_stylebox_override("disabled", _box(Color("#302922"), Color("#735b43")))
	var focus_box := _box(Color.TRANSPARENT, edge.lightened(0.30))
	focus_box.draw_center = false
	focus_box.shadow_size = 0
	button.add_theme_stylebox_override("focus", focus_box)
	for key in COLOR_STATES:
		var color := icon_color if String(key).begins_with("icon") else text_color
		button.add_theme_color_override(key, Color("#b5a395") if String(key).contains("disabled") else color)


static func _box(body: Color, edge: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = body
	box.border_color = edge
	box.set_border_width_all(2)
	box.set_corner_radius_all(5)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	box.shadow_color = Color("#1f130f99")
	box.shadow_size = 2
	box.shadow_offset = Vector2(0, 2)
	return box
