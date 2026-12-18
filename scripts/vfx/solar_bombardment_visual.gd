## 按原Manifest时钟采样太阳轰击；领域美术直接读取真实作用半径。
extends Node2D

var manifest: Node2D
var smite: AnimatedSprite2D
var crown: AnimatedSprite2D


func _ready() -> void:
	manifest = get_parent() as Node2D
	smite = _sprite("solar_smite")
	crown = _sprite("solar_crown")
	crown.scale = Vector2.ONE * 0.5
	crown.position = Vector2(-32, -184)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _sprite(key: String) -> AnimatedSprite2D:
	var sprite := AnimatedSprite2D.new()
	sprite.sprite_frames = PixelfxLibrary.frames(key)
	sprite.centered = false
	sprite.position = PixelfxLibrary.offset(key)
	add_child(sprite)
	return sprite


func _process(_delta: float) -> void:
	visible = PixelfxLibrary.enabled("solar_smite")
	if not visible or not is_instance_valid(manifest): return
	var time: float = float(manifest.get("elapsed"))
	var warning: float = float(manifest.get("warning_time"))
	var source_time: float = time / maxf(warning, 0.01) * 0.54 if time < warning else time - warning + 0.54
	smite.visible = source_time < 2.8
	if smite.visible: _sample(smite, source_time / 2.8)
	crown.visible = time < warning + 0.45 and PixelfxLibrary.enabled("solar_crown")
	if crown.visible: _sample(crown, fmod(time, 4.0) / 4.0)
	queue_redraw()


func _sample(sprite: AnimatedSprite2D, progress: float) -> void:
	if sprite.sprite_frames == null: return
	var count: int = sprite.sprite_frames.get_frame_count(&"default")
	sprite.frame = clampi(roundi(progress * (count - 1)), 0, count - 1)


func _draw() -> void:
	if not is_instance_valid(manifest): return
	var time: float = float(manifest.get("elapsed"))
	var warning: float = float(manifest.get("warning_time"))
	var age: float = time - warning
	var extent: float = float(manifest.get("radius")) if age < 0.0 else float(manifest.get("field_radius"))
	var fade: float = clampf((float(manifest.get("field_seconds")) - age) / 0.3, 0.0, 1.0)
	draw_arc(Vector2.ZERO, extent, 0.0, TAU, 96, Color(1.0, 0.79, 0.36, 0.7 * fade), 1.0, false)
	if age < 0.0:
		draw_arc(Vector2.ZERO, lerpf(extent, 12.0, time / maxf(warning, 0.01)), 0.0, TAU, 64, Color("ffca5b"), 1.0, false)
		return
	var pulse: float = pow(maxf(1.0 - fmod(age, 1.0) / 0.23, 0.0), 2.0) if age >= 1.0 else 0.0
	draw_circle(Vector2.ZERO, extent, Color(1.0, 0.79, 0.36, (0.035 + pulse * 0.06) * fade))
	draw_arc(Vector2.ZERO, extent * 0.896, 0.0, TAU, 96, Color(1.0, 0.79, 0.36, 0.28 * fade), 1.0, false)
	for index: int in range(24):
		var direction: Vector2 = Vector2.RIGHT.rotated(TAU * index / 24.0)
		draw_line(direction * extent * 0.91, direction * extent * 0.97, Color(1.0, 0.79, 0.36, 0.75 * fade), 1.0, false)
