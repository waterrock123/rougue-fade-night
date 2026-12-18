class_name ShopKeeperCard
extends RefCounted

const CONTENT := "PanelContainer/VBoxContainer/"
const DISPLAYED_KEEPER_ID := &"displayed_keeper_id"


static func show_keeper(card: Control, keeper: ShopKeeper) -> void:
	# The card can be refreshed before the shop is bound; both states use integer IDs.
	var keeper_id := keeper.get_instance_id() if keeper != null else 0
	if int(card.get_meta(DISPLAYED_KEEPER_ID, -1)) == keeper_id:
		return
	var name_label := card.get_node(CONTENT + "KeeperName") as Label
	var frame := card.get_node(CONTENT + "Portrait") as PanelContainer
	var portrait := frame.get_node("ShopKeeperTexture") as TextureRect
	name_label.text = keeper.name if keeper != null else ""
	portrait.texture = null
	if keeper != null:
		portrait.texture = keeper.shop_portrait if keeper.shop_portrait != null else keeper.texture
		var panel := frame.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
		panel.bg_color = keeper.shop_portrait_backdrop
		frame.add_theme_stylebox_override("panel", panel)
	_show_preferences(card.get_node(CONTENT + "Preferences"), keeper)
	card.set_meta(DISPLAYED_KEEPER_ID, keeper_id)


static func show_wallet(card: Control, gold: int, level: int) -> void:
	var balance := card.get_node(CONTENT + "HBoxContainer/GoldBar/GoldLabel") as Label
	preload("res://scripts/ui/item_action_feedback.gd").update_wallet(balance, gold, level > 0)
	if level > 0:
		(card.get_node(CONTENT + "HBoxContainer/HBoxContainer2/LevelLabel") as Label).text = "Lv.%d" % level


static func _show_preferences(row: Node, keeper: ShopKeeper) -> void:
	var tags := PackedStringArray()
	if keeper != null:
		for tag in keeper.havetag:
			if tag != null:
				tags.append(tag.tag_name)
	for index in range(row.get_child_count()):
		var chip := row.get_child(index) as Label
		chip.visible = index < tags.size()
		chip.text = tags[index] if chip.visible else ""
