## 网络手感回归：短攻击缓冲、弹丸平滑和既有HUD/物理/底层回环，不启动完整游戏。
extends "res://scripts/utils/coop_hud_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path: String in ["res://scripts/hub/coop_combat_controller.gd", "res://scripts/hub/coop_projectile_presenter.gd"]:
		var script: GDScript = load(path) as GDScript
		_check(script != null and script.reload() == OK, "联机手感脚本编译：" + path)
	_check_combat()
	_check_attack_buffer()
	_check_buffer_lifecycle()
	_check_attack_capacity()
	_check_projectile_smoothing()
	_check_projectile_lifecycle()
	_check_packets()
	_check_cooldown_packets()
	_check_aim_conversion()
	_check_downed_animation()
	_check_departure_session()
	_check_departure_assets()
	_check_static_map()
	await _check_hud()
	await _check_physics_movement()
	await _check_network()
	print("联机手感与HUD编辑器回归：%d项，失败%d项；未启动完整游戏，延迟与双窗口手感需实测。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_attack_buffer() -> void:
	var model: CoopCombatState = _model()
	_check(model.request_attack(22, 1, Vector2.RIGHT), "首发不增加缓冲等待")
	model.tick(maxf(model.skills.definition(22, 0).cooldown_seconds() - 0.02, 0.0))
	_check(model.queue_attack(22, 2, Vector2.UP), "冷却前20毫秒的请求进入缓冲")
	_check(model.consume_attack(22) == Vector2.ZERO and model.shots[22] == 1, "缓冲不提前攻击或增加连发计数")
	model.tick(0.02)
	_check(model.consume_attack(22) == Vector2.UP, "冷却完成后消费提前到达的请求")
	_check(model.consume_attack(22) == Vector2.ZERO and model.shots[22] == 2, "缓冲只消费一次")
	_check(not model.queue_attack(22, 2, Vector2.LEFT), "已消费请求不能重放")
	model.tick(maxf(model.skills.definition(22, 0).cooldown_seconds() - 0.02, 0.0))
	model.queue_attack(22, 3, Vector2.LEFT)
	model.queue_attack(22, 4, Vector2.DOWN)
	_check(model.pending_attacks.size() == 1, "快速多次输入只保留最新一次")
	_check(not model.queue_attack(22, 3, Vector2.RIGHT), "乱序请求不能覆盖最新瞄准")
	model.tick(0.02)
	_check(model.consume_attack(22) == Vector2.DOWN and model.shots[22] == 3, "缓冲按最新方向射击并保留第三次双发计数")
	_check(model.queue_attack(1, 1, Vector2(5, 0)) and model.consume_attack(1) == Vector2.RIGHT, "房主与队友缓冲独立并归一化方向")
	_check(not model.queue_attack(99, 1, Vector2.RIGHT), "未知身份不能排队")
	_check(not model.queue_attack(1, 2, Vector2(INF, 0)), "非法方向不能排队")
	_check(not model.queue_attack(1, 2, Vector2.ZERO), "零方向不能排队")
	_check(not model.queue_attack(1, -1, Vector2.RIGHT), "非法序号不能排队")


func _check_buffer_lifecycle() -> void:
	var model: CoopCombatState = _model()
	model.request_attack(22, 1, Vector2.RIGHT)
	model.queue_attack(22, 2, Vector2.LEFT)
	model.tick(0.11)
	_check(model.pending_attacks.is_empty(), "太早到达的请求短时间后过期，不留成长时间自动射击")
	model.tick(0.1)
	_check(model.consume_attack(22) == Vector2.ZERO, "过期请求不能在后续冷却结束时复活")
	model.queue_attack(22, 3, Vector2.UP)
	model.apply_damage(true, 22, 30.0)
	_check(model.consume_attack(22) == Vector2.ZERO and model.pending_attacks.is_empty(), "倒地后丢弃缓冲，不能死亡补枪")
	model.queue_attack(1, 1, Vector2.RIGHT)
	for id: int in range(3):
		model.apply_damage(false, id, 25.0)
	_check(model.consume_attack(1) == Vector2.ZERO, "结算后不能补发缓冲攻击")
	model.begin([1, 22])
	_check(model.pending_attacks.is_empty() and model.sequences[22] == -1, "重新开场清空输入缓冲和序号")
	var time: float = 0.0
	var previous: float = -1.0
	var too_fast: bool = false
	for sequence: int in range(120):
		model.queue_attack(22, sequence, Vector2.RIGHT)
		if model.consume_attack(22) != Vector2.ZERO:
			too_fast = too_fast or (previous >= 0.0 and time - previous < model.skills.definition(22, 0).cooldown_seconds() - 0.000001)
			previous = time
		model.tick(1.0 / 60.0)
		time += 1.0 / 60.0
	_check(not too_fast and model.shots[22] <= ceili(time / model.skills.definition(22, 0).cooldown_seconds()), "每帧请求也不能超过原技能冷却允许的攻击次数")


func _check_attack_capacity() -> void:
	var script: GDScript = GDScript.new()
	var code: String = "@tool\nextends Node\nvar state: CoopCombatState = CoopCombatState.new()\nvar bullets: Dictionary = {}\nvar next_bullet: int = 0\nvar world: Node\n"
	code += _source("res://scripts/hub/coop_combat_controller.gd", "_release_attack").replace("var actor: CoopMapPlayer", "var actor: Node2D")
	code += "\n\nfunc _release_missiles(_id: int, _point: Vector2, _aim: Vector2) -> void:\n\tpass\n"
	code += "\n\n" + _source("res://scripts/hub/coop_combat_controller.gd", "_projectile_capacity")
	script.source_code = code
	_check(script.reload() == OK, "实际缓冲发射方法可隔离编译")
	if not script.can_instantiate():
		return
	var controller: Node = script.new()
	var world_script: GDScript = GDScript.new()
	world_script.source_code = "@tool\nextends Node\nvar avatars: Dictionary = {}\n"
	_check(world_script.reload() == OK, "弹丸上限检查世界壳可编译")
	var owner_world: Node = world_script.new()
	var actor: Node2D = Node2D.new()
	actor.position = Vector2(10, 20)
	owner_world.get("avatars")[22] = actor
	controller.set("world", owner_world)
	var model: CoopCombatState = controller.get("state")
	model.begin([1, 22])
	model.queue_attack(22, 1, Vector2.RIGHT)
	for id: int in range(60):
		controller.get("bullets")[id] = {}
	controller.call("_release_attack", 22)
	_check(model.cooldowns[22] == 0.0 and model.shots[22] == 0, "弹丸已满不会白扣冷却或射击次数")
	controller.get("bullets").clear()
	controller.call("_release_attack", 22)
	_check(controller.get("bullets").size() == 1 and model.shots[22] == 1, "恢复容量后仅消费一次有效缓冲")
	_check(controller.get("bullets")[1]["position"] == actor.position, "缓冲发射使用当前角色位置")
	controller.call("_release_attack", 22)
	_check(controller.get("bullets").size() == 1, "反复消费不生成重复弹丸")
	actor.free()
	owner_world.free()
	controller.free()


func _projectile_rows(point: Vector2, id: int = 7) -> Dictionary:
	return {id: {"position": point, "direction": Vector2.RIGHT}}


func _check_projectile_smoothing() -> void:
	var presenter: CoopProjectilePresenter = CoopProjectilePresenter.new()
	presenter.push(_projectile_rows(Vector2.ZERO), 1.0)
	_check(presenter.sample(0.0)[7]["position"] == Vector2.ZERO, "首帧弹丸直接在已确认位置显示")
	var rows: Dictionary = _projectile_rows(Vector2(15, 0))
	presenter.push(rows, 1.05)
	_check(presenter.sample(0.0)[7]["position"] == Vector2.ZERO, "新同步包不让已存在弹丸跳到终点")
	var mid: Vector2 = presenter.sample(0.025)[7]["position"]
	_check(mid.is_equal_approx(Vector2(7.5, 0)), "同步包之间按渲染帧平滑移动")
	_check(rows[7]["position"] == Vector2(15, 0), "显示插值不修改房主原始快照")
	_check((presenter.sample(0.025)[7]["position"] as Vector2).is_equal_approx(Vector2(15, 0)), "一个同步周期后抵达确认位置")
	_check(presenter.sample(5.0)[7]["position"] == Vector2(15, 0), "缺包时不外推穿墙或自行判定命中")
	presenter.push(_projectile_rows(Vector2(30, 0)), 1.10)
	presenter.sample(0.025)
	var current: Vector2 = presenter.sample(0.0)[7]["position"]
	presenter.push(_projectile_rows(Vector2(45, 0)), 1.15)
	_check(presenter.sample(0.0)[7]["position"] == current, "连续包从当前显示位置衔接，不倒退到旧起点")
	presenter.sample(0.02)
	_check((presenter.sample(0.0)[7]["position"] as Vector2).x > current.x, "连续更新仍向前移动")


func _check_projectile_lifecycle() -> void:
	var presenter: CoopProjectilePresenter = CoopProjectilePresenter.new()
	presenter.push(_projectile_rows(Vector2.ZERO), 1.0)
	presenter.push(_projectile_rows(Vector2(30, 0)), 1.5)
	_check(is_equal_approx(presenter.interval, 0.1), "长时间缺包恢复后插值最多100毫秒")
	presenter.push({}, 1.51)
	_check(presenter.sample(0.0).is_empty(), "房主确认命中或消失时立即移除，不保留幽灵子弹")
	presenter.push(_projectile_rows(Vector2(60, 0), 8), 1.52)
	_check(presenter.sample(0.0).size() == 1 and presenter.sample(0.0).has(8), "新弹丸不复用已删除弹丸的轨迹")
	presenter.clear()
	_check(presenter.tracks.is_empty() and presenter.last_packet_time == -1.0, "清理显示缓冲不留跨场景轨迹")
	var rows: Dictionary = {}
	for id: int in range(64):
		rows.merge(_projectile_rows(Vector2(id, 0), id))
	presenter.push(rows, 4.0)
	_check(presenter.sample(0.1).size() == 64, "可显示协议上限64枚弹丸")
	presenter.push({}, 4.05)
	_check(presenter.sample(0.0).is_empty(), "批量清理无旧弹丸残留")
