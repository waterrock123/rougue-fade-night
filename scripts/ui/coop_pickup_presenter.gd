class_name CoopPickupPresenter
extends RefCounted

const ICONS: Array[Texture2D] = [
	preload("res://assets/Free - Raven Fantasy Icons/Separated Files/32x32/fb659.png"),
	preload("res://assets/Lucid V1.2/PNG/Flat/32/Star.png"),
]
const COLORS: Array[Color] = [Color(1, 0.12, 0.4), Color(0.38, 0.72, 1)]
var views: Dictionary = {}


func refresh(rows: Dictionary, world: Node2D, delta: float) -> void:
	for kind: int in views.keys():
		if rows.has(kind): continue
		views[kind].queue_free()
		views.erase(kind)
	for kind: int in rows:
		var sprite: Sprite2D = views.get(kind)
		if not is_instance_valid(sprite):
			sprite = Sprite2D.new()
			sprite.texture = ICONS[kind]
			sprite.modulate = COLORS[kind]
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sprite.scale = Vector2(0.55, 0.55)
			sprite.position = rows[kind]
			world.add_child(sprite)
			views[kind] = sprite
		var seconds: float = Time.get_ticks_msec() * 0.001
		sprite.offset.y = -8.0 + sin(seconds * 4.0 + kind) * 3.0
		sprite.position = sprite.position.lerp(rows[kind], 1.0 - exp(-30.0 * delta))
