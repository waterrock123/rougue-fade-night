## 给当前 AbilityContext.targets 中的目标添加 StatusData 状态。适合做中毒、减速、眩晕、护甲等 buff/debuff。
class_name AbilityApplyStatus
extends AbilityComponent

@export var status_data: StatusData
@export var stacks: int = 1
## 本次施加状态的持续时间覆盖。INF 表示使用 StatusData 资源里的默认 duration。
@export var duration_override: float = INF


# 给当前 AbilityContext 里的目标添加状态。
# 通常放在 AbilityGetTarget / 命中检测组件之后使用。
func _activate(context: AbilityContext) -> void:
	if status_data == null or context == null or not context.is_caster_action_valid():
		return

	for target_data in context.targets:
		var target := _resolve_target(target_data)
		if target == null:
			continue
		if not context.status_receiver.is_null():
			if context.status_receiver.is_valid():
				context.status_receiver.call(target, status_data, stacks, duration_override, context.ability.id)
			continue

		var status_controller = target.get_status_controller() if target.has_method("get_status_controller") else null
		if status_controller == null:
			status_controller = target.get_node_or_null("StatusController") as StatusController
		if status_controller == null:
			continue

		status_controller.add_status(status_data, context.caster, context.ability.id, stacks, duration_override)


func _resolve_target(target_data) -> Node:
	if typeof(target_data) == TYPE_OBJECT and is_instance_valid(target_data) and target_data is Node:
		return target_data as Node
	return null
