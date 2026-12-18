class_name PictorialEquipmentBookDetail
extends VBoxContainer

const TAG_UI_SCENE := preload("res://scenes/tooltip/tag_ui.tscn")
const EFFECT_TEXT := preload("res://scripts/ui/relic_effect_text.gd")
@export var keyword_database: KeywordDatabase = preload("res://custom_resource/default_keyword_database.tres")
@export var show_keyword_explanations: bool = false

@onready var icon_rect: TextureRect = %Icon
@onready var name_label: Label = %NameLabel
@onready var level_label: Label = %LevelLabel
@onready var tag_list: Control = %TagList
@onready var tooltip_label: RichTextLabel = %TooltipLabel
@onready var upgrade_label: RichTextLabel = %UpgradeLabel
@onready var upgrade_title: Label = %UpgradeTitle
@onready var upgrade_rule: ColorRect = %UpgradeRule
@onready var desc_label: RichTextLabel = %DescLabel
@onready var description_title: Label = %DescriptionTitle
@onready var description_rule: ColorRect = %DescriptionRule
@onready var description_scroll: ScrollContainer = %DescriptionScroll
@onready var keyword_summary: VBoxContainer = %KeywordSummary
@onready var keyword_descriptions: Label = %KeywordDescriptions


# 右侧装备详情面板，只负责把 Relic 的静态信息填进 UI。
func setup(relic: Relic) -> void:
	_resolve_nodes()
	if relic == null:
		hide()
		return

	show()
	if icon_rect != null:
		icon_rect.texture = relic.icon
	if name_label != null:
		name_label.text = relic.relic_name
	level_label.text = "Lv.%s" % str(relic.level)
	_refresh_tags(relic)
	var keywords := _refresh_effects(relic.tooltip)
	var description := KeywordTextFormatter.format_text(relic.desc, keyword_database, true)
	desc_label.text = description.bbcode_text
	desc_label.visible = not relic.desc.strip_edges().is_empty()
	description_title.visible = desc_label.visible
	description_rule.visible = desc_label.visible
	for keyword in description.keywords:
		if not keywords.has(keyword):
			keywords.append(keyword)
	_refresh_keyword_summary(keywords)
	if description_scroll != null:
		description_scroll.scroll_vertical = 0


func _refresh_effects(raw_effect: String) -> Array[KeywordData]:
	var sections := EFFECT_TEXT.split_upgrade(raw_effect)
	var effect := sections[0]
	var upgrade := sections[1]
	var effect_result := KeywordTextFormatter.format_text(effect, keyword_database, true)
	var upgrade_result := KeywordTextFormatter.format_text(upgrade, keyword_database, true)
	tooltip_label.text = effect_result.bbcode_text if not effect.is_empty() else "暂无描述"
	upgrade_label.text = upgrade_result.bbcode_text
	upgrade_label.visible = not upgrade.is_empty()
	upgrade_title.visible = upgrade_label.visible
	upgrade_rule.visible = upgrade_label.visible
	for keyword in upgrade_result.keywords:
		effect_result.add_keyword(keyword)
	return effect_result.keywords


func _refresh_keyword_summary(keywords: Array[KeywordData]) -> void:
	keyword_summary.visible = show_keyword_explanations and not keywords.is_empty()
	if not keyword_summary.visible:
		return
	var lines: PackedStringArray = []
	for keyword: KeywordData in keywords:
		lines.append("%s：%s" % [keyword.display_name, keyword.desc])
	keyword_descriptions.text = "\n\n".join(lines)


func _refresh_tags(relic: Relic) -> void:
	if tag_list == null:
		return

	for child in tag_list.get_children():
		tag_list.remove_child(child)
		child.queue_free()

	for tag in relic.tags:
		if tag == null:
			continue
		var tag_ui := TAG_UI_SCENE.instantiate() as TagUI
		tag_list.add_child(tag_ui)
		tag_ui.setup_compact(tag, 19, true)


func _resolve_nodes() -> void:
	if icon_rect == null:
		icon_rect = get_node_or_null("%Icon") as TextureRect
	if name_label == null:
		name_label = get_node_or_null("%NameLabel") as Label
	if level_label == null:
		level_label = get_node_or_null("%LevelLabel") as Label
	if tag_list == null:
		tag_list = get_node_or_null("%TagList") as Control
	if tooltip_label == null:
		tooltip_label = get_node_or_null("%TooltipLabel") as RichTextLabel
	if desc_label == null:
		desc_label = get_node_or_null("%DescLabel") as RichTextLabel
	if description_title == null:
		description_title = get_node_or_null("%DescriptionTitle") as Label
	if description_scroll == null:
		description_scroll = get_node_or_null("%DescriptionScroll") as ScrollContainer
