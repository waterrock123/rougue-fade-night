## 一次施法的任务计数。原组件树自行决定时序，执行器不再硬编码前摇或完成时间。
@tool
class_name AbilityExecutionState
extends RefCounted

signal finished
var pending: int = 0
var armed: bool = false
var ended: bool = false
var cleanups: Array[Callable] = []


func begin_task() -> void:
	pending += 1


func end_task() -> void:
	pending = maxi(pending - 1, 0)
	_check_finished()


func arm() -> void:
	armed = true
	_check_finished()


func cleanup() -> void:
	var callbacks: Array[Callable] = cleanups.duplicate()
	cleanups.clear()
	for callback: Callable in callbacks:
		if callback.is_valid(): callback.call()


func _check_finished() -> void:
	if armed and pending == 0 and not ended:
		ended = true
		finished.emit()
