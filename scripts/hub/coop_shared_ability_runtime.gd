## 联机权威环境适配：付费后交给通用执行器运行原Ability组件树，不重写具体技能的时序和效果。
class_name CoopSharedAbilityRuntime
extends Node

signal cue_emitted(data: Dictionary)
signal player_hurt(id: int)
var model: CoopCombatState
var avatars: Dictionary
var enemies: Dictionary
var players: Dictionary = {}
var targets: Dictionary = {}
var runners: Dictionary = {}
## 可选场景覆盖仅用于隔离测试；正常按已登记技能数据加载。
var scene: PackedScene
var serial: int = 0
var scene_instantiator: Callable
var enemy_feedback: Dictionary = {}
var consumables: Dictionary = {}
var member_provider: Callable
var persistent_members: Dictionary = {}
var manifests: CoopManifestRuntime = CoopManifestRuntime.new()
var damage_feedback: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
var formation: CoopFormationController = CoopFormationController.new()
var axe_stock: CoopAxeStock = CoopAxeStock.new()


func _process(delta: float) -> void:
	damage_feedback.tick(delta)
	if model != null and not model.result.is_empty() and formation.model != null: formation.clear()
	if model != null and not model.result.is_empty() and axe_stock.model != null: axe_stock.clear()


func configure(state: CoopCombatState, bodies: Dictionary, opponents: Dictionary, members: Array) -> void:
	model = state
	avatars = bodies
	enemies = opponents
	for member: Dictionary in members:
		var id: int = int(member["peer_id"])
		var key: String = str(member["character_id"])
		var persistent: CoopRunMember = member_provider.call(id) if member_provider.is_valid() else null
		if persistent != null: persistent_members[id] = persistent
		var data: StatsData = (persistent.stats if persistent != null else CoopSkillCatalog.character_stats(key)).duplicate(true) as StatsData
		players[id] = _entity(avatars[id], data, true, id)
		var port: CoopAbilityModifierPort = CoopAbilityModifierPort.new()
		port.model = model
		port.peer_id = id
		players[id].add_child(port)
		players[id].ability_modifier_port = port
	for id: int in enemies.keys():
		var data: StatsData = (load("res://resource/enemy/skeleton.tres") as StatsData).duplicate(true) as StatsData
		targets[id] = _entity(enemies[id], data, false, id)
		model.enemy_max_health[id] = targets[id].stats_controller.get_stat("max_health")
		model.enemies[id] = targets[id].current_health
		targets[id].resource_updated = _refresh_enemy_health.bind(id)
	_configure_enemy_feedback()
	manifests.targets = targets
	manifests.players = players
	manifests.player_protected = _player_protected
	model.register_executor(&"shared_ability", request, cancel, visual)
	for id: int in players.keys():
		var actor: CoopAuthorityEntity = players[id]
		var persistent: CoopRunMember = persistent_members.get(id)
		if persistent != null: persistent.restore_actor(actor)
		_refresh_player_resources(id)
		actor.resource_updated = _refresh_player_resources.bind(id)
		var character_id: String = ""
		for member: Dictionary in members:
			if int(member["peer_id"]) == id: character_id = str(member["character_id"])
		var inventory: CoopConsumableRuntime = CoopConsumableRuntime.new()
		if persistent != null: inventory.configure(actor, persistent.equipment, true)
		else: inventory.configure_character(actor, CoopLobbyRules.get_character(character_id) as Character, true)
		consumables[id] = inventory
		inventory.manifest_executor = _use_manifest.bind(id)
		if persistent != null:
			CoopLuckRelic.refresh(actor, persistent.inventory, inventory.equipment)
			actor.lethal_hit_guard = CoopLuckRelic.spend_upgrade.bind(actor, persistent.inventory, inventory.equipment)
	model.skills.energy_changed.connect(_energy_changed)
	model.skills.cooldown_provider = _cooldown
	formation.configure(model, players, persistent_members)
	axe_stock.configure(model, players, manifests)
	synchronize()


func _cooldown(id: int, slot: int, duration: float) -> float:
	var actor: CoopAuthorityEntity = players.get(id)
	var port: CoopAbilityModifierPort = actor.get_ability_modifier_port() as CoopAbilityModifierPort if is_instance_valid(actor) else null
	return port.cooldown(slot, duration) if port != null else duration


func can_collect_pickup(id: int) -> bool:
	var actor: CoopAuthorityEntity = players.get(id)
	return model != null and model.result.is_empty() and is_instance_valid(actor) and not actor.is_dead and float(model.players.get(id, 0.0)) > 0.0


func apply_pickup(collector: int, kind: int) -> void:
	if kind not in [0, 1] or not can_collect_pickup(collector): return
	var member: CoopRunMember = persistent_members.get(collector)
	var share: bool = member != null and member.skill_progression.passives.has("047")
	for id: int in players:
		if (id != collector and not share) or not can_collect_pickup(id): continue
		var actor: CoopAuthorityEntity = players[id]
		if kind == 0:
			actor.apply_heal(5.0)
		else:
			var before: float = actor.current_energy
			actor.current_energy = minf(before + 5.0, actor.max_energy)
			actor.stats_controller.current_energy = actor.current_energy
			_refresh_player_resources(id)
			actor.show_heal_popup(actor.current_energy - before, Color(0.48, 0.78, 1.0))


func _configure_enemy_feedback() -> void:
	var original: Node = (load("res://entity/enemy/skeleton.tscn") as PackedScene).instantiate()
	for id: int in targets.keys():
		_add_enemy_feedback(id, original)
	original.free()


## 后续波次也要登记真实属性与受击/削韧控制器，且共享目标字典不能换成副本。
func add_enemy(id: int, body: CoopCombatEnemy, original: Node, external: bool = false) -> bool:
	if targets.has(id) or not model.result.is_empty(): return false
	var source: StatsController = original.get_node_or_null("StatsController") as StatsController
	if source == null or source.stats_data == null: return false
	var actor: CoopAuthorityEntity = _entity(body, source.stats_data.duplicate(true) as StatsData, false, id)
	if not model.register_enemy(id, actor.current_health, external):
		actor.queue_free()
		return false
	targets[id] = actor
	actor.resource_updated = _refresh_enemy_health.bind(id)
	actor.synchronize(actor.current_health)
	_add_enemy_feedback(id, original)
	return true


func _add_enemy_feedback(id: int, original: Node) -> void:
	if not enemies[id] is CoopCombatEnemy: return
	var adapter: CoopEnemyFeedbackAdapter = CoopEnemyFeedbackAdapter.new()
	add_child(adapter)
	adapter.configure(targets[id], enemies[id], original)
	adapter.action_interrupted.connect(_interrupt_enemy.bind(id))
	enemy_feedback[id] = adapter
	(enemies[id] as CoopCombatEnemy).maximum_health = float(model.enemy_max_health[id])
	(enemies[id] as CoopCombatEnemy).label.hide()


func _player_protected(id: int) -> bool:
	return not model.result.is_empty() or bool(model.presentation(id).get("invulnerable", false))


func _interrupt_enemy(id: int) -> void:
	var body: CoopCombatEnemy = enemies.get(id) as CoopCombatEnemy
	if body != null:
		body.cancel_committed_attack()
		body.windup = 0.0
		body.velocity = Vector2.ZERO


func tick_consumables(delta: float) -> void:
	axe_stock.tick()
	formation.tick(delta)
	manifests.profile_factory = scene_instantiator
	manifests.tick(delta)
	for inventory: CoopConsumableRuntime in consumables.values():
		inventory.active = model.result.is_empty()
		inventory.tick(delta)


## 消耗品与主动技能共用实体适配器。成功生成后才允许消耗物品和启动冷却。
func _use_manifest(relic: Relic, aim: Vector2, id: int) -> bool:
	var effect: UseSpawnManifestEffect = relic.effects[0] as UseSpawnManifestEffect
	if effect == null: return false
	if aim.distance_squared_to(players[id].global_position) <= 0.001: aim = players[id].global_position + players[id].get_facing_direction() * 100.0
	var context: AbilityContext = AbilityContext.new(players[id], null)
	context.bind_execution_scope(model.execution_scopes[id])
	context.targets = [aim]
	context.input_snapshot = SkillInputSnapshot.from_directions(players[id].global_position, aim - players[id].global_position, Vector2.ZERO)
	var overrides: Dictionary = effect.manifest_property_overrides.duplicate()
	if relic.leveltip == Relic.LevelTip.LEVELUP: overrides.merge(effect.levelup_manifest_property_overrides, true)
	manifests.profile_factory = scene_instantiator
	return manifests.launch(effect.manifest_scene, context, players[id].global_position + effect.spawn_offset, players[id].global_position.direction_to(aim), effect.scale_multiplier, overrides)


func use_consumable(id: int, slot: int, revision: int, aim: Vector2) -> Dictionary:
	if not model.can_execute(id) or not consumables.has(id): return {"ok": false, "reason": "inactive"}
	synchronize()
	var result: Dictionary = (consumables[id] as CoopConsumableRuntime).try_use(slot, revision, aim)
	if result.get("ok", false): _refresh_player_resources(id)
	return result


func consumable_snapshot() -> Dictionary:
	var rows: Dictionary = {}
	for id: int in consumables.keys():
		var inventory: CoopConsumableRuntime = consumables[id]
		inventory.active = model.can_execute(id)
		rows[id] = inventory.snapshot()
	return rows


func feedback_snapshot(id: int) -> Dictionary:
	var adapter: CoopEnemyFeedbackAdapter = enemy_feedback.get(id)
	return adapter.snapshot() if adapter != null else {}


func refresh_enemy_animation(id: int) -> void:
	var adapter: CoopEnemyFeedbackAdapter = enemy_feedback.get(id)
	if adapter != null: adapter.presenter.refresh_animation()


func _refresh_player_resources(id: int) -> void:
	var actor: CoopAuthorityEntity = players.get(id)
	if not is_instance_valid(actor): return
	var stats: StatsController = actor.stats_controller
	model.player_max_health[id] = maxf(stats.get_stat("max_health"), 1.0)
	model.players[id] = clampf(actor.current_health, 0.0, model.player_max_health[id])
	model.skills.max_energy[id] = maxf(stats.get_stat("max_energy"), 0.0)
	model.skills.energy[id] = clampf(stats.current_energy, 0.0, model.skills.max_energy[id])
	model.skills.cooldown_reduction[id] = stats.get_stat("cooldown_reduction")
	model.formula_stats[id] = SkillStatSnapshot.from_reader(stats.get_stat)
	model.skills.regen_profiles[id] = {"period": CoopSkillCatalog.ENERGY_RECOVERY.interval, "amount": maxf(stats.get_stat("energy_regen_tick_value") * stats.get_stat("energy_regen_multiplier", 1.0), 0.0)}
	if is_instance_valid(actor.body) and actor.body is CoopMapPlayer: actor.body.move_speed = maxf(stats.get_stat("move_speed"), 0.0)


func _energy_changed(id: int, amount: float) -> void:
	var actor: CoopAuthorityEntity = players.get(id)
	if not is_instance_valid(actor): return
	actor.current_energy = amount
	actor.stats_controller.current_energy = amount


func _refresh_enemy_health(id: int) -> void:
	var actor: CoopAuthorityEntity = targets.get(id)
	if not is_instance_valid(actor) or not model.result.is_empty(): return
	model.enemy_max_health[id] = actor.get_runtime_max_health()
	model.enemies[id] = actor.current_health


func _entity(body: CharacterBody2D, data: StatsData, side: bool, id: int) -> CoopAuthorityEntity:
	var actor: CoopAuthorityEntity = CoopAuthorityEntity.new()
	actor.configure(body, data, side, _resolved.bind(side, id))
	actor.damage_feedback_receiver = _record_damage_feedback.bind(actor, side, id)
	actor.heal_feedback_receiver = _record_heal_feedback.bind(actor, side, id)
	add_child(actor)
	return actor


func _record_damage_feedback(data: DamageData, actor: CoopAuthorityEntity, side: bool, id: int) -> void:
	if data == null or not is_instance_valid(actor) or not is_instance_valid(actor.body): return
	var color: Color = data.get_damage_type_color(actor.damage_text_color)
	if data.is_crit: color = actor.crit_damage_text_color
	if data.is_miss: color = actor.miss_damage_text_color
	var text: String = "miss" if data.is_miss else str(int(data.get_display_damage()))
	var point: Vector2 = actor.body.global_position + Vector2(0, -actor.get_height() * absf(actor.body.global_scale.y) * 0.5)
	var impact: String = PixelfxLibrary.damage_effect(data)
	var facing: int = PixelfxLibrary.hit_facing(data.source.global_position, actor.global_position) if is_instance_valid(data.source) else 1
	damage_feedback.record(id if side else -id - 1, point, text, color, not data.is_miss and data.final_damage > 0.0, "damage", impact, facing)


## 共享原生治疗入口的结果；客户端只消费表现事件，不再次回血。
func _record_heal_feedback(amount: float, color: Color, actor: CoopAuthorityEntity, side: bool, id: int) -> void:
	if not is_instance_valid(actor) or not is_instance_valid(actor.body): return
	if not is_finite(amount) or amount <= 0.0: return
	var point: Vector2 = actor.body.global_position + Vector2(0, -actor.get_height() * absf(actor.body.global_scale.y) * 0.5)
	damage_feedback.record(id if side else -id - 1, point, "+%s" % int(amount), color, false, "heal")


func synchronize() -> void:
	for id: int in players.keys():
		players[id].synchronize(float(model.players.get(id, 0.0)))
		_energy_changed(id, float(model.skills.energy.get(id, 0.0)))
		var actor: CoopAuthorityEntity = players[id]
		model.controls[id] = {"action": not actor.can_act(), "movement": actor.is_movement_locked(), "frozen": not actor.animation_pause_sources.is_empty()}
		if not actor.can_act(): model.cancel_actions(id)
	for id: int in targets.keys(): targets[id].synchronize(float(model.enemies.get(id, 0.0)))
	if not model.result.is_empty():
		for actor: CoopAuthorityEntity in targets.values(): actor.status_controller.clear_all_statuses()


func _resolved(lost: float, side: bool, id: int) -> void:
	model.apply_damage(side, id, lost)
	if side and float(model.players.get(id, 0.0)) <= 0.0: formation.tick(0.0)
	if side and float(model.players.get(id, 0.0)) <= 0.0: axe_stock.tick()
	if side and float(model.players.get(id, 0.0)) <= 0.0:
		players[id].status_controller.remove_status(&"instant_injection")
	if side and lost > 0.0: player_hurt.emit(id)
	if not model.result.is_empty():
		formation.clear()
		for actor: CoopAuthorityEntity in players.values():
			actor.health_loss_blocked = true
			actor.status_controller.remove_status(&"instant_injection")
		for actor: CoopAuthorityEntity in targets.values(): actor.health_loss_blocked = true


## 原型弹丸也提交真实伤害事件，不能绕过护甲、闪避、受击和削韧组件。
func submit_hit(source_side: bool, source_id: int, target_id: int, damage: float, kind: StringName, poise: float) -> float:
	if not model.result.is_empty(): return 0.0
	var source: CoopAuthorityEntity = (players if source_side else targets).get(source_id)
	var target: CoopAuthorityEntity = (targets if source_side else players).get(target_id)
	if not is_instance_valid(source) or not is_instance_valid(target) or source.is_dead or target.is_dead: return 0.0
	if not source_side and bool(model.presentation(target_id).get("invulnerable", false)): return 0.0
	synchronize()
	var types: Array[int] = [DamageData.DamageType.PHYSICAL]
	if kind == &"fireball": types = [DamageData.DamageType.FIRE]
	elif kind in [&"bullet", &"missile", &"sidestep_bullet"]: types = [DamageData.DamageType.RANGED]
	var tags: Array[String] = ["melee" if kind in [&"slash", &"enemy_melee"] else "projectile"]
	var basic: bool = source_side and kind in [&"bullet", &"missile", &"slash"]
	if basic: tags.append("basic_attack")
	var scaling: DamageScalingRule = DamageScalingRule.new()
	# 与原技能的成长规则一致：物理按力量、子弹按半敏捷；火球额外按两倍智力。
	if kind == &"fireball": scaling.fire_formula = "intelligence * 2.0"
	if kind == &"missile": scaling.enabled = false
	var slot: int = 0 if source_side and basic else -1
	if source_side and not basic:
		var key: StringName = &"fireball" if kind == &"fireball" else &"scount_sidestep_shot"
		for equipped_slot: int in model.skills.loadouts.get(source_id, {}):
			if StringName(model.skills.loadouts[source_id][equipped_slot]) == key: slot = equipped_slot
	var event: DamageData = DamageData.create(damage, types, tags, source, target, true, scaling, kind, slot, poise)
	if source_side:
		var definition: CoopSkillDefinition = model.skills.definition(source_id, slot)
		if definition != null and definition.source_data() != null:
			event.source_ability_id = StringName(definition.source_data().get("id"))
			event.skill_element_tags = (definition.source_data() as ActiveSkillData).get_element_tags()
	var before: float = target.current_health
	target.apply_damage(event)
	return maxf(before - target.current_health, 0.0)


func enemy_can_act(id: int) -> bool:
	var actor: CoopAuthorityEntity = targets.get(id)
	return is_instance_valid(actor) and actor.can_act()


func revive_player(id: int) -> bool:
	var actor: CoopAuthorityEntity = players.get(id)
	if not is_instance_valid(actor) or not model.result.is_empty() or float(model.players.get(id, 1.0)) > 0.0: return false
	actor.status_controller.clear_all_statuses()
	if not model.revive_player(id): return false
	actor.is_dead = false
	actor.health_loss_blocked = false
	actor.grant_invulnerability(2.0)
	synchronize()
	if is_instance_valid(actor.passive_controller): actor.passive_controller.call("restore_statuses")
	return true


func request(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	if not model.can_execute(id) or runners.has(id) or not players.has(id): return false
	var definition: CoopSkillDefinition = model.skills.definition(id, slot)
	if definition == null or definition.executor_key != &"shared_ability": return false
	var selected: PackedScene = scene if scene != null else definition.ability_scene()
	if selected == null: return false
	if not players[id].can_act(): return false
	var source: Resource = definition.source_data()
	if source != null and "stock_manifest" in source and not axe_stock.can_grant(id, source): return false
	if definition.skill_id == &"instant_injection" and manifests.normal_count() >= CoopManifestRuntime.LIMIT: return false
	var previous_energy: float = float(model.skills.energy[id])
	var previous_cooldown: float = float(model.skills.times(slot).get(id, 0.0))
	if not model.skills.enqueue(id, slot, sequence, aim, movement): return false
	var paid: Dictionary = model.skills.consume(id, slot)
	if paid.is_empty(): return false
	synchronize()
	var runner: AuthorityAbilityRunner = AuthorityAbilityRunner.new()
	runner.scene_instantiator = scene_instantiator
	add_child(runner)
	runners[id] = runner
	runner.completed.connect(_finished.bind(id, runner), CONNECT_ONE_SHOT)
	players[id].facing = aim.normalized()
	if runner.start(selected, players[id], _setup.bind(id, slot, paid["aim"], runner)): return true
	# 实例化失败时尚未执行任何效果；恢复成本但保留已接收序号，拒绝重复包。
	model.skills.energy[id] = previous_energy
	_energy_changed(id, previous_energy)
	model.skills.times(slot)[id] = previous_cooldown
	_finished(id, runner)
	return false


func _setup(context: AbilityContext, id: int, slot: int, aim: Vector2, runner: AuthorityAbilityRunner) -> void:
	var definition: CoopSkillDefinition = model.skills.definition(id, slot)
	context.ability.apply_skill_data(definition.source_data() as ActiveSkillData)
	context.ability.runtime_slot_index = slot
	# 上下文早于资源绑定创建，必须在这里同步元素快照，不能遗漏后来配置的技能元素。
	context.element_tags = context.ability.get_element_tags()
	context.cast_record.is_basic_attack = context.ability.skill_data.is_basic_attack
	context.bind_execution_scope(model.execution_scopes[id])
	context.input_snapshot = SkillInputSnapshot.from_directions(context.caster.global_position, aim, Vector2.ZERO)
	context.locked_direction = aim
	context.target_candidates_provider = _candidates
	context.presentation_receiver = _cue.bind(id, String(definition.skill_id), runner)
	context.manifest_receiver = _spawn_manifest.bind(runner)
	if "stock_manifest" in definition.source_data(): context.team_stock_receiver = axe_stock.grant.bind(id, definition.source_data())


func _spawn_manifest(packed: PackedScene, position: Vector2, direction: Vector2, multiplier: float, runner: AuthorityAbilityRunner) -> void:
	manifests.profile_factory = scene_instantiator
	if is_instance_valid(runner) and runner.context != null: manifests.launch(packed, runner.context, position, direction, multiplier)


func _candidates() -> Array:
	synchronize()
	return targets.values()


func _cue(kind: StringName, component: Node, parameters: Dictionary, id: int, skill: String, runner: AuthorityAbilityRunner) -> void:
	serial += 1
	cue_emitted.emit({"serial": serial, "peer": id, "skill": skill, "kind": String(kind),
		"component": String(runner.ability.get_path_to(component)), "position": parameters.get("position", players[id].global_position), "direction": parameters.get("direction", players[id].facing)})


func visual(id: int, _slot: int) -> Dictionary:
	var actor: CoopAuthorityEntity = players.get(id)
	return {"phase": "cast" if runners.has(id) else "", "blocks_movement": is_instance_valid(actor) and actor.is_movement_locked(), "blocks_basic": runners.has(id), "facing": actor.facing if is_instance_valid(actor) else Vector2.ZERO}


func cancel(id: int) -> void:
	var runner: AuthorityAbilityRunner = runners.get(id)
	if is_instance_valid(runner): runner.cancel()


func _finished(id: int, runner: AuthorityAbilityRunner) -> void:
	if runners.get(id) == runner: runners.erase(id)
	runner.queue_free()


func enemy_speed(id: int) -> float:
	var actor: CoopAuthorityEntity = targets.get(id)
	# 保持原型42基础移动节奏，但减速比例来自真实属性和真实虚弱状态。
	if not is_instance_valid(actor): return 42.0
	if not model.wave_info.is_empty(): return maxf(actor.stats_controller.get_stat("move_speed"), 0.0)
	var data: StatsData = actor.stats_controller.stats_data
	var original: float = data.base_move_speed + float(data.speed) * 10.0
	return 42.0 * maxf(actor.stats_controller.get_stat("move_speed"), 0.0) / maxf(original, 1.0)


func enemy_locked(id: int) -> bool:
	var actor: CoopAuthorityEntity = targets.get(id)
	return is_instance_valid(actor) and actor.is_movement_locked()


func _exit_tree() -> void:
	axe_stock.clear()
	formation.clear()
	for id: int in runners.keys(): cancel(id)
	for inventory: CoopConsumableRuntime in consumables.values(): inventory.active = false
	for actor: CoopAuthorityEntity in players.values():
		if not is_instance_valid(actor): continue
		actor.damage_feedback_receiver = Callable()
		actor.heal_feedback_receiver = Callable()
		actor.resource_updated = Callable()
		actor.lethal_hit_guard = Callable()
		if is_instance_valid(actor.status_controller): actor.status_controller.clear_all_statuses()
	for actor: CoopAuthorityEntity in targets.values():
		if is_instance_valid(actor):
			actor.damage_feedback_receiver = Callable()
			actor.heal_feedback_receiver = Callable()
			actor.resource_updated = Callable()
		if is_instance_valid(actor) and is_instance_valid(actor.status_controller): actor.status_controller.clear_all_statuses()
	if model != null:
		model.skills.cooldown_provider = Callable()
		for registry: Dictionary in [model.handlers, model.cancellers, model.presenters, model.receivers]: registry.erase(&"shared_ability")
