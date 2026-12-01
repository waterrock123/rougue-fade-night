## Pure visuals: limited overlapping sprites, smooth follow and a total counter.
class_name CoopAxeStockPresenter
extends RefCounted

var views: Dictionary = {}
var texture: Texture2D
var elapsed: float = 0.0


func refresh(rows: Dictionary, avatars: Dictionary, world: Node2D, delta: float) -> void:
	elapsed += maxf(delta, 0.0)
	for id: int in views.keys():
		if not is_instance_valid(views[id]):
			views.erase(id)
		elif not avatars.has(id) or int(rows.get(id, 0)) == 0:
			views[id].hide()
	for id: int in rows:
		var count: int = int(rows[id])
		if count <= 0 or not is_instance_valid(avatars.get(id)): continue
		var actor: Node2D = avatars[id]
		var target: Vector2 = actor.global_position + Vector2(20, -16 + sin(elapsed * 2.5 + id) * 2.0)
		if not views.has(id): views[id] = _create(world, target)
		var root: Node2D = views[id]
		root.show()
		root.global_position = root.global_position.lerp(target, 1.0 - exp(-12.0 * maxf(delta, 0.0)))
		for index: int in range(8):
			var sprite: Sprite2D = root.get_child(index) as Sprite2D
			sprite.visible = index < mini(count, 8)
			sprite.rotation = -0.3 + index * 0.08 + sin(elapsed * 2.0 + index) * 0.05
		(root.get_child(8) as Label).text = "飞斧 ×%d" % count


func _create(world: Node2D, point: Vector2) -> Node2D:
	if texture == null:
		var source: Node = (load("res://scenes/ability/manifest/weapon_thrown_manifest.tscn") as PackedScene).instantiate()
		texture = (source.get_node("Sprite2D") as Sprite2D).texture
		source.free()
	var root: Node2D = Node2D.new()
	world.add_child(root)
	root.global_position = point
	for index: int in range(8):
		var sprite: Sprite2D = Sprite2D.new()
		sprite.texture = texture
		sprite.position = Vector2(index * 2.5, -index * 1.2)
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		root.add_child(sprite)
	var label: Label = Label.new()
	label.position = Vector2(-6, 12)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
	label.add_theme_font_size_override("font_size", 10)
	root.add_child(label)
	return root
