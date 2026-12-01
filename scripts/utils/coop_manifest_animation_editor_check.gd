## 联机动画时序专项；不启动主游戏，不修改原SpriteFrames和玩家存档。
extends "res://scripts/utils/coop_manifest_sound_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for name: String in ["coop_manifest_profile", "coop_manifest_runtime", "coop_manifest_presenter", "coop_combat_controller"]:
		_check((load("res://scripts/hub/%s.gd" % name) as GDScript).reload() == OK, "生产脚本编译：" + name)
	_check_weighted_animation()
	await _check_ice_lifetime()
	await _check_ice_wall()
	resources.clear()
	print("联机Manifest动画时序检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _weighted_ice(scene: PackedScene) -> Node:
	var node: Node = _instantiate_editor_scene(scene)
	var sprite: AnimatedSprite2D = node.get_node("AnimatedSprite2D")
	sprite.sprite_frames = sprite.sprite_frames.duplicate(true)
	sprite.speed_scale = 2.0
	for name: StringName in [&"start", &"repeatable", &"hit"]:
		sprite.sprite_frames.set_animation_speed(name, 10.0)
		for index: int in range(sprite.sprite_frames.get_frame_count(name)):
			sprite.sprite_frames.set_frame(name, index, sprite.sprite_frames.get_frame_texture(name, index), 2.0 if index == 0 else 1.0)
	return node


func _check_weighted_animation() -> void:
	var scene: PackedScene = load(CoopManifestProfile.SCENES[2])
	var node: Node = _weighted_ice(scene)
	var profile: Dictionary = CoopManifestProfile.build(scene, {}, 1.0, _weighted_ice)
	var sprite: AnimatedSprite2D = node.get_node("AnimatedSprite2D")
	var presenter: Node = (load("res://scripts/hub/coop_manifest_presenter.gd") as Script).new()
	var row: Dictionary = {"kind": 2, "phase": "fly", "elapsed": 0.075}
	presenter.call("_sample_animation", node, profile, row)
	_check(sprite.animation == &"start" and sprite.frame == 0 and is_equal_approx(sprite.frame_progress, 0.75), "起手取帧保留帧权重与speed_scale")
	row["elapsed"] = 0.1
	presenter.call("_sample_animation", node, profile, row)
	_check(sprite.frame == 1 and is_zero_approx(sprite.frame_progress), "帧边界切换到下一帧")
	var start: float = profile["timelines"][&"start"]["duration"]
	var repeat: float = profile["timelines"][&"repeatable"]["duration"]
	row["elapsed"] = start + repeat + 0.075
	presenter.call("_sample_animation", node, profile, row)
	_check(sprite.animation == &"repeatable" and sprite.frame == 0 and is_equal_approx(sprite.frame_progress, 0.75), "起手结束后循环飞行且保留帧权重")
	row["phase"] = "hit"
	row["elapsed"] = profile["hit_duration"] + 1.0
	presenter.call("_sample_animation", node, profile, row)
	_check(sprite.animation == &"hit" and sprite.frame == sprite.sprite_frames.get_frame_count(&"hit") - 1, "命中收尾不错误循环")
	_check(sprite.sprite_frames.get_frame_duration(&"start", 0) == 2.0, "表现取帧不改写共享资源")
	node.free()
	presenter.free()


func _check_ice_lifetime() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var context: RefCounted = _flight(fixture)
	var manifests: RefCounted = runtime.get("manifests")
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[2]), context, Vector2(40, 0), Vector2.LEFT), "发射原冰锥")
	await physics_frame
	await physics_frame
	manifests.call("tick", 0.2)
	var row: Dictionary = manifests.get("rows").values()[0]
	_check(row["phase"] == "hit" and row["profile"]["hit_duration"] > 0.2, "命中进入原动画时长收尾")
	var health: float = fixture["model"].players[1]
	manifests.call("tick", 0.21)
	_check(manifests.get("rows").size() == 1 and fixture["model"].players[1] == health, "0.2秒后仍显示收尾且不再造成伤害")
	manifests.call("tick", row["profile"]["hit_duration"])
	_check(manifests.get("rows").is_empty(), "完整收尾动画结束后释放")
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[2]), context, Vector2(900, 900), Vector2.RIGHT), "远处发射不会命中目标")
	manifests.call("tick", 2.0)
	_check(manifests.get("rows").is_empty(), "最远距离直接释放，不播放命中动画")
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _check_ice_wall() -> void:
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
	var manifests: RefCounted = runtime.get("manifests")
	var health: float = fixture["model"].players[1]
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[2]), context, Vector2(40, 0), Vector2.LEFT), "墙前发射冰锥")
	manifests.call("tick", 0.2)
	_check(manifests.get("rows").size() == 1 and manifests.get("rows").values()[0]["phase"] == "hit", "撞墙保留命中收尾")
	_check(fixture["model"].players[1] == health and manifests.call("sound_snapshot").is_empty(), "撞墙不隔墙伤害且不伪造命中音效")
	fixture["model"].close_execution()
	context.get("execution_scope").close()
	manifests.call("tick", 0.01)
	_check(manifests.get("rows").is_empty(), "作用域关闭清理尚未播完的收尾")
	fixture["viewport"].free()
