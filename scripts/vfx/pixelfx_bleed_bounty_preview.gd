## 两项纯表现预览，不创建状态控制器、伤害、赏金或电力事件。
extends Node2D


func _ready() -> void:
	$BleedAnchor.add_child((load("res://scenes/entity_aura_vfx/pixelfx_bleeding.tscn") as PackedScene).instantiate())
	$MarkAnchor.add_child(BountyMarkVisual.new())
	for index: int in range(2):
		var label := Label.new()
		label.text = ["流血", "赏金标记"][index]
		label.position = Vector2(540 + index * 720, 340)
		label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
		label.add_theme_font_size_override("font_size", 28)
		add_child(label)
