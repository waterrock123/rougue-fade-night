## Display only. No client-side stat changes or collision nodes.
class_name CoopFormationPresenter
extends RefCounted

var views: Dictionary = {}


func refresh(rows: Dictionary, avatars: Dictionary) -> void:
	for id: int in views.keys():
		if not is_instance_valid(views[id]) or not avatars.has(id):
			if is_instance_valid(views[id]): views[id].queue_free()
			views.erase(id)
	for id: int in rows:
		if not avatars.has(id) or not is_instance_valid(avatars[id]): continue
		var row: Dictionary = rows[id]
		if not views.has(id): views[id] = _create(avatars[id])
		var view: Node2D = views[id]
		view.visible = row["active"] or row["remaining"] > 0.0
		(view.get_node("Ring") as Line2D).visible = row["active"]
		var counts: Array = row["counts"]
		(view.get_node("Text") as Label).text = "战阵" if row["remaining"] <= 0.0 else "战阵 力+%d 敏+%d 速+%d · %ds" % [counts[0], counts[1], counts[2], ceili(row["remaining"])]
	for id: int in views:
		if not rows.has(id): views[id].hide()


func _create(avatar: Node2D) -> Node2D:
	var root: Node2D = Node2D.new()
	avatar.add_child(root)
	var ring: Line2D = Line2D.new()
	ring.name = "Ring"
	ring.width = 0.8
	ring.default_color = Color(0.65, 0.9, 1.0, 0.6)
	for index: int in range(25): ring.add_point(Vector2.RIGHT.rotated(TAU * index / 24.0) * 12.0)
	root.add_child(ring)
	var label: Label = Label.new()
	label.name = "Text"
	label.position = Vector2(16, -24)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
	label.add_theme_font_size_override("font_size", 10)
	root.add_child(label)
	return root
