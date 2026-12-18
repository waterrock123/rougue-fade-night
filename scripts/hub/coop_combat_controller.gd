## 测试战斗编排：仅房主推进AI、扫掠子弹和扣血，客户端只重建显示。
class_name CoopCombatController
extends Node

const BULLET_TEXTURE: Texture2D = preload("res://assets/GunsPack/Bullets/PistolAmmoSmall.png")
const MAGIC_ATLAS: Texture2D = preload("res://assets/特效/Effect and Bullet 16x16/Effect and Bullet 16x16/Purple Effect and Bullet 16x16.png")
var magic_texture: AtlasTexture
var slash_frames: SpriteFrames
var slash_visuals: Dictionary = {}
var basic_sound: CoopBasicSoundPresenter = CoopBasicSoundPresenter.new()
var area_visuals: Dictionary = {}
var shock_visual_scene: PackedScene
var explosion_visual_scene: PackedScene
var slash_hit_visual_scene: PackedScene
const FIRE_TEXTURE: Texture2D = preload("res://assets/FB00_nyknck/FB00_nyknck/FB001.png")
var projectile_presenter: CoopProjectilePresenter = CoopProjectilePresenter.new()
var sidestep_runner: CoopSidestepRunner = CoopSidestepRunner.new()
var world: CoopDepartureWorld
var session: CoopLobbySession
var state: CoopCombatState = CoopCombatState.new()
var enemies: Dictionary = {}
var bullets: Dictionary = {}
var bullet_visuals: Dictionary = {}
var next_bullet: int = 0
var started: bool = false
const BossView := preload("res://scripts/ui/boss_encounter_view.gd")
var boss_view: BossView
var boss_id := -1
var intro_left := 0.0
var elapsed: float = 0.0
var navigation: BattleMap
var enemy_frames: SpriteFrames
var received_tick: int = 0
var send_tick: int = 0
var ending: bool = false
var shared_runtime: CoopSharedAbilityRuntime
var shared_presenter: CoopAbilityPresenter
var feedback_presenters: Dictionary = {}
var enemy_cue_presenters: Dictionary = {}
var consumable_rows: Dictionary = {}
var rescue: CoopRescueState = CoopRescueState.new()
var rescue_hurt: Dictionary = {}
var manifest_presenter: CoopManifestPresenter
var status_vfx_presenter: PixelfxStatusPresenter = PixelfxStatusPresenter.new()
var damage_presenter: CoopDamageFeedbackPresenter
var enemy_abilities: Dictionary = {}
var enemy_impact_audio: AudiioConfig
var enemy_configs: Dictionary = {}
var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
var preview_encounter: bool = false
var formation_presenter: CoopFormationPresenter = CoopFormationPresenter.new()
var axe_presenter: CoopAxeStockPresenter = CoopAxeStockPresenter.new()
var pickups: CoopBattlePickups = CoopBattlePickups.new()
var pickup_presenter: CoopPickupPresenter = CoopPickupPresenter.new()
var spawn_random: RandomNumberGenerator = RandomNumberGenerator.new()
var vault_bounties_pending: int = 0
var vault_bounty_retry: float = 0.0
var summon_queue: Array[Dictionary] = []


func setup(owner_world: CoopDepartureWorld) -> void:
	world = owner_world
	session = world.session
	state.expected_loadouts = CoopSkillCatalog.member_loadouts(session.departure.payload["players"])
	session.combat_action_requested.connect(_action)
	session.combat_snapshot_received.connect(_receive)
	session.consumable_requested.connect(_use_consumable)
	session.rescue_requested.connect(_rescue_input)
	# 只提取现有美术，不让原Enemy进入树，避免全局battle_completed等单人信号。
	for kind: int in range(CoopEnemyCatalog.SCENES.size()):
		var config: Node = (load(CoopEnemyCatalog.SCENES[kind]) as PackedScene).instantiate()
		if not CoopEnemySource.prepare(config):
			config.free()
			session.cancel_departure("敌人变体配置无效，已返回等候室。")
			return
		enemy_configs[kind] = config
	var source: Node = enemy_configs[0]
	enemy_frames = (source.get_node("AnimatedSprite2D") as AnimatedSprite2D).sprite_frames
	enemy_impact_audio = source.get_node("AbilityController/SkeletonSlash/DealDamageGroup/AbilityDealDamage/PlayImpactSound").audio_config
	var slash_source: Node = (load("res://scenes/ability/manifest/slash_ability_manifest.tscn") as PackedScene).instantiate()
	slash_frames = (slash_source.get_node("AnimatedSprite2D") as AnimatedSprite2D).sprite_frames
	slash_source.free()
	shock_visual_scene = load("res://scenes/ability/manifest/shock_wave_manifest.tscn") as PackedScene
	explosion_visual_scene = load("res://scenes/ability/manifest/guiren_fireball_explosion_visual.tscn") as PackedScene
	slash_hit_visual_scene = load("res://scenes/ability/manifest/pixelfx_slash_hit_visual.tscn") as PackedScene
	shared_presenter = CoopAbilityPresenter.new()
	add_child(shared_presenter)
	shared_presenter.configure(world, world.avatars)
	manifest_presenter = CoopManifestPresenter.new()
	manifest_presenter.world = world
	add_child(manifest_presenter)
	damage_presenter = CoopDamageFeedbackPresenter.new()
	add_child(damage_presenter)
	damage_presenter.configure(world, world.avatars)
	add_child(status_vfx_presenter)
	damage_presenter.enemy_targets = enemies
	session.ability_cue_received.connect(shared_presenter.present)
	magic_texture = AtlasTexture.new()
	magic_texture.atlas = MAGIC_ATLAS
	magic_texture.region = Rect2(160, 16, 16, 16)


func _start() -> void:
	started = true
	state.begin(world.avatars.keys(), state.expected_loadouts, session.mode == CoopLobbySession.Mode.HOSTING)
	if session.mode != CoopLobbySession.Mode.HOSTING:
		return
	state.skills.regen_profiles = CoopSkillCatalog.regeneration_profiles(session.departure.payload["players"])
	state.formula_stats = CoopSkillCatalog.stat_profiles(session.departure.payload["players"])
	if state.formula_stats.size() != world.avatars.size():
		session.cancel_departure("角色属性初始化失败，已返回等候室。")
		return
	navigation = BattleMap.new()
	navigation.ground_layers.append(world.get_node("GroundLayer") as TileMapLayer)
	navigation.obstacle_layer = world.get_node("ObstacleLayer") as TileMapLayer
	navigation.spawn_points_node = world.get_node_or_null("SpawnPoints")
	navigation.rebuild_navigation_grid()
	if not _configure_schedule():
		session.cancel_departure("战斗波次配置无效，已返回等候室。")
		return
	shared_runtime = CoopSharedAbilityRuntime.new()
	shared_runtime.formation.random.seed = int(session.departure.payload.get("seed", 0)) ^ session.departure.ticket
	add_child(shared_runtime)
	if is_instance_valid(session.journey): shared_runtime.member_provider = session.journey.get_member
	shared_runtime.configure(state, world.avatars, enemies, session.departure.payload["players"])
	session.battle_runtime = shared_runtime
	shared_runtime.cue_emitted.connect(session.broadcast_ability_cue)
	shared_runtime.player_hurt.connect(_player_hurt)
	rescue.configure(world.avatars.keys())
	_place_supply_pickups()
	for member: CoopRunMember in shared_runtime.persistent_members.values():
		vault_bounties_pending += member.vault_bounty_count
		member.vault_bounty_count = 0


func _place_supply_pickups() -> void:
	var anchor: CoopMapPlayer = _living_anchor()
	if anchor == null: return
	var reserved: Array[Vector2] = []
	for avatar: CoopMapPlayer in world.avatars.values(): reserved.append(avatar.position)
	for kind: int in range(2):
		var offset: Vector2 = Vector2(-64, 32) if kind == 0 else Vector2(64, 32)
		var point: Variant = _enemy_spawn(anchor.position + offset, reserved, 0, 5, 36.0)
		if point is Vector2:
			pickups.rows[kind] = point
			reserved.append(point)


func _configure_schedule() -> bool:
	var payload: Dictionary = session.departure.payload
	var battle: Resource
	if payload.has("battle_index"):
		battle = CoopCampaignRules.battle(int(payload.get("floor_index", 0)), int(payload.get("room_id", 0)) >> 2, int(payload["battle_index"]))
		if battle == null: return false
	var seed_value: int = int(payload.get("seed", 0)) ^ (int(payload.get("room_id", 0)) * 104729) ^ (int(payload.get("floor_index", 0)) * 130363)
	if battle != null and not schedule.configure(battle, seed_value): return false
	preview_encounter = battle == null or not CoopEnemyCatalog.supports(schedule)
	if preview_encounter:
		# 尚未适配的原阵容明确进入预演，不伪装成真实Boss或悄悄替换其技能。
		if not schedule.configure(load(CoopEnemyCatalog.PREVIEW) as Resource, seed_value): return false
	spawn_random.seed = seed_value ^ 49999
	return state.begin_waves(schedule.snapshot(preview_encounter))


func _create_enemy(id: int, point: Vector2, kind: int = 0) -> CoopCombatEnemy:
	var original: Node = enemy_configs[kind]
	var enemy: CoopCombatEnemy = CoopCombatEnemy.new()
	enemy.configure(id, (original.get_node("AnimatedSprite2D") as AnimatedSprite2D).sprite_frames)
	enemy.apply_original_config(original as Node2D)
	enemy.set_meta("kind", kind)
	enemy.position = point
	world.add_child(enemy)
	enemies[id] = enemy
	if enemy.boss_visual and boss_id < 0:
		boss_id = id
		var members: Array = session.departure.payload["players"]
		var roll_seed := hash([int(session.departure.payload["seed"]), session.departure.ticket, id])
		if session.mode == CoopLobbySession.Mode.HOSTING:
			intro_left = BossView.duration_for(members.size())
		boss_view = BossView.new()
		add_child(boss_view)
		boss_view.setup(enemy, original, intro_left, members, roll_seed)
	var cues: CoopEnemyCuePresenter = CoopEnemyCuePresenter.new()
	cues.world = world
	cues.body = enemy
	cues.source = original
	# 房主已在原组件触发时播放声音，快照只负责客户端声音，避免本机重复。
	cues.play_sounds = session.mode == CoopLobbySession.Mode.CONNECTED
	add_child(cues)
	enemy_cue_presenters[id] = cues
	enemy.display(CoopCombatState.ENEMY_HP, &"idle")
	if session.mode == CoopLobbySession.Mode.CONNECTED:
		var presenter: CoopEnemyFeedbackPresenter = CoopEnemyFeedbackPresenter.new()
		add_child(presenter)
		presenter.configure(null, enemy, original)
		feedback_presenters[id] = presenter
		enemy.label.hide()
	return enemy


func _step_waves(delta: float) -> bool:
	var alive: int = state.required_enemies_alive()
	for row: Dictionary in schedule.advance(delta, alive):
		if not _spawn_scheduled_enemy(row):
			session.cancel_departure("敌人生成或原技能注册失败，已安全返回等候室。")
			return false
	state.wave_info = schedule.snapshot(preview_encounter)
	state.wave_info["total"] += state.external_enemy_count
	return true


func _spawn_vault_bounties(delta: float) -> void:
	if vault_bounties_pending <= 0: return
	vault_bounty_retry -= delta
	if vault_bounty_retry > 0.0: return
	vault_bounty_retry = 0.5
	var kind: int = CoopEnemyCatalog.BOUNTY_KNIGHT
	var scene: PackedScene = load(CoopEnemyCatalog.SCENES[kind]) as PackedScene
	var bounty_gold: int = int(enemy_configs[kind].get("bounty_gold"))
	var pool: BountyEnemyPool = load("res://custom_resource/default_bounty_enemy_pool.tres") as BountyEnemyPool
	if pool != null:
		for entry: BountyEnemyEntry in pool.entries:
			if entry != null and CoopEnemyCatalog.kind(entry.enemy_scene) == kind:
				bounty_gold = entry.bounty_gold
				break
	var reserved: Array[Vector2] = []
	for body: CoopCombatEnemy in enemies.values():
		if body.health > 0.0: reserved.append(body.position)
	for player: CoopMapPlayer in world.avatars.values(): reserved.append(player.position)
	var anchor: Vector2 = _scheduled_anchor(null)
	while vault_bounties_pending > 0 and int(state.wave_info["total"]) < CoopWaveSchedule.MAX_ENEMIES:
		var point: Variant = _enemy_spawn(anchor, reserved, kind, 12, 42.0)
		if not point is Vector2: return
		var id: int = state.enemies.size()
		if not _register_spawn(scene, point, kind, true):
			session.cancel_departure("悬赏精英配置无效，已返回等候室。")
			return
		state.bounty_enemies[id] = true
		var body: CoopCombatEnemy = enemies[id]
		body.set_meta("bounty_origin", point)
		body.set_meta("bounty_gold", maxi(bounty_gold, 0))
		body.show_bounty_marker()
		shared_runtime.targets[id].damage_taken.connect(_bounty_hit.bind(id))
		vault_bounties_pending -= 1
		reserved.append(point)


func _bounty_hit(data: DamageData, id: int) -> void:
	var body: CoopCombatEnemy = enemies[id]
	if not is_instance_valid(data.source) or not shared_runtime.players.values().has(data.source): return
	if not body.has_meta("bounty_active"): body.route_timer = 0.0
	body.set_meta("bounty_active", true)
	if float(state.enemies[id]) > 0.0 or body.has_meta("bounty_paid"): return
	body.set_meta("bounty_paid", true)
	var member: CoopRunMember = shared_runtime.persistent_members.get(shared_runtime.players.find_key(data.source))
	if member == null: return
	member.gold = mini(member.gold + int(body.get_meta("bounty_gold", 0)), 1000000)
	member.version += 1


func _spawn_scheduled_enemy(row: Dictionary) -> bool:
	var kind: int = CoopEnemyCatalog.kind(row["scene"])
	if kind < 0: return false
	var reserved: Array[Vector2] = []
	for existing: CoopCombatEnemy in enemies.values():
		if existing.health > 0.0: reserved.append(existing.position)
	for player: CoopMapPlayer in world.avatars.values(): reserved.append(player.position)
	var entry: Resource = row.get("entry") as Resource
	var anchor: Variant = _scheduled_anchor(entry)
	if not anchor is Vector2:
		push_warning("联机固定出生点不存在：%s" % str(entry.get("marker_path")))
		return false
	var fixed_marker: bool = entry != null and int(entry.get("spawn_position_mode")) == 3
	if kind == CoopEnemyCatalog.ANCIENT_TREE:
		var original: AnchoredEncounterBoss = enemy_configs[kind] as AnchoredEncounterBoss
		var sizing: AbilityRelocateToAnchor = original.get_node("AbilityController/Relocation/Sequence/Move") as AbilityRelocateToAnchor
		var center: Variant = navigation.get_map_center_world()
		if center is Vector2: anchor = world.to_local(center) + Vector2(entry.get("spawn_offset") if entry != null else Vector2.ZERO)
		var boss_spawn: Variant = _enemy_spawn(anchor, reserved, kind, original.center_search_radius_cells, sizing.minimum_player_distance, sizing.clearance_cells)
		return boss_spawn is Vector2 and _register_spawn(row["scene"], boss_spawn, kind)
	var spawn: Variant = _enemy_spawn(anchor, reserved, kind)
	if not spawn is Vector2 and not fixed_marker:
		spawn = _enemy_spawn(_living_anchor().position + Vector2(80, 0), reserved, kind)
	if not spawn is Vector2: return false
	return _register_spawn(row["scene"], spawn, kind)


## 波次与技能召唤共享连续编号，不能拿预抽计划里的序号覆盖中途召唤的小怪。
func _register_spawn(scene: PackedScene, spawn: Vector2, kind: int, external: bool = false) -> bool:
	var id: int = state.enemies.size()
	var enemy: CoopCombatEnemy = _create_enemy(id, spawn, kind)
	if not shared_runtime.add_enemy(id, enemy, enemy_configs[kind], external): return false
	var executor: CoopEnemyAbilityRuntime = CoopEnemyAbilityRuntime.new()
	executor.enemy_spawn_receiver = _queue_summon
	executor.teleport_receiver = _enemy_teleport_position.bind(id)
	if kind == CoopEnemyCatalog.ANCIENT_TREE:
		executor.encounter_map = navigation
		executor.anchors = _encounter_anchors(enemy_configs[kind], enemy.global_position)
		executor.summon_random.seed = spawn_random.randi()
	executor.scene_instantiator = shared_runtime.scene_instantiator
	add_child(executor)
	# configure持有技能模板，故单独实例化，不拆走缓存场景中的孩子。
	var original: Node = shared_runtime.scene_instantiator.call(scene) if shared_runtime.scene_instantiator.is_valid() else scene.instantiate()
	var valid: bool = executor.configure(shared_runtime, id, original)
	original.free()
	enemy_abilities[id] = executor
	return valid


func _encounter_anchors(original: AnchoredEncounterBoss, origin: Vector2) -> Array[Vector2]:
	var points: Array[Vector2] = [origin]
	for marker: Node in get_tree().get_nodes_in_group(original.anchor_marker_group):
		if marker is Marker2D and world.is_ancestor_of(marker): points.append(marker.global_position)
	if points.size() == 1:
		for marker: Node in original.get_node("RelocationPoints").get_children():
			if marker is Marker2D: points.append(origin + world.global_transform.basis_xform(original.transform.basis_xform(marker.position)))
	return points


## 原组件只能申请白名单怪物；不在伤害/物理回调中直接改物理世界。
func _queue_summon(scene: PackedScene, point: Vector2, component: AbilitySummonEnemies, guard: Callable) -> bool:
	if session.mode != CoopLobbySession.Mode.HOSTING or not state.result.is_empty(): return false
	if not guard.is_valid() or not guard.call() or not point.is_finite(): return false
	if not component.register_to_enemy_spawner or not component.start_aggressive: return false
	var kind: int = CoopEnemyCatalog.kind(scene)
	if kind < 0 or kind == CoopEnemyCatalog.ANCIENT_TREE or summon_queue.size() >= 32: return false
	if int(state.wave_info.get("total", 256)) + summon_queue.size() >= CoopWaveSchedule.MAX_ENEMIES: return false
	# Callable不持有RefCounted上下文，队列必须保留它，否则瞬时技能结束后合法请求会丢失。
	summon_queue.append({"scene": scene, "kind": kind, "point": world.to_local(point), "guard": guard, "lifetime": guard.get_object(),
		"radius": clampi(component.safe_search_radius_cells, 0, 20), "clearance": clampi(component.spawn_clearance_cells, 0, 3),
		"separation": clampf(component.minimum_spawn_separation, 0.0, 128.0)})
	return true


func _step_summons() -> void:
	if not state.result.is_empty():
		summon_queue.clear()
		return
	for index: int in range(mini(summon_queue.size(), 4)):
		var row: Dictionary = summon_queue.pop_front()
		var guard: Callable = row["guard"]
		if not guard.is_valid() or not guard.call(): continue
		var reserved: Array[Vector2] = []
		for body: CoopCombatEnemy in enemies.values():
			if body.health > 0.0: reserved.append(body.position)
		for player: CoopMapPlayer in world.avatars.values(): reserved.append(player.position)
		var point: Variant = _enemy_spawn(row["point"], reserved, row["kind"], row["radius"], row["separation"], row["clearance"])
		if not point is Vector2: continue
		if not _register_spawn(row["scene"], point, row["kind"], true):
			session.cancel_departure("召唤敌人注册失败，已安全返回等候室。")
			return


func _scheduled_anchor(entry: Resource) -> Variant:
	var center: Vector2 = _living_anchor().position
	var low: float = 100.0
	var high: float = 180.0
	if entry != null:
		var mode: int = int(entry.get("spawn_position_mode"))
		if mode != 0: center = world.map_bounds.get_center()
		if mode == 2: return center + Vector2(entry.get("spawn_offset"))
		if mode == 3:
			var marker: Node2D = CoopEnemySpawnAnchor.marker(world, entry.get("marker_path"))
			if marker != null: return world.to_local(marker.global_position) + Vector2(entry.get("spawn_offset"))
			return null
		if float(entry.get("min_spawn_radius")) >= 0.0: low = float(entry.get("min_spawn_radius"))
		if float(entry.get("max_spawn_radius")) >= 0.0: high = float(entry.get("max_spawn_radius"))
	return center + Vector2.RIGHT.rotated(spawn_random.randf() * TAU) * spawn_random.randf_range(minf(low, high), maxf(low, high))


func _living_anchor() -> CoopMapPlayer:
	for id: int in world.avatars:
		if float(state.players.get(id, 0.0)) > 0.0: return world.avatars[id]
	return world.avatars.values()[0]


func _enemy_spawn(anchor: Vector2, reserved: Array[Vector2], kind: int = 0, search_radius: int = 7, separation: float = 20.0, clearance: int = 0) -> Variant:
	var query: PhysicsShapeQueryParameters2D = _enemy_spawn_query(kind)
	var local: Transform2D = query.transform
	for ring: int in range(search_radius + 1):
		for y: int in range(-ring, ring + 1):
			for x: int in range(-ring, ring + 1):
				if ring > 0 and absi(x) != ring and absi(y) != ring:
					continue
				var point: Vector2 = anchor + Vector2(x, y) * 16
				if not world._spawn_is_on_ground(point):
					continue
				if navigation != null and not navigation.is_world_position_in_playable_region(world.to_global(point)): continue
				if not _spawn_clearance_valid(point, clearance): continue
				var occupied: bool = false
				for previous: Vector2 in reserved:
					occupied = occupied or previous.distance_to(point) < separation
				query.transform = world.global_transform * Transform2D(0.0, point) * local
				if not occupied and world.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
					return point
	return null


func _spawn_clearance_valid(point: Vector2, clearance: int) -> bool:
	if clearance <= 0 or navigation == null: return true
	for y: int in range(-clearance, clearance + 1):
		for x: int in range(-clearance, clearance + 1):
			if not navigation.is_world_position_walkable(world.to_global(point + Vector2(x, y) * 16.0)): return false
	return true


## 瞬移允许越过施法者与目标间的障碍，但目标到背后落点必须在同一合法区域。
func _enemy_teleport_position(component: AbilityTeleportBehindTarget, target: Entity, id: int) -> Variant:
	if session.mode != CoopLobbySession.Mode.HOSTING or not state.result.is_empty() or navigation == null: return null
	if not enemies.has(id) or not shared_runtime.players.values().has(target) or not target.can_be_targeted(): return null
	var caster: CoopCombatEnemy = enemies[id]
	var approach: Vector2 = caster.global_position.direction_to(target.global_position)
	if approach.is_zero_approx(): approach = shared_runtime.targets[id].get_facing_direction()
	if approach.is_zero_approx(): approach = Vector2.RIGHT
	var angles: Array[float] = [0.0]
	for step: int in range(1, clampi(component.fallback_angle_steps, 0, 6) + 1):
		var angle: float = deg_to_rad(component.fallback_angle_step_degrees) * step
		angles.append(angle)
		angles.append(-angle)
	var reserved: Array[Vector2] = []
	for enemy: CoopCombatEnemy in enemies.values():
		if enemy.net_id != id and enemy.health > 0.0: reserved.append(enemy.position)
	for player: CoopMapPlayer in world.avatars.values(): reserved.append(player.position)
	for angle: float in angles:
		var direction: Vector2 = approach.rotated(angle)
		var desired: Vector2 = target.global_position + direction * component.behind_distance + Vector2(-direction.y, direction.x) * component.side_offset
		var point: Variant = _enemy_spawn(world.to_local(desired), reserved, int(caster.get_meta("kind", 0)), clampi(component.safe_search_radius_cells, 0, 4), 20.0, clampi(component.teleport_clearance_cells, 0, 3))
		if not point is Vector2: continue
		var global_point: Vector2 = world.to_global(point)
		if not navigation.is_world_segment_in_playable_region(target.global_position, global_point, component.teleport_clearance_cells): continue
		if not _clear_line(world.to_local(target.global_position), point): continue
		return global_point
	return null


func _enemy_spawn_query(kind: int) -> PhysicsShapeQueryParameters2D:
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.collision_mask = 1
	var config: Node2D = enemy_configs.get(kind) as Node2D
	var collider: CollisionShape2D = config.get_node_or_null("BodyCollisionShape2D") as CollisionShape2D if config != null else null
	if collider != null and collider.shape != null:
		query.shape = collider.shape
		query.transform = Transform2D(0.0, config.scale, 0.0, Vector2.ZERO) * collider.transform
	else:
		var shape: CircleShape2D = CircleShape2D.new()
		shape.radius = 8.0
		query.shape = shape
	return query


func _physics_process(delta: float) -> void:
	if not world.map_ready or session.departure.phase != CoopDepartureState.Phase.ACTIVE:
		return
	if not started:
		_start()
	if shared_runtime == null or session.departure.phase != CoopDepartureState.Phase.ACTIVE: return
	if session.mode != CoopLobbySession.Mode.HOSTING: return
	# Status damage can finish the fight between physics steps.
	if not state.result.is_empty():
		_begin_result_transition()
		return
	var step: float = minf(delta, 0.05)
	if intro_left > 0.0:
		_step_intro(step)
		return
	state.tick(step)
	state.regenerate_energy(step)
	_spawn_vault_bounties(step)
	if session.departure.phase != CoopDepartureState.Phase.ACTIVE: return
	if not _step_waves(step): return
	if intro_left > 0.0:
		shared_runtime.synchronize()
		_step_intro(0.0)
		return
	_step_summons()
	if session.departure.phase != CoopDepartureState.Phase.ACTIVE: return
	shared_runtime.synchronize()
	pickups.step(step, shared_runtime, _clear_line)
	shared_runtime.tick_consumables(step)
	manifest_presenter.push(shared_runtime.manifests.snapshot(shared_runtime.players))
	manifest_presenter.push_sounds(shared_runtime.manifests.sound_snapshot())
	consumable_rows = shared_runtime.consumable_snapshot()
	_step_area_skills(step)
	sidestep_runner.step(step, world.avatars, state, _spawn_skill_bullet)
	for id: int in world.avatars.keys():
		_release_attack(id)
	_step_basic_attacks(step)
	for enemy: CoopCombatEnemy in enemies.values():
		_step_enemy(enemy, step)
		shared_runtime.refresh_enemy_animation(enemy.net_id)
		if enemy_abilities.has(enemy.net_id): enemy_cue_presenters[enemy.net_id].push(enemy_abilities[enemy.net_id].cues.snapshot())
	_step_bullets(step)
	_step_rescue(step)
	if not state.result.is_empty():
		_begin_result_transition()
		return
	_refresh_players()
	elapsed += delta
	if elapsed >= 0.05:
		elapsed = 0.0
		send_tick += 1
		session.send_combat_snapshot(_snapshot(), send_tick, false)


func _begin_result_transition() -> void:
	if ending: return
	ending = true
	pickups.rows.clear()
	for executor: CoopEnemyAbilityRuntime in enemy_abilities.values(): executor.stop_battle()
	shared_runtime.manifests.rows.clear()
	manifest_presenter.push([])
	_refresh_players()
	send_tick += 1
	session.send_combat_snapshot(_snapshot(), send_tick, true)
	_finish_later()


func _nearest_player(enemy: CoopCombatEnemy, require_targetable: bool = false) -> CoopMapPlayer:
	var chosen: CoopMapPlayer
	var distance: float = INF
	for id: int in world.avatars.keys():
		var actor: CoopMapPlayer = world.avatars[id]
		if require_targetable and not shared_runtime.players[id].can_be_targeted(): continue
		if float(state.players.get(id, 0)) > 0 and enemy.position.distance_squared_to(actor.position) < distance:
			chosen = actor
			distance = enemy.position.distance_squared_to(actor.position)
	return chosen


func _step_enemy(enemy: CoopCombatEnemy, delta: float) -> void:
	var executor: CoopEnemyAbilityRuntime = enemy_abilities.get(enemy.net_id)
	if executor != null: executor.tick(delta)
	if float(state.enemies[enemy.net_id]) <= 0.0:
		enemy.collision_layer = 0
		enemy.display(0, &"die")
		return
	if not state.result.is_empty():
		enemy.velocity = Vector2.ZERO
		return
	enemy.attack_timer = maxf(enemy.attack_timer - delta, 0)
	if shared_runtime != null and not shared_runtime.enemy_can_act(enemy.net_id):
		enemy.windup = 0.0
		enemy.velocity = Vector2.ZERO
		enemy.display(float(state.enemies[enemy.net_id]), &"idle")
		return
	if state.bounty_enemies.has(enemy.net_id) and not bool(enemy.get_meta("bounty_active", false)):
		_step_neutral_bounty(enemy, delta)
		return
	var target: CoopMapPlayer = _nearest_player(enemy, executor != null and executor.actor.anchored)
	if executor != null and executor.actor.anchored:
		enemy.velocity = Vector2.ZERO
		if not executor.busy() and target != null:
			var direction: Vector2 = target.global_position - enemy.global_position
			if not is_zero_approx(direction.x): enemy.sprite.flip_h = (direction.x < 0.0) != enemy.faces_left_by_default
			executor.try_cast(shared_runtime.players[target.peer_id], _clear_line(enemy.position, target.position))
		enemy.display(float(state.enemies[enemy.net_id]), StringName(enemy.get_meta("native_attack_animation", "idle")) if executor.busy() else &"idle")
		return
	if target == null:
		return
	if executor != null:
		executor.actor.turn_combat_facing(target.global_position - enemy.global_position, delta)
		if executor.actor.combat_facing_enabled and not is_zero_approx(executor.actor.facing.x):
			enemy.sprite.flip_h = (executor.actor.facing.x < 0.0) != enemy.faces_left_by_default
	if executor != null and _step_native_enemy(enemy, executor, target): return
	if enemy.windup > 0.0:
		enemy.windup -= delta
		if enemy.windup <= 0.0:
			_resolve_melee(enemy)
		enemy.display(float(state.enemies[enemy.net_id]), &"slash")
		return
	if executor == null and enemy.is_attack_committed():
		enemy.display(float(state.enemies[enemy.net_id]), enemy.committed_animation)
		return
	if executor == null and enemy.position.distance_to(target.position) <= 24 and enemy.attack_timer <= 0.0 and _clear_line(enemy.position, target.position):
		enemy.windup = 0.45
		enemy.play_committed_attack(&"slash")
		enemy.attack_timer = 1.2
		enemy.attack_target = target.peer_id
		return
	_move_enemy_towards(enemy, target, delta)


func _step_neutral_bounty(enemy: CoopCombatEnemy, delta: float) -> void:
	enemy.route_timer -= delta
	if enemy.route_timer <= 0.0:
		enemy.route_timer = 2.0
		var origin: Vector2 = enemy.get_meta("bounty_origin", enemy.position)
		var point: Vector2 = origin + Vector2.RIGHT.rotated(spawn_random.randf() * TAU) * 28.0
		enemy.route = navigation.get_agent_navigation_path(enemy.position + enemy.navigation_offset, point + enemy.navigation_offset, enemy.navigation_half_extents)
		for index: int in range(enemy.route.size()): enemy.route[index] -= enemy.navigation_offset
	while not enemy.route.is_empty() and enemy.position.distance_to(enemy.route[0]) < 3.0: enemy.route.remove_at(0)
	var direction: Vector2 = enemy.position.direction_to(enemy.route[0]) if not enemy.route.is_empty() else Vector2.ZERO
	enemy.move_authority(direction, delta, shared_runtime.enemy_speed(enemy.net_id) * 0.45)
	enemy.display(float(state.enemies[enemy.net_id]), &"walk" if not direction.is_zero_approx() else &"idle")


func _move_enemy_towards(enemy: CoopCombatEnemy, target: CoopMapPlayer, delta: float) -> void:
	var retreat: bool = enemy.should_retreat(target.position)
	if retreat != enemy.retreating:
		enemy.retreating = retreat
		enemy.route_timer = 0.0
	var goal: Vector2 = enemy.retreat_goal(target.position) if retreat else target.position
	enemy.route_timer -= delta
	if enemy.route_timer <= 0.0:
		enemy.route_timer = 0.45 + float(enemy.net_id % 5) * 0.05
		enemy.route = navigation.get_agent_navigation_path(enemy.position + enemy.navigation_offset, goal + enemy.navigation_offset, enemy.navigation_half_extents)
		for index: int in range(enemy.route.size()): enemy.route[index] -= enemy.navigation_offset
	while not enemy.route.is_empty() and enemy.position.distance_to(enemy.route[0]) < 3.0:
		enemy.route.remove_at(0)
	var direction: Vector2 = enemy.position.direction_to(enemy.route[0]) if not enemy.route.is_empty() else Vector2.ZERO
	if retreat or enemy.position.distance_to(target.position) > enemy.stop_distance or not _clear_line(enemy.position, target.position):
		if shared_runtime == null or not shared_runtime.enemy_locked(enemy.net_id):
			enemy.move_authority(direction, delta, shared_runtime.enemy_speed(enemy.net_id) if shared_runtime != null else 42.0)
	else:
		direction = Vector2.ZERO
		enemy.velocity = Vector2.ZERO
	enemy.display(float(state.enemies[enemy.net_id]), &"walk" if not direction.is_zero_approx() else &"idle")


func _step_native_enemy(enemy: CoopCombatEnemy, executor: CoopEnemyAbilityRuntime, target: CoopMapPlayer) -> bool:
	if executor.busy():
		enemy.display(float(state.enemies[enemy.net_id]), StringName(enemy.get_meta("native_attack_animation", "slash")))
		return true
	if enemy.should_retreat(target.position): return false
	var direction: Vector2 = target.position - enemy.position
	if not executor.actor.combat_facing_enabled and not is_zero_approx(direction.x): enemy.sprite.flip_h = (direction.x < 0.0) != enemy.faces_left_by_default
	return _clear_line(enemy.position, target.position) and executor.try_cast(shared_runtime.players[target.peer_id])


func _clear_line(from: Vector2, to: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(world.to_global(from), world.to_global(to), 1)
	return world.get_world_2d().direct_space_state.intersect_ray(query).is_empty()


func _resolve_melee(enemy: CoopCombatEnemy) -> void:
	var target: CoopMapPlayer = world.avatars.get(enemy.attack_target) as CoopMapPlayer
	if target != null and enemy.position.distance_to(target.position) <= 30 and _clear_line(enemy.position, target.position):
		_hit(false, enemy.net_id, target.peer_id, 5.0, &"enemy_melee", 0.0)


func _action(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> void:
	if intro_left > 0.0: return
	if state.rescuing.has(id): return
	if not started or session.mode != CoopLobbySession.Mode.HOSTING or not world.avatars.has(id):
		return
	var entry: CoopSkillDefinition = state.skills.definition(id, slot)
	if entry != null and entry.skill_id == &"fireball" and _projectile_capacity() <= 0:
		return
	if not state.request_action(id, slot, sequence, aim, movement):
		return
	if state.skills.definition(id, slot).is_basic:
		_release_attack(id)


## 请求只含槽位和版本；物品与效果由房主该玩家的独立装备数据决定。
func _use_consumable(id: int, slot: int, revision: int, aim: Vector2) -> void:
	if intro_left > 0.0: return
	if state.rescuing.has(id): return
	if shared_runtime == null or session.mode != CoopLobbySession.Mode.HOSTING: return
	shared_runtime.use_consumable(id, slot, revision, aim)
	consumable_rows = shared_runtime.consumable_snapshot()


func _rescue_input(id: int, held: bool, sequence: int) -> void:
	if shared_runtime == null or not state.result.is_empty(): return
	rescue.accept(id, held, sequence, Time.get_ticks_msec())


func _player_hurt(id: int) -> void:
	rescue.cancel(id)
	rescue_hurt[id] = true
	if float(state.players.get(id, 0.0)) <= 0.0:
		for bullet: int in bullets.keys():
			if int(bullets[bullet].get("owner", -1)) == id: bullets.erase(bullet)


func _step_rescue(delta: float) -> void:
	if not state.result.is_empty():
		state.rescue_rows.clear()
		state.rescuing.clear()
		return
	var positions: Dictionary = {}
	var moving: Dictionary = {}
	var blocked: Dictionary = rescue_hurt.duplicate()
	for id: int in world.avatars:
		positions[id] = (world.avatars[id] as CoopMapPlayer).position
		moving[id] = not session.map_motion.get_direction(id, Time.get_ticks_msec()).is_zero_approx()
		blocked[id] = blocked.get(id, false) or not shared_runtime.players[id].can_act() or shared_runtime.players[id].is_movement_locked()
	var before: Dictionary = state.rescuing.duplicate()
	for row: Dictionary in rescue.tick(delta, Time.get_ticks_msec(), state.players, positions, moving, blocked, _clear_line):
		shared_runtime.revive_player(int(row["target"]))
	rescue_hurt.clear()
	state.rescue_rows = rescue.snapshot()
	state.rescuing.clear()
	for row: Dictionary in state.rescue_rows:
		var id: int = row["rescuer"]
		state.rescuing[id] = true
		if not before.has(id): state.cancel_actions(id)


func _spawn_skill_bullet(id: int, point: Vector2, aim: Vector2) -> void:
	if _projectile_capacity() <= 0 or not state.result.is_empty():
		return
	next_bullet += 1
	# 从身体中心扫掠出去，不从墙另一侧的枪口偏移处生成，避免贴墙射穿。
	bullets[next_bullet] = {"position": point, "direction": aim, "distance": 0.0, "kind": 1, "owner": id}


func _release_attack(id: int) -> void:
	var entry: CoopSkillDefinition = state.skills.definition(id, CoopSkillCatalog.BASIC_SLOT)
	# 达到弹丸上限时不消耗输入、冷却和连发计数，缓冲自然超时即可。
	if entry == null or (entry.executor_key != &"warrior_slash" and bullets.size() >= 60):
		return
	if entry.executor_key != &"warrior_slash" and _projectile_capacity() < (3 if entry.executor_key == &"magic_missiles" else 2):
		return
	var aim: Vector2 = state.consume_attack(id)
	if aim.is_zero_approx():
		return
	var actor: CoopMapPlayer = world.avatars[id]
	if entry.executor_key == &"warrior_slash":
		state.basic.start(id, String(entry.skill_id), int(state.shots[id]), aim)
		return
	if entry.executor_key == &"magic_missiles":
		_release_missiles(id, actor.position, aim)
		return
	var count: int = 2 if int(state.shots[id]) % 3 == 0 else 1
	for index: int in range(count):
		next_bullet += 1
		var direction: Vector2 = aim.normalized().rotated(float(index) * 0.04)
		bullets[next_bullet] = {"position": actor.position, "direction": direction, "distance": 0.0, "owner": id}


func _step_area_skills(delta: float) -> void:
	for event: Dictionary in state.area.advance(delta):
		if event["skill_id"] != "fireball": continue
		var id: int = int(event["peer_id"])
		if not state.can_execute(id): continue
		var actor: CoopMapPlayer = world.avatars.get(id) as CoopMapPlayer
		if actor == null: continue
		if bullets.size() < 64:
			next_bullet += 1
			bullets[next_bullet] = {"position": actor.position, "direction": event["aim"], "distance": 0.0, "kind": 3, "owner": id}


## 已付费但尚未生成的火球预留容量，避免其他攻击占满后吃掉这次技能。
func _projectile_capacity() -> int:
	var reserved: int = 0
	for row: Dictionary in state.area.casts.values():
		reserved += int(row["skill_id"] == "fireball")
	return 64 - bullets.size() - reserved


## 只伤害敌人，遮挡防止隔墙爆炸；击退使用物理扫掠。
func _blast(point: Vector2, radius: float, damage: float, shock: bool, _caster_id: int = -1) -> void:
	if not state.result.is_empty() or shock: return
	# 震荡波仅由原Ability场景结算，这里只保留尚未迁移的火球爆炸。
	state.area.add_effect("explosion", point)
	for row: Dictionary in CoopSkillTargets.enemies_in_range(enemies, state.enemies, point, radius, Vector2.ZERO, 360.0, _clear_line):
		var enemy: CoopCombatEnemy = row["actor"]
		_hit(true, _caster_id, enemy.net_id, damage, &"fireball", 20.0)
		if float(state.enemies[enemy.net_id]) <= 0.0: enemy.collision_layer = 0


func _release_missiles(id: int, point: Vector2, aim: Vector2) -> void:
	var target: Variant = _missile_target(point)
	var direction: Vector2 = point.direction_to(target) if target is Vector2 and not point.is_equal_approx(target) else aim
	state.basic.start(id, "magic_missiles", int(state.shots[id]), direction)
	for shot_direction: Vector2 in CoopAttackRules.volley(direction):
		next_bullet += 1
		bullets[next_bullet] = {"position": point, "direction": shot_direction, "distance": 0.0, "kind": 2, "owner": id}


func _missile_target(point: Vector2) -> Variant:
	var positions: Array[Vector2] = []
	for row: Dictionary in CoopSkillTargets.enemies_in_range(enemies, state.enemies, point, CoopAttackRules.ACQUIRE_RADIUS, Vector2.ZERO, 360.0, _clear_line):
		positions.append(row["position"])
	var nearest: int = CoopAttackRules.nearest(point, positions)
	if nearest >= 0:
		return positions[nearest]
	return null


func _step_basic_attacks(delta: float) -> void:
	for hit: Dictionary in state.basic.advance(delta):
		_resolve_slash(int(hit["peer_id"]), hit["aim"])


func _resolve_slash(id: int, aim: Vector2) -> void:
	if not state.can_execute(id) or not world.avatars.has(id):
		return
	var actor: CoopMapPlayer = world.avatars[id]
	for row: Dictionary in CoopSkillTargets.enemies_in_range(enemies, state.enemies, actor.position, CoopAttackRules.SLASH_RADIUS, aim, 120.0, _clear_line):
		var enemy: CoopCombatEnemy = row["actor"]
		var before: float = float(state.enemies[enemy.net_id])
		_hit(true, id, enemy.net_id, CoopAttackRules.SLASH_DAMAGE, &"slash", 10.0)
		if state.basic.actions.has(id) and float(state.enemies[enemy.net_id]) < before: state.basic.actions[id]["impact"] = true
		# 只追加已结算成功的表现事件，不改变原伤害或硬直。
		if float(state.enemies[enemy.net_id]) < before:
			state.area.add_effect("slash_hit", enemy.global_position, PixelfxLibrary.hit_facing(actor.global_position, enemy.global_position))
		if float(state.enemies[enemy.net_id]) <= 0.0:
			enemy.collision_layer = 0


func _step_bullets(delta: float) -> void:
	for id: int in bullets.keys():
		if not bullets.has(id): continue
		var bullet: Dictionary = bullets[id]
		var point: Vector2 = bullet["position"]
		var skill_shot: bool = int(bullet.get("kind", 0)) == 1
		var magic: bool = int(bullet.get("kind", 0)) == 2
		if magic:
			var target: Variant = _missile_target(point)
			if target is Vector2:
				bullet["direction"] = CoopAttackRules.steer(bullet["direction"], target - point, delta)
		var fire: bool = int(bullet.get("kind", 0)) == 3
		var speed: float = 280.0 if fire else (CoopAttackRules.MISSILE_SPEED if magic else (CoopSidestepState.BULLET_SPEED if skill_shot else 300.0))
		var next: Vector2 = point + (bullet["direction"] as Vector2) * speed * delta
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(world.to_global(point), world.to_global(next), 5)
		query.hit_from_inside = true
		var hit: Dictionary = world.get_world_2d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var enemy: CoopCombatEnemy = hit.get("collider") as CoopCombatEnemy
			if fire:
				_blast(hit["position"] + (hit["normal"] as Vector2) * 0.5, 90.0, 50.0, false, int(bullet.get("owner", -1)))
			elif enemy != null:
				_hit(true, int(bullet.get("owner", -1)), enemy.net_id, CoopAttackRules.MISSILE_DAMAGE if magic else (CoopSidestepState.BULLET_DAMAGE if skill_shot else 5.0), &"missile" if magic else (&"sidestep_bullet" if skill_shot else &"bullet"), 1.0 if magic else 3.0)
				if float(state.enemies[enemy.net_id]) <= 0:
					enemy.collision_layer = 0
			bullets.erase(id)
			continue
		bullet["position"] = next
		bullet["distance"] = float(bullet["distance"]) + speed * delta
		if float(bullet["distance"]) >= (CoopSidestepState.BULLET_RANGE if skill_shot else 600.0):
			bullets.erase(id)
	_draw_bullets(bullets)


func _hit(side: bool, source_id: int, target_id: int, damage: float, kind: StringName, poise: float) -> void:
	if shared_runtime != null:
		shared_runtime.submit_hit(side, source_id, target_id, damage, kind, poise)


func _refresh_players() -> void:
	for id: int in world.avatars.keys():
		var actor: CoopMapPlayer = world.avatars[id]
		actor.downed = float(state.players.get(id, 0)) <= 0.0
		if actor.downed or not state.result.is_empty():
			state.cancel_actions(id)
		var visual: Dictionary = state.presentation(id)
		actor.set_meta("coop_frozen", bool(visual.get("frozen", false)))
		actor.set_meta("coop_cast_phase", visual["phase"])
		actor.set_meta("coop_basic_serial", int(state.basic.actions.get(id, {}).get("serial", 0)))
		var facing_direction: Vector2 = visual["facing"]
		PixelfxSidestepVisual.sync(actor, visual["phase"] == "slide" and not actor.downed and state.result.is_empty(), facing_direction)
		if not is_zero_approx(facing_direction.x):
			actor.facing = -1 if facing_direction.x < 0.0 else 1
		if actor.downed or bool(visual["blocks_movement"]) or not state.result.is_empty():
			actor.velocity = Vector2.ZERO
		actor.name_label.text = str(session.state.players[id]["name"]) + (" · 已倒地" if actor.downed else "")
		actor.animated_sprite.modulate = Color(0.5, 0.5, 0.5) if actor.downed else (Color(0.7, 0.88, 1.0, 0.65) if bool(visual["invulnerable"]) else Color.WHITE)


## 演出期间只发送现有状态和剩余时间，不推进波次、行动、救援和伤害。
func _step_intro(delta: float) -> void:
	intro_left = maxf(0.0, intro_left - delta)
	elapsed += delta
	if delta > 0 and elapsed < 0.05 and intro_left > 0:
		return
	elapsed = 0.0
	send_tick += 1
	session.send_combat_snapshot(_snapshot(), send_tick, false)


func _snapshot() -> Dictionary:
	var snapshot := _battle_snapshot()
	if intro_left > 0.0:
		snapshot["boss_intro"] = intro_left
	return snapshot


func _battle_snapshot() -> Dictionary:
	if shared_runtime != null: consumable_rows = shared_runtime.consumable_snapshot()
	var rows: Array = []
	for enemy: CoopCombatEnemy in enemies.values():
		rows.append({"id": enemy.net_id, "position": enemy.position, "health": state.enemies[enemy.net_id], "max_health": state.enemy_max_health.get(enemy.net_id, CoopCombatState.ENEMY_HP), "animation": String(enemy.sprite.animation), "left": enemy.sprite.flip_h, "feedback": shared_runtime.feedback_snapshot(enemy.net_id), "frozen": not shared_runtime.targets[enemy.net_id].animation_pause_sources.is_empty()})
		rows.back()["kind"] = int(enemy.get_meta("kind", 0))
		if state.bounty_enemies.has(enemy.net_id): rows.back()["bounty"] = true
		rows.back()["guarded"] = enemy.guarded
		if enemy_abilities.has(enemy.net_id):
			var executor: CoopEnemyAbilityRuntime = enemy_abilities[enemy.net_id]
			rows.back()["impact_seq"] = executor.sound_sequence
			rows.back()["teleport_seq"] = executor.teleport_sequence
			rows.back()["cues"] = executor.cues.snapshot() if state.result.is_empty() else []
	return {"pickups": pickups.rows.duplicate(), "axe_stock": state.axe_stock.duplicate(), "formations": state.formations.duplicate(true), "waves": state.wave_info.duplicate(), "controls": state.controls.duplicate(true), "players": state.players.duplicate(), "player_max_health": state.player_max_health.duplicate(), "skills": state.skill_snapshot(), "area": state.area.snapshot(), "attacks": state.basic.snapshot(), "enemies": rows, "bullets": bullets.duplicate(true), "result": state.result, "consumables": consumable_rows, "rescue": state.rescue_rows.duplicate(true), "revive_grace": state.revive_grace.duplicate(), "manifest_shots": shared_runtime.manifests.snapshot(shared_runtime.players), "manifest_sounds": shared_runtime.manifests.sound_snapshot(), "damage_feedback": shared_runtime.damage_feedback.snapshot(), "status_vfx": PixelfxStatusSnapshot.capture(shared_runtime.players, shared_runtime.targets)}


func _receive(data: Dictionary) -> void:
	if session.mode != CoopLobbySession.Mode.CONNECTED:
		return
	started = true
	intro_left = float(data.get("boss_intro", 0.0))
	state.wave_info = data.get("waves", {}).duplicate()
	state.formations = data.get("formations", {}).duplicate(true)
	state.axe_stock = data.get("axe_stock", {}).duplicate()
	pickups.rows = data.get("pickups", {}).duplicate()
	state.controls = data.get("controls", {}).duplicate(true)
	state.enemies.clear()
	state.enemy_max_health.clear()
	state.bounty_enemies.clear()
	state.players = data["players"].duplicate()
	state.rescue_rows = data.get("rescue", []).duplicate(true)
	state.revive_grace = data.get("revive_grace", {}).duplicate()
	state.rescuing.clear()
	for row: Dictionary in state.rescue_rows: state.rescuing[int(row["rescuer"])] = true
	state.player_max_health = data.get("player_max_health", {}).duplicate()
	state.basic.apply_snapshot(data["attacks"])
	state.area.apply_snapshot(data["area"])
	if not state.apply_skill_snapshot(data["skills"]):
		return
	state.result = data["result"]
	consumable_rows = data.get("consumables", {}).duplicate(true)
	manifest_presenter.push(data.get("manifest_shots", []))
	manifest_presenter.push_sounds(data.get("manifest_sounds", []))
	for row: Dictionary in data["enemies"]:
		var id: int = int(row["id"])
		state.enemies[id] = float(row["health"])
		state.enemy_max_health[id] = float(row.get("max_health", CoopCombatState.ENEMY_HP))
		var enemy: CoopCombatEnemy = enemies.get(id) as CoopCombatEnemy
		if enemy == null:
			enemy = _create_enemy(id, row["position"], int(row.get("kind", 0)))
		if row.has("bounty"):
			state.bounty_enemies[id] = true
			enemy.show_bounty_marker()
		enemy_cue_presenters[id].push(row.get("cues", []) if state.result.is_empty() and float(row["health"]) > 0.0 else [])
		enemy.target_position = row["position"]
		# 死亡停在房主确认的位置，不继续追赶插值产生“尸体滑行”。
		if float(row["health"]) <= 0.0: enemy.position = row["position"]
		_apply_enemy_teleport(enemy, row)
		enemy.maximum_health = state.enemy_max_health[id]
		enemy.sprite.flip_h = row["left"]
		enemy.display(float(row["health"]), StringName(row["animation"]))
		enemy.show_guard(bool(row.get("guarded", false)))
		var presenter: CoopEnemyFeedbackPresenter = feedback_presenters.get(id)
		if presenter != null:
			presenter.remote_frozen = bool(row.get("frozen", false))
			presenter.apply_presentation(row.get("feedback", {}))
			presenter.refresh_animation()
	projectile_presenter.push(data["bullets"], float(Time.get_ticks_usec()) / 1000000.0)
	_draw_bullets(projectile_presenter.sample(0.0))
	_refresh_players()
	damage_presenter.push(data.get("damage_feedback", []), enemies.keys())
	status_vfx_presenter.push(data.get("status_vfx", {}), world.avatars, enemies)


func _refresh_boss_view(delta: float) -> void:
	if not is_instance_valid(boss_view) or not state.enemies.has(boss_id):
		return
	if not state.result.is_empty():
		boss_view.advance(0.0)
		boss_view.hide()
		return
	# 客户端用快照校准进度，在两个包之间按本地帧插值。
	if session.mode == CoopLobbySession.Mode.CONNECTED:
		intro_left = maxf(0.0, intro_left - delta)
	boss_view.advance(intro_left)
	var poise: Node
	if session.mode == CoopLobbySession.Mode.HOSTING:
		var adapter: CoopEnemyFeedbackAdapter = shared_runtime.enemy_feedback.get(boss_id)
		if adapter != null: poise = adapter.poise_controller
	else:
		var presenter: CoopEnemyFeedbackPresenter = feedback_presenters.get(boss_id)
		if presenter != null: poise = presenter.poise_controller
	boss_view.update_values(state.enemies[boss_id], state.enemy_max_health.get(boss_id, 0.0), poise)


func _process(delta: float) -> void:
	_refresh_boss_view(delta)
	if world != null: formation_presenter.refresh(state.formations, world.avatars)
	if world != null: axe_presenter.refresh(state.axe_stock, world.avatars, world, delta)
	if world != null: pickup_presenter.refresh(pickups.rows, world, delta)
	if damage_presenter != null and shared_runtime != null and session != null and session.mode == CoopLobbySession.Mode.HOSTING:
		damage_presenter.push(shared_runtime.damage_feedback.snapshot(), enemies.keys())
		status_vfx_presenter.push(PixelfxStatusSnapshot.capture(shared_runtime.players, shared_runtime.targets), world.avatars, enemies)
	if not state.result.is_empty():
		summon_queue.clear()
		for presenter: CoopEnemyCuePresenter in enemy_cue_presenters.values(): presenter.push([])
	if session != null and session.mode == CoopLobbySession.Mode.HOSTING and not state.result.is_empty():
		state.area.tick_visual(delta)
	if session != null and session.mode == CoopLobbySession.Mode.CONNECTED:
		# 客户端仅平滑HUD冷却，不能据此决定施法；实际冷却仍由房主校验。
		state.tick(delta)
		state.basic.tick_visual(delta)
		state.area.tick_visual(delta)
		_draw_bullets(projectile_presenter.sample(delta))
		for enemy: CoopCombatEnemy in enemies.values():
			enemy.position = enemy.position.lerp(enemy.target_position, 1.0 - exp(-20.0 * delta))
	_draw_basic_actions()
	_draw_area_effects()


## 瞬移不是高速跑步：新序号立刻跳转；同一快照重复到达不能打断后续插值。
func _apply_enemy_teleport(enemy: CoopCombatEnemy, row: Dictionary) -> void:
	var sequence: int = int(row.get("teleport_seq", 0))
	if sequence > int(enemy.get_meta("teleport_seq", 0)):
		enemy.position = row["position"]
	enemy.set_meta("teleport_seq", sequence)


func _draw_bullets(rows: Dictionary) -> void:
	for id: int in bullet_visuals.keys():
		if not rows.has(id):
			(bullet_visuals[id] as Node).queue_free()
			bullet_visuals.erase(id)
	for id: int in rows.keys():
		if not bullet_visuals.has(id):
			_show_muzzle(rows[id])
			bullet_visuals[id] = _make_bullet_visual(int(rows[id].get("kind", 0)))
		var visual: Sprite2D = bullet_visuals[id]
		visual.position = rows[id]["position"]
		visual.rotation = (rows[id]["direction"] as Vector2).angle()
		if int(rows[id].get("kind", 0)) == 2:
			_update_magic_trail(visual)


func _make_bullet_visual(kind: int) -> Sprite2D:
	var sprite: Sprite2D = Sprite2D.new()
	sprite.texture = FIRE_TEXTURE if kind == 3 else (magic_texture if kind == 2 else BULLET_TEXTURE)
	sprite.scale = Vector2(0.5, 0.5) if kind == 2 else Vector2(0.6, 0.6)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var trail: Line2D = Line2D.new()
	trail.name = "Trail"
	trail.z_index = -1
	trail.width = 1.2 if kind == 2 else 1.0
	trail.default_color = Color(0.72, 0.5, 1, 0.55) if kind == 2 else Color(1, 1, 1, 0.6)
	trail.points = PackedVector2Array([Vector2(-16, 0), Vector2.ZERO])
	if kind == 2:
		var curve: Curve = Curve.new()
		curve.add_point(Vector2.ZERO)
		curve.add_point(Vector2.ONE)
		trail.width_curve = curve
		trail.top_level = true
	sprite.add_child(trail)
	world.add_child(sprite)
	return sprite


func _update_magic_trail(sprite: Sprite2D) -> void:
	var trail: Line2D = sprite.get_node("Trail") as Line2D
	trail.global_transform = Transform2D.IDENTITY
	var point: Vector2 = sprite.global_position
	if trail.get_point_count() == 2 and not sprite.has_meta("trail_ready"):
		trail.clear_points()
		sprite.set_meta("trail_ready", true)
	if trail.get_point_count() == 0 or trail.get_point_position(trail.get_point_count() - 1).distance_squared_to(point) >= 4.0:
		trail.add_point(point)
		while trail.get_point_count() > 12:
			trail.remove_point(0)


func _draw_area_effects() -> void:
	for id: int in area_visuals.keys():
		if not state.area.effects.has(id):
			(area_visuals[id] as Node).queue_free()
			area_visuals.erase(id)
	for id: int in state.area.effects.keys():
		if not area_visuals.has(id):
			var visual: CoopAreaSkillVisual = CoopAreaSkillVisual.new()
			world.add_child(visual)
			area_visuals[id] = visual
		var node: CoopAreaSkillVisual = area_visuals[id]
		var row: Dictionary = state.area.effects[id]
		if row["kind"] == "shockwave" and node.manifest == null and shock_visual_scene != null:
			node.set_manifest(shock_visual_scene)
		if row["kind"] == "explosion" and node.manifest == null and PixelfxLibrary.enabled("fireball_explosion"):
			node.set_manifest(explosion_visual_scene, 1.0)
		if row["kind"] == "slash_hit" and node.manifest == null and PixelfxLibrary.enabled("hit_spark"):
			node.set_manifest(slash_hit_visual_scene, 1.0)
		node.position = row["position"]
		node.kind = row["kind"]
		if node.kind == "slash_hit": node.hit_facing = int(row["facing"])
		node.remaining = float(row["remaining"])
		node.refresh()


## 复用斩击SpriteFrames并按同步进度取帧，不启动原Manifest脚本或单人施法信号。
func _draw_basic_actions() -> void:
	if not is_instance_valid(world):
		return
	basic_sound.push(state.basic.actions, world.avatars)
	for id: int in slash_visuals.keys():
		if float(state.basic.actions.get(id, {}).get("remaining", 0.0)) <= 0.0 or not state.result.is_empty():
			(slash_visuals[id] as Node).queue_free()
			slash_visuals.erase(id)
	for id: int in state.basic.actions.keys():
		var row: Dictionary = state.basic.actions[id]
		if row["skill_id"] != "warrior_slash" or float(row["remaining"]) <= 0.0 or not state.result.is_empty() or not world.avatars.has(id):
			continue
		if not slash_visuals.has(id):
			var slash: AnimatedSprite2D = AnimatedSprite2D.new()
			slash.sprite_frames = slash_frames
			slash.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			slash.z_index = 10
			world.add_child(slash)
			slash_visuals[id] = slash
		var visual: AnimatedSprite2D = slash_visuals[id]
		visual.position = (world.avatars[id] as CoopMapPlayer).render_position
		visual.rotation = (row["aim"] as Vector2).angle()
		visual.flip_v = int(row["serial"]) % 2 == 0
		if slash_frames != null:
			var count: int = slash_frames.get_frame_count(&"default")
			visual.frame = clampi(int((1.0 - float(row["remaining"]) / CoopBasicAttackState.DURATION) * count), 0, maxi(count - 1, 0))


func _finish_later() -> void:
	await get_tree().create_timer(_result_transition_delay()).timeout
	if is_inside_tree() and session.departure.phase == CoopDepartureState.Phase.ACTIVE:
		if state.result == "胜利" and session.enter_intermission(shared_runtime): return
		session.cancel_departure("共斗%s，已返回等候室。" % state.result)


func _result_transition_delay() -> float:
	var delay: float = 1.0 if state.result == "胜利" else 3.0
	if state.result == "胜利":
		for enemy: CoopCombatEnemy in enemies.values():
			delay = maxf(delay, enemy.defeat_remaining_seconds() + 0.05)
	return delay


func _exit_tree() -> void:
	summon_queue.clear()
	state.close_execution()
	for config: Node in enemy_configs.values():
		if is_instance_valid(config): config.free()
	enemy_configs.clear()
	if is_instance_valid(session) and is_instance_valid(shared_presenter) and session.ability_cue_received.is_connected(shared_presenter.present):
		session.ability_cue_received.disconnect(shared_presenter.present)
	if is_instance_valid(navigation):
		navigation.free()
	if is_instance_valid(session):
		if session.rescue_requested.is_connected(_rescue_input): session.rescue_requested.disconnect(_rescue_input)
		if session.consumable_requested.is_connected(_use_consumable):
			session.consumable_requested.disconnect(_use_consumable)
		if session.combat_action_requested.is_connected(_action):
			session.combat_action_requested.disconnect(_action)
		if session.combat_snapshot_received.is_connected(_receive):
			session.combat_snapshot_received.disconnect(_receive)


## 只在新弹丸首次进入表现树时闪枪口，重复快照不重播，晚到的旧弹不补播。
func _show_muzzle(row: Dictionary) -> void:
	if int(row.get("kind", 0)) not in [0, 1] or float(row.get("distance", 0.0)) > 40.0: return
	var actor: Node2D = world.avatars.get(int(row.get("owner", 0))) as Node2D
	if not is_instance_valid(actor): return
	var direction: Vector2 = row["direction"]
	var visual: PixelfxFeedbackVisual = PixelfxFeedbackVisual.play(world, "muzzle", actor.global_position + direction * 16.0)
	if visual != null: visual.rotation = direction.angle()
