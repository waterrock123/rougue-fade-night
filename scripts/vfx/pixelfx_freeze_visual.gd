## 冰壳不使用固定四秒控制动画：短结冰后保持，原状态移除时才碎裂。
extends Node2D

var anchor: Node2D
var elapsed: float = 0.0
var ending: bool = false


func _ready() -> void:
	anchor = get_parent() as Node2D
	top_level = true
	if is_instance_valid(anchor): global_transform = Transform2D(0.0, anchor.global_position)
	visible = PixelfxLibrary.enabled("freeze_shell")
	_sample(0.0)


func _process(delta: float) -> void:
	if not is_instance_valid(anchor):
		queue_free()
		return
	var target: Node = anchor.get_parent() if anchor.name == "VFXAnchor" else anchor
	if ("is_dead" in target and target.get("is_dead")) or ("downed" in target and target.get("downed")) or ("health" in target and float(target.get("health")) <= 0.0):
		queue_free()
		return
	global_position = anchor.global_position
	elapsed += maxf(delta, 0.0)
	if ending:
		_sample(lerpf(2.2, 4.0, clampf(elapsed / 0.25, 0.0, 1.0)))
		if elapsed >= 0.25: queue_free()
	else:
		_sample(lerpf(0.0, 1.2, clampf(elapsed / 0.12, 0.0, 1.0)))


func _sample(source_time: float) -> void:
	CoopManifestVisual.sample($AnimatedSprite2D, source_time / 4.0)


func finish_vfx() -> void:
	if ending: return
	ending = true
	elapsed = 0.0
