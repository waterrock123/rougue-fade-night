## Validate the shared tooltip layout without starting a run.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const TOOLTIP_PATH := "res://scenes/tooltip/relic_tool_tip_panel.tscn"
const TEXT_PATH := "res://scripts/ui/relic_effect_text.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	var splitter := _fixture("@tool\n" + FileAccess.get_file_as_string(TEXT_PATH))
	if splitter != null:
		var text: RefCounted = splitter.new()
		_check_sections(text)
		await _check_layout(text)
		_check_popup_wrapper()
	print("Relic journal tooltip: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_sections(text: RefCounted) -> void:
	var sections: PackedStringArray = text.call("split_upgrade", "基础效果。\r\n  升级：升级首行。\r\n续行。")
	_check(sections == PackedStringArray(["基础效果。", "升级首行。\r\n续行。"]), "Explicit upgrade starts a separate block and preserves continuation")
	sections = text.call("split_upgrade", "基础属性。\n升级:额外属性。")
	_check(sections == PackedStringArray(["基础属性。", "额外属性。"]), "ASCII colon in older item text is supported")
	sections = text.call("split_upgrade", "装备升级后生效。")
	_check(sections == PackedStringArray(["装备升级后生效。", ""]), "Inline mentions do not split the base effect")
	sections = text.call("split_upgrade", "基础属性。\n升级：  ")
	_check(sections == PackedStringArray(["基础属性。", ""]), "Empty upgrade does not reserve content")


func _check_layout(text: RefCounted) -> void:
	var scene := load(TOOLTIP_PATH) as PackedScene
	var tooltip := scene.instantiate() as PanelContainer if scene != null else null
	_check(tooltip != null and tooltip.has_method("set_tool_tip"), "Shared scene keeps the existing tooltip API")
	if tooltip == null:
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(700, 680)
	root.add_child(viewport)
	viewport.add_child(tooltip)
	var relic := load("res://relics/special/205_命定之剑.tres") as Resource
	var sections: PackedStringArray = text.call("split_upgrade", relic.get("tooltip"))
	var base := tooltip.get_node("%TooltipLabel") as RichTextLabel
	var upgrade := tooltip.get_node("%UpgradeLabel") as RichTextLabel
	var lore := tooltip.get_node("%DescLabel") as RichTextLabel
	var paper := tooltip.get_node("Columns/PaperCard") as PanelContainer
	var tags := tooltip.get_node("%TagList") as HFlowContainer
	(tooltip.get_node("%NameLabel") as Label).text = relic.get("relic_name")
	(tooltip.get_node("%LevelLabel") as Label).text = "Lv.6"
	(tooltip.get_node("%PriceLabel") as Label).text = "2"
	base.text = sections[0]
	upgrade.text = sections[1].repeat(3)
	lore.text = relic.get("desc")
	(tooltip.get_node("%UpgradeEffect") as Control).show()
	await process_frame
	await process_frame
	_check((paper.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a == 1.0, "The bag cannot show through the tooltip")
	_check(tags != null, "Tag chips can wrap as the layout narrows")
	_check(base.bbcode_enabled and upgrade.bbcode_enabled and lore.bbcode_enabled, "Each section supports keyword colors")
	_check(base.get_global_rect().end.y < upgrade.get_global_rect().position.y, "Base and upgrade never overlap")
	_check(upgrade.get_global_rect().end.y < lore.get_global_rect().position.y, "Long upgrade text pushes the lore downward")
	_check(paper.get_global_rect().encloses(lore.get_global_rect()), "Lore stays within the parchment")
	_check(base.fit_content and upgrade.fit_content and not upgrade.scroll_active, "Tooltip grows instead of requiring scrolling")
	_check(not tooltip.get_node("%KeywordExplainPanel").visible, "No keyword column is reserved for items without explained terms")
	viewport.free()


func _check_popup_wrapper() -> void:
	var body := _function_source("res://scripts/package_system/relic_tool_tip_panel.gd", "_ready")
	var script := _fixture("@tool\nextends PanelContainer\n" + body)
	if script == null:
		return
	var tooltip_popup := PopupPanel.new()
	tooltip_popup.theme_type_variation = &"TooltipPanel"
	tooltip_popup.hide()
	root.add_child(tooltip_popup)
	var content := (load(TOOLTIP_PATH) as PackedScene).instantiate() as PanelContainer
	content.set_script(script)
	tooltip_popup.add_child(content)
	var paper := content.get_node("Columns/PaperCard") as PanelContainer
	var card_style := paper.get_theme_stylebox("panel") as StyleBoxFlat
	_check(tooltip_popup.get_theme_stylebox("panel") is StyleBoxEmpty, "Native equipment tooltip wrapper is transparent")
	_check(card_style.bg_color.a == 1.0 and card_style.shadow_size == 0, "Only the opaque card is drawn, without an outer shadow")
	tooltip_popup.free()

	var normal_popup := PopupPanel.new()
	normal_popup.theme_type_variation = &"TooltipPanel"
	root.add_child(normal_popup)
	_check(not normal_popup.get_theme_stylebox("panel") is StyleBoxEmpty, "Other tooltips keep their own default backdrop")
	normal_popup.free()
