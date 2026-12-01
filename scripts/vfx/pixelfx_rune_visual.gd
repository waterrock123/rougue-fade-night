## 法阵图集持续循环；闪亮只跟随真实已发出的脉冲，绝不触发或重排伤害。
extends Node2D

var area: Node2D
var sprite: AnimatedSprite2D
var seen_pulses: int = 0
var glow: float = 0.0


func _ready() -> void:
	area = get_parent() as Node2D
	sprite = AnimatedSprite2D.new()
	sprite.sprite_frames = PixelfxLibrary.frames("rune_circle")
	sprite.centered = false
	sprite.position = PixelfxLibrary.offset("rune_circle")
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)
	top_level = true
	visible = false


func _process(delta: float) -> void:
	if not is_instance_valid(area): return
	var enabled: bool = PixelfxLibrary.enabled("rune_circle")
	var old: CanvasItem = area.get_node_or_null("VisualRoot/Sprite2D") as CanvasItem
	if old != null: old.visible = not enabled
	visible = enabled and bool(area.get("active"))
	if not visible: return
	global_transform = Transform2D(0.0, area.global_position)
	# 上游离线改成俯视圆，外圈美术半径50；与原80判定半径一致。
	scale = Vector2.ONE * float(area.get("radius")) / 50.0
	var elapsed: float = float(area.get("elapsed"))
	var duration: float = float(PixelfxLibrary.definition("rune_circle")["duration"])
	sprite.frame = int(fmod(elapsed, duration) / duration * sprite.sprite_frames.get_frame_count(&"default"))
	var emitted: int = int(area.get("emitted"))
	glow = 1.0 if emitted != seen_pulses else maxf(glow - maxf(delta, 0.0) * 4.0, 0.0)
	seen_pulses = emitted
	var last: float = float(area.get("initial_delay")) + (maxi(int(area.get("pulse_count")), 1) - 1) * maxf(float(area.get("pulse_interval")), 0.05)
	modulate.a = (0.5 + glow * 0.5) * clampf((last + 0.3 - elapsed) / 0.2, 0.0, 1.0)
