## 状态只读视觉，按实际状态生命周期移除；世界像素尺寸不继承角色缩放。
class_name PixelfxStatusVisual
extends Node2D

@export var effect_key: String = "burning"
var anchor: Node2D


func _ready() -> void:
	anchor = get_parent() as Node2D
	top_level = true
	if is_instance_valid(anchor): global_transform = Transform2D(0.0, anchor.global_position)
	$AnimatedSprite2D.play(&"active")
	visible = PixelfxLibrary.enabled(effect_key)


func _process(_delta: float) -> void:
	if not is_instance_valid(anchor) or _dead_anchor():
		queue_free()
		return
	global_position = anchor.global_position


func _dead_anchor() -> bool:
	var target: Node = anchor
	if target.name == "VFXAnchor": target = target.get_parent()
	if "is_dead" in target: return bool(target.get("is_dead"))
	if "downed" in target: return bool(target.get("downed"))
	if "health" in target: return float(target.get("health")) <= 0.0
	return false


func finish_vfx() -> void:
	queue_free()
