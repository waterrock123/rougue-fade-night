## 原单人奖励与RestPeriod的视觉复用层。隔离视口承载CanvasLayer，阶段切换不泄漏图层。
class_name CoopIntermissionView
extends Control

var controller: CoopIntermissionPanel
var viewport: SubViewport
var host: SubViewportContainer
var reward_scene: Control
var shop_scene: Control
var rewards: HBoxContainer
var stock: HBoxContainer
var leave_button: Button
var refresh_button: Button
var upgrade_button: Button
var status: Label
var shop: Control
var version: int = -1
var pending_buy: int = -1
var pending_upgrade: bool = false
var reward_refresh: Button
var preview_character_id: String = ""
var upgrade_view: ShopUpgradeButtonView
var upgrade_confirmation: ShopUpgradeConfirmation = ShopUpgradeConfirmation.new()
var freeze_button: Button
var merchant_card: Control
var merchant_key := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host = SubViewportContainer.new()
	host.size = Vector2(1920, 1080)
	add_child(host)
	viewport = SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.world_2d = World2D.new()
	host.add_child(viewport)
	reward_scene = CoopSceneVisual.create("res://scenes/ability/level_up_controller.tscn")
	shop_scene = CoopSceneVisual.create("res://scenes/rest_period/rest_period.tscn")
	viewport.add_child(reward_scene)
	viewport.add_child(shop_scene)
	_setup_rewards()
	_setup_shop()
	status = Label.new()
	status.position = Vector2(30, 22)
	status.add_theme_font_override("font", preload("res://assets/字体/LanaPixel.ttf"))
	status.add_theme_font_size_override("font_size", 30)
	status.add_theme_color_override("font_shadow_color", Color.BLACK)
	status.add_theme_constant_override("shadow_offset_x", 2)
	# 商店自身有CanvasLayer，队友等待提示必须位于其背景与UI之上。
	var status_layer: CanvasLayer = CanvasLayer.new()
	status_layer.layer = 90
	viewport.add_child(status_layer)
	status_layer.add_child(status)
	_set_stage(false)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	var factor: float = minf(size.x / 1920.0, size.y / 1080.0)
	host.scale = Vector2.ONE * maxf(factor, 0.01)
	host.position = (size - Vector2(1920, 1080) * factor) * 0.5


func _setup_rewards() -> void:
	rewards = reward_scene.get_node("MarginContainer/HBoxContainer") as HBoxContainer
	var attributes: Control = reward_scene.get_node("AttributesPanel")
	RewardArchiveView.apply_attributes(attributes)
	attributes.show()
	(reward_scene.get_node("Panel/Label") as Label).text = "请选择战斗奖励"
	var detail := reward_scene.get_node("Panel/TooltipLabel") as RichTextLabel
	detail.mouse_filter = Control.MOUSE_FILTER_PASS
	detail.text = "每人选择一项，全部选完后一起进入商店"
	reward_refresh = reward_scene.get_node("HBoxContainer2/RefreshButton") as Button
	reward_refresh.mouse_filter = Control.MOUSE_FILTER_STOP
	reward_refresh.pressed.connect(controller.request.bind("reward_refresh", 0))
	for index: int in range(rewards.get_child_count()):
		var button: Button = rewards.get_child(index) as Button
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		(button.get_node("IndexLabel") as Label).text = "%02d" % (index + 1)
		button.pressed.connect(controller.request.bind("reward", index))
		button.mouse_entered.connect(_focus_reward.bind(index))
		button.focus_mode = Control.FOCUS_ALL
		button.focus_entered.connect(_focus_reward.bind(index))


func _setup_shop() -> void:
	shop = shop_scene.get_node("UILayer/Shop") as Control
	leave_button = shop_scene.get_node("UILayer/Button") as Button
	leave_button.mouse_filter = Control.MOUSE_FILTER_STOP
	leave_button.pressed.connect(func() -> void: controller.request("ready", 0 if controller.data.get("ready", false) else 1))
	refresh_button = shop.get_node("VBoxContainer/MarginContainer/FunctionContainer/RefreshButton") as Button
	refresh_button.mouse_filter = Control.MOUSE_FILTER_STOP
	refresh_button.pressed.connect(controller.request.bind("refresh", 0))
	freeze_button = shop.get_node("VBoxContainer/MarginContainer/FunctionContainer/FrezeButton")
	freeze_button.mouse_filter = Control.MOUSE_FILTER_STOP
	freeze_button.pressed.connect(controller.request.bind("freeze_all", 0))
	ShopButtonSkin.apply(leave_button, ShopButtonSkin.Icon.LEAVE)
	ShopButtonSkin.apply(refresh_button, ShopButtonSkin.Icon.REFRESH)
	ShopButtonSkin.set_freeze_state(freeze_button, false)
	upgrade_button = shop.get_node("VBoxContainer/BuyContainer/LevelUpButton") as Button
	upgrade_button.mouse_filter = Control.MOUSE_FILTER_STOP
	upgrade_button.pressed.connect(_upgrade)
	# 保留单人原商品容器的右对齐及底对齐，不用EXPAND滚动区挤走升级按钮。
	stock = shop.get_node("VBoxContainer/BuyContainer/EquipContainer") as HBoxContainer
	stock.z_index = 0
	for child: Node in stock.get_children():
		stock.remove_child(child)
		child.queue_free()
	upgrade_button.text = ""
	(upgrade_button.get_node("Panel") as Control).hide()
	(upgrade_button.get_node("LevelUpNumber") as Control).hide()
	upgrade_view = CoopSceneVisual.create_with_script("res://scenes/rest_period/shop_upgrade_button_view.tscn", load("res://scripts/rest_period/shop_upgrade_button_view.gd")) as ShopUpgradeButtonView
	upgrade_button.add_child(upgrade_view)
	upgrade_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	merchant_card = shop.get_node("VBoxContainer/BuyContainer/ShowContainer/MoneyToken") as Control
	(merchant_card.get_node("DialogueUI") as Control).hide()


func refresh(data: Dictionary) -> void:
	CoopCharacterView.refresh(reward_scene.get_node("AttributesPanel"), data)
	var character_id: String = str(data.get("character_id", ""))
	if character_id != preview_character_id:
		preview_character_id = character_id
		RewardCharacterPreview.apply(reward_scene.get_node("CharacterPreview"), CoopLobbyRules.get_character(character_id))
	var resting: bool = data["phase"] == "rest" and not data.get("opening", false)
	reward_refresh.disabled = data["phase"] != "reward" or int(data.get("reward_refresh_count", 0)) <= 0
	(reward_scene.get_node("HBoxContainer2/HBoxContainer/RefreshLabel") as Label).text = "剩余次数：%d" % int(data.get("reward_refresh_count", 0))
	_set_stage(resting)
	var waiting: PackedStringArray = []
	for member: Dictionary in data["team"]:
		if member["phase"] == "reward": waiting.append(member["name"])
	status.text = "等待队友选择奖励：" + "、".join(waiting) if data["phase"] == "waiting" else ("各自选择奖励" if not resting else "我的商店 · 金币 %d" % data["gold"])
	_update_status_position(resting)
	(reward_scene.get_node("Panel/Label") as Label).text = "等待队友选择奖励" if data["phase"] == "waiting" else ("请选择一个开局技能！" if data.get("opening", false) else "战斗胜利")
	(reward_scene.get_node("Panel/DetailTitle") as Label).text = "奖励详情"
	(reward_scene.get_node("Panel/TooltipLabel") as RichTextLabel).text = "每人选择一个主动技能，全员选完后进入路线地图" if data.get("opening", false) else "每人选择一项，全员选完后一起进入商店"
	if resting and data["ready"]: status.text = "已结束修整，等待队友……（可取消结束）"
	if not str(data["message"]).is_empty(): status.text += "\n" + str(data["message"])
	if data.get("free_choice_count", 0) > 0 and resting: status.text += "\n合成奖励：免费三选一（剩余%d次）" % data["free_choice_count"]
	leave_button.disabled = not resting
	leave_button.text = "取消结束修整" if data["ready"] else "结束修整"
	leave_button.add_theme_font_size_override("font_size", 23 if data["ready"] else 30)
	refresh_button.disabled = not resting or data["ready"]
	freeze_button.disabled = not resting or data["ready"] or int(data.get("free_choice_count", 0)) > 0
	refresh_button.tooltip_text = "刷新会放弃当前免费三选一机会，并刷新普通货架" if int(data.get("free_choice_count", 0)) > 0 else "刷新普通货架，解除冻结"
	upgrade_button.disabled = not resting or data["ready"] or data["upgrade_cost"] < 0
	(shop.get_node("VBoxContainer/MarginContainer/FunctionContainer/RefreshButton/RefreshCost") as Label).text = str(data["refresh_cost"])
	var count: Label = shop.get_node("VBoxContainer/MarginContainer/FunctionContainer/RefreshButton/CountLabel") as Label
	count.visible = int(data.get("free_refresh_count", 0)) > 0
	count.text = "x%s" % str(data.get("free_refresh_count", 0))
	if resting:
		_refresh_merchant(data, character_id)
	if version != int(data["version"]):
		version = int(data["version"])
		pending_buy = -1
		pending_upgrade = false
		_draw_rewards(data)
		_refresh_owned_skills(data)
		if resting: _draw_stock(data)
	if resting:
		_update_stock_wallet(int(data["gold"]))
		_refresh_freeze_button(data)
	_update_upgrade(data)
	for button: Button in rewards.get_children(): button.disabled = data["phase"] != "reward" or not button.visible


func _update_status_position(resting: bool) -> void:
	status.position = Vector2(30, 22) if resting else Vector2(930, 142)
	status.size = Vector2(560 if resting else 490, 0)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color.WHITE if resting else RewardArchiveView.MUTED_INK)
	status.add_theme_color_override("font_shadow_color", Color.BLACK if resting else Color.TRANSPARENT)
	status.add_theme_font_size_override("font_size", 30 if resting else 20)


func _refresh_merchant(data: Dictionary, character_id: String) -> void:
	ShopKeeperCard.show_wallet(merchant_card, data["gold"], data["shop_level"])
	var keeper_name := str(data.get("shopkeeper_name", ""))
	var key := character_id + ":" + keeper_name
	if merchant_key == key:
		return
	merchant_key = key
	var character := CoopLobbyRules.get_character(character_id) as Character
	var keeper: ShopKeeper
	if character != null:
		# Resolve display only against installed resources; network text is never loaded as a path.
		for candidate in character.shop_keeper_pool:
			if candidate == null:
				continue
			if keeper == null:
				keeper = candidate
			if candidate.name == keeper_name:
				keeper = candidate
				break
	ShopKeeperCard.show_keeper(merchant_card, keeper)


func _refresh_freeze_button(data: Dictionary) -> void:
	var has_goods := false
	for index in range(data["stock"].size()):
		if str(data["stock"][index]["id"]).is_empty():
			continue
		has_goods = true
		if not bool(data["frozen"][index]):
			ShopButtonSkin.set_freeze_state(freeze_button, false)
			return
	ShopButtonSkin.set_freeze_state(freeze_button, has_goods)


func _refresh_owned_skills(data: Dictionary) -> void:
	var active: Array = CoopCharacterView.active_sources(data.get("skills", {}), data.get("character_id", ""))
	var passive: Array = []
	for key: String in data.get("skills", {}).get("passives", []): passive.append(CoopSkillProgression.passive(key))
	CoopCharacterView.skill_grid(reward_scene.get_node("SkillContainer/HBoxContainer/ActiveSkill/GridContainer"), active)
	CoopCharacterView.skill_grid(reward_scene.get_node("SkillContainer/HBoxContainer/PassiveSkill/GridContainer"), passive)


func _set_stage(resting: bool) -> void:
	reward_scene.visible = not resting
	CoopSceneVisual.show_stage(reward_scene, not resting)
	shop_scene.visible = resting
	CoopSceneVisual.show_stage(shop_scene, resting)


func _draw_rewards(data: Dictionary) -> void:
	for index: int in range(rewards.get_child_count()):
		var button: Button = rewards.get_child(index)
		button.visible = index < data["rewards"].size()
		if not button.visible: continue
		var key: String = data["rewards"][index]
		var source: Resource = controller._skill_resource(key)
		var title: String = controller._stat_name(key) + " +%s" % data["reward_amount"]
		var desc: String = "本局永久提升"
		if source != null:
			title = str(source.get("skill_name"))
			desc = str(source.get("desc")) + controller._replacement_hint(key)
		(button.get_node("MarginContainer/VBoxContainer/NameLabel") as Label).text = title
		(button.get_node("MarginContainer/VBoxContainer/KindLabel") as Label).text = "主动" if key.begins_with("active:") else ("被动" if key.begins_with("passive:") else "属性")
		var label: RichTextLabel = button.get_node("MarginContainer/VBoxContainer/DescLabel") as RichTextLabel
		label.bbcode_enabled = true
		label.text = KeywordTextFormatter.format_text(desc, controller.keyword_database, true).bbcode_text
		var icon: TextureRect = button.get_node("MarginContainer/VBoxContainer/Texture") as TextureRect
		icon.texture = source.get("icon") as Texture2D if source != null else preload("res://assets/Free - Raven Fantasy Icons/Separated Files/64x64/fc606.png")


func _focus_reward(index: int) -> void:
	if controller.data.is_empty() or index >= controller.data["rewards"].size(): return
	var key: String = controller.data["rewards"][index]
	var source: Resource = controller._skill_resource(key)
	var text: String = str(source.get("desc")) + controller._replacement_hint(key) if source != null else "%s +%s" % [controller._stat_name(key), controller.data["reward_amount"]]
	var tooltip: RichTextLabel = reward_scene.get_node("Panel/TooltipLabel")
	var name_label := rewards.get_child(index).get_node("MarginContainer/VBoxContainer/NameLabel") as Label
	(reward_scene.get_node("Panel/DetailTitle") as Label).text = "奖励详情 · " + name_label.text
	tooltip.bbcode_enabled = true
	tooltip.text = KeywordTextFormatter.format_text(text, controller.keyword_database, true).bbcode_text
	tooltip.scroll_to_line(0)


func _draw_stock(data: Dictionary) -> void:
	for child: Node in stock.get_children():
		stock.remove_child(child)
		child.queue_free()
	for index: int in range(data["stock"].size()):
		var card := CoopSceneVisual.create_with_script("res://scenes/rest_period/shop_equip_button.tscn", preload("res://scripts/ui/coop_shop_card.gd")) as CoopShopCard
		var row: Dictionary = data["stock"][index]
		var original: Relic = controller.catalog.get(row["id"])
		var item: Relic = original.duplicate(true) as Relic if original != null else null
		if item != null and row["upgraded"]: item.leveltip = Relic.LevelTip.LEVELUP
		card.relic = item
		card.row = row
		card.frozen = data["frozen"][index]
		card.wallet = data["gold"]
		card.free_choice = int(data.get("free_choice_count", 0)) > 0 and index < 3
		card.disabled = data["ready"] or str(row["id"]).is_empty() or (int(data.get("free_choice_count", 0)) > 0 and index >= 3)
		card.pressed.connect(_buy.bind(index))
		card.gui_input.connect(_freeze.bind(index))
		stock.add_child(card)


func _update_stock_wallet(gold: int) -> void:
	for card: CoopShopCard in stock.get_children():
		card.update_wallet(gold)
		if card.get_index() == pending_buy and not card.can_afford():
			pending_buy = -1


func _buy(index: int) -> void:
	var card := stock.get_child(index) as CoopShopCard
	if card.can_afford() and card.is_purchase_pending and pending_buy == index:
		controller.request("buy", index)
		return
	pending_buy = index if card.can_afford() else -1
	for other: CoopShopCard in stock.get_children():
		other.set_purchase_pending(other.get_index() == pending_buy)


func _freeze(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		controller.request("freeze", index)
		get_viewport().set_input_as_handled()


func _upgrade() -> void:
	if pending_upgrade and upgrade_confirmation.matches(int(controller.data["shop_level"]) + 1, int(controller.data["upgrade_cost"]), Time.get_ticks_msec()):
		pending_upgrade = false
		controller.request("upgrade")
	else:
		pending_upgrade = true
		upgrade_confirmation.begin(int(controller.data["shop_level"]) + 1, int(controller.data["upgrade_cost"]), Time.get_ticks_msec())
		_update_upgrade(controller.data)


func _update_upgrade(data: Dictionary) -> void:
	upgrade_view.display(data["shop_level"], int(data["shop_level"]) + 1 if data["upgrade_cost"] >= 0 else -1, maxi(data["upgrade_cost"], 0), int(data.get("upgrade_slots", 0)), pending_upgrade, int(data["gold"]) >= int(data["upgrade_cost"]))


func _process(_delta: float) -> void:
	if pending_upgrade and not upgrade_confirmation.is_active(Time.get_ticks_msec()):
		pending_upgrade = false
		_update_upgrade(controller.data)
