class_name RunFloorFeedback
extends Control

@onready var banner: PanelContainer = %FloorBanner
@onready var floor_index_label: Label = %FloorIndexLabel
@onready var floor_name_label: Label = %FloorNameLabel
@onready var history: PanelContainer = %RewardHistory
@onready var history_scroll: ScrollContainer = %HistoryScroll
@onready var history_list: VBoxContainer = %HistoryList

var banner_tween: Tween


func _ready() -> void:
	%CloseHistory.pressed.connect(hide_history)


func announce_floor(floor_index: int, floor_name: String) -> void:
	hide_banner()
	floor_index_label.text = "第 %d 层" % (floor_index + 1)
	floor_name_label.text = "进入 %s" % floor_name
	banner.modulate.a = 0.0
	banner.show()
	banner_tween = create_tween()
	banner_tween.tween_property(banner, "modulate:a", 1.0, 0.18)
	banner_tween.tween_interval(1.55)
	banner_tween.tween_property(banner, "modulate:a", 0.0, 0.28)
	banner_tween.tween_callback(banner.hide)


func hide_banner() -> void:
	if is_instance_valid(banner_tween):
		banner_tween.kill()
	banner.hide()


func hide_history() -> void:
	history.hide()


func toggle_history(progress: BossRewardProgress, floors: Array[RunFloorConfig]) -> void:
	if history.visible:
		hide_history()
		return
	for child: Node in history_list.get_children():
		history_list.remove_child(child)
		child.queue_free()
	var indices: Array[int] = progress.settled_floors.duplicate()
	indices.sort()
	for floor: int in indices:
		if history_list.get_child_count() > 0:
			history_list.add_child(HSeparator.new())
		var name_text: String = "第 %d 层" % (floor + 1)
		if floor < floors.size() and floors[floor] != null:
			name_text += "  /  " + floors[floor].display_name
		history_list.add_child(_make_label(name_text, 22, Color(0.65, 0.85, 0.95)))
		history_list.add_child(_make_label("固定奖励：解锁 %d 个背包格，结算时回满生命。" % BossRewardProgress.FIXED_BAG_SLOTS, 17, Color(0.8, 0.84, 0.88)))
		var receipt: Dictionary = progress.claimed_choices.get(str(floor), {})
		if receipt.is_empty():
			var hint: String = "自选奖励待领取" if progress.has_pending_choice(floor) else "旧存档未记录该层自选奖励。"
			history_list.add_child(_make_label(hint, 17, Color(0.8, 0.84, 0.88)))
		else:
			_add_receipt(receipt, progress)
	history.show()
	history_scroll.scroll_vertical = 0


func _add_receipt(receipt: Dictionary, progress: BossRewardProgress) -> void:
	var key: String = str(receipt["key"])
	var card: LevelUpReward = BossRewardProgress.make_card(key)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	history_list.add_child(row)
	var icon := TextureRect.new()
	icon.texture = card.icon
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(54, 54)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(icon)
	var text_stack := VBoxContainer.new()
	text_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_stack)
	text_stack.add_child(_make_label(card.title, 23, Color(1.0, 0.83, 0.51)))
	var detail: String = card.desc
	if key == "gold" and progress.pending_rest_gold == 0:
		detail = "一次性奖励 · 10 金币已发放。"
	elif receipt.has("character_name"):
		detail = "已切换为 %s，保留原有属性、技能和装备；后续升级奖励使用新角色的奖励池。" % receipt["character_name"]
	text_stack.add_child(_make_label(detail, 18, Color(0.9, 0.94, 0.97)))


func _make_label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
