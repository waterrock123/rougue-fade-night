## 只读取单人指示器配置。鼠标越界时，小圆和实际提交目标使用同一段限制逻辑。
class_name CoopAimPreview
extends CoopAreaSkillVisual

var indicator: AbilityAreaIndicator


func configure_consumable(effect: UseSpawnManifestEffect) -> void:
	indicator = AbilityAreaIndicator.new()
	effect.configure_indicator(indicator)
	indicator.border_width = 1.0


func configure_skill(entry: CoopSkillDefinition) -> void:
	kind = "aim" if entry.skill_id == &"fireball" else "shock_aim"
	var packed: PackedScene = entry.ability_scene()
	if packed == null: return
	var source: Node = packed.instantiate()
	_find_indicator(source)
	source.free()


func _find_indicator(node: Node) -> void:
	if node is AbilityAreaIndicator and indicator == null:
		indicator = AbilityAreaIndicator.new()
		for info: Dictionary in node.get_property_list():
			if int(info["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and String(info["name"]) in indicator:
				indicator.set(info["name"], node.get(info["name"]))
		indicator.border_width = 1.0
	for child: Node in node.get_children(): _find_indicator(child)


func target_offset() -> Vector2:
	return aim.limit_length(indicator.radius) if indicator != null and indicator.shape == AbilityAreaIndicator.IndicatorShape.TARGET_CIRCLE_IN_RANGE else aim


func _draw() -> void:
	if indicator == null:
		super._draw()
		return
	var fill: Color = indicator.fill_color
	fill.a = minf(fill.a, 0.14)
	var edge: Color = indicator.border_color
	edge.a = minf(edge.a, 0.45)
	match indicator.shape:
		AbilityAreaIndicator.IndicatorShape.TARGET_CIRCLE_IN_RANGE:
			draw_circle(Vector2.ZERO, indicator.radius, fill)
			draw_arc(Vector2.ZERO, indicator.radius, 0, TAU, 64, edge, 1)
			draw_circle(target_offset(), indicator.target_radius, Color(edge, 0.2))
			draw_arc(target_offset(), indicator.target_radius, 0, TAU, 40, edge, 1)
		AbilityAreaIndicator.IndicatorShape.CIRCLE:
			draw_circle(Vector2.ZERO, indicator.radius, fill)
			draw_arc(Vector2.ZERO, indicator.radius, 0, TAU, 64, edge, 1)
		AbilityAreaIndicator.IndicatorShape.FAN_LINE_RECTS:
			for direction: Vector2 in indicator._build_fan_directions(aim.normalized()): _line(direction.angle(), fill, edge)
		AbilityAreaIndicator.IndicatorShape.SECTOR:
			draw_set_transform(Vector2.ZERO, aim.angle())
			var points: PackedVector2Array = indicator._build_sector_points()
			draw_colored_polygon(points, fill)
			draw_polyline(points, edge, 1)
			draw_set_transform(Vector2.ZERO)
		_:
			_line(aim.angle(), fill, edge)


func _line(angle: float, fill: Color, edge: Color) -> void:
	draw_set_transform(Vector2.ZERO, angle)
	var bounds: Rect2 = Rect2(0, -indicator.width * 0.5, indicator.length, indicator.width)
	draw_rect(bounds, fill)
	draw_rect(bounds, edge, false, 1)
	draw_set_transform(Vector2.ZERO)


func _exit_tree() -> void:
	if is_instance_valid(indicator): indicator.free()
