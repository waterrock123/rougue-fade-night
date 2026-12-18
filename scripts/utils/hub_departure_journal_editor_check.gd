## Layout regression without opening the hub or reading a player save.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const DEPARTURE := "res://scenes/hub/hub_departure_panel.tscn"
const PANEL_SCRIPT := "res://scripts/hub/hub_departure_panel.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	await _check_journal()
	print("Departure journal: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_journal() -> void:
	var scene := load(DEPARTURE) as PackedScene
	var window := scene.instantiate() as Window if scene != null else null
	_check(window != null and not window.get_script().get_script_method_list().is_empty(), "Departure window loads with its script")
	if window == null:
		return
	_check(window.transient and window.exclusive and not window.visible, "Departure opens on demand as a modal window")
	for event_name: StringName in [&"confirmed", &"canceled", &"continue_requested"]:
		_check(window.has_signal(event_name), "Hub can listen for " + String(event_name))
	var journal := window.get_node("Journal") as PanelContainer
	var grid := window.get_node("%PrimaryGrid") as GridContainer
	await _check_layout(window, journal)
	_check_attributes(grid)
	window.free()


func _check_layout(window: Window, journal: PanelContainer) -> void:
	var viewport := SubViewport.new()
	viewport.size = window.size
	root.add_child(viewport)
	# Give the controls a real layout pass without calling the window's save-dependent _ready.
	viewport.add_child(journal.duplicate() as Control)
	var page := viewport.get_child(0)
	var save := page.get_node("Page/Footer/Content/SaveBanner") as PanelContainer
	var continue_button := page.get_node("Page/Footer/Content/Actions/Continue") as Button
	var start_button := page.get_node("Page/Footer/Content/Actions/Start") as Button
	var relic := page.get_node("Page/Footer/Content/CarriedRelicLabel") as RichTextLabel
	var stats := page.get_node("Page/Body/Columns/CharacterScroll/Character/Stats") as Control
	var tokens := page.get_node("Page/Body/Columns/Tokens/TokenScroll/TokenList") as Control
	save.show()
	relic.text = "[b]大厅背包：护身符　Lv.5　荒域阻力 25%[/b]\n新冒险最大生命与最大能量降低 25%，持续整局且无法通过丢弃装备解除。继续冒险不会消耗该装备。"
	var token_holder := Label.new()
	token_holder.text = "信物说明"
	tokens.add_child(token_holder)
	await process_frame
	await process_frame
	_check(stats.get_global_rect().end.x < tokens.get_global_rect().position.x, "Initial attributes stay to the left of the token list")
	_check(relic.get_global_rect().end.y <= save.get_global_rect().position.y, "Carried gear text stays above the save notice")
	_check(save.get_global_rect().end.y <= start_button.get_global_rect().position.y, "Overwrite notice never overlaps the actions")
	_check(not continue_button.get_global_rect().intersects(start_button.get_global_rect()), "Continue and start use distinct buttons")
	_check(start_button.get_global_rect().end.y <= viewport.size.y, "Actions fit inside the window on first layout")
	save.hide()
	continue_button.hide()
	await process_frame
	_check(start_button.visible and start_button.get_global_rect().end.y <= viewport.size.y, "New-game action still fits with no save")
	viewport.free()


func _check_attributes(grid: GridContainer) -> void:
	var attributes := (load("res://scenes/ui/attributes_panel.tscn") as PackedScene).instantiate()
	var shared := attributes.get_node("Panel/MarginContainer/VBoxContainer/PrimaryGrid") as GridContainer
	_check(shared.scene_file_path == grid.scene_file_path, "Departure and inventory instance the same attribute grid")
	_check(grid.columns == 2 and grid.get_child_count() == 7, "Seven primary stats in two columns")
	var order: Array[StringName] = []
	for row: Node in grid.get_children():
		order.append(row.get("attribute"))
		_check(row.get("icon") is Texture2D, "Attribute icon loads: " + str(row.get("attribute")))
	_check(order == [&"constitution", &"strength", &"dexterity", &"intelligence", &"speed", &"charm", &"luck"], "Attribute order matches the build panel")
	var refresh := _function_source(PANEL_SCRIPT, "_update_character_stats")
	_check(refresh.contains("character.start_stats") and refresh.contains("show_base_stats(stats)"), "Preview reads base stats only")
	attributes.free()
