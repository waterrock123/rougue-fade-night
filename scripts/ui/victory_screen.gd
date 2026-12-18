class_name VictoryScreen
extends Control

const HOME_SCENE := preload("res://scenes/home_scene.tscn")

@onready var background: ColorRect = $Background
@onready var title_label: Label = %TitleLabel
@onready var subtitle_label: Label = %SubtitleLabel


func _ready() -> void:
	get_tree().paused = false
	_play_victory_sequence()


func show_report(stats: RunStats, recovered: Array[Relic], effects: Array[Dictionary]) -> void:
	if stats == null:
		return
	var report := preload("res://scripts/ui/adventure_report.gd").new()
	report.name = "AdventureReport"
	add_child(report)
	report.setup(stats, true, recovered, effects, "")
	report.home_requested.connect(_return_to_home)
	report.hide()


func _play_victory_sequence() -> void:
	if background != null:
		background.color.a = 0.0
	if title_label != null:
		title_label.modulate.a = 0.0
	if subtitle_label != null:
		subtitle_label.modulate.a = 0.0

	var tween := create_tween()
	tween.set_parallel(true)
	if background != null:
		tween.tween_property(background, "color:a", 0.92, 1.0)
	if title_label != null:
		tween.tween_property(title_label, "modulate:a", 1.0, 0.8).set_delay(0.25)
	if subtitle_label != null:
		tween.tween_property(subtitle_label, "modulate:a", 1.0, 0.8).set_delay(0.75)

	tween.chain().tween_interval(0.65)
	if title_label != null:
		tween.tween_property(title_label, "modulate:a", 0.0, 0.8)
	if subtitle_label != null:
		tween.parallel().tween_property(subtitle_label, "modulate:a", 0.0, 0.8)
	if background != null:
		tween.parallel().tween_property(background, "color:a", 1.0, 0.8)
	tween.chain().tween_callback(_reveal_report)


func _reveal_report() -> void:
	var report := get_node_or_null("AdventureReport") as Control
	if report == null:
		_return_to_home()
		return
	$CenterContainer.hide()
	report.show()


func _return_to_home() -> void:
	Run.pending_startup = null
	ResourceLocator.go_to_hub_scene(false)
