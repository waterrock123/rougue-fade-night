## 只提供与生产Manifest同名的只读时钟、范围；不创建实体或执行结算。
extends Node2D

@export var radius: float = 96.0
@export var field_radius: float = 72.0
@export var warning_time: float = 0.35
@export var field_seconds: int = 5
var elapsed: float = 0.0


func _process(delta: float) -> void:
	elapsed = fmod(elapsed + maxf(delta, 0.0), 6.2)
	$SolarVisual.visible = elapsed < warning_time + field_seconds
