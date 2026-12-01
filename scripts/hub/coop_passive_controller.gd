## 每实体独立的原生被动效果生命周期。不加入单人组，不监听全局EventBus。
class_name CoopPassiveController
extends Node

var applied: Array[Dictionary] = []


func rebuild(actor: Entity, keys: Array[String], cloner: Callable = Callable()) -> void:
	clear()
	for key: String in keys:
		var original: Resource = CoopSkillProgression.passive(key)
		if original == null: continue
		var data: PassiveSkillData = (cloner.call(original) if cloner.is_valid() else original.duplicate(true)) as PassiveSkillData
		for index: int in range(data.effects.size()):
			var effect: PassiveSkillEffect = data.effects[index]
			# 白名单之外不静默执行依赖单人Run/背包/全局事件的效果。
			if not (effect is PassiveAddPrimaryStatEffect or effect is PassiveAddDerivedStatEffect or effect is PassiveAddStatusEffect): continue
			var context: SkillContext = SkillContext.new()
			context.caster = actor
			context.stats_controller = actor.stats_controller
			context.status_controller = actor.status_controller
			context.skill_data = data
			context.effect_key = "coop_passive_%d_%s_%d" % [get_instance_id(), key, index]
			effect.apply(context)
			applied.append({"effect": effect, "context": context})


func clear() -> void:
	for row: Dictionary in applied:
		var context: SkillContext = row["context"]
		if not is_instance_valid(context.caster) or not is_instance_valid(context.stats_controller): continue
		if row["effect"] is PassiveAddStatusEffect and not is_instance_valid(context.status_controller): continue
		row["effect"].remove(context)
	applied.clear()


## 救援清除了战斗状态后，仅恢复被动提供的状态来源，不重复叠加一级/派生属性。
func restore_statuses() -> void:
	for row: Dictionary in applied:
		var context: SkillContext = row["context"]
		if not row["effect"] is PassiveAddStatusEffect or not is_instance_valid(context.status_controller): continue
		row["effect"].remove(context)
		row["effect"].apply(context)


func _exit_tree() -> void:
	clear()
