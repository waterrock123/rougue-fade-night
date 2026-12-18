@tool
extends RefCounted

const GOLD_KEY := &"wallet_balance"


# 首次绑定只记录余额，避免重复刷新或初始化时弹出伪收入。
static func update_wallet(label: Label, gold: int, bound: bool) -> void:
	label.text = str(gold)
	var previous := int(label.get_meta(GOLD_KEY, gold))
	if not bound:
		label.remove_meta(GOLD_KEY)
		return
	label.set_meta(GOLD_KEY, gold)
	if previous == gold or not label.is_visible_in_tree():
		return
	var delta := gold - previous
	var popup := Label.new()
	popup.name = "GoldChange"
	_replace_overlay(label, popup)
	popup.text = "%+d" % delta
	popup.add_theme_font_size_override("font_size", 23)
	popup.add_theme_color_override("font_color", Color("b6ef94") if delta > 0 else Color("ffab91"))
	popup.add_theme_color_override("font_outline_color", Color("352016"))
	popup.add_theme_constant_override("outline_size", 6)
	popup.position = Vector2(roundf((label.size.x - popup.get_minimum_size().x) / 2.0), -28)
	var tween := popup.create_tween().set_parallel()
	tween.tween_property(popup, "position:y", -55.0, 0.75).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(popup, "modulate:a", 0.0, 0.3).set_delay(0.45)
	tween.chain().tween_callback(popup.queue_free)


static func flash(slot: Control, upgraded := false) -> void:
	if not slot.is_visible_in_tree():
		return
	var rim := Panel.new()
	rim.name = "ItemActionFlash"
	_replace_overlay(slot, rim)
	rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.border_color = Color("ffbf43") if upgraded else Color("81b760")
	style.bg_color = Color(style.border_color, 0.23)
	style.set_border_width_all(4 if upgraded else 3)
	style.set_corner_radius_all(6)
	rim.add_theme_stylebox_override("panel", style)
	var tween := rim.create_tween()
	if upgraded:
		tween.tween_property(rim, "modulate:a", 0.45, 0.15)
		tween.tween_property(rim, "modulate:a", 1.0, 0.15)
	tween.tween_property(rim, "modulate:a", 0.0, 0.48)
	tween.tween_callback(rim.queue_free)


# 只动画独立覆盖层，不改变格子布局、拖放命中和原有颜色。
static func _replace_overlay(parent: Control, overlay: Control) -> void:
	var old := parent.get_node_or_null(NodePath(overlay.name))
	if old != null:
		parent.remove_child(old)
		old.queue_free()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 2
	parent.add_child(overlay)
