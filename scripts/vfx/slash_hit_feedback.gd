## 只监听本次施法的真实伤害结果；不使用通用物理伤害或动画帧猜测命中。
class_name SlashHitFeedback
extends AbilityComponent

var active_context: AbilityContext
var caster: Entity


func _activate(context: AbilityContext) -> void:
	# 联机专用斩击由房主的既有命中结果发送表现，不在权威实体上生成视觉。
	if not context.damage_receiver.is_null(): return
	_disconnect()
	active_context = context
	caster = context.caster
	if is_instance_valid(caster): caster.damage_dealt.connect(_on_damage_dealt)


func _on_damage_dealt(data: DamageData) -> void:
	if active_context == null or not active_context.is_caster_action_valid(): return
	if data.cast_record != active_context.cast_record or data.is_miss or data.final_damage <= 0.0: return
	if is_instance_valid(active_context.ability) and data.source_ability_id != active_context.ability.id: return
	if not is_instance_valid(data.target) or not data.target.is_inside_tree(): return
	var facing: int = PixelfxLibrary.hit_facing(caster.global_position, data.target.global_position)
	PixelfxFeedbackVisual.play(data.target.get_tree().current_scene, "hit_spark", data.target.global_position, 0.0, facing)


func _disconnect() -> void:
	if is_instance_valid(caster) and caster.damage_dealt.is_connected(_on_damage_dealt):
		caster.damage_dealt.disconnect(_on_damage_dealt)


func _exit_tree() -> void:
	_disconnect()
	active_context = null
