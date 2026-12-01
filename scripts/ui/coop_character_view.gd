## 只绑定房主快照到原生属性面板；不创建StatsController，也不订阅单人EventBus。
class_name CoopCharacterView
extends RefCounted


static func refresh(panel: Control, data: Dictionary) -> void:
	var values: Dictionary = data.get("display_stats", {})
	_fill_attributes(panel, values)
	var bar: TextureProgressBar = panel.get_node("Panel/MarginContainer/VBoxContainer/PlayerHealthBar")
	var maximum: float = float(data.get("max_health", 0.0))
	var health: float = float(data.get("health", 0.0))
	bar.value = bar.min_value + (bar.max_value - bar.min_value) * clampf(health / maximum, 0.0, 1.0) if maximum > 0.0 else bar.min_value
	(bar.get_node("Label") as Label).text = "%d/%d" % [health, maximum]


static func _fill_attributes(node: Node, values: Dictionary) -> void:
	if node.has_meta("coop_attribute_view"):
		(node as Control).mouse_filter = Control.MOUSE_FILTER_STOP
		var settings: Dictionary = node.get_meta("coop_attribute_view")
		var row: Node = node.get_node("Panel/MarginContainer/HBoxContainer")
		(row.get_node("Icon") as TextureRect).texture = settings["icon"]
		(row.get_node("NameLabel") as Label).text = settings["display_name"]
		var value: Label = row.get_node("DataLabel")
		var key: String = String(settings["attribute"])
		value.text = "--"
		if values.has(key):
			var amount: float = float(values[key]) * (100.0 if settings["value_format"] == 1 else 1.0)
			var places: int = int(settings["decimal_places"])
			value.text = str(roundi(amount)) if places == 0 else str(snappedf(amount, pow(10.0, -places))).pad_decimals(places)
			if settings["value_format"] == 1: value.text += "%"
	for child: Node in node.get_children(): _fill_attributes(child, values)


static func skill_grid(grid: GridContainer, sources: Array) -> void:
	for child: Node in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	grid.columns = 3 if sources.size() > 4 else 2
	for index: int in range(maxi(sources.size(), 4)):
		var icon: Control = CoopSceneVisual.create_with_script("res://scenes/ui/spell_ui.tscn", load("res://scripts/level_up/spell_ui.gd"))
		icon.mouse_filter = Control.MOUSE_FILTER_STOP
		if sources.size() > 4:
			icon.custom_minimum_size = Vector2(140, 140)
			for child: Control in icon.get_children():
				child.custom_minimum_size = Vector2.ZERO
				child.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				if child is TextureRect: child.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		grid.add_child(icon)
		var entry: SkillEntry = null
		if index < sources.size():
			entry = SkillEntry.new()
			entry.skill_data = sources[index]
		icon.call("setup", entry)


static func active_sources(skills: Dictionary, character_id: String) -> Array:
	var sources: Array = []
	var basic: CoopSkillDefinition = CoopSkillCatalog.definition(CoopSkillCatalog.character_loadout(character_id).get(0, &""))
	if basic != null: sources.append(basic.source_data())
	var keys: Array = skills.get("owned", []).duplicate()
	for key: String in skills.get("extra", []):
		if not keys.has(key): keys.append(key)
	for key: String in keys:
		var definition: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(key))
		if definition != null: sources.append(definition.source_data())
	return sources
