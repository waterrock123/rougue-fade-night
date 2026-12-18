extends SceneTree

var failed: int = 0
var checked: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path: String in [
		"res://scripts/ui/screen_space_world_hint.gd",
		"res://scripts/battlemap/battle_delivery_task.gd",
		"res://scripts/ui/setting_scene.gd",
		"res://scripts/ui/pictorial_equipment_book_detail.gd",
		"res://scripts/autoload/audio_controller.gd",
		"res://scripts/keyword/keyword_text_formatter.gd",
	]:
		var script: GDScript = load(path) as GDScript
		_check(script != null and not script.get_script_method_list().is_empty(), path)
	_check_keywords()
	_check_scenes()
	_check_audio_buses()
	print("Player UI editor checks: %d checks, %d failed." % [checked, failed])
	quit(0 if failed == 0 else 1)


func _check_keywords() -> void:
	var database: Resource = load("res://custom_resource/default_keyword_database.tres")
	if database == null:
		_check(false, "Keyword database loads")
		return
	var known: Dictionary = {}
	for keyword: Resource in database.get("keywords"):
		known[String(keyword.get("id"))] = true
	_check(known.has("ammo"), "Ammo keyword exists")
	var token := RegEx.create_from_string("\\{([a-z][a-z0-9_]*)\\}")
	for folder: String in ["res://relics", "res://activate_skill", "res://passive_skill"]:
		_scan_tokens(folder, token, known)
	var formatter: GDScript = load("res://scripts/keyword/keyword_text_formatter.gd") as GDScript
	_check(formatter._escape_bbcode("[a]") == "[lb]a[rb]", "Bracket escaping does not replace its own output")


func _scan_tokens(folder: String, token: RegEx, known: Dictionary) -> void:
	for file: String in DirAccess.get_files_at(folder):
		if file.get_extension() != "tres":
			continue
		var path: String = folder.path_join(file)
		for found: RegExMatch in token.search_all(FileAccess.get_file_as_string(path)):
			_check(known.has(found.get_string(1)), "%s in %s" % [found.get_string(), path])
	for subfolder: String in DirAccess.get_directories_at(folder):
		_scan_tokens(folder.path_join(subfolder), token, known)


func _check_scenes() -> void:
	var packed: PackedScene = load("res://scenes/ui/equipment_book_detail_ui.tscn") as PackedScene
	var detail: Control = packed.instantiate()
	var body: ScrollContainer = detail.get_node("%DescriptionScroll") as ScrollContainer
	var description: RichTextLabel = detail.get_node("%DescLabel") as RichTextLabel
	_check(body.is_ancestor_of(description) and description.fit_content and not description.scroll_active, "Long detail text expands inside a single scroll container")
	_check(description.bbcode_enabled, "Equipment detail parses colored keywords")
	detail.free()
	var card: Control = (load("res://scenes/ui/reward_chose_button.tscn") as PackedScene).instantiate()
	_check(card.get_node("%DescLabel").bbcode_enabled, "Victory reward card parses colored keywords")
	card.free()
	for scene: String in ["delivery_cargo", "delivery_destination"]:
		var marker: Node = (load("res://scenes/battlemap/%s.tscn" % scene) as PackedScene).instantiate()
		_check(not marker.has_node("Hint") and marker.has_node("CollisionShape2D"), "Delivery preserves triggers without world-scale labels")
		marker.free()


func _check_audio_buses() -> void:
	var layout: AudioBusLayout = load("res://default_bus_layout.tres") as AudioBusLayout
	var bus_names: Array = []
	for property: Dictionary in layout.get_property_list():
		var key := String(property["name"])
		if key.begins_with("bus/") and key.ends_with("/name"):
			bus_names.append(String(layout.get(key)))
	_check(bus_names.has("music") and bus_names.has("sfx"), "Music and sound effects have separate audio buses")


func _check(condition: bool, description: String) -> void:
	checked += 1
	if not condition:
		failed += 1
		printerr("FAIL: " + description)
