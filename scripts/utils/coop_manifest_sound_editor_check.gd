## Manifest命中音效专项：真实碰撞与快照，注入接收器，不播放真实声音。
extends "res://scripts/utils/coop_enemy_sound_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for name: String in ["coop_manifest_profile", "coop_manifest_runtime", "coop_manifest_presenter", "coop_combat_controller"]:
		_check((load("res://scripts/hub/%s.gd" % name) as GDScript).reload() == OK, "生产脚本编译：" + name)
	_check_sound_receiver()
	await _check_frame_sounds()
	await _check_final_projectile_sound()
	_check_sound_budget()
	resources.clear()
	print("联机Manifest命中音效检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _impact_row(id: int, elapsed: float = 0.0) -> Dictionary:
	return {"id": id, "kind": 4, "position": Vector2(20, 30), "elapsed": elapsed}


func _check_sound_receiver() -> void:
	var presenter: Node = (load("res://scripts/hub/coop_manifest_presenter.gd") as Script).new()
	var profile: Dictionary = CoopManifestProfile.build(load(CoopManifestProfile.SCENES[4]), {}, 1.0, _instantiate_editor_scene)
	_check(profile.get("hit_sound") != null, "读取原斩击余波命中音效")
	presenter.get("profiles")[4] = profile
	var played: Array = []
	presenter.set("audio_receiver", func(config: Resource, point: Vector2) -> void: played.append([config, point]))
	presenter.call("push_sounds", [_impact_row(1), _impact_row(2)])
	_check(played.size() == 2 and played[0] == [profile["hit_sound"], Vector2(20, 30)], "按本地原配置与权威位置播放")
	presenter.call("push_sounds", [])
	presenter.call("push_sounds", [_impact_row(1), _impact_row(2)])
	_check(played.size() == 2, "重复及移除后重发的旧快照不重播")
	presenter.call("push_sounds", [_impact_row(3, 0.4)])
	presenter.call("push_sounds", [_impact_row(3)])
	_check(played.size() == 2, "过期事件不补播且旧序号不能返年轻")
	var bad: Dictionary = _impact_row(4)
	bad["path"] = "res://arbitrary.ogg"
	presenter.call("push_sounds", [bad])
	_check(presenter.get("last_sound_id") == 3, "非法资源路径不推进序号")
	_check(not CoopManifestProfile.valid_sound_snapshot([_impact_row(5), _impact_row(4)]), "拒绝乱序声音快照")
	_check(not CoopManifestProfile.valid_sound_snapshot([_impact_row(4), _impact_row(4)]), "拒绝重复序号")
	bad = _impact_row(4)
	bad["kind"] = 999
	_check(not CoopManifestProfile.valid_sound_snapshot([bad]), "拒绝未知Manifest种类")
	bad = _impact_row(4)
	bad["elapsed"] = NAN
	_check(not CoopManifestProfile.valid_sound_snapshot([bad]), "拒绝非法时间")
	presenter.set("audio_receiver", Callable(self, "missing_audio_receiver"))
	presenter.call("push_sounds", [_impact_row(4)])
	_check(played.size() == 2 and presenter.get("last_sound_id") == 4, "失效接收器不回退全局播放")
	presenter.free()


func _check_frame_sounds() -> void:
	var fixture: Dictionary = _ranged_fixture(0, 4, true)
	var runtime: Node = fixture["runtime"]
	var context: RefCounted = _flight(fixture)
	var manifests: RefCounted = runtime.get("manifests")
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[4]), context, Vector2.ZERO, Vector2.RIGHT), "生成原两段命中盒")
	await physics_frame
	await physics_frame
	manifests.call("tick", 0.19)
	_check(manifests.call("sound_snapshot").is_empty(), "判定帧前没有命中声音")
	manifests.call("tick", 0.02)
	_check(manifests.call("sound_snapshot").size() == 1, "单帧命中多人只产生一条音效")
	manifests.call("tick", 0.01)
	_check(manifests.call("sound_snapshot").size() == 1, "同一帧不重复触发音效")
	manifests.call("tick", 0.4)
	_check(manifests.call("sound_snapshot").size() == 2, "第二判定帧产生独立音效")
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", fixture["model"])
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	var packet: Dictionary = controller.call("_snapshot")
	controller.free()
	_check(packet.get("manifest_sounds", []).size() == 2 and CoopCombatState.valid_snapshot(packet, fixture["model"].players.keys(), fixture["model"].expected_loadouts), "真实碰撞音效进入完整合法战斗快照")
	packet["manifest_sounds"] = [_impact_row(1, -1.0)]
	_check(not CoopCombatState.valid_snapshot(packet, fixture["model"].players.keys(), fixture["model"].expected_loadouts), "完整协议拒绝非法声音时间")
	manifests.call("tick", 0.51)
	_check(manifests.call("sound_snapshot").is_empty(), "事件0.5秒后过期")
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _check_final_projectile_sound() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var context: RefCounted = _flight(fixture)
	var manifests: RefCounted = runtime.get("manifests")
	manifests.set("profile_factory", func(scene: PackedScene) -> Node:
		var node: Node = _instantiate_editor_scene(scene)
		node.set("hit_sound", AudiioConfig.new())
		return node)
	_check(manifests.call("launch", load(CoopManifestProfile.SCENES[5]), context, Vector2(40, 0), Vector2.LEFT), "生成配置了音效的穿透剑气")
	await physics_frame
	await physics_frame
	manifests.call("tick", 1.2)
	_check(manifests.get("rows").is_empty() and manifests.call("sound_snapshot").size() == 1, "最远距离移除弹体仍保留本帧命中声音")
	var saved: Array = manifests.call("sound_snapshot")
	saved.clear()
	_check(manifests.call("sound_snapshot").size() == 1, "外部快照不能修改权威音效缓存")
	manifests.call("tick", 0.51)
	_check(manifests.call("sound_snapshot").is_empty(), "弹体移除后音效仍正常过期")
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _check_sound_budget() -> void:
	var manifests: RefCounted = (load("res://scripts/hub/coop_manifest_runtime.gd") as Script).new()
	var row: Dictionary = {"profile": {"kind": 4, "hit_sound": AudiioConfig.new()}}
	for index: int in range(40): manifests.call("_record_hit_sound", row, Vector2.ZERO)
	_check(manifests.call("sound_snapshot").size() == 32 and CoopManifestProfile.valid_sound_snapshot(manifests.call("sound_snapshot")), "密集命中有32条独立音效预算")
	var invalid: Array = manifests.call("sound_snapshot")
	invalid.append(_impact_row(33))
	_check(not CoopManifestProfile.valid_sound_snapshot(invalid), "接收端拒绝超容量声音包")
	manifests.call("tick", 0.51)
	manifests.call("_record_hit_sound", row, Vector2.ZERO)
	_check(manifests.call("sound_snapshot")[0]["id"] == 33, "配额释放后序号不重置")
	row["profile"]["hit_sound"] = null
	manifests.call("_record_hit_sound", row, Vector2.ZERO)
	_check(manifests.call("sound_snapshot").size() == 1, "原Manifest未配置音效时保持静音")
