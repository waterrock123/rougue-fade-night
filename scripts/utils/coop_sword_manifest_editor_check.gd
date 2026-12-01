## 原剑气/动画命中盒的编辑器隔离验证，不启动主游戏或写入玩家存档。
extends "res://scripts/utils/coop_flash_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for name: String in ["coop_manifest_runtime", "coop_manifest_presenter", "coop_combat_controller"]:
		_check((load("res://scripts/hub/%s.gd" % name) as GDScript).reload() == OK, "生产脚本编译：" + name)
	_check_profiles()
	await _check_hitbox()
	await _check_wave()
	await _check_wave_wall()
	await _check_super_slash()
	await _check_slash_wave_graph()
	resources.clear()
	print("联机剑气与动画命中盒检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_profiles() -> void:
	var scene: PackedScene = load(CoopManifestProfile.SCENES[4])
	var profile: Dictionary = CoopManifestProfile.build(scene, {}, 1.0, _instantiate_editor_scene)
	_check(profile["damage"] == 12.0 and profile["damage_times"] == [0.2, 0.6], "读取原两段伤害帧与伤害值")
	_check(profile["animation_duration"] > 0.6 and profile["shape"] is CircleShape2D, "读取原动画寿命与碰撞形状")
	var factory: Callable = func(packed: PackedScene) -> Node:
		var node: Node = _instantiate_editor_scene(packed)
		var sprite: AnimatedSprite2D = node.get_node("AnimatedSprite2D")
		sprite.sprite_frames = sprite.sprite_frames.duplicate(true)
		sprite.sprite_frames.set_frame(&"default", 0, sprite.sprite_frames.get_frame_texture(&"default", 0), 2.0)
		node.get("damage_frames").assign([2, 2, 6, 999])
		return node
	var weighted: Dictionary = CoopManifestProfile.build(scene, {}, 1.0, factory)
	_check(weighted["damage_times"].size() == 2 and is_equal_approx(weighted["damage_times"][0], 0.3), "保留帧权重并去重重复/越界判定帧")
	var packet: Array = [{"id": 1, "owner": -1, "kind": 4, "position": Vector2.ZERO, "direction": Vector2.RIGHT, "phase": "fly", "elapsed": 0.0}]
	_check(CoopManifestProfile.valid_snapshot(packet, [1, 22]), "敌方动画命中盒可同步")
	packet[0]["owner"] = 1
	_check(not CoopManifestProfile.valid_snapshot(packet, [1, 22]), "敌方专用命中盒不能冒充玩家来源")


func _flight(fixture: Dictionary) -> RefCounted:
	var runtime: Node = fixture["runtime"]
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(runtime.get("targets")[0], null)
	context.call("bind_execution_scope", fixture["executor"].get("scope"))
	runtime.get("manifests").profile_factory = _instantiate_editor_scene
	for target: Node in runtime.get("players").values(): target.stats_controller.final_stats["dodge_rate"] = 0.0
	return context


func _check_hitbox() -> void:
	var fixture: Dictionary = _ranged_fixture(0, 4, true)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	for id: int in model.players:
		model.players[id] = 5000.0
		model.player_max_health[id] = 5000.0
	runtime.call("synchronize")
	var context: RefCounted = _flight(fixture)
	var manifests: RefCounted = runtime.get("manifests")
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[4]), context, Vector2.ZERO, Vector2.RIGHT), "原命中盒生成")
	await physics_frame
	await physics_frame
	manifests.call("tick", 0.19)
	_check(model.players[1] == 5000.0, "判定帧前没有伤害")
	model.revive_grace[22] = 2.0
	manifests.call("tick", 0.02)
	_check(model.players[1] < 5000.0 and model.players[23] < 5000.0 and model.players[24] < 5000.0, "同一帧实际命中四人中的合法目标")
	_check(model.players[22] == 5000.0, "复活保护不受第一段伤害")
	var first: float = model.players[1]
	manifests.call("tick", 0.1)
	_check(model.players[1] == first, "同一判定帧不重复命中")
	model.revive_grace.clear()
	manifests.call("tick", 0.3)
	_check(model.players[1] < first and model.players[22] < 5000.0, "第二判定帧重新查询，保护结束后也可被命中")
	_check_visual(manifests.call("snapshot", runtime.get("players")), fixture)
	manifests.call("tick", 10.0)
	_check(manifests.get("rows").is_empty(), "动画结束释放命中盒")
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[4]), context, Vector2.ZERO, Vector2.RIGHT), "再次生成可测试死亡清理")
	model.enemies[0] = 0.0
	runtime.call("synchronize")
	manifests.call("tick", 1.0)
	_check(manifests.get("rows").is_empty(), "施法者死亡取消后续判定")
	model.close_execution()
	fixture["viewport"].free()


func _check_visual(rows: Array, fixture: Dictionary) -> void:
	_check(CoopManifestProfile.valid_snapshot(rows, fixture["model"].players.keys()), "完整命中盒快照可同步")
	var world: Node2D = Node2D.new()
	fixture["viewport"].add_child(world)
	var presenter: Node = (load("res://scripts/hub/coop_manifest_presenter.gd") as Script).new()
	presenter.set("world", world)
	fixture["viewport"].add_child(presenter)
	presenter.call("push", rows)
	presenter.call("_process", 0.0)
	var visual: Node = presenter.get("views").values()[0]
	var sprite: AnimatedSprite2D = visual.get_node("AnimatedSprite2D")
	_check(sprite.animation == &"default" and sprite.frame == 6, "客户端按权威进度显示原第六帧，不错误循环start动画")
	_check(visual.get_script() == null and visual.find_children("*", "CollisionObject2D", true, false).is_empty(), "客户端只显示原美术，无业务脚本/碰撞")
	presenter.call("push", [])
	_check(presenter.get("views").is_empty(), "权威移除后客户端清理表现")


func _check_wave() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var context: RefCounted = _flight(fixture)
	var manifests: RefCounted = runtime.get("manifests")
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[5]), context, Vector2(40, 0), Vector2.LEFT), "读取原移动剑气")
	await physics_frame
	await physics_frame
	var before: float = fixture["model"].players[1]
	manifests.call("tick", 0.3)
	_check(fixture["model"].players[1] < before and not manifests.get("rows").is_empty(), "移动剑气实际命中且继续穿透")
	var after: float = fixture["model"].players[1]
	manifests.call("tick", 0.1)
	_check(fixture["model"].players[1] == after, "穿透剑气同一敌人只命中一次")
	_check(CoopManifestProfile.valid_snapshot(manifests.call("snapshot", runtime.get("players")), fixture["model"].players.keys()), "移动剑气可信来源可同步")
	manifests.call("tick", 2.0)
	_check(manifests.get("rows").is_empty(), "剑气最远距离自动释放")
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _check_super_slash() -> void:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var executor: Node = fixture["executor"]
	var model: CoopCombatState = fixture["model"]
	fixture["body"].position = Vector2(60, 0)
	executor.get("cooldown_times").fill(100.0)
	executor.get("cooldown_times")[1] = 0.0
	model.players[1] = 5000.0
	model.player_max_health[1] = 5000.0
	runtime.call("synchronize")
	var context: RefCounted = _flight(fixture)
	_check(context != null and executor.call("try_cast", runtime.get("players")[1]), "原超级斩击完整图启动")
	await create_timer(1.4).timeout
	_check(model.players[1] < 5000.0 and runtime.get("manifests").rows.size() == 1, "保留第一段斩击及延迟Manifest生成")
	var first: float = model.players[1]
	runtime.get("manifests").call("tick", 0.65)
	_check(model.players[1] < first, "原技能生成的余波按两段动画帧继续伤害")
	model.close_execution()
	fixture["viewport"].free()
	fixture["session"].free()


func _check_wave_wall() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var context: RefCounted = _flight(fixture)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = Vector2(20, 0)
	wall.collision_layer = 1
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(4, 200)
	shape.shape = rectangle
	wall.add_child(shape)
	fixture["viewport"].add_child(wall)
	await physics_frame
	await physics_frame
	var before: float = fixture["model"].players[1]
	var manifests: RefCounted = runtime.get("manifests")
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[5]), context, Vector2(40, 0), Vector2.LEFT), "墙前发射原宽剑气")
	manifests.call("tick", 0.3)
	_check(manifests.get("rows").is_empty() and fixture["model"].players[1] == before, "宽碰撞盒不能隔着墙伤害另一侧玩家")
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _check_slash_wave_graph() -> void:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var executor: Node = fixture["executor"]
	var model: CoopCombatState = fixture["model"]
	executor.get("cooldown_times").fill(100.0)
	executor.get("cooldown_times")[2] = 0.0
	model.players[1] = 5000.0
	model.player_max_health[1] = 5000.0
	runtime.call("synchronize")
	var context: RefCounted = _flight(fixture)
	_check(context != null and executor.call("try_cast", runtime.get("players")[1]), "原移动剑气技能图开始执行")
	await create_timer(1.4).timeout
	var manifests: RefCounted = runtime.get("manifests")
	_check(manifests.get("rows").size() == 1 and manifests.get("rows").values()[0]["profile"]["kind"] == 5, "原延迟组件生成正确的飞行剑气")
	manifests.call("tick", 0.2)
	_check(model.players[1] < 5000.0, "原技能图生成的剑气实际命中玩家")
	model.close_execution()
	fixture["viewport"].free()
	fixture["session"].free()
