class_name TagEffectChosePanel
extends Control

signal closed

const TAG_BUTTON_SCENE := preload("res://scenes/tag_effect_show_button.tscn")
const EFFECT_DETAIL_SCENE := preload("res://scenes/effect_detail_ui.tscn")

@export var database: TagEffectDatabase = preload("res://custom_resource/default_tag_effect_database.tres")
@export var keyword_database: KeywordDatabase = preload("res://custom_resource/default_keyword_database.tres")

@onready var tag_button_container: VBoxContainer = %TagList
@onready var tag_count: Label = %TagCount
@onready var effect_detail_container: VBoxContainer = %EffectOptions
@onready var detail_scroll: ScrollContainer = %DetailScroll
@onready var detail_content: VBoxContainer = %DetailContent
@onready var empty_state: Label = %EmptyState
@onready var current_tag_chip: TagUI = %CurrentTag
@onready var effect_icon: TextureRect = %EffectIcon
@onready var effect_name: Label = %EffectName
@onready var effect_requirement: Label = %EffectRequirement
@onready var effect_description: RichTextLabel = %EffectDescription
@onready var exit_button: Button = %ExitButton

var tag_buttons: Array[TagEffectShowButton] = []
var detail_items: Array[TagEffectDetailUI] = []
var current_tag: RelicTag


func _ready() -> void:
	exit_button.pressed.connect(_on_exit_button_pressed)
	if database != null:
		database.load_selection()
		_build_tag_buttons()

	tag_count.text = "%d 类标签" % tag_buttons.size()
	if not tag_buttons.is_empty():
		_on_tag_button_pressed(tag_buttons[0].tag)
	else:
		_show_empty_detail()


func _build_tag_buttons() -> void:
	for tag in database.get_all_tags():
		var button := TAG_BUTTON_SCENE.instantiate() as TagEffectShowButton
		tag_button_container.add_child(button)
		button.setup(tag, database.get_selected_effect_for_tag(tag))
		button.tag_pressed.connect(_on_tag_button_pressed)
		tag_buttons.append(button)


func _on_tag_button_pressed(tag: RelicTag) -> void:
	for button in tag_buttons:
		button.set_selected(button.tag == tag)
	if tag == null or current_tag == tag:
		return
	current_tag = tag
	_clear_effect_details()
	detail_scroll.scroll_vertical = 0

	var selected_effect := database.get_selected_effect_for_tag(tag)
	if selected_effect == null:
		_show_empty_detail()
		return

	for effect in database.get_effects_for_tag(tag):
		var detail := EFFECT_DETAIL_SCENE.instantiate() as TagEffectDetailUI
		effect_detail_container.add_child(detail)
		detail.setup(effect, _format_description(effect))
		detail.choose_requested.connect(_on_effect_choose_requested)
		detail_items.append(detail)
	_refresh_current_effect(selected_effect)


func _on_effect_choose_requested(effect: TagEffect) -> void:
	if effect == null or effect.tag != current_tag:
		return
	var selected_effect := database.get_selected_effect_for_tag(current_tag)
	if effect != selected_effect:
		database.select_effect(effect)
		for button in tag_buttons:
			if button.tag == current_tag:
				button.setup(current_tag, effect)
				break
	# Keep the option nodes alive so keyboard focus and scroll position survive a choice.
	_refresh_current_effect(effect)


func _refresh_current_effect(effect: TagEffect) -> void:
	detail_content.show()
	empty_state.hide()
	current_tag_chip.setup_compact(current_tag, 21, true)
	effect_icon.texture = effect.icon
	effect_name.text = effect.get_display_name()
	var source := "装备栏与背包" if effect.count_source == TagEffect.CountSource.INVENTORY_AND_EQUIPMENT else "装备栏"
	effect_requirement.text = "生效门槛 · %d 件不同的「%s」装备（%s）" % [effect.required_count, current_tag.tag_name, source]
	effect_description.text = _format_description(effect)
	for detail in detail_items:
		detail.set_selected(detail.effect == effect)


func _format_description(effect: TagEffect) -> String:
	if effect.desc.strip_edges().is_empty():
		return "暂无效果说明。"
	return KeywordTextFormatter.format_text(effect.desc, keyword_database, true).bbcode_text


func _show_empty_detail() -> void:
	detail_content.hide()
	empty_state.show()


func _clear_effect_details() -> void:
	for detail in detail_items:
		effect_detail_container.remove_child(detail)
		detail.queue_free()
	detail_items.clear()


func _on_exit_button_pressed() -> void:
	closed.emit()
	queue_free()
