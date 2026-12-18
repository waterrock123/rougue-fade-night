## 只演示身体位置和美术，不创建真实移动/格挡/伤害或存档。
extends Node2D

var clock: float = 0.0
var cycle: int = -1


func _ready() -> void:
	for index: int in range(3):
		var label := Label.new()
		label.text = ["滑步风痕", "震荡波", "普通格挡"][index]
		label.position = Vector2(240 + index * 580, 340)
		label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
		label.add_theme_font_size_override("font_size", 28)
		add_child(label)


func _process(delta: float) -> void:
	clock += maxf(delta, 0.0)
	var age: float = fmod(clock, 1.2)
	$SlideActor.position = Vector2(300 + minf(age / 0.2, 1.0) * 90.0, 600)
	PixelfxSidestepVisual.sync($SlideActor, age < 0.2, Vector2.RIGHT)
	var current: int = floori(clock / 1.2)
	if current == cycle: return
	cycle = current
	var ring: Node2D = (load("res://scenes/ability/manifest/pixelfx_shockwave_visual.tscn") as PackedScene).instantiate()
	add_child(ring)
	ring.position = Vector2(940, 600)
	ring.scale = Vector2.ONE * 0.8
	ring.get_node("AnimatedSprite2D").play(&"default")
	PixelfxFeedbackVisual.play(self, "guard_block", Vector2(1520, 600))
