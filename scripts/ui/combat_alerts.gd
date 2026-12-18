@tool
extends Control

const LOW_HP := 0.25
const REPEAT_MS := 1800
var pulse: Tween
var actor: Node
var recent := {}
var notices := VBoxContainer.new()
var edges := ColorRect.new()
var finished := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	edges.mouse_filter = MOUSE_FILTER_IGNORE
	edges.hide()
	add_child(edges)
	edges.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = """
	shader_type canvas_item;
	void fragment() {
		vec2 margin = min(UV, vec2(1.0) - UV) / SCREEN_PIXEL_SIZE;
		float edge = 1.0 - smoothstep(0.0, 0.085 / SCREEN_PIXEL_SIZE.y, min(margin.x, margin.y));
		COLOR = vec4(0.87, 0.07, 0.09, edge * COLOR.a);
	}"""
	var material_fx := ShaderMaterial.new()
	material_fx.shader = shader
	edges.material = material_fx
	add_child(notices)
	notices.mouse_filter = MOUSE_FILTER_IGNORE
	notices.position = Vector2(32, 184)
	notices.add_theme_constant_override("separation", 5)


# 只在跨过阈值时启动或停止，联机每帧同步也不会重复建立 Tween。
func health(current: float, maximum: float) -> void:
	var danger := not finished and current > 0 and maximum > 0 and current < maximum * LOW_HP
	if edges.visible == danger:
		return
	edges.visible = danger
	if pulse != null:
		pulse.kill()
		pulse = null
	if danger:
		edges.modulate.a = 0.16
		pulse = edges.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		pulse.tween_property(edges, "modulate:a", 0.46, 0.65)
		pulse.tween_property(edges, "modulate:a", 0.16, 0.65)


func finish() -> void:
	finished = true
	health(0, 0)
	hide()


func notify_item(source: Node, item: Resource) -> void:
	if finished or source != actor or item == null or not is_visible_in_tree():
		return
	var key := str(item.get("id"))
	var now := Time.get_ticks_msec()
	if now < int(recent.get(key, 0)) or notices.get_child_count() >= 3:
		return
	recent[key] = now + REPEAT_MS
	var row := PanelContainer.new()
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("30251fee")
	paper.border_color = Color("e7b766")
	paper.border_width_left = 4
	paper.set_corner_radius_all(5)
	paper.content_margin_left = 9
	paper.content_margin_right = 12
	row.add_theme_stylebox_override("panel", paper)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 9)
	var icon := TextureRect.new()
	icon.texture = item.get("icon") as Texture2D
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = TEXTURE_FILTER_NEAREST
	icon.custom_minimum_size = Vector2(38, 38)
	var title := Label.new()
	title.text = str(item.get("relic_name"))
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Color("ffe4a8"))
	for control: Control in [row, line, icon, title]:
		control.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_child(icon)
	line.add_child(title)
	row.add_child(line)
	notices.add_child(row)
	row.modulate.a = 0.0
	var tween := row.create_tween()
	tween.tween_property(row, "modulate:a", 1.0, 0.1)
	tween.tween_property(row, "modulate:a", 0.0, 0.28).set_delay(1.0)
	tween.tween_callback(row.queue_free)
