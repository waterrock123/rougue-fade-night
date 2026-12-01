## 编辑器隔离运行原蘑菇技能。测试真实关键帧、碰撞位移和伤害窗口，不启动主游戏或访问存档。
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["coop_combat_controller", "coop_enemy_ability_runtime", "coop_overlap_query"]:
		var script: GDScript = load("res://scripts/hub/%s.gd" % path)
		_check(script.reload() == OK, "生产脚本编译：" + path)
	_check_native_plans()
	await _check_charge_hit()
	await _check_charge_wall()
	await _check_charge_cancel(false)
	await _check_charge_cancel(true)
	await _check_charge_scope()
	await _check_overlap_protection()
	await _check_single_charge()
	await _check_single_entity()
	resources.clear()
	print("联机原蘑菇冲撞检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_native_plans() -> void:
	var scene: PackedScene = load("res://scenes/ability/dash_attack_ability.tscn")
	var ability: Node = _instantiate_editor_scene(scene)
	_check(not ability.get_node("AbilityChargeToTarget").auto_activate and not ability.get_node("AbilityDealDamageOnOverlap").auto_activate, "冲撞与伤害只能由原关键帧触发一次")
	_check(ability.cooldown == 5.0 and ability.energy_cost == 0.0, "原敌人技能保留五秒冷却且不耗能")
	ability.free()
	for column: int in [2, 3]:
		for battle: Resource in CoopCampaignRules.battle_pool(0, column):
			if int(battle.get("battle_tier")) != 1: continue
			var plan: CoopWaveSchedule = CoopWaveSchedule.new()
			_check(plan.configure(battle, 654321) and CoopEnemyCatalog.supports(plan), "草原一阶蘑菇混编阵容不再使用预演")


func _charge_fixture(count: int = 2, compact: bool = false) -> Dictionary:
	var fixture: Dictionary = _ranged_fixture(2, count, compact)
	var runtime: Node = fixture["runtime"]
	var source: Node = runtime.get("targets")[0]
	var body: Node = runtime.get("enemies")[0]
	var target: Node = runtime.get("players")[1]
	source.stats_controller.final_stats["crit_chance"] = 0.0
	target.stats_controller.final_stats["dodge_rate"] = 0.0
	_check(body.get("faces_left_by_default") and body.get("navigation_half_extents").x > 10.0, "原默认朝向与大型碰撞体已应用")
	_check(source.animated_sprite == body.sprite, "数据实体绑定真实原动画")
	fixture["source"] = source
	fixture["body"] = body
	fixture["target"] = target
	return fixture


func _dispose_charge(fixture: Dictionary) -> void:
	fixture["model"].close_execution()
	fixture["executor"].get("scope").close()
	fixture["viewport"].free()


func _check_charge_hit() -> void:
	var fixture: Dictionary = _charge_fixture()
	var model: CoopCombatState = fixture["model"]
	var executor: Node = fixture["executor"]
	var body: Node = fixture["body"]
	var before: float = model.players[1]
	var energy: float = fixture["source"].current_energy
	var hits: Array = []
	fixture["target"].damage_taken.connect(func(_event: Resource) -> void: hits.append(true))
	await physics_frame
	await physics_frame
	_check(executor.call("try_cast", fixture["target"]), "原蘑菇技能启动")
	var windup: float = _frame_time(body.sprite, 5)
	var release_time: float = windup + 0.7
	await create_timer(windup * 0.5).timeout
	_check(body.position.is_equal_approx(Vector2(40, 0)) and model.players[1] == before, "第五帧前没有提前冲撞或伤害")
	await create_timer(release_time - windup * 0.5).timeout
	_check(body.position.x < 10.0 and model.players[1] < before, "原关键帧驱动真实身体冲撞并命中")
	_check(hits.size() == 1, "同一窗口仅伤害同一玩家一次")
	_check(model.players[22] == model.player_max_health[22], "未碰撞的队友不会被全局误伤")
	_check(not fixture["source"].is_movement_locked(), "冲撞完成撤销自己的移动锁：" + _charge_diagnostics(fixture))
	_check(fixture["source"].current_energy == energy and not executor.call("try_cast", fixture["target"]), "不扣怪物能量且原冷却仍生效")
	await create_timer(maxf(_frame_time(body.sprite, body.sprite.sprite_frames.get_frame_count(&"attack")) + 0.2 - release_time, 0.1)).timeout
	executor.call("tick", 5.1)
	body.position = Vector2(40, 0)
	fixture["runtime"].call("synchronize")
	before = model.players[1]
	_check(executor.call("try_cast", fixture["target"]), "冷却后可以再次释放同一原技能：" + _charge_diagnostics(fixture))
	_check(body.sprite.frame == 0 and model.players[1] == before, "连续释放从第零帧重播，不在旧末帧瞬间命中")
	_check_dynamic_snapshot(fixture["runtime"], model)
	_dispose_charge(fixture)


func _charge_diagnostics(fixture: Dictionary) -> String:
	var actor: Node = fixture["source"]
	var task: Node = fixture["executor"].get("runner")
	var context: RefCounted = task.get("context") if is_instance_valid(task) else null
	return "locks=%s timer=%s frame=%s playing=%s pending=%s position=%s" % [actor.movement_lock_sources, actor.movement_lock_timer, fixture["body"].sprite.frame, fixture["body"].sprite.is_playing(), context.execution.pending if context != null else -1, fixture["body"].position]


func _frame_time(sprite: AnimatedSprite2D, frame: int) -> float:
	var duration: float = 0.0
	for index: int in range(frame): duration += sprite.sprite_frames.get_frame_duration(&"attack", index)
	return duration / maxf(sprite.sprite_frames.get_animation_speed(&"attack") * sprite.speed_scale, 0.001)


func _check_charge_wall() -> void:
	var fixture: Dictionary = _charge_fixture()
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = Vector2(20, -12)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(4, 100)
	shape.shape = rectangle
	wall.add_child(shape)
	fixture["viewport"].add_child(wall)
	await physics_frame
	await physics_frame
	var before: float = fixture["model"].players[1]
	_check(fixture["executor"].call("try_cast", fixture["target"]), "隔离执行器启动墙体阻挡测试")
	await create_timer(_frame_time(fixture["body"].sprite, 5) + 0.7).timeout
	_check(fixture["body"].position.x >= 33.0 and fixture["body"].position.x < 40.0, "用原大型碰撞体停在墙前而非穿墙")
	_check(fixture["model"].players[1] == before, "隔墙玩家没有受到冲撞伤害")
	_check(not fixture["source"].is_movement_locked(), "撞墙提前停止也释放移动锁")
	_dispose_charge(fixture)


func _check_charge_cancel(killed: bool) -> void:
	var fixture: Dictionary = _charge_fixture()
	await physics_frame
	await physics_frame
	_check(fixture["executor"].call("try_cast", fixture["target"]), "启动取消用例")
	await create_timer(_frame_time(fixture["body"].sprite, 5) + 0.2).timeout
	var position: Vector2 = fixture["body"].position
	var health: float = fixture["model"].players[1]
	if killed:
		fixture["model"].apply_damage(false, 0, 1000000.0)
		fixture["runtime"].call("synchronize")
	else:
		fixture["source"].add_action_lock("fixture_stun")
	await create_timer(0.8).timeout
	_check(fixture["body"].position.is_equal_approx(position), "死亡停止位移" if killed else "受击打断停止位移")
	_check(fixture["model"].players[1] == health, "取消后旧伤害窗口不再命中")
	_check(not fixture["source"].is_movement_locked(), "中断后不遗留移动锁")
	_dispose_charge(fixture)


func _check_charge_scope() -> void:
	var fixture: Dictionary = _charge_fixture()
	await physics_frame
	await physics_frame
	_check(fixture["executor"].call("try_cast", fixture["target"]), "启动战斗结束用例")
	await create_timer(_frame_time(fixture["body"].sprite, 5) + 0.2).timeout
	fixture["executor"].get("scope").close()
	var position: Vector2 = fixture["body"].position
	var health: float = fixture["model"].players[1]
	await create_timer(0.8).timeout
	_check(fixture["body"].position.is_equal_approx(position) and fixture["model"].players[1] == health, "作用域关闭后无继续位移或伤害")
	_check(not fixture["source"].is_movement_locked(), "战斗取消撤销组件锁")
	_dispose_charge(fixture)


func _check_overlap_protection() -> void:
	var fixture: Dictionary = _charge_fixture(4, true)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	fixture["body"].move_and_collide(-fixture["body"].position)
	# 直接按重叠布局创建临时物理实体，避免依赖编辑器未运行的全局物理步进。
	runtime.call("synchronize")
	var component: Node = (load("res://scripts/ability/component/ability_deal_damage_on_overlap.gd") as Script).new()
	component.set("active_duration", 0.25)
	component.set("damage", 3.0)
	component.set("can_crit", false)
	component.get("scaling_rule").enabled = false
	fixture["source"].add_child(component)
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(fixture["source"], null)
	context.set("overlap_targets_provider", fixture["executor"].get("overlap_query").collect)
	context.set("damage_receiver", fixture["executor"]._submit)
	context.call("bind_execution_scope", fixture["executor"].get("scope"))
	var hits: Array[int] = [0, 0, 0, 0]
	for index: int in range(4):
		var id: int = [1, 22, 23, 24][index]
		for stat: String in ["dodge_rate", "static_damage_reduction", "damage_reduction_rate"]: runtime.get("players")[id].stats_controller.final_stats[stat] = 0.0
		runtime.get("players")[id].damage_taken.connect(func(_event: Resource) -> void: hits[index] += 1)
	await physics_frame
	await physics_frame
	var contacts: Array = fixture["executor"].get("overlap_query").collect(^"Area2D")
	var details: Array = []
	for id: int in runtime.get("players"):
		var player: Node = runtime.get("players")[id]
		details.append({"id": id, "position": player.body.global_position, "physics": PhysicsServer2D.body_get_state(player.body.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM), "proxy": player.global_position, "layer": player.body.collision_layer, "targetable": player.can_be_targeted(), "contact": contacts.has(player)})
	_check(contacts.size() == 4, "原命中形状能查询到同时重叠的四名玩家：%s / %s" % [details, fixture["executor"].get("overlap_query").shapes])
	model.revive_grace[1] = 2.0
	var health: float = model.players[1]
	component.call("activate", context)
	_check(model.players[1] == health and hits == [0, 1, 1, 1], "同时重叠时只命中未受保护的队友：%s" % [hits])
	await create_timer(0.08).timeout
	model.revive_grace.clear()
	await create_timer(0.3).timeout
	_check(hits == [1, 1, 1, 1], "保护结束后可在剩余窗口命中，且每人只命中一次：%s" % [hits])
	_check(fixture["source"].current_health == model.enemy_max_health[0], "碰撞查询不伤害施法者自身")
	_dispose_charge(fixture)


func _check_single_charge() -> void:
	var fixture: Dictionary = _charge_fixture()
	var component: Node = (load("res://scripts/ability/component/ability_charge_to_target.gd") as Script).new()
	component.set("charge_distance", 10.0)
	component.set("duration", 0.15)
	fixture["source"].add_child(component)
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(fixture["source"], null)
	context.set("targets", [Vector2.ZERO])
	fixture["source"].add_movement_lock("other_skill")
	component.call("activate", context)
	await create_timer(0.25).timeout
	_check(absf(fixture["body"].position.x - 30.0) < 0.1, "没有联机输入端的普通上下文也使用相同物理冲撞")
	_check(fixture["source"].movement_lock_sources.has("other_skill") and fixture["source"].movement_lock_sources.size() == 1, "只撤销自身锁，不撤销其他技能的锁")
	_dispose_charge(fixture)


func _single_entity() -> Node:
	# 仅静默全局表现/通知，移动、命中与扣血仍执行真实Entity和生产组件。
	var script: GDScript = GDScript.new()
	script.source_code = "extends Entity\nfunc _notify_damage_applied(data: DamageData, _amount: float, _lost: float) -> void:\n\tdamage_taken.emit(data)\nfunc show_damage_popup(_data: DamageData) -> void:\n\tpass\n"
	_check(script.reload() == OK, "普通Entity隔离表现编译")
	var actor: Node = script.new()
	var area: Area2D = Area2D.new()
	area.name = "Area2D"
	area.collision_layer = 2
	area.collision_mask = 0
	area.monitoring = false
	var shape: CollisionShape2D = CollisionShape2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 20.0
	shape.shape = circle
	area.add_child(shape)
	actor.add_child(area)
	return actor


func _check_single_entity() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.world_2d = World2D.new()
	root.add_child(viewport)
	PhysicsServer2D.space_set_active(viewport.world_2d.space, true)
	var actor: Node = _single_entity()
	actor.collision_mask = 1
	actor.add_to_group("enemy")
	viewport.add_child(actor)
	var target: Node = _single_entity()
	target.add_to_group("player")
	target.position = Vector2(10, 0)
	viewport.add_child(target)
	var component: Node = (load("res://scripts/ability/component/ability_deal_damage_on_overlap.gd") as Script).new()
	component.set("active_duration", 0.1)
	component.set("damage", 1.0)
	component.set("can_crit", false)
	component.get("scaling_rule").enabled = false
	actor.add_child(component)
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(actor, null)
	await physics_frame
	await physics_frame
	component.call("activate", context)
	await create_timer(0.2).timeout
	_check(target.current_health == 49.0 and actor.current_health == 50.0, "普通单人上下文沿用原Area2D命中路径并只伤害敌对实体一次")
	var movement: Node = (load("res://scripts/ability/component/ability_charge_to_target.gd") as Script).new()
	movement.set("charge_distance", 10.0)
	movement.set("duration", 0.1)
	actor.add_child(movement)
	context.set("targets", [Vector2(100, 0)])
	movement.call("activate", context)
	await create_timer(0.2).timeout
	_check(absf(actor.position.x - 10.0) < 0.1 and not actor.is_movement_locked(), "真实Entity不依赖联机代理也能完成物理冲撞并清锁")
	viewport.free()
