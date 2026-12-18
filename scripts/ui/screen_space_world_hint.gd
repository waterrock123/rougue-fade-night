## Render world-anchored text in the HUD without inheriting camera zoom.
class_name ScreenSpaceWorldHint
extends Label

var target: Node2D
var screen_offset := Vector2.ZERO
var clamp_to_viewport: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	process_priority = 100
	add_theme_font_size_override("font_size", 22)
	add_theme_constant_override("outline_size", 6)
	add_theme_color_override("font_outline_color", Color(0.08, 0.10, 0.16))
	_process(0.0)


func _process(_delta: float) -> void:
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		hide()
		return
	var screen_position: Vector2 = target.get_global_transform_with_canvas().origin
	var viewport_rect: Rect2 = get_viewport_rect()
	visible = viewport_rect.has_point(screen_position) or clamp_to_viewport
	if not visible:
		return
	var label_size: Vector2 = get_combined_minimum_size()
	if size != label_size:
		size = label_size
	var point: Vector2 = screen_position + screen_offset
	if clamp_to_viewport:
		var margin := Vector2(12, 12)
		point = point.clamp(viewport_rect.position + margin, viewport_rect.end - margin - label_size)
	var hud: CanvasItem = get_parent() as CanvasItem
	position = (hud.get_global_transform_with_canvas().affine_inverse() * point).round() if hud != null else point.round()
