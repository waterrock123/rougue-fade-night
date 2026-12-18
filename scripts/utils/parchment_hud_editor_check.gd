## Editor-only check: no battle, save or main scene is started.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const HUD_SCRIPT := "res://scripts/ui/battle_vitals_card.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	await _check_layout()
	_check_portraits()
	print("Parchment HUD: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_layout() -> void:
	var run := _instantiate("res://scenes/run/run.tscn")
	var battle := _instantiate("res://scenes/play_scene.tscn")
	var indicator := _instantiate("res://scenes/ui/battle_target_indicator_controller.tscn") as Control
	if run == null or battle == null or indicator == null:
		for node: Node in [run, battle, indicator]:
			if node != null:
				node.free()
		return

	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	var top_bar := run.get_node("TopBar") as CanvasLayer
	var hud := battle.get_node("CanvasLayer") as CanvasLayer
	var card := hud.get_node("UI/BattleVitalsCard") as Control
	top_bar.owner = null
	hud.owner = null
	run.remove_child(top_bar)
	battle.remove_child(hud)
	viewport.add_child(top_bar)
	viewport.add_child(hud)
	hud.get_node("UI").add_child(indicator)
	await process_frame
	await process_frame
	_check_layout_bounds(top_bar, card, indicator.get_node("RemainingLabel") as Label)
	_check_vitals(run, card)
	viewport.free()
	run.free()
	battle.free()


func _check_layout_bounds(top_bar: CanvasLayer, card: Control, counter: Label) -> void:
	var previous_right := counter.get_global_rect().end.x
	_check(card.get_global_rect().position.is_equal_approx(Vector2(32, 32)), "Character card is inset from the viewport corner")
	_check(card.get_global_rect().end.x < counter.get_global_rect().position.x, "Counter is separate from character card")
	_check(counter.has_theme_stylebox_override("normal"), "Counter uses its own paper-backed style")
	for path: String in ["DebugButton", "MapTagButton", "PackageButton", "PauseButton"]:
		var button := top_bar.get_node(path) as Button
		var rect := button.get_global_rect()
		_check(rect.position.x > previous_right and rect.end.x < 1920.0, path + " has a non-overlapping right-anchored slot")
		previous_right = rect.end.x
		_check(button.theme != null and button.anchor_right == 1.0, path + " shares the parchment theme")

	var bag := top_bar.get_node("PackageButton") as Button
	var paper := bag.get_theme_stylebox("normal")
	var shop_path := "res://scripts/rest_period/shop_button_skin.gd"
	var shop := _fixture(FileAccess.get_file_as_string(shop_path).replace("class_name ShopButtonSkin", "@tool"))
	if shop != null:
		var skin: RefCounted = shop.new()
		skin.call("apply", bag, 2)
		_check(bag.get_theme_stylebox("normal") != paper, "Rest period keeps its copper style")
		skin.call("restore", bag)
		_check(bag.get_theme_stylebox("normal") == paper and bag.icon == null, "Leaving the shop restores the parchment style")


func _check_vitals(run: Node, card: Control) -> void:
	var bag_vitals := run.get_node("InventoryLayer/AttributesPanel/Panel/MarginContainer/VBoxContainer/PackVitals")
	var hud_vitals := card.get_node("PackVitals")
	_check(bag_vitals.scene_file_path == hud_vitals.scene_file_path, "Battle and inventory reuse the same vitals scene")
	var slot := card.get_parent().get_node("ConsumableContainer") as Control
	var rect := card.get_global_rect()
	var status := card.get_parent().get_node("StatusContainer") as Control
	_check(rect.size.x <= 470.0 and rect.size.y <= 140.0, "Character card stays within its compact footprint")
	_check(status.get_global_rect().position.y > rect.end.y, "Status icons remain below the compact card")
	_check(rect.encloses(slot.get_global_rect()), "Consumable shortcut fits within the card: %s in %s" % [slot.get_global_rect(), rect])
	_check(not slot.get_global_rect().intersects((hud_vitals as Control).get_global_rect()), "Consumable shortcut does not overlap the meters")
	_check(card.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Character card does not intercept combat input")


func _check_portraits() -> void:
	var code := "@tool\nextends RefCounted\nvar portrait: TextureRect\n"
	var script := _fixture(code + _function_source(HUD_SCRIPT, "_set_portrait"))
	if script == null:
		return
	var helper: RefCounted = script.new()
	var portrait := TextureRect.new()
	helper.set("portrait", portrait)
	for id: String in ["warrior", "scount", "wizard"]:
		var visual := load("res://character_resource/%s/%s_visual_data.tres" % [id, id]) as CharacterVisualData
		var sprite := AnimatedSprite2D.new()
		sprite.sprite_frames = visual.sprite_frames
		portrait.texture = null
		helper.call("_set_portrait", sprite, visual)
		_check(portrait.texture != null and portrait.texture == visual.sprite_frames.get_frame_texture(&"idle", 0), id + " uses its own idle artwork")
		sprite.free()
	portrait.free()


func _instantiate(path: String) -> Node:
	var scene := load(path) as PackedScene
	var instance := scene.instantiate() if scene != null else null
	_check(instance != null, "Scene loads: " + path)
	return instance
