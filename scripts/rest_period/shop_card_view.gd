extends Button

const CARD_SHADER := preload("res://shaders/shop_slot_match_glow.gdshader")
const ICON_SHADER := preload("res://shaders/shop_card_icon.gdshader")
const TAG_SCENE := preload("res://scenes/tooltip/tag_ui.tscn")
enum CardFinish { COPPER, SILVER, GOLD, IRIDESCENT }

const FINISH_TEXT: Array[Color] = [Color("#efbd88"), Color("#e1eff9"), Color("#ffe69e"), Color("#f3e7ff")]

@onready var _background: ColorRect = $SlotBackground
@onready var _item_icon: TextureRect = $SlotBackground/Icon
@onready var _upgrade_icon: TextureRect = $SlotBackground/UpgradeIcon
@onready var _unique_icon: TextureRect = $SlotBackground/UniqueIcon
@onready var _item_name: Label = $SlotBackground/NameLabel
@onready var _price: Label = $SlotBackground/NumberLabel
@onready var _coin: TextureRect = $SlotBackground/Coin
@onready var _level: Label = $SlotBackground/LevelLabel
@onready var _tags: HFlowContainer = $SlotBackground/Tags
@onready var _status: Label = $SlotBackground/Status
@onready var _frozen_mark: Label = $SlotBackground/FrozenMark
@onready var _empty_label: Label = $SlotBackground/ClearLabel

var is_frozen := false
var is_purchase_pending := false
var gold_shortage := 0
var alternate_cost := 0
var _relic: Relic
var _is_free_choice := false
var _is_hovered := false
var _card_material: ShaderMaterial
var _icon_material: ShaderMaterial


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	flat = true
	_card_material = ShaderMaterial.new()
	_card_material.shader = CARD_SHADER
	_background.material = _card_material
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_SHADER
	_item_icon.material = _icon_material
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	focus_entered.connect(_refresh_style)
	focus_exited.connect(_refresh_style)


func display_item(item: Relic, price: int, original_price: int, free_choice: bool = false) -> void:
	_relic = item
	_is_free_choice = free_choice
	var has_item := item != null
	_item_icon.texture = item.icon if has_item else null
	_upgrade_icon.visible = has_item and item.leveltip == Relic.LevelTip.LEVELUP
	_unique_icon.visible = has_item and item.relic_type == Relic.RelicType.UNIQUE
	_item_name.text = item.relic_name if has_item else ""
	_level.text = "LV %d" % item.level if has_item else ""
	var finish := _finish_for_level(item.level) if has_item else CardFinish.COPPER
	_card_material.set_shader_parameter("card_finish", int(finish))
	if has_item:
		_level.add_theme_color_override("font_color", FINISH_TEXT[finish])
	_price.text = str(price)
	var price_color := Color("#ffe4a5")
	if price < original_price:
		price_color = Color("#97e1a4")
	elif price > original_price:
		price_color = Color("#ff9f8d")
	_price.add_theme_color_override("font_color", price_color)
	_price.visible = has_item
	_coin.visible = has_item
	_empty_label.visible = not has_item
	tooltip_text = " " if has_item else ""
	_refresh_tags()
	_refresh_style()


static func _finish_for_level(level: int) -> CardFinish:
	match level:
		2, 3: return CardFinish.SILVER
		4, 5: return CardFinish.GOLD
		6: return CardFinish.IRIDESCENT
		_: return CardFinish.COPPER


func set_payment(shortage: int, intelligence_cost: int = 0) -> void:
	gold_shortage = maxi(shortage, 0)
	alternate_cost = intelligence_cost if gold_shortage > 0 else 0
	if not can_afford():
		is_purchase_pending = false
	_refresh_style()


func can_afford() -> bool:
	return gold_shortage == 0 or alternate_cost > 0


func set_frozen(frozen: bool) -> void:
	is_frozen = frozen
	_refresh_style()


func set_purchase_pending(enabled: bool) -> void:
	is_purchase_pending = enabled and _relic != null and can_afford()
	_refresh_style()


func set_owned_match_highlight(enabled: bool) -> void:
	_card_material.set_shader_parameter("glow_enabled", enabled)


func _set_hovered(hovered: bool) -> void:
	_is_hovered = hovered
	_refresh_style()


func _refresh_style() -> void:
	var has_item := _relic != null
	var available := can_afford()
	var pending := is_purchase_pending and available
	_status.text = _status_text(has_item, pending)
	_status.add_theme_color_override("font_color", Color("#332014") if pending else Color("#f2d3b9"))
	_frozen_mark.visible = has_item and is_frozen
	_icon_material.set_shader_parameter("muted", has_item and not available)
	_tags.modulate = Color.WHITE if available else Color("#b9a8ab")
	_card_material.set_shader_parameter("occupied", has_item)
	_card_material.set_shader_parameter("frozen", has_item and is_frozen)
	_card_material.set_shader_parameter("unaffordable", not available)
	_card_material.set_shader_parameter("pending", pending)
	_card_material.set_shader_parameter("hovered", (_is_hovered or has_focus()) and not disabled)


func _status_text(has_item: bool, pending: bool) -> String:
	if not has_item:
		return "货架空位"
	if not can_afford():
		return "金币不足 · 差 %d" % gold_shortage
	if pending:
		if alternate_cost > 0:
			return "再次点击 · 花费 %d 智力" % alternate_cost
		return "再次点击领取" if _is_free_choice else "再次点击购买"
	if alternate_cost > 0:
		return "可用 %d 智力代付" % alternate_cost
	return "免费领取" if _is_free_choice else "点击选中"


func _refresh_tags() -> void:
	for child in _tags.get_children():
		_tags.remove_child(child)
		child.queue_free()
	if _relic == null:
		return
	for tag in _relic.tags:
		if tag == null:
			continue
		var chip := TAG_SCENE.instantiate() as TagUI
		_tags.add_child(chip)
		chip.setup_compact(tag)


func _make_custom_tooltip(_text: String) -> Object:
	if _relic == null:
		return null
	var tooltip: RelicToolTip = FloatText.RELIC_TOOL_TIP_PANEL.instantiate()
	tooltip.set_tool_tip(_relic)
	return tooltip
