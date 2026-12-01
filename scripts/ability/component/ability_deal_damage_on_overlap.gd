## 碰撞命中伤害组件。在短时间窗口内监听指定 Area2D，目标进入碰撞区域时才造成伤害，适合冲撞、旋风斩、AOE 范围等技能。
class_name AbilityDealDamageOnOverlap
extends AbilityComponent

# 碰撞判定的激活时间窗口。
@export var active_duration: float = 0.2
@export var hit_once_per_activation: bool = true
@export var collision_area_path: NodePath = ^"Area2D"

# Damage settings.
@export var damage: float = 10.0
@export var can_crit: bool = true
@export var damage_types: Array[int] = [DamageData.DamageType.PHYSICAL]
@export var tags: Array[String] = ["skill", "charge"]
@export var scaling_rule: DamageScalingRule = DamageScalingRule.new()
## 冲撞、旋风斩等碰撞攻击冲击力更强，默认造成 16 点削韧。
@export var poise_damage: float = 16.0


func _activate(context: AbilityContext) -> void:
	var hit_cache: Dictionary = {}
	var elapsed: float = 0.0
	var submission: SkillDamageSubmission = context.create_damage_submission()
	while elapsed < active_duration:
		if not is_inside_tree() or not context.is_caster_action_valid() or not context.caster.is_inside_tree() or not context.caster.can_act(): return
		var targets: Array[Entity] = _collect_overlap_targets(context.caster, context)
		context.targets.assign(targets)
		for target: Entity in targets:
			if not is_instance_valid(target) or (hit_once_per_activation and hit_cache.has(target.get_instance_id())): continue
			# 与直接伤害组件共用权威提交入口，不能绕过阵营、战斗状态或复活保护。
			if submission.submit(_make_request(context, target)): hit_cache[target.get_instance_id()] = true
		var tree: SceneTree = get_tree() if is_inside_tree() else null
		if tree == null or not context.is_caster_action_valid(): return
		await tree.physics_frame
		if not is_inside_tree(): return
		elapsed += maxf(get_physics_process_delta_time(), 0.0)


func _make_request(context: AbilityContext, target: Entity) -> SkillDamageRequest:
	var request: SkillDamageRequest = SkillDamageRequest.create(damage, damage_types, tags)
	request.source = context.caster
	request.target = target
	request.can_crit = can_crit
	request.scaling_rule = scaling_rule
	request.poise_damage = poise_damage
	if is_instance_valid(context.ability):
		request.ability_id = context.ability.id
		request.slot_index = context.ability.runtime_slot_index
	request.element_tags = context.element_tags.duplicate()
	request.cast_record = context.cast_record
	request.damage_multiplier = context.cast_record.damage_multiplier
	return request


func _collect_overlap_targets(caster: Entity, context: AbilityContext = null) -> Array[Entity]:
	if context != null and not context.overlap_targets_provider.is_null():
		var targets: Array[Entity] = []
		if not context.overlap_targets_provider.is_valid(): return targets
		for candidate: Variant in context.overlap_targets_provider.call(collision_area_path):
			if typeof(candidate) != TYPE_OBJECT or not is_instance_valid(candidate) or not candidate is Entity: continue
			if _is_valid_target(caster, candidate) and not targets.has(candidate): targets.append(candidate)
		return targets
	var area := caster.get_node_or_null(collision_area_path) as Area2D
	if area == null:
		return []

	var hit_targets: Array[Entity] = []

	for shape_node in area.get_children():
		if not (shape_node is CollisionShape2D):
			continue

		var collision_shape := shape_node as CollisionShape2D
		if collision_shape.disabled or collision_shape.shape == null:
			continue

		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = collision_shape.shape
		query.transform = collision_shape.global_transform
		query.collide_with_areas = true

		var results := caster.get_world_2d().direct_space_state.intersect_shape(query)
		for result in results:
			var collider = result.collider
			if collider == null or collider == area:
				continue

			var parent = collider.get_parent()
			if not (parent is Entity):
				continue

			var target := parent as Entity
			if target == caster:
				continue
			if not _is_valid_target(caster, target):
				continue
			if hit_targets.has(target):
				continue

			hit_targets.push_back(target)

	return hit_targets


func _is_valid_target(caster: Entity, target: Entity) -> bool:
	if target.has_method("can_be_targeted") and not target.can_be_targeted():
		return false
	if caster.is_enemy_side():
		return target.is_player_side()
	if caster.is_player_side():
		return target.is_enemy_side()
	return target != caster
