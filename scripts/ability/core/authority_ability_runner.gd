## 统一权威执行器：单人和房主均可注入Entity及上下文，执行同一个Ability场景；不承担网络和扣费。
class_name AuthorityAbilityRunner
extends Node

signal completed
var ability: Ability
var context: AbilityContext
## 可选实例化端口，支持对象池及编辑器隔离实例；不改变场景配置或组件行为。
var scene_instantiator: Callable


func start(scene: PackedScene, caster: Entity, setup: Callable) -> bool:
	if ability != null or scene == null or not is_instance_valid(caster): return false
	var instance: Node = scene_instantiator.call(scene) if scene_instantiator.is_valid() else scene.instantiate()
	if not instance is Ability:
		if is_instance_valid(instance): instance.free()
		return false
	ability = instance as Ability
	add_child(ability)
	context = AbilityContext.new(caster, ability)
	if setup.is_valid(): setup.call(context)
	if not context.is_caster_action_valid():
		ability.queue_free()
		ability = null
		context = null
		return false
	context.execution = AbilityExecutionState.new()
	context.execution.finished.connect(_finish, CONNECT_ONE_SHOT)
	ability.activate(caster, 0.0, context)
	context.execution.arm()
	return true


func cancel() -> void:
	if context != null and is_instance_valid(context.caster): context.caster.cancel_active_actions()
	_finish()


func _process(_delta: float) -> void:
	if context != null and not context.is_caster_action_valid(): cancel()


func _finish() -> void:
	if ability == null: return
	if context != null and context.execution != null: context.execution.cleanup()
	ability.queue_free()
	ability = null
	context = null
	completed.emit()
