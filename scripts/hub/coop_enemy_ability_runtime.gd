## 房主执行原敌人Ability场景。只适配运行环境，不复制前摇、伤害或取目标规则。
class_name CoopEnemyAbilityRuntime
extends Node

const RELOCATION_DAMAGE_RATIO: float = 0.22
const RELOCATION_PLAYER_GAP: float = 100.0
## 共斗摄像机为 5 倍，画面世界范围为 384×216；给树冠预留上下边距。
const RELOCATION_VIEW_HALF: Vector2 = Vector2(145.0, 65.0)

var runtime: CoopSharedAbilityRuntime
var actor: CoopAuthorityEntity
var body: CoopCombatEnemy
var template: Ability
var packed: PackedScene
var runner: AuthorityAbilityRunner
var scope: SkillExecutionScope = SkillExecutionScope.new()
var cooldown: float = 0.0
var sound_sequence: int = 0
var play_sounds: bool = true
var scene_instantiator: Callable
var overlap_query: CoopOverlapQuery = CoopOverlapQuery.new()
var templates: Array[Ability] = []
var scenes: Array[PackedScene] = []
var cooldown_times: Array[float] = []
var queries: Array[CoopOverlapQuery] = []
var selection_mode: int = 0
var next_index: int = 0
var current_index: int = 0
var fallback_range: float = 30.0
var random: RandomNumberGenerator = RandomNumberGenerator.new()
var cues: CoopEnemyCueState = CoopEnemyCueState.new()
var cue_action_version: int = 0
var enemy_spawn_receiver: Callable
var summon_random: RandomNumberGenerator = RandomNumberGenerator.new()
var teleport_receiver: Callable
var teleport_sequence: int = 0
var cast_target: Entity
var encounter_map: BattleMap
var anchors: Array[Vector2] = []
var relocation_index: int = -1
var relocation_health: float = 0.0
var relocation_retry: float = 0.0
var relocation_point: Vector2
var relocation_moved: bool = false
var completed_attacks: int = 0
var phase_two_ratio: float = 0.0
var rest_remaining: float = 0.0
var interrupted_recovery: float = 0.0
var sequence_completed: bool = false


func configure(environment: CoopSharedAbilityRuntime, enemy_id: int, original: Node) -> bool:
	runtime = environment
	actor = environment.targets[enemy_id]
	body = environment.enemies[enemy_id]
	if not CoopEnemySource.prepare(original, scene_instantiator): return false
	actor.combat_facing_enabled = original.has_method("get_combat_ability_scenes")
	if actor.combat_facing_enabled:
		actor.facing_turn_speed = float(original.get("facing_turn_speed"))
		actor.guarded_status_id = original.get("guarded_status_id")
	var controller: Node = original.get_node_or_null("AbilityController")
	if controller == null: return false
	selection_mode = int(original.get("ability_select_mode")) if "ability_select_mode" in original else 0
	fallback_range = float(original.get("stop_distance")) if "stop_distance" in original else 30.0
	if "energy_region_freq" in original: actor.energy_region_freq = float(original.get("energy_region_freq"))
	random.seed = enemy_id + 1
	if not original is AnchoredEncounterBoss: summon_random.seed = (enemy_id + 1) ^ 73571
	for child: Node in controller.get_children():
		if child is Ability and not child.scene_file_path.is_empty():
			controller.remove_child(child)
			templates.append(child)
			if original is AnchoredEncounterBoss and child.name == &"Relocation": relocation_index = templates.size() - 1
			scenes.append(load(child.scene_file_path) as PackedScene)
			cooldown_times.append(maxf(float(original.get("initial_ability_delay")), 0.0) if "initial_ability_delay" in original else 0.0)
			var query: CoopOverlapQuery = CoopOverlapQuery.new()
			query.configure(actor, original as Node2D, child, runtime.players, runtime.synchronize)
			queries.append(query)
	if templates.is_empty() or scenes.has(null): return false
	if original is AnchoredEncounterBoss:
		if relocation_index < 0 or templates.size() < 2: return false
		actor.anchored = true
		actor.popup_height_override = original.visual_popup_height * CoopCombatEnemy.TREE_VISUAL_SCALE
		relocation_health = actor.current_health
		phase_two_ratio = original.phase_two_health_ratio
		rest_remaining = original.opening_delay
		interrupted_recovery = original.interrupted_recovery
		selection_mode = 1
		for ability: Ability in templates: ability.id = StringName(ability.name)
	_select(0)
	return true


func tick(delta: float) -> void:
	actor.facing_lock_remaining = maxf(actor.facing_lock_remaining - delta, 0.0)
	body.show_guard(not actor.is_dead and actor.guarded_status_id != &"" and actor.status_controller.has_status(actor.guarded_status_id))
	if runtime.model.result.is_empty(): actor.recover_energy_tick(delta)
	cues.tick(delta, actor.is_dead or not actor.can_act() or actor.get_action_version() != cue_action_version or not runtime.model.result.is_empty())
	for index: int in range(cooldown_times.size()): cooldown_times[index] = maxf(cooldown_times[index] - maxf(delta, 0.0), 0.0)
	if not cooldown_times.is_empty(): cooldown = cooldown_times[current_index]
	actor.movement_lock_timer = maxf(actor.movement_lock_timer - delta, 0.0)
	if actor.anchored and actor.can_act():
		relocation_retry = maxf(relocation_retry - delta, 0.0)
		rest_remaining = maxf(rest_remaining - delta, 0.0)
		if actor.current_health <= actor.get_runtime_max_health() * phase_two_ratio:
			actor.encounter_phase = 2
	if actor.is_dead or not actor.can_act() or actor.get_action_version() != cue_action_version or not runtime.model.result.is_empty():
		body.cancel_committed_attack()
		if is_instance_valid(runner): runner.cancel()


func busy() -> bool:
	return is_instance_valid(runner) or (is_instance_valid(body) and body.is_attack_committed())


func try_cast(target: Entity, has_line: bool = true) -> bool:
	if busy() or templates.is_empty() or rest_remaining > 0.0: return false
	if not runtime.model.result.is_empty() or not actor.can_act() or actor.is_movement_locked() or not is_instance_valid(target) or not target.can_be_targeted(): return false
	var index: int = _choose(target, has_line)
	if index < 0: return false
	_select(index)
	cast_target = target
	relocation_moved = false
	sequence_completed = false
	if not actor.combat_facing_enabled: actor.facing = actor.global_position.direction_to(target.global_position)
	cue_action_version = actor.get_action_version()
	runner = AuthorityAbilityRunner.new()
	runner.scene_instantiator = scene_instantiator
	add_child(runner)
	var task: AuthorityAbilityRunner = runner
	task.completed.connect(_finished.bind(task), CONNECT_ONE_SHOT)
	if not task.start(packed, actor, _setup):
		_finished(task)
		return false
	cooldown = maxf(template.cooldown * (1.0 - clampf(actor.stats_controller.get_stat("cooldown_reduction"), 0.0, 0.9)), 0.05) if template.cooldown > 0.0 else 0.0
	cooldown_times[index] = cooldown
	if index != relocation_index: next_index = (index + 1) % templates.size()
	actor.current_energy -= template.energy_cost
	actor.stats_controller.current_energy = actor.current_energy
	return true


## 各技能分别检查距离、能量和冷却；顺序模式跳过暂不可用项，不被首技能卡住。
func _choose(target: Entity, has_line: bool = true) -> int:
	if actor.anchored and relocation_retry <= 0.0 and cooldown_times[relocation_index] <= 0.0:
		if relocation_health - actor.current_health >= actor.get_runtime_max_health() * RELOCATION_DAMAGE_RATIO:
			var point: Variant = _find_relocation(target)
			if point is Vector2:
				relocation_point = point
				return relocation_index
			relocation_retry = 1.5
	var available: Array[int] = []
	var distance: float = actor.global_position.distance_to(target.global_position)
	for offset: int in range(templates.size()):
		var index: int = (next_index + offset) % templates.size() if selection_mode == 1 else offset
		var ability: Ability = templates[index]
		if cooldown_times[index] > 0.0 or actor.current_energy < ability.energy_cost: continue
		if index == relocation_index or not ability.can_ai_cast_at_distance(distance, fallback_range): continue
		if not has_line and ability.ai_requires_line_of_sight: continue
		available.append(index)
	return available[random.randi_range(0, available.size() - 1)] if selection_mode == 2 and not available.is_empty() else (available[0] if not available.is_empty() else -1)


func _select(index: int) -> void:
	current_index = index
	template = templates[index]
	packed = scenes[index]
	overlap_query = queries[index]
	cooldown = cooldown_times[index]


func _setup(context: AbilityContext) -> void:
	context.bind_execution_scope(scope)
	context.targets = [cast_target] if is_instance_valid(cast_target) else []
	context.locked_direction = actor.facing
	context.input_snapshot = SkillInputSnapshot.from_directions(actor.global_position, actor.facing, Vector2.ZERO)
	context.target_candidates_provider = _candidates
	context.presentation_receiver = _present
	context.damage_receiver = _submit
	context.status_receiver = _apply_status
	# 即使生成端未就绪也注入拒绝端，禁止回退单人生成路径。
	context.enemy_spawn_receiver = _spawn_enemy
	context.summon_random = summon_random
	context.teleport_receiver = _teleport
	context.manifest_receiver = _manifest
	context.overlap_targets_provider = overlap_query.collect
	if actor.anchored:
		context.encounter_map = encounter_map
		context.radial_manifest_receiver = _radial
		context.landing_manifest_receiver = _landing
		context.anchor_candidates_provider = _planned_anchor
		context.anchor_move_receiver = _move_to_anchor
		if current_index == relocation_index:
			var move: AbilityRelocateToAnchor = context.ability.get_node("Sequence/Move") as AbilityRelocateToAnchor
			move.minimum_player_distance = RELOCATION_PLAYER_GAP
		var sequence: AbilityTimedSequence = context.ability.get_node_or_null("Sequence") as AbilityTimedSequence
		if sequence != null: sequence.sequence_finished.connect(_on_encounter_done)
	for key: String in ["id", "cooldown", "energy_cost", "ai_min_cast_distance", "ai_max_cast_distance"]:
		context.ability.set(key, template.get(key))


func _find_relocation(target: Entity) -> Variant:
	var move: AbilityRelocateToAnchor = templates[relocation_index].get_node("Sequence/Move") as AbilityRelocateToAnchor
	var teammates: Array = _candidates()
	var candidates: Array[Vector2] = anchors.duplicate()
	var start: float = summon_random.randf() * TAU
	for index: int in 20:
		candidates.append(target.global_position + Vector2.RIGHT.rotated(start + TAU * index / 20.0) * 124.0)
	for point: Vector2 in candidates:
		if _anchor_on_screen(point, target) and move.is_authority_candidate_safe(actor, encounter_map, teammates, point, RELOCATION_PLAYER_GAP):
			return point
	return null


func _anchor_on_screen(point: Vector2, target: Entity) -> bool:
	if not is_instance_valid(target) or not target.can_be_targeted(): return false
	var offset: Vector2 = (point - target.global_position).abs()
	return offset.x <= RELOCATION_VIEW_HALF.x and offset.y <= RELOCATION_VIEW_HALF.y


func _planned_anchor() -> Array[Vector2]:
	return [relocation_point]


func _move_to_anchor(point: Vector2) -> void:
	if not runtime.model.result.is_empty() or not actor.can_act() or not _anchor_on_screen(point, cast_target): return
	body.global_position = point
	body.velocity = Vector2.ZERO
	body.target_position = body.position
	actor.global_position = point
	teleport_sequence += 1
	relocation_health = actor.current_health
	relocation_moved = true


func _landing(scene: PackedScene, point: Vector2) -> void:
	if not is_instance_valid(runner) or runner.context == null: return
	runtime.manifests.profile_factory = scene_instantiator
	runtime.manifests.launch(scene, runner.context, actor.global_position, Vector2.ZERO, 1.0, {}, {}, point)


func _radial(scene: PackedScene, radius: float, directions: Array[Vector2]) -> void:
	if not is_instance_valid(runner) or runner.context == null: return
	runtime.manifests.launch_ring(scene, runner.context, radius, directions, scene_instantiator)


func _on_encounter_done(_context: AbilityContext, completed: bool) -> void:
	sequence_completed = completed
	if not completed or actor.is_dead: return
	if current_index == relocation_index:
		relocation_retry = 4.0 if relocation_moved else 2.0
		if relocation_moved: completed_attacks = 0
	else: completed_attacks += 1


func _candidates() -> Array:
	runtime.synchronize()
	return runtime.players.values()


func _spawn_enemy(scene: PackedScene, point: Vector2, component: AbilitySummonEnemies, guard: Callable) -> bool:
	if not runtime.model.result.is_empty() or not guard.is_valid() or not guard.call(): return false
	return bool(enemy_spawn_receiver.call(scene, point, component, guard)) if enemy_spawn_receiver.is_valid() else false


func _manifest(scene: PackedScene, position: Vector2, direction: Vector2, multiplier: float) -> void:
	if not is_instance_valid(runner) or runner.context == null: return
	runtime.manifests.profile_factory = scene_instantiator
	runtime.manifests.launch(scene, runner.context, position, direction, multiplier)


func _teleport(component: AbilityTeleportBehindTarget, target: Entity) -> Variant:
	if not runtime.model.result.is_empty() or not actor.can_act() or not teleport_receiver.is_valid(): return null
	if not runtime.players.values().has(target) or not target.can_be_targeted(): return null
	var point: Variant = teleport_receiver.call(component, target)
	if not point is Vector2 or not point.is_finite(): return null
	body.global_position = point
	body.target_position = body.position
	body.velocity = Vector2.ZERO
	body.route.clear()
	body.route_timer = 0.0
	actor.global_position = point
	if component.face_target_after_teleport: actor.facing = point.direction_to(target.global_position)
	teleport_sequence += 1
	return point


## 复用原伤害结算前验证本场阵营、战斗状态与联机闪避/复活保护。
func _submit(request: SkillDamageRequest) -> bool:
	if not runtime.model.result.is_empty() or actor.is_dead or request.source != actor: return false
	var peer: Variant = runtime.players.find_key(request.target)
	if peer == null or bool(runtime.model.presentation(peer).get("invulnerable", false)): return false
	return EntitySkillDamage.submit(request)


func _present(kind: StringName, component: Node, parameters: Dictionary) -> void:
	if kind in [&"telegraph", &"manifest", &"afterimage", &"sound", &"encounter_warning"]:
		# setup期间runner已创建；组件提示总是来自本次实际执行的原技能树。
		_record_cue(kind, component, parameters)
	if kind == &"animation" and (component is AbilityAnimationRunner or component is AbilityTimedSequence):
		body.set_meta("native_attack_animation", component.animation_name)
		body.play_committed_attack(StringName(component.animation_name))
	elif kind == &"sound" and component is AbilityPlaySound:
		sound_sequence += 1
		if play_sounds and component.audio_config != null:
			AudioController.play(component.audio_config, body.global_position)


func _apply_status(target: Node, data: StatusData, stacks: int, duration: float, source_id: StringName) -> void:
	if not runtime.model.result.is_empty() or actor.is_dead or not actor.can_act(): return
	var peer: Variant = runtime.players.find_key(target)
	if peer == null or not is_instance_valid(target) or not target.can_be_targeted(): return
	if bool(runtime.model.presentation(peer).get("invulnerable", false)): return
	target.status_controller.add_status(data, actor, source_id, stacks, duration)
	runtime.synchronize()


func _record_cue(kind: StringName, component: Node, parameters: Dictionary) -> void:
	var duration: float = 0.0
	if kind == &"encounter_warning":
		duration = parameters.get("lifetime", 0.0)
		if component is AbilityRelocateToAnchor: duration += component.reappear_duration
	if component is AbilityEnemyTelegraph:
		duration = component.warning_duration
	elif component is AbilitySpawnAfterimage:
		duration = component.lifetime
	elif component is AbilityPlaySound and component.audio_config != null:
		duration = 0.5
	elif component is AbilitySpawnManifest and component.presentation_only and component.manifest_scene != null:
		var visual: Node2D = CoopManifestVisual.create(component.manifest_scene)
		if visual != null:
			duration = CoopManifestVisual.duration(visual)
			visual.free()
	var data: Dictionary = parameters.duplicate()
	if not data.has("position"): data["position"] = body.global_position
	if not data.has("direction"): data["direction"] = actor.facing
	cues.record(kind, String(runner.ability.get_path_to(component)), current_index, data, duration)


func _finished(task: AuthorityAbilityRunner) -> void:
	if runner == task:
		runner = null
		if is_instance_valid(actor) and actor.anchored:
			if not sequence_completed: rest_remaining = interrupted_recovery
			if current_index == relocation_index and not relocation_moved: relocation_retry = maxf(relocation_retry, 2.0)
			if is_instance_valid(body):
				body.cancel_committed_attack()
				body.remove_meta("native_attack_animation")
	if is_instance_valid(task): task.queue_free()


func stop_battle() -> void:
	scope.close()
	cues.tick(0.0, true)
	if is_instance_valid(body): body.cancel_committed_attack()
	if is_instance_valid(runner): runner.cancel()


func _exit_tree() -> void:
	stop_battle()
	for value: Variant in templates:
		if is_instance_valid(value): value.free()
	templates.clear()
