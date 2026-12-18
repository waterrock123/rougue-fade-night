class_name ShopController
extends Control

@export var run_stats: RunStats
@export var shop_config: ShopConfig
@export var shop: Shop

@onready var equip_container: HBoxContainer = %EquipContainer
@onready var refresh_button: Button = %RefreshButton
@onready var freeze_button: Button = %FrezeButton
@onready var level_up_button: Button = %LevelUpButton
@onready var refresh_cost_label: Label = %RefreshCost
@onready var free_refresh_count_label: Label = get_node_or_null("%CountLabel") as Label
@onready var level_up_cost_label: Label = %LevelUpNumber
@onready var level_up_cost_panel: Panel = level_up_button.get_node_or_null("Panel") as Panel
@onready var money_token: ShopKeeperUI = $VBoxContainer/BuyContainer/ShowContainer/MoneyToken

var shop_slots: Array[ShopEquipButton] = []
var shop_button_scene := preload("res://scenes/rest_period/shop_equip_button.tscn")
const FREE_CHOICE_SLOT_COUNT := 3
const BASE_RELIC_ROLL_WEIGHT := 1.0
const PREFERRED_TAG_WEIGHT_BONUS := 2.0
const UPGRADE_VIEW: PackedScene = preload("res://scenes/rest_period/shop_upgrade_button_view.tscn")

var is_free_choice_active: bool = false
var free_choice_level: int = -1
var free_choice_slot_indices: Array[int] = []
var saved_shop_slots: Array[Slot] = []
var saved_frozen_slots: Array[bool] = []
var suppress_free_choice_start: bool = false
var pending_purchase_slot_index: int = -1
var is_level_up_pending: bool = false
var upgrade_view: ShopUpgradeButtonView
var upgrade_confirmation: ShopUpgradeConfirmation = ShopUpgradeConfirmation.new()
var free_choice_status_label: Label


func _ready() -> void:
	ShopButtonSkin.set_freeze_state(freeze_button, false)
	ShopButtonSkin.apply(refresh_button, ShopButtonSkin.Icon.REFRESH)
	_setup_level_up_confirmation_ui()
	_setup_free_choice_status()
	_bind_runtime_data()
	_connect_signals()
	_initialize_shop()


func _process(_delta: float) -> void:
	if is_level_up_pending and not upgrade_confirmation.is_active(Time.get_ticks_msec()):
		_set_level_up_pending(false)


## 取消确认不吞掉外部点击，玩家可直接转去购买、打开背包或点击其他按钮。
func _input(event: InputEvent) -> void:
	if not is_level_up_pending:
		return
	if event.is_action_pressed(&"ui_cancel"):
		_set_level_up_pending(false)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if not level_up_button.get_global_rect().has_point(level_up_button.get_global_mouse_position()):
			_set_level_up_pending(false)


# 允许运行时从外部重新绑定修整期共享数据。
func bind_run_stats(new_run_stats: RunStats) -> void:
	run_stats = new_run_stats
	_bind_runtime_data()
	_update_shop_ui()


# 允许外部把本局共享的商店状态和配置绑定进来。
# 这里不 duplicate，目的是让修整期里对商店的修改直接沉淀到 RunStats 中。
func bind_shop_runtime(new_shop: Shop, new_shop_config: ShopConfig) -> void:
	shop = new_shop
	shop_config = new_shop_config
	_bind_runtime_data()
	_initialize_shop()


# 离开修整期时恢复真实商店状态，避免临时三选一覆盖态被保存到下一次修整期。
func cancel_free_choice_state() -> void:
	_clear_pending_purchase()
	_set_level_up_pending(false)
	_end_free_relic_choice(false)


# 进入商店时初始化数据、按钮数量和商品内容。
func _initialize_shop() -> void:
	if shop == null or shop_config == null:
		return

	shop.ensure_slot_count()
	_rebuild_shop_buttons()
	_roll_slots(0)
	_sync_shop_ui()
	_update_shop_ui()
	_try_start_free_relic_choice()


# 玩家二次确认后提升商店等级，并应用该等级配置的效果。
# 如果升级带来了额外槽位，只给新增槽位补货，不刷新旧商品。
func level_up() -> void:
	if shop == null or shop_config == null or run_stats == null:
		return

	var next_level := shop.level + 1
	var data := get_level_data(next_level)
	if data == null:
		_show_shop_tip("商店已达到最高等级", "shop:upgrade:max")
		return

	if run_stats.gold < data.upgrade_cost:
		_show_shop_tip("金币不足，升级需要%d金币（还差%d）" % [data.upgrade_cost, data.upgrade_cost - run_stats.gold], "shop:upgrade:gold")
		return

	var previous_slot_count := shop.slot_count
	run_stats.set_gold(run_stats.gold - data.upgrade_cost)
	shop.level = next_level

	for effect in data.effects:
		if effect != null:
			effect.apply(shop)

	shop.ensure_slot_count()

	if shop.slot_count != previous_slot_count:
		_rebuild_shop_buttons()
		_roll_slots(previous_slot_count)
		_sync_shop_ui()

	_update_shop_ui()
	_save_run_if_available()
	_show_shop_tip("商店已升级至Lv.%d，已有商品保留，下次刷新使用新等级" % shop.level, "shop:upgrade:success")


func get_level_data(level: int) -> ShopLevelData:
	if shop_config == null:
		return null

	for data in shop_config.level_data:
		if data.level == level:
			return data
	return null


# 手动刷新商店商品。
# 主动刷新优先级高于冻结：会先解除所有冻结，再重新生成商品。
func refresh() -> void:
	if shop == null or shop.shopkeeper == null or run_stats == null:
		return
	if run_stats.is_shop_refresh_disabled():
		_show_shop_tip("当前效果禁止刷新商店", "shop:refresh:disabled")
		return

	var refresh_cost := _get_refresh_cost()
	if run_stats.get_shop_free_refresh_count() > 0:
		run_stats.spend_shop_free_refresh_count()
	elif run_stats.gold < refresh_cost:
		_show_shop_tip("金币不足，刷新需要%d金币" % refresh_cost, "shop:refresh:gold")
		return
	else:
		run_stats.set_gold(run_stats.gold - refresh_cost)

	_do_refresh_shop_slots()


# 不消耗金币、不消耗储存次数的立即免费刷新。用于未升级兑换券的出售效果。
func refresh_for_free() -> void:
	if shop == null or shop.shopkeeper == null:
		return

	_do_refresh_shop_slots()


# 切换所有商店商品的冻结状态。
func frezee() -> void:
	if shop == null or shop_slots.is_empty():
		return

	if is_free_choice_active:
		AudioController.play_ui_sound(&"lock_item")
		_toggle_free_choice_visual_freeze()
		_refresh_freeze_button()
		return

	# 只让有商品的格子参与冻结判断，避免买空的格子把整体状态卡死。
	var has_filled_slot := false
	var should_freeze := false
	for slot_button in shop_slots:
		if slot_button.is_empty():
			continue

		has_filled_slot = true
		if not slot_button.is_frozen:
			should_freeze = true
			break

	if not has_filled_slot:
		return

	AudioController.play_ui_sound(&"lock_item")
	for slot_button in shop_slots:
		if not slot_button.is_empty():
			slot_button.set_frozen(should_freeze)
			shop.set_slot_frozen(slot_button.slot_index, should_freeze)
	_refresh_freeze_button()
	_save_run_if_available()


# 处理购买逻辑：双击商品格购买，并将遗物塞进库存的第一个空位。
func buy_relic(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= shop.current_slot.size():
		return

	if is_free_choice_active:
		_buy_free_choice_relic(slot_index)
		return

	var player_build := _get_player_build()
	if run_stats == null or player_build == null:
		return

	var slot_ := shop.current_slot[slot_index]
	if slot_ == null or slot_.item == null:
		return

	var relic := slot_.item
	if not player_build.can_accept_relic(relic):
		_show_shop_tip("背包已满，请先整理格子再购买", "shop:buy:full")
		return
	if not _pay_relic_cost(relic):
		_show_shop_tip(_purchase_failure_reason(relic), "shop:buy:gold")
		return

	EventBus.relic_purchase_preprocess.emit(relic)
	suppress_free_choice_start = true
	EventBus.buy_equipment.emit(relic)
	_trigger_relic_gain_effects(relic, "shop_buy_%s" % str(slot_index))
	EventBus.relic_purchased.emit(relic)
	suppress_free_choice_start = false
	slot_.item = null
	shop.set_slot_frozen(slot_index, false)

	var slot_button := shop_slots[slot_index]
	slot_button.set_frozen(false)
	slot_button.clear_relic()
	_clear_pending_purchase()
	if money_token != null:
		money_token.speak_buy()
	_update_shop_ui()
	_try_start_free_relic_choice()
	_save_run_if_available()


func _on_buy_equipment(relic: Relic) -> void:
	var player_build := _get_player_build()
	if run_stats == null or player_build == null:
		return

	var success := player_build.add_relic(relic)
	if not success:
		_show_shop_tip("背包已满，装备未能放入，请先整理格子", "shop:buy:full")


func _on_refresh_button_gui_input(event: InputEvent) -> void:
	if _is_left_click(event):
		_set_level_up_pending(false)
		refresh()


func _on_freeze_button_gui_input(event: InputEvent) -> void:
	if _is_left_click(event):
		_set_level_up_pending(false)
		frezee()


func _on_level_up_button_pressed() -> void:
	var reason: String = _get_upgrade_block_reason()
	if not reason.is_empty():
		_set_level_up_pending(false)
		_show_shop_tip(reason, "shop:upgrade:blocked")
		return
	var data: ShopLevelData = get_level_data(shop.level + 1)
	if is_level_up_pending and upgrade_confirmation.matches(data.level, data.upgrade_cost, Time.get_ticks_msec()):
		_set_level_up_pending(false)
		level_up()
		return

	_clear_pending_purchase()
	_set_level_up_pending(true)


func _connect_signals() -> void:
	if not EventBus.buy_equipment.is_connected(_on_buy_equipment):
		EventBus.buy_equipment.connect(_on_buy_equipment)

	if not EventBus.gold_changed.is_connected(_update_shop_ui):
		EventBus.gold_changed.connect(_update_shop_ui)

	if not EventBus.attribute_update.is_connected(_sync_shop_affordability):
		EventBus.attribute_update.connect(_sync_shop_affordability, CONNECT_DEFERRED)

	if run_stats != null and not run_stats.shop_intelligence_payment_changed.is_connected(_sync_shop_affordability):
		run_stats.shop_intelligence_payment_changed.connect(_sync_shop_affordability, CONNECT_DEFERRED)

	if not EventBus.shop_free_refresh_changed.is_connected(_update_shop_ui):
		EventBus.shop_free_refresh_changed.connect(_update_shop_ui)

	if not EventBus.shop_refresh_state_changed.is_connected(_update_shop_ui):
		EventBus.shop_refresh_state_changed.connect(_update_shop_ui)

	if not refresh_button.gui_input.is_connected(_on_refresh_button_gui_input):
		refresh_button.gui_input.connect(_on_refresh_button_gui_input)

	if not freeze_button.gui_input.is_connected(_on_freeze_button_gui_input):
		freeze_button.gui_input.connect(_on_freeze_button_gui_input)

	if not level_up_button.pressed.is_connected(_on_level_up_button_pressed):
		level_up_button.pressed.connect(_on_level_up_button_pressed)

	if not EventBus.free_relic_choice_changed.is_connected(_on_free_relic_choice_changed):
		EventBus.free_relic_choice_changed.connect(_on_free_relic_choice_changed)

	if not EventBus.shop_inventory_update.is_connected(_on_shop_inventory_update):
		EventBus.shop_inventory_update.connect(_on_shop_inventory_update)

	if not EventBus.inventory_update.is_connected(_sync_shop_match_highlights):
		EventBus.inventory_update.connect(_sync_shop_match_highlights)

	if not EventBus.equipment_update.is_connected(_sync_shop_match_highlights):
		EventBus.equipment_update.connect(_sync_shop_match_highlights)


# 把运行时数据绑定给 UI 子节点。
func _bind_runtime_data() -> void:
	if money_token != null:
		money_token.run_stats = run_stats
		money_token.shop = shop


# 按照 shop.slot_count 重建可售卖按钮数量。
func _rebuild_shop_buttons() -> void:
	_clear_pending_purchase()
	for child in equip_container.get_children():
		equip_container.remove_child(child)
		child.queue_free()

	shop_slots.clear()

	for slot_index in range(shop.slot_count):
		var slot_button := shop_button_scene.instantiate() as ShopEquipButton
		slot_button.slot_index = slot_index
		slot_button.purchase_focus_requested.connect(_on_shop_slot_purchase_focus_requested)
		slot_button.purchase_requested.connect(_on_shop_slot_purchase_confirmed)
		equip_container.add_child(slot_button)
		shop_slots.append(slot_button)

	_sync_shop_ui()


# 把 Shop.current_slot 的数据同步到每个按钮上。
func _sync_shop_ui() -> void:
	if shop == null:
		return

	for slot_index in range(min(shop_slots.size(), shop.current_slot.size())):
		var slot_ := shop.current_slot[slot_index]
		if slot_ == null:
			slot_ = Slot.new()
			shop.current_slot[slot_index] = slot_

		shop_slots[slot_index].set_slot(slot_, is_free_choice_active)
		shop_slots[slot_index].set_frozen(shop.is_slot_frozen(slot_index))

	_sync_shop_match_highlights()
	_sync_shop_affordability()
	_refresh_freeze_button()


func _sync_shop_affordability() -> void:
	if run_stats == null:
		return
	var intelligence_cost := run_stats.get_available_shop_intelligence_cost()
	for card in shop_slots:
		var shortage := 0
		if not is_free_choice_active and not card.is_empty():
			shortage = maxi(card.get_item().price, 0) - run_stats.gold
		card.set_payment(shortage, intelligence_cost)
		if card.slot_index == pending_purchase_slot_index and (card.is_empty() or not card.can_afford()):
			pending_purchase_slot_index = -1


func _on_shop_inventory_update() -> void:
	_sync_shop_ui()
	_update_shop_ui()


# 把指定范围内的格子重新随机补货。
# start_index 可用于升级扩槽时只处理新增格子。
func _roll_slots(start_index: int) -> void:
	if shop == null or shop.shopkeeper == null:
		return

	shop.ensure_slot_count()
	var candidate_relics := _get_available_relics()
	if candidate_relics.is_empty():
		return

	for slot_index in range(start_index, shop.slot_count):
		var slot_ := shop.current_slot[slot_index]
		if slot_ == null:
			slot_ = Slot.new()
			shop.current_slot[slot_index] = slot_

		if shop.is_slot_frozen(slot_index):
			continue

		slot_.item = _pick_random_relic(candidate_relics)


func _update_shop_ui() -> void:
	_sync_shop_affordability()
	_refresh_freeze_button()
	if money_token != null:
		money_token.updata_ui()

	if refresh_cost_label != null:
		refresh_cost_label.text = "0" if _has_free_refresh_count() else str(_get_refresh_cost())

	if free_refresh_count_label != null:
		var free_count := _get_free_refresh_count()
		free_refresh_count_label.visible = free_count > 0
		free_refresh_count_label.text = "x%s" % str(free_count)

	if refresh_button != null:
		refresh_button.disabled = run_stats != null and run_stats.is_shop_refresh_disabled()
		refresh_button.tooltip_text = "当前效果禁止刷新商店" if refresh_button.disabled else ("刷新会放弃当前免费三选一机会，并刷新普通货架" if is_free_choice_active else "刷新普通货架，解除冻结")
		if not refresh_button.disabled and run_stats != null and run_stats.boss_rewards.rest_refreshes_remaining > 0:
			refresh_button.tooltip_text += "\n置换手套：本期还有 %d 次额外免费刷新。" % run_stats.boss_rewards.rest_refreshes_remaining
	_refresh_level_up_button()
	if free_choice_status_label != null:
		free_choice_status_label.visible = is_free_choice_active
		free_choice_status_label.text = "合成奖励 · 免费三选一（Lv.%d）\n仅选1件，领取后恢复普通货架" % free_choice_level


func _refresh_freeze_button() -> void:
	var has_goods := false
	for card in shop_slots:
		if card.is_empty():
			continue
		has_goods = true
		if not card.is_frozen:
			ShopButtonSkin.set_freeze_state(freeze_button, false)
			return
	ShopButtonSkin.set_freeze_state(freeze_button, has_goods)


func _get_available_relics() -> Array[Relic]:
	var result: Array[Relic] = []
	if shop == null or shop.shopkeeper == null:
		return result

	return shop.shopkeeper.get_available_relics(shop.level)


func _do_refresh_shop_slots() -> void:
	_clear_pending_purchase()
	if is_free_choice_active:
		_end_free_relic_choice(false)

	shop.clear_all_frozen()
	_roll_slots(0)
	EventBus.shop_refreshed.emit(shop)
	if run_stats != null:
		# 在信号回调完成后再递增，监听者可以准确判断这是不是本期第一次刷新。
		run_stats.record_shop_refresh()
	_sync_shop_ui()
	_update_shop_ui()
	_try_start_free_relic_choice()
	_save_run_if_available()


func _has_free_refresh_count() -> bool:
	return _get_free_refresh_count() > 0


func _get_free_refresh_count() -> int:
	if run_stats == null:
		return 0
	return run_stats.get_shop_free_refresh_count()


func _pick_random_relic(candidate_relics: Array[Relic]) -> Relic:
	if candidate_relics.is_empty():
		return null

	var relic := _pick_weighted_relic(candidate_relics)
	if relic == null:
		return null

	var shop_relic := relic.duplicate(true) as Relic
	if shop_relic != null:
		shop_relic.initialize_shop_price_reference()
	return shop_relic


# 商店老板的 havetag 会提高带有对应标签遗物的刷新权重，但不排除其他遗物。
func _pick_weighted_relic(candidate_relics: Array[Relic]) -> Relic:
	return ShopRollRules.pick(candidate_relics, _get_relic_roll_weight, RunRng.randf_range(0.0, 1.0)) as Relic


func _get_relic_roll_weight(relic: Relic) -> float:
	return ShopRollRules.weight_for(relic, shop.shopkeeper if shop != null else null)


func _get_preferred_tag_match_count(relic: Relic) -> int:
	if relic == null or shop == null or shop.shopkeeper == null:
		return 0
	if shop.shopkeeper.havetag.is_empty() or relic.tags.is_empty():
		return 0

	var count := 0
	for preferred_tag in shop.shopkeeper.havetag:
		if preferred_tag == null:
			continue
		if _relic_has_tag(relic, preferred_tag):
			count += 1

	return count


func _relic_has_tag(relic: Relic, target_tag: RelicTag) -> bool:
	for tag in relic.tags:
		if tag == null:
			continue
		# 优先用资源引用判断；如果以后复制了 tag 资源，也用 tag_name 做兜底匹配。
		if tag == target_tag or tag.tag_name == target_tag.tag_name:
			return true
	return false


func _on_free_relic_choice_changed() -> void:
	_try_start_free_relic_choice()


# 如果存在待消费机会，切入一次免费装备三选一。
func _try_start_free_relic_choice() -> void:
	if suppress_free_choice_start or is_free_choice_active or run_stats == null or shop == null:
		return
	if not run_stats.has_free_relic_choice():
		return

	var choice_level := run_stats.pop_free_relic_choice_level()
	if choice_level < 0:
		return

	_begin_free_relic_choice(choice_level)


func _begin_free_relic_choice(choice_level: int) -> void:
	_clear_pending_purchase()
	_save_shop_state()
	is_free_choice_active = true
	free_choice_level = choice_level

	shop.ensure_slot_count()
	_clear_shop_slots_for_free_choice()
	if not _roll_free_choice_slots(choice_level):
		_end_free_relic_choice(true)
		return
	_sync_shop_ui()
	_update_shop_ui()


# 结束当前三选一。consume_next 为 true 时，会继续消费队列里的下一次机会。
func _end_free_relic_choice(consume_next: bool = true) -> void:
	if not is_free_choice_active:
		return

	_clear_pending_purchase()
	is_free_choice_active = false
	free_choice_level = -1
	free_choice_slot_indices.clear()
	_restore_shop_state()
	_sync_shop_ui()
	_update_shop_ui()

	if consume_next:
		_try_start_free_relic_choice()


func _buy_free_choice_relic(slot_index: int) -> void:
	if not free_choice_slot_indices.has(slot_index):
		return

	var player_build := _get_player_build()
	if player_build == null:
		return

	var slot_ := shop.current_slot[slot_index]
	if slot_ == null or slot_.item == null:
		return

	var relic := slot_.item
	if not player_build.can_accept_relic(relic):
		_show_shop_tip("背包已满，请先整理格子再领取免费装备", "shop:reward:full")
		return

	EventBus.relic_purchase_preprocess.emit(relic)
	EventBus.buy_equipment.emit(relic)
	_trigger_relic_gain_effects(relic, "free_choice_%s" % str(slot_index))
	EventBus.relic_purchased.emit(relic)
	if money_token != null:
		money_token.speak_buy()
	_clear_pending_purchase()
	_end_free_relic_choice(true)
	_save_run_if_available()
	_show_shop_tip("已领取【%s】，%s" % [relic.relic_name, "继续选择下一份免费奖励" if is_free_choice_active else "普通货架已恢复"], "shop:reward:success")


func _on_shop_slot_purchase_focus_requested(slot_index: int) -> void:
	_set_level_up_pending(false)
	if slot_index < 0 or slot_index >= shop_slots.size():
		_clear_pending_purchase()
		return

	var slot_button := shop_slots[slot_index]
	if slot_button == null or slot_button.is_empty():
		_clear_pending_purchase()
		return

	if not slot_button.can_afford():
		_clear_pending_purchase()
		_show_shop_tip(_purchase_failure_reason(slot_button.get_item()), "shop:buy:gold")
		return

	pending_purchase_slot_index = slot_index
	_sync_pending_purchase_visuals()


func _on_shop_slot_purchase_confirmed(slot_index: int) -> void:
	if slot_index != pending_purchase_slot_index:
		_on_shop_slot_purchase_focus_requested(slot_index)
		return

	buy_relic(slot_index)


func _clear_pending_purchase() -> void:
	pending_purchase_slot_index = -1
	for slot_button in shop_slots:
		if slot_button != null:
			slot_button.set_purchase_pending(false)


func _sync_pending_purchase_visuals() -> void:
	if pending_purchase_slot_index < 0 or pending_purchase_slot_index >= shop_slots.size():
		pending_purchase_slot_index = -1

	for slot_button in shop_slots:
		if slot_button == null:
			continue

		var should_pending := slot_button.slot_index == pending_purchase_slot_index and not slot_button.is_empty()
		slot_button.set_purchase_pending(should_pending)


# 升级按钮复用商品购买的“内容淡出 + 二次确认文案”交互，避免误触升级。
func _setup_level_up_confirmation_ui() -> void:
	if level_up_button == null or upgrade_view != null:
		return
	level_up_button.text = ""
	if level_up_cost_panel != null:
		level_up_cost_panel.hide()
	if level_up_cost_label != null:
		level_up_cost_label.hide()
	upgrade_view = UPGRADE_VIEW.instantiate() as ShopUpgradeButtonView
	level_up_button.add_child(upgrade_view)
	upgrade_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _set_level_up_pending(enabled: bool) -> void:
	if level_up_button == null:
		return
	is_level_up_pending = enabled and _get_upgrade_block_reason().is_empty()
	if is_level_up_pending:
		var data: ShopLevelData = get_level_data(shop.level + 1)
		upgrade_confirmation.begin(data.level, data.upgrade_cost, Time.get_ticks_msec())
	else:
		upgrade_confirmation.clear()
	_refresh_level_up_button()


func _get_upgrade_block_reason() -> String:
	if shop == null or run_stats == null:
		return "商店尚未就绪，请稍后重试"
	var data: ShopLevelData = get_level_data(shop.level + 1)
	if data == null:
		return "商店已达到最高等级"
	if run_stats.gold < data.upgrade_cost:
		return "金币不足，升级需要%d金币（还差%d）" % [data.upgrade_cost, data.upgrade_cost - run_stats.gold]
	return ""


func _refresh_level_up_button() -> void:
	if level_up_button == null or upgrade_view == null or shop == null:
		return
	var data: ShopLevelData = get_level_data(shop.level + 1)
	var affordable: bool = data != null and run_stats != null and run_stats.gold >= data.upgrade_cost
	if is_level_up_pending and (not affordable or not upgrade_confirmation.matches(data.level, data.upgrade_cost, Time.get_ticks_msec())):
		_set_level_up_pending(false)
		return
	var added_slots: int = 0
	if data != null:
		for effect: ShopEffect in data.effects:
			if effect is AddSlotEffect:
				added_slots += maxi((effect as AddSlotEffect).add_count, 0)
	level_up_button.disabled = data == null
	level_up_button.tooltip_text = "商店已达到最高等级" if data == null else "升至Lv.%d，花费%d金币。已有商品不刷新，下次刷新使用新等级；当前免费奖励等阶不变。" % [data.level, data.upgrade_cost]
	upgrade_view.display(shop.level, data.level if data != null else -1, data.upgrade_cost if data != null else 0, added_slots, is_level_up_pending, affordable)


func _setup_free_choice_status() -> void:
	free_choice_status_label = Label.new()
	free_choice_status_label.name = "FreeChoiceStatus"
	free_choice_status_label.visible = false
	free_choice_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	free_choice_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	free_choice_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	free_choice_status_label.add_theme_font_size_override("font_size", 21)
	free_choice_status_label.add_theme_color_override("font_color", Color(1, 0.85, 0.45))
	var header: Node = refresh_button.get_parent()
	header.add_child(free_choice_status_label)
	header.move_child(free_choice_status_label, 0)


func _purchase_failure_reason(relic: Relic) -> String:
	if run_stats.gold == 0 and run_stats.can_pay_shop_with_intelligence():
		return "金币不足，当前智力也不足以代替支付"
	return "金币不足，购买【%s】需要%d金币" % [relic.relic_name, maxi(relic.price, 0)]


func _show_shop_tip(message: String, key: String) -> void:
	FloatText.show_action_tip(message, key)


# 优先用金币付款；若激活了对应套装且金币为 0，则允许永久消耗智力购买。
func _pay_relic_cost(relic: Relic) -> bool:
	if run_stats == null or relic == null:
		return false

	var price = max(relic.price, 0)
	if run_stats.gold >= price:
		run_stats.set_gold(run_stats.gold - price)
		return true

	if run_stats.can_pay_shop_with_intelligence() and run_stats.spend_intelligence_for_shop_purchase():
		_refresh_run_ui_if_available()
		return true

	return false


func _save_shop_state() -> void:
	saved_shop_slots = _duplicate_slot_array(shop.current_slot)
	saved_frozen_slots = _duplicate_bool_array(shop.frozen_slots)


func _restore_shop_state() -> void:
	shop.current_slot = _duplicate_slot_array(saved_shop_slots)
	shop.frozen_slots = _duplicate_bool_array(saved_frozen_slots)
	shop.ensure_slot_count()
	saved_shop_slots.clear()
	saved_frozen_slots.clear()


func _duplicate_slot_array(source_slots: Array[Slot]) -> Array[Slot]:
	var result: Array[Slot] = []
	for slot_ in source_slots:
		if slot_ == null:
			result.append(Slot.new())
		else:
			result.append(slot_.duplicate(true) as Slot)
	return result


func _duplicate_bool_array(source_values: Array[bool]) -> Array[bool]:
	var result: Array[bool] = []
	for value in source_values:
		result.append(bool(value))
	return result


func _clear_shop_slots_for_free_choice() -> void:
	shop.clear_all_frozen()
	for slot_index in range(shop.current_slot.size()):
		var slot_ := shop.current_slot[slot_index]
		if slot_ == null:
			slot_ = Slot.new()
			shop.current_slot[slot_index] = slot_
		slot_.item = null


func _roll_free_choice_slots(choice_level: int) -> bool:
	free_choice_slot_indices.clear()
	var slot_count = min(FREE_CHOICE_SLOT_COUNT, shop.slot_count)
	if slot_count <= 0:
		return false

	var start_index := 0
	if shop.slot_count > slot_count:
		start_index = RunRng.randi_range(0, shop.slot_count - slot_count)

	var candidate_relics := _get_available_relics_by_level(choice_level)
	if candidate_relics.is_empty():
		candidate_relics = _get_available_relics()
	if candidate_relics.is_empty():
		return false

	for offset in range(slot_count):
		var slot_index := start_index + offset
		var slot_ := shop.current_slot[slot_index]
		var relic := _pick_random_relic(candidate_relics)
		if relic == null:
			continue

		relic.price = 0
		slot_.item = relic
		free_choice_slot_indices.append(slot_index)

	return not free_choice_slot_indices.is_empty()


func _get_available_relics_by_level(relic_level: int) -> Array[Relic]:
	var result: Array[Relic] = []
	if shop == null or shop.shopkeeper == null:
		return result

	return shop.shopkeeper.get_available_relics_by_level(relic_level)


# 三选一状态下的冻结只是视觉提示，不写入 Shop.frozen_slots，因此不会跨修整期保存。
func _toggle_free_choice_visual_freeze() -> void:
	var should_freeze := false
	for slot_index in free_choice_slot_indices:
		if slot_index < 0 or slot_index >= shop_slots.size():
			continue
		if not shop_slots[slot_index].is_frozen:
			should_freeze = true
			break

	for slot_index in free_choice_slot_indices:
		if slot_index < 0 or slot_index >= shop_slots.size():
			continue
		shop_slots[slot_index].set_frozen(should_freeze)


func _get_refresh_cost() -> int:
	if shop_config == null:
		return 0
	return max(shop_config.refresh_cost, 0)


func _get_player_inventory() -> Inventory:
	if run_stats == null or run_stats.player_build == null:
		return null

	return run_stats.player_build.player_inventory


# 购买/免费三选一获得遗物后，统一触发“获得时”效果。
# 目前 PlayerBuild 是纯数据资源，所以由商店节点作为上下文 owner，方便效果访问 run_stats。
func _trigger_relic_gain_effects(relic: Relic, relic_key: String) -> void:
	if relic == null:
		return

	relic.gain_relic(self, null, relic_key)


func _get_player_build() -> PlayerBuild:
	if run_stats == null:
		return null
	return run_stats.player_build


# 根据玩家当前拥有的遗物 id，刷新商店格子的“可合成/同款提示”金光。
func _sync_shop_match_highlights() -> void:
	var owned_relic_ids := _get_owned_relic_ids()
	for slot_button in shop_slots:
		if slot_button == null:
			continue

		var relic := slot_button.get_item()
		var has_match := relic != null and owned_relic_ids.has(relic.id)
		slot_button.set_owned_match_highlight(has_match)


func _get_owned_relic_ids() -> Dictionary:
	var result := {}
	var player_build := _get_player_build()
	if player_build == null:
		return result

	_collect_relic_ids_from_inventory(result, player_build.player_inventory)
	_collect_relic_ids_from_equipment(result, player_build.player_equipment)
	return result


func _collect_relic_ids_from_inventory(result: Dictionary, inventory: Inventory) -> void:
	if inventory == null:
		return

	for slot in inventory.slots:
		_add_relic_id_from_slot(result, slot)


func _collect_relic_ids_from_equipment(result: Dictionary, equipment: Equipment) -> void:
	if equipment == null:
		return

	for slot in equipment.equip_slots:
		_add_relic_id_from_slot(result, slot)


func _add_relic_id_from_slot(result: Dictionary, slot: Slot) -> void:
	if slot == null or slot.item == null:
		return
	if slot.item.id.is_empty():
		return

	# 升级态和未升级态同 id 视为同一件装备，所以只记录 id。
	result[slot.item.id] = true


func _is_left_click(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		return mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed
	return false


func _save_run_if_available() -> void:
	var current_run := get_tree().get_first_node_in_group("run") as Run
	if current_run != null:
		current_run.save_current_run()


func _refresh_run_ui_if_available() -> void:
	var current_run := get_tree().get_first_node_in_group("run") as Run
	if current_run != null and current_run.has_method("_refresh_persistent_ui"):
		current_run.call("_refresh_persistent_ui")
