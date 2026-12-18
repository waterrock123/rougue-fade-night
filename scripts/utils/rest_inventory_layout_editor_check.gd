## Run a layout-only check without loading a save or initializing the shop.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const RUN_SCRIPT := "res://scripts/run/run.gd"
const REST_SCRIPT := "res://scripts/rest_period/rest_period.gd"
const ACTIONS_PATH := "Shop/VBoxContainer/MarginContainer/FunctionContainer/"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	await _check_layout()
	print("Rest inventory layout: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_layout() -> void:
	var run := _instantiate("res://scenes/run/run.tscn")
	var rest := _instantiate("res://scenes/rest_period/rest_period.tscn")
	var stats := _instantiate("res://scenes/ui/battle_statistics_panel.tscn") as Control
	if run == null or rest == null or stats == null:
		for instance: Node in [run, rest, stats]:
			if instance != null:
				instance.free()
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	var inventory: CanvasLayer = _move_layer(run, "InventoryLayer", viewport)
	var shop: CanvasLayer = _move_layer(rest, "UILayer", viewport)
	var statistics := CanvasLayer.new()
	statistics.layer = 1
	viewport.add_child(statistics)
	statistics.add_child(stats)
	await process_frame
	await process_frame
	_check_rest_controls(run, inventory, shop, statistics, stats)
	viewport.free()
	run.free()
	rest.free()


func _check_rest_controls(run: Node, inventory: CanvasLayer, shop: CanvasLayer, statistics: CanvasLayer, stats: Control) -> void:
	var skills := inventory.get_node("SkillOverviewPanel") as Control
	var leave := shop.get_node("Button") as Button
	var layout := _layout_fixture(inventory, shop, statistics)
	if layout == null:
		return
	var original_y := skills.position.y
	layout.call("use_run_overlay_layout")
	layout.call("_set_rest_inventory_layout", true)
	var skill_bounds := skills.get_global_rect()
	_check(shop.layer > inventory.layer and statistics.layer > shop.layer, "Shop actions and statistics are above inventory")
	_check(run.get_node("UI").layer > statistics.layer and run.get_node("TopBar").layer > run.get_node("UI").layer, "Modals and top bar stay above shop and statistics")
	_check(not leave.get_global_rect().intersects(stats.get_node("Panel").get_global_rect()), "Finish and statistics have separate slots")
	var refresh := shop.get_node(ACTIONS_PATH + "RefreshButton") as Button
	var freeze := shop.get_node(ACTIONS_PATH + "FrezeButton") as Button
	var cost := refresh.get_node("Panel") as Control
	for control: Control in [leave, stats.get_node("Panel"), refresh, freeze, cost]:
		_check(not skill_bounds.intersects(control.get_global_rect()), "Skills do not overlap " + str(control.name))
	_check(shop.get_node("Shop").mouse_filter == Control.MOUSE_FILTER_IGNORE and refresh.mouse_filter == Control.MOUSE_FILTER_STOP, "Empty shop region ignores the mouse, buttons stay clickable")
	layout.call("_set_rest_inventory_layout", false)
	_check(skills.position.y == original_y and skills.scale == Vector2.ONE and statistics.layer == 1, "Leaving rest restores skill position, scale and statistics layer")


func _layout_fixture(inventory: CanvasLayer, shop: CanvasLayer, statistics: CanvasLayer) -> RefCounted:
	var source := "@tool\nextends RefCounted\nvar skill_overview_panel\nvar tag_effect_ui\nvar package_ui\nvar default_skill_panel_y\nvar default_tag_bar_right\nvar battle_statistics_layer\nvar shop_layer\nvar leave_button\n"
	source += _function_source(RUN_SCRIPT, "_set_rest_inventory_layout") + "\n"
	source += _function_source(REST_SCRIPT, "use_run_overlay_layout")
	var script := _fixture(source)
	if script == null:
		return null
	var layout: RefCounted = script.new()
	var skills := inventory.get_node("SkillOverviewPanel") as Control
	var tags := inventory.get_node("TagEffectBar") as Control
	layout.set("skill_overview_panel", skills)
	layout.set("default_skill_panel_y", skills.position.y)
	layout.set("tag_effect_ui", tags)
	layout.set("default_tag_bar_right", tags.offset_right)
	layout.set("package_ui", inventory.get_node("PackageUI"))
	layout.set("battle_statistics_layer", statistics)
	layout.set("shop_layer", shop)
	layout.set("leave_button", shop.get_node("Button"))
	return layout


func _move_layer(scene: Node, path: NodePath, viewport: SubViewport) -> CanvasLayer:
	var layer := scene.get_node(path) as CanvasLayer
	layer.owner = null
	scene.remove_child(layer)
	viewport.add_child(layer)
	return layer


func _instantiate(path: String) -> Node:
	var scene := load(path) as PackedScene
	var instance := scene.instantiate() if scene != null else null
	_check(instance != null, "Scene loads: " + path)
	return instance
