## 使用原ShopEquipButton场景的纯显示卡片，不绑定单人RelicUI或全局背包。
class_name CoopShopCard
extends Button

var relic: Relic
var row: Dictionary
var pending: bool = false
var frozen: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	text = ""
	var background: Node = get_node("SlotBackground")
	(background.get_node("NameLabel") as Label).text = relic.relic_name if relic != null else "等待补货"
	var price: Label = background.get_node("NumberLabel") as Label
	price.text = str(row["price"])
	price.label_settings = price.label_settings.duplicate() as LabelSettings
	price.label_settings.font_color = Color.WHITE if relic == null or row["price"] == relic.price else (Color.GREEN_YELLOW if row["price"] < relic.price else Color.RED)
	var icon: TextureRect = background.get_node("CenterContainer/RelicUI/Icon") as TextureRect
	icon.texture = relic.icon if relic != null else null
	(background.get_node("CenterContainer/RelicUI/Sellbox") as Control).hide()
	(background.get_node("CenterContainer/RelicUI/LevelupTip") as Control).visible = relic != null and bool(row["upgraded"])
	(background.get_node("CenterContainer/RelicUI/RelicType") as Control).hide()
	var level: Label = background.get_node("LevelLabel") as Label
	level.text = "LV %d" % relic.level if relic != null else ""
	level.label_settings = level.label_settings.duplicate() as LabelSettings
	if relic != null: level.label_settings.font_color = ShopEquipButton.LEVEL_COLORS[clampi(relic.level - 1, 0, 5)]
	var tags: VBoxContainer = background.get_node("VBoxContainer") as VBoxContainer
	for child: Node in tags.get_children():
		tags.remove_child(child)
		child.queue_free()
	if relic != null:
		for tag: RelicTag in relic.tags:
			if tag == null: continue
			var ui: Control = CoopSceneVisual.create("res://scenes/tooltip/tag_ui.tscn")
			var label: Label = ui.get_node("Label") as Label
			label.text = tag.tag_name
			var style: StyleBoxFlat = label.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
			style.bg_color = tag.color
			label.add_theme_stylebox_override("normal", style)
			tags.add_child(ui)
	modulate = Color(0.6, 0.8, 1) if frozen else Color.WHITE
	tooltip_text = " " if relic != null else ""
	if pending:
		(background as CanvasItem).modulate.a = 0.3
		var prompt: Label = Label.new()
		prompt.text = "再次点击购买"
		prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(prompt)
		prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		prompt.position -= prompt.get_minimum_size() * 0.5


func _make_custom_tooltip(_text: String) -> Object:
	if relic == null: return null
	var tooltip: RelicToolTip = FloatText.RELIC_TOOL_TIP_PANEL.instantiate() as RelicToolTip
	tooltip.set_tool_tip(relic)
	return tooltip
