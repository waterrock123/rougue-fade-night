## 寒星环只读父级脉冲时间；不修改伤害、半径、冻结时长或Manifest寿命。
class_name PixelfxRadialVisual
extends Node2D

var area: Node


func _ready() -> void:
	area = get_parent()
	# 围绕技能中心上下拉伸，Sprite偏移与图集一起变换，原点不漂移。
	scale = PixelfxLibrary.visual_scale("frost_nova")
	visible = false


func _process(_delta: float) -> void:
	if not is_instance_valid(area): return
	visible = bool(area.get("active")) and PixelfxLibrary.enabled("frost_nova")
	if not visible: return
	var age: float = maxf(float(area.get("elapsed")) - float(area.get("initial_delay")), 0.0)
	CoopManifestVisual.sample(self, age / float(PixelfxLibrary.definition("frost_nova")["duration"]))
