## 显示已锁定方向的扇形预警；半径、角度须与取目标组件一致。
class_name AbilitySectorWarning
extends AbilityComponent

@export var radius: float = 130.0
@export var angle_degrees: float = 110.0
@export var duration: float = 0.8


func _activate(context: AbilityContext) -> void:
	EncounterWarning.show_warning(context, self, context.caster.global_position, radius, duration, EncounterWarning.Shape.SECTOR, context.locked_direction.angle(), angle_degrees)
