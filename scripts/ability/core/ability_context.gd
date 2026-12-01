class_name AbilityContext
extends RefCounted

var caster: Entity
var ability: Ability
var targets: Array[Variant] = []
## 释放时的元素快照。投射物飞出后不再反查可能已经移除或重建的Ability。
var element_tags: Array[StringName] = []
var cast_record: AbilityCastRecord = AbilityCastRecord.new()
# 技能释放时锁定的方向。用于 Boss 预警和延迟伤害保持一致。
var locked_direction: Vector2 = Vector2.ZERO
## 本次释放的基础伤害倍率与齐射数量快照，不修改共享场景或技能资源。
var projectile_damage_multiplier: float = 1.0
var projectile_count_override: int = 0
## 松开按键时记录的蓄力比例；取消预览不会传入正式释放。
var charge_ratio: float = 0.0
# 创建上下文时记录施法者动作版本，施法者死亡或取消动作后，旧上下文会自动失效。
var caster_action_version: int = 0
## 有值时只使用注入输入；网络执行不能回退读取房主本机的鼠标/按键。
var input_snapshot: SkillInputSnapshot
## 可选运行环境。目标提供器返回本次允许查询的Entity；不会回退混入全局候选。
var target_candidates_provider: Callable
var execution_scope: SkillExecutionScope
var execution_version: int = 0
## 注入结算端后不再回退单人入口；客户端/已释放接收器必须安全拒绝。
var damage_receiver: Callable
var execution: AbilityExecutionState
## 有接收器时，表现组件只发送提示，不在权威端再实例化一份业务Manifest。
var presentation_receiver: Callable
## 运行环境注入的实体生成端；存在时不可回退到单人当前场景。
var manifest_receiver: Callable
## 可选空间查询端：按施法者原碰撞区域路径返回本场实体；注入后不回退全局物理目标。
var overlap_targets_provider: Callable
## 可选状态结算端；联机环境校验阵营与复活保护，不回退单人入口。
var status_receiver: Callable
## 敌方召唤注入端：联机只入房主生成队列，不查找单人EnemySpawner。
var enemy_spawn_receiver: Callable
var summon_random: RandomNumberGenerator
## 可选瞬移落点端；注入后由运行环境检查地图和实体形状，不回退单人地图组。
var teleport_receiver: Callable
var team_stock_receiver: Callable
var encounter_map: BattleMap
var landing_manifest_receiver: Callable
var radial_manifest_receiver: Callable
var anchor_candidates_provider: Callable
var anchor_move_receiver: Callable


func present(kind: StringName, component: Node, parameters: Dictionary = {}) -> bool:
	if presentation_receiver.is_null(): return false
	if presentation_receiver.is_valid() and is_caster_action_valid():
		presentation_receiver.call(kind, component, parameters)
	return true


func create_damage_submission() -> SkillDamageSubmission:
	var submission: SkillDamageSubmission = SkillDamageSubmission.new()
	submission.scope = execution_scope
	submission.version = execution_version
	submission.action_guard = is_caster_action_valid
	submission.receiver = EntitySkillDamage.submit if damage_receiver.is_null() else damage_receiver
	return submission


func bind_execution_scope(scope: SkillExecutionScope) -> void:
	execution_scope = scope
	execution_version = scope.version if scope != null else 0


func is_battle_active() -> bool:
	return execution_scope.active if execution_scope != null else EventBus.is_battle_active


func get_aim_position() -> Vector2:
	if input_snapshot != null:
		if input_snapshot.direction_only and is_instance_valid(caster):
			return caster.global_position + input_snapshot.direction
		return input_snapshot.aim_position
	return caster.get_global_mouse_position() if is_instance_valid(caster) else Vector2.ZERO


func get_movement_direction(left: StringName, right: StringName, up: StringName, down: StringName) -> Vector2:
	if input_snapshot != null: return input_snapshot.movement
	return Input.get_vector(left, right, up, down)


func resolve_movement_direction(left: StringName, right: StringName, up: StringName, down: StringName) -> Vector2:
	if not is_instance_valid(caster): return Vector2.ZERO
	return SkillInputSnapshot.resolve_direction(get_movement_direction(left, right, up, down), get_aim_position() - caster.global_position, caster.get_facing_direction())


func _init(_caster: Entity, _ability: Ability) -> void:
	caster = _caster
	ability = _ability
	if is_instance_valid(ability):
		element_tags = ability.get_element_tags()
		cast_record.is_basic_attack = ability.skill_data.is_basic_attack if ability.skill_data != null else ability.runtime_slot_index == 0
	if is_instance_valid(caster) and caster.has_method("get_action_version"):
		caster_action_version = caster.get_action_version()


func has_element_tag(tag: StringName) -> bool:
	return SkillElementTags.has_tag(element_tags, tag)


func matches_element_tags(required: Array[StringName], require_all: bool = false) -> bool:
	return SkillElementTags.matches(element_tags, required, require_all)


## 直接伤害组件调用；与伤害类型和普通tags分开，不推断或改变元素伤害。
func stamp_damage_elements(data: DamageData) -> void:
	if data != null:
		data.skill_element_tags = element_tags.duplicate()
		data.cast_record = cast_record
		data.skill_damage_multiplier = cast_record.damage_multiplier


func get_target_positon(idx: int) -> Vector2:
	if idx < 0 or idx >= targets.size(): return Vector2.ZERO
	var target = targets[idx]
	if target is Vector2:
		return target
	if typeof(target) == TYPE_OBJECT and is_instance_valid(target) and target is Entity:
		return target.global_position
	return Vector2.ZERO


func is_caster_action_valid() -> bool:
	if not is_instance_valid(caster):
		return false
	if caster.is_dead:
		return false
	if caster.has_method("get_action_version") and caster.get_action_version() != caster_action_version:
		return false
	return execution_scope == null or execution_scope.allows(execution_version)
