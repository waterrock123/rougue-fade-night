## 只在原Manifest已经发出脉冲后采样；火雷间隔仍由原初始延迟决定。
extends Node2D

@export var effect_key: String = "fireball_explosion"
var area: Node2D
var sprite: AnimatedSprite2D


func _ready() -> void:
	area = get_parent() as Node2D
	sprite = AnimatedSprite2D.new()
	sprite.sprite_frames = PixelfxLibrary.frames(effect_key)
	sprite.centered = false
	sprite.position = PixelfxLibrary.offset(effect_key)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)
	visible = false


func _process(_delta: float) -> void:
	visible = is_instance_valid(area) and bool(area.get("active")) and int(area.get("emitted")) > 0 and PixelfxLibrary.enabled(effect_key)
	if not visible: return
	var age: float = maxf(float(area.get("elapsed")) - float(area.get("initial_delay")), 0.0)
	CoopManifestVisual.sample(sprite, age / 0.3)
