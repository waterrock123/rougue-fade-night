## 仅复用剥离后的美术树，不生成敌人、碰撞、伤害或存档操作。
extends Node2D

var rows: Array[Dictionary] = []
var elapsed: float = 0.0


func _ready() -> void:
	var specs: Array = [["skeleton_slash_wave", "飞行剑气"], ["skeleton_slash_manifest", "重斩"], ["skeleton_flash_blade_visual", "闪现斩刀光"]]
	for index: int in range(specs.size()):
		var scene: PackedScene = load("res://scenes/ability/manifest/%s.tscn" % specs[index][0])
		var visual: Node2D = CoopManifestVisual.create(scene)
		add_child(visual)
		visual.position = Vector2(320 + index * 600, 500)
		rows.append({"node": visual, "duration": CoopManifestVisual.duration(visual)})
		var label: Label = Label.new()
		label.text = specs[index][1]
		label.position = visual.position + Vector2(-100, -180)
		label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
		label.add_theme_font_size_override("font_size", 28)
		add_child(label)


func _process(delta: float) -> void:
	elapsed += maxf(delta, 0.0)
	for row: Dictionary in rows:
		var duration: float = maxf(row["duration"], 0.01)
		CoopManifestVisual.sample(row["node"], fmod(elapsed, duration + 0.5) / duration)
