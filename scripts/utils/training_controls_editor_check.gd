## Editor-only panel checks: no battle, scene transition, or save access.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const PANEL := "res://scenes/hub/training_controls_panel.tscn"
const PANEL_SCRIPT := "res://scripts/ui/training_controls_panel.gd"
const ROOM := "res://scenes/hub/training_room.tscn"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	var packed := load(PANEL) as PackedScene
	var room := load(ROOM) as PackedScene
	_check_training_statistics()
	await _check_analysis_panel()
	_check(room != null and room.can_instantiate(), "Training room loads")
	_check(packed != null and packed.can_instantiate(), "Training panel loads")
	if packed != null and packed.can_instantiate():
		await _check_panel(packed)
	print("Training controls: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_training_statistics() -> void:
	var model := preload("res://scripts/hub/training_statistics.gd").new()
	model.advance(10.0)
	model.record(0.0, true, "无效")
	_check(model.elapsed == 0.0 and model.hits == 0, "No timing before effective damage")
	model.record(20, true, "基础攻击")
	model.advance(0.5)
	model.record(30, false, "火球术")
	_check(model.peak == 50 and model.crits == 1 and model.average() == 50, "Opening burst and crit")
	model.advance(0.5)
	model.record(15, false, "基础攻击")
	_check(model.peak == 50 and model.sources["基础攻击"] == 35, "Rolling peak expires old hits")
	model.advance(12.0)
	_check(model.elapsed == 6.0 and model.state_text() == "已暂停", "Idle cutoff at five seconds")
	model.record(42, false, "召唤物")
	model.advance(1.0)
	_check(model.total == 107 and model.hits == 4 and model.largest == 42 and model.peak == 50, "Resuming retains totals but not the old burst")
	_check(is_equal_approx(model.average(), 107.0 / 7.0), "Paused time excluded")
	for path: String in ["res://scripts/ui/training_statistics_panel.gd", "res://scripts/hub/training_room.gd"]:
		var script := load(path) as GDScript
		_check(script != null and script.reload(true) == OK, "Script parses: " + path)


func _check_analysis_panel() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/ui/training_statistics_panel.gd")
	source = source.replace("PaperStyle.frame(", "_test_frame(")
	source += "\nfunc _test_frame(_fill, _edge, _width = 1) -> StyleBoxFlat:\n\treturn StyleBoxFlat.new()\n"
	var fixture := _fixture("@tool\n" + source)
	if fixture == null:
		return
	var view: PanelContainer = fixture.new()
	root.add_child(view)
	var model: RefCounted = view.get("stats")
	for i in range(6):
		model.call("record", 10.0, false, "技能%d" % i)
	view.call("_refresh")
	await process_frame
	var rows: VBoxContainer = view.get("_rows")
	_check(rows.get_child(4).get_child(2).text == "33.3%", "Overflow damage is grouped")
	var body: VBoxContainer = view.get("_body")
	(body.get_child(-1) as Button).pressed.emit()
	_check(view.get("stats").hits == 0 and view.get("stats").sources.is_empty(), "Independent reset clears analysis")
	view.free()


func _check_panel(packed: PackedScene) -> void:
	var source := FileAccess.get_file_as_string(PANEL_SCRIPT)
	source = source.replace("class_name TrainingControlsPanel", "@tool")
	# The production style helper is not a tool script; the fixture bypasses only that call.
	source = source.replace("STYLE.frame(STYLE.OCCUPIED, STYLE.EDGE).duplicate() as StyleBoxFlat", "StyleBoxFlat.new()")
	var fixture := _fixture(source)
	if fixture == null:
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	var layer := CanvasLayer.new()
	viewport.add_child(layer)
	var panel := packed.instantiate() as Control
	panel.set_script(fixture)
	layer.add_child(panel)
	await process_frame
	_check_placement(panel, 1920.0)
	viewport.size = Vector2i(960, 600)
	await process_frame
	_check_placement(panel, 960.0)
	await _check_fold(panel)
	_check_settings_signals(panel)
	viewport.free()


func _check_placement(panel: Control, width: float) -> void:
	var rect := panel.get_rect()
	_check(is_equal_approx(rect.end.x, width - 34.0) and rect.position.y >= 100.0, "Panel stays below the right-hand buttons")
	_check(not rect.intersects(Rect2(32, 32, 470, 140)), "Training panel stays clear of the vitals area")


func _check_fold(panel: Control) -> void:
	var expanded_size := panel.size
	var fold := panel.get_node("%Fold") as Button
	fold.button_pressed = false
	await process_frame
	await process_frame
	_check(not panel.get_node("%Settings").visible and panel.size.y < expanded_size.y, "Folding removes the settings footprint")
	_check(is_equal_approx(panel.size.x, expanded_size.x), "Folding does not change the width")
	fold.button_pressed = true
	await process_frame
	_check(panel.get_node("%Settings").visible, "Settings can be expanded again")


func _check_settings_signals(panel: Control) -> void:
	panel.call("setup", 1000.0, 0, 10.0, true, true, false)
	var toggles: Array[bool] = []
	panel.connect("short_cooldown_toggled", func(enabled: bool) -> void: toggles.append(enabled))
	(panel.get_node("%ShortCooldown") as Button).button_pressed = true
	_check(toggles == [true], "Short cooldown control sends the new value")
	var parameters: Array = []
	panel.connect("dummy_reset_requested", func(health: float, armor: int, poise: float) -> void:
		parameters.append([health, armor, poise])
	)
	(panel.get_node("%HealthField") as SpinBox).get_line_edit().text = "2400"
	(panel.get_node("%Apply") as Button).pressed.emit()
	_check(parameters == [[2400.0, 0, 10.0]], "Apply reads a typed number without an Enter press")
