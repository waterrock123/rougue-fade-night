extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for file in ["ui/boss_encounter_view", "entity/enemy_spawner", "scenes/play_scene",
			"ui/battle_target_indicator_controller", "hub/coop_combat_enemy", "hub/coop_combat_controller",
			"hub/coop_combat_state", "hub/coop_departure_world", "ui/coop_battle_hud"]:
		var script := load("res://scripts/" + file + ".gd") as Script
		_check(script != null and script.reload(true) == OK, file)
	for key in ["mushroom_tree_boss", "skeleton_boss"]:
		var scene := load("res://entity/enemy/" + key + ".tscn") as PackedScene
		var actor := scene.instantiate()
		_check(actor.is_in_group("boss") and actor.has_meta("boss_title") and actor.has_meta("boss_epithet"), key)
		_check_banter(str(actor.get_meta("boss_title")))
		actor.free()
	if failures == 0:
		_check_view()
	print("BOSS_VIEW_CHECK checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _check_banter(title: String) -> void:
	var banter := load("res://scripts/ui/boss_banter.gd") as GDScript
	for role in ["warrior", "scount", "wizard"]:
		var team := [{"character_id": role}, {"character_id": role}, {"character_id": role}, {"character_id": role}]
		var lines: Array = banter.choose(title, team, 123)
		_check(banter.LINES.get(title, {}).has(role), title + role)
		_check(lines == banter.choose(title, team, 123), "同步台词")
		for line in lines:
			_check(lines.count(line) == 1, "同角色不重复")
		var host := Control.new()
		banter.attach(host, title, team, 123)
		_check(host.get_child_count() == 4, "四人气泡")
		for row in host.get_children():
			var icon := row.get_child(0).get_child(0) as TextureRect
			_check(icon.texture != null and row.position.x + row.size.x <= 1920, "头像与边界")
		host.free()


func _check_view() -> void:
	var script := GDScript.new()
	script.source_code = "@tool\n" + FileAccess.get_file_as_string("res://scripts/ui/boss_encounter_view.gd")
	_check(script.reload() == OK, "演出组件")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	var stage := Node2D.new()
	viewport.add_child(stage)
	var camera := Camera2D.new()
	stage.add_child(camera)
	camera.make_current()
	var actor := Node2D.new()
	stage.add_child(actor)
	var view = script.new()
	stage.add_child(view)
	actor.set_meta("boss_title", "菌冠古树")
	view.setup(actor, actor, 3.55, [{"character_id": "scount"}], 123)
	_check(view.intro.has_node("Banter0"), "单机登场气泡")
	view.bind_single(stage)
	_check(stage.process_mode == Node.PROCESS_MODE_DISABLED and view.can_process(), "单机暂停战场但演出继续")
	_check(not camera.is_current() and view.intro.visible, "镜头接管")
	actor.position = Vector2(320, 160)
	view.advance(1.8)
	_check(view.shot.global_position.x == 320.0, "延迟修正的出生位置")
	_check(view.paper.position.x + view.paper.size.x * view.paper.scale.x < 1250, "右侧菜单留白")
	view.advance(1.0)
	view.advance(2.0)
	_check(view.remaining == 1.0, "旧快照不倒放")
	view.advance(0.0)
	_check(camera.is_current() and stage.process_mode == Node.PROCESS_MODE_INHERIT, "归还镜头与处理模式")
	view.update_values(50, 100, null)
	_check(view.paper.visible and not view.intro.visible and view.life.size.x == 321 and not view.guard.visible, "半血无韧性")
	var poise := GDScript.new()
	poise.source_code = "@tool\nextends Node\nvar poise_active = true\nvar current_poise = 5\nvar max_poise = 10\nvar poise_break_active = false"
	poise.reload()
	var state = poise.new()
	view.update_values(40, 100, state)
	_check(view.guard.visible and view.guard.get_child(0).size.x == 321, "韧性")
	state.poise_active = false
	state.poise_break_active = true
	view.update_values(39, 100, state)
	_check(not view.guard.visible and view.phase_label.text == "破韧", "破韧")
	view.update_values(38, 100, null, 2)
	_check(view.phase_label.text == "第二阶段", "阶段")
	state.free()
	view.free()
	view = script.new()
	stage.add_child(view)
	view.setup(actor, actor, 2.0)
	view.bind_single(stage)
	view.free()
	_check(camera.is_current() and stage.process_mode == Node.PROCESS_MODE_INHERIT, "中途退出")
	viewport.free()
