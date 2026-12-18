class_name TagEffectShowButton
extends Button

signal tag_pressed(tag: RelicTag)

@onready var tag_chip: TagUI = %TagChip
@onready var effect_icon: TextureRect = %TagEffectIcon
@onready var effect_name_label: Label = %TagEffectName
@onready var count_label: Label = %CountLabel

var tag: RelicTag


func _ready() -> void:
	pressed.connect(_on_pressed)


func setup(new_tag: RelicTag, effect: TagEffect) -> void:
	tag = new_tag
	tag_chip.setup_compact(tag, 18, true)
	effect_icon.texture = effect.icon if effect != null else null
	effect_name_label.text = effect.get_display_name() if effect != null else "未选择"
	count_label.text = "%d 件" % effect.required_count if effect != null else "—"


func set_selected(selected: bool) -> void:
	set_pressed_no_signal(selected)


func _on_pressed() -> void:
	tag_pressed.emit(tag)
