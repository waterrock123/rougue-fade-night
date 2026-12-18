## 纯美术演示：冻结保持两秒再解除，不创建角色、控制或伤害。
extends Node2D

var clock: float = 0.0
var cycle: int = -1
var ice: Node2D


func _ready() -> void:
	var poison: Node2D = (load("res://scenes/entity_aura_vfx/pixelfx_poisoned.tscn") as PackedScene).instantiate()
	$PoisonAnchor.add_child(poison)
	for index: int in range(3):
		var label := Label.new()
		label.text = ["中毒", "冻结：两秒后解除", "麻痹反噬"][index]
		label.position = Vector2(240 + index * 580, 300)
		label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
		label.add_theme_font_size_override("font_size", 28)
		add_child(label)


func _process(delta: float) -> void:
	clock += maxf(delta, 0.0)
	var current: int = floori(clock / 3.0)
	if current != cycle:
		cycle = current
		if is_instance_valid(ice): ice.queue_free()
		ice = (load("res://scenes/entity_aura_vfx/pixelfx_freeze_shell.tscn") as PackedScene).instantiate()
		$IceAnchor.add_child(ice)
		PixelfxFeedbackVisual.play(self, "paralysis_strike", Vector2(1520, 600))
	if fmod(clock, 3.0) >= 2.0 and is_instance_valid(ice): ice.call("finish_vfx")
