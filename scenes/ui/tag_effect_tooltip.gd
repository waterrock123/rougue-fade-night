class_name TagEffectTooltip
extends VBoxContainer

@export var keyword_database: KeywordDatabase = preload("res://custom_resource/default_keyword_database.tres")

@onready var tag_ui: TagUI = $HBoxContainer/TagUI
@onready var icon: TextureRect = %EffectIcon
@onready var effect_name_label: Label = %TagEffectName
@onready var count_label: Label = $HBoxContainer/CountLabel
@onready var desc_label: RichTextLabel = $TagEffectDesc


func setup(snapshot: Dictionary) -> void:
	var effect := snapshot.get("effect") as TagEffect
	tag_ui.setup_compact(snapshot.get("tag") as RelicTag, 18, true)
	icon.texture = effect.icon if effect != null else null
	icon.visible = icon.texture != null
	effect_name_label.text = str(snapshot.get("name", ""))
	count_label.text = "%d / %d" % [int(snapshot.get("count", 0)), int(snapshot.get("required_count", 0))]
	var description := str(snapshot.get("desc", ""))
	desc_label.text = KeywordTextFormatter.format_text(description, keyword_database, true).bbcode_text
