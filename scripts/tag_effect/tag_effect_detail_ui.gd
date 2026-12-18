class_name TagEffectDetailUI
extends VBoxContainer

signal choose_requested(effect: TagEffect)

@onready var icon_rect: TextureRect = %OptionIcon
@onready var name_label: Label = %OptionName
@onready var status_label: Label = %OptionState
@onready var desc_label: RichTextLabel = %OptionDescription
@onready var description_margin: MarginContainer = %DescriptionMargin
@onready var chosen_button: Button = %ChosenButton

var effect: TagEffect


func _ready() -> void:
	chosen_button.pressed.connect(_on_chosen_button_pressed)


func setup(new_effect: TagEffect, description: String) -> void:
	effect = new_effect
	icon_rect.texture = effect.icon
	name_label.text = effect.get_display_name()
	desc_label.text = description


func set_selected(is_selected: bool) -> void:
	chosen_button.set_pressed_no_signal(is_selected)
	status_label.text = "✓ 已选用" if is_selected else "改用 · %d 件" % effect.required_count
	chosen_button.tooltip_text = "%s：%s" % [name_label.text, status_label.text]
	# Selected effects already show their description in the main detail area.
	description_margin.visible = not is_selected


func _on_chosen_button_pressed() -> void:
	choose_requested.emit(effect)
