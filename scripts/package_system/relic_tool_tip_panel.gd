class_name RelicToolTip
extends PanelContainer

const TAG_UI_SCENE := preload("res://scenes/tooltip/tag_ui.tscn")
const EFFECT_TEXT := preload("res://scripts/ui/relic_effect_text.gd")

## Inks keep each tier readable against the parchment badge.
@export var LevelColor: Array[Color] = [
	Color("#524d40"),
	Color("#405c31"),
	Color("#246063"),
	Color("#674274"),
	Color("#87451f"),
	Color("#8d372d"),
]
@export var keyword_database: KeywordDatabase = preload("res://custom_resource/default_keyword_database.tres")


func _ready() -> void:
	var popup := get_parent() as PopupPanel
	if popup == null or popup.theme_type_variation != &"TooltipPanel":
		return
	# Godot wraps custom tooltips in its own panel. Only strip that wrapper.
	popup.add_theme_stylebox_override("panel", get_theme_stylebox("panel"))
	# Fit again after wrapped text has settled, instead of keeping the first height.
	minimum_size_changed.connect(popup.reset_size, CONNECT_DEFERRED)


func set_tool_tip(relic: Relic) -> void:
	# Tooltip callers populate the detached scene before it receives _ready.
	visible = relic != null
	if relic == null:
		return

	var texture_rect: TextureRect = %TextureRect
	var level_label: Label = %LevelLabel
	(%NameLabel as Label).text = relic.relic_name
	texture_rect.texture = relic.icon
	(texture_rect.get_parent() as Control).visible = relic.icon != null
	(%PriceLabel as Label).text = str(relic.get_effective_sell_price())
	level_label.text = "Lv.%d" % relic.level
	if not LevelColor.is_empty():
		level_label.add_theme_color_override("font_color", LevelColor[clampi(relic.level - 1, 0, LevelColor.size() - 1)])
	_refresh_keyword_text(relic)
	_refresh_tags(relic)


func _refresh_tags(relic: Relic) -> void:
	var tag_list: HFlowContainer = %TagList
	for child: Node in tag_list.get_children():
		tag_list.remove_child(child)
		child.queue_free()

	for tag: RelicTag in relic.tags:
		if tag == null:
			continue
		var tag_ui := TAG_UI_SCENE.instantiate() as TagUI
		tag_list.add_child(tag_ui)
		tag_ui.setup_compact(tag, 14, true)
	tag_list.visible = tag_list.get_child_count() > 0


func _refresh_keyword_text(relic: Relic) -> void:
	var sections := EFFECT_TEXT.split_upgrade(relic.tooltip)
	var base := KeywordTextFormatter.format_text(sections[0], keyword_database, true)
	var upgrade := KeywordTextFormatter.format_text(sections[1], keyword_database, true)
	var lore := KeywordTextFormatter.format_text(relic.desc.strip_edges(), keyword_database, true)

	(%TooltipLabel as RichTextLabel).text = base.bbcode_text
	(%UpgradeLabel as RichTextLabel).text = upgrade.bbcode_text
	(%DescLabel as RichTextLabel).text = lore.bbcode_text
	(%BaseEffect as Control).visible = not sections[0].is_empty()
	(%UpgradeEffect as Control).visible = not sections[1].is_empty()
	(%Effects as Control).visible = not sections[0].is_empty() or not sections[1].is_empty()
	(%Lore as Control).visible = not lore.bbcode_text.is_empty()

	for keyword: KeywordData in upgrade.keywords + lore.keywords:
		base.add_keyword(keyword)
	(%KeywordExplainPanel as KeywordExplainPanel).setup_keywords(base.keywords)
