extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const RECORD := preload("res://scripts/run/adventure_record.gd")
const REPORT := "res://scripts/ui/adventure_report.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path in [REPORT, "res://scripts/ui/death_screen.gd", "res://scripts/ui/victory_screen.gd",
			"res://scripts/ui/battle_statistics_collector.gd", "res://scripts/scenes/play_scene.gd",
			"res://scripts/run/run.gd", "res://scripts/autoload/save_manager.gd"]:
		var script := load(path) as GDScript
		_check(script != null and script.reload(true) == OK, path)
	_check_record()
	await _check_report()
	print("Adventure report: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_record() -> void:
	var record := RECORD.new()
	record.visit(0, "草原", 0, 1, 6)
	record.visit(0, "草原", 0, 1, 6)
	record.visit(1, "冰原", 0, 1, 5)
	_check(record.route.size() == 2 and record.route[0].type == "事件", "Route preserves floors")
	var model := BattleStatisticsModel.new()
	model.begin({})
	model.advance(10)
	model.record_output(20)
	model.record_output(10, true)
	model.record_received(5)
	model.poise_breaks = 2
	model.finish("结束点通关")
	record.record(model)
	var restored := RECORD.new()
	restored.restore(JSON.parse_string(JSON.stringify(record.save_data())))
	model.begin({})
	model.advance(2)
	model.record_output(18)
	model.finish("战败")
	restored.record(model)
	var totals := restored.totals()
	_check(totals.damage == 48 and totals.dps == 4 and totals.taken == 5, "Weighted totals after resume")
	_check(totals.breaks == 2 and restored.route.size() == 2, "Breaks and route survive resume")
	_check(record.battles.size() == 1 and not restored.partial, "No checkpoint aliasing")
	restored.restore({})
	_check(restored.partial and restored.totals().dps == 0, "Legacy save without history")


func _check_report() -> void:
	var source := FileAccess.get_file_as_string(REPORT)
	source = source.replace("stats: RunStats", "stats: Dictionary").replace("RunRng.seed_value", "42")
	source = source.replace("var character :=", "var character: Variant =").replace("var name_text :=", "var name_text: String =")
	source = source.replace("var battles :=", "var battles: Array =").replace("var data :=", "var data: Dictionary =")
	source = source.replace("Array[Relic]", "Array").replace(": Relic", ": Variant").replace("Relic.LevelTip.LEVELUP", "1")
	source = source.replace("Paper.frame(tint, Paper.EDGE, 2).duplicate() as StyleBoxFlat", "StyleBoxFlat.new()")
	var script := _fixture("@tool\n" + source)
	if script == null: return
	var record := RECORD.new()
	record.visit(0, "草原", 1, 2, 6)
	var model := BattleStatisticsModel.new()
	model.begin({"floor": "草原", "room": "第2列"})
	model.finish("战败")
	record.record(model)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	for won in [false, true]:
		var panel: CenterContainer = script.new()
		viewport.add_child(panel)
		var saved := []
		if won:
			for i in range(48):
				saved.append({"relic_name": "测试装备%d" % i, "level": 5, "leveltip": 1, "icon": null})
		var effects: Array[Dictionary] = []
		panel.call("setup", {"adventure_record": record, "picked_character": null, "player_build": null}, won, saved, effects, "")
		await process_frame
		await process_frame
		await process_frame
		var pages: Array = panel.get("pages")
		if won:
			_check(pages[0].get_v_scroll_bar().max_value > pages[0].size.y, "Long recovered inventory scrolls")
		_check(pages.size() == 3 and pages[0].visible and not pages[2].visible, "Summary opens first")
		panel.call("_show_page", 2)
		_check(pages[2].visible and not pages[0].visible, "Route opens")
		_check(panel.get_child(0).size.y <= 1080 and panel.get_child(0).size.x <= 1920, "Report fits viewport")
		panel.free()
	viewport.free()
