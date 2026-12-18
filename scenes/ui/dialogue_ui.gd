class_name DialogueUI
extends Control

signal dialogue_finished()

@export var fade_time: float = 0.18
@export var default_duration: float = 1.8
@export var speaker_label_path: NodePath = ^"VBoxContainer/PanelContainer/RichTextLabel"
@export var content_label_path: NodePath = ^"VBoxContainer/HBoxContainer/PanelContainer2/RichTextLabel"
@export var tail_anchor_path: NodePath
@export var adaptive_text_width: float = 0.0

@onready var name_label: RichTextLabel = get_node(speaker_label_path) as RichTextLabel
@onready var content_label: RichTextLabel = get_node(content_label_path) as RichTextLabel
@onready var tail_anchor: Node2D = get_node_or_null(tail_anchor_path) as Node2D if not tail_anchor_path.is_empty() else null

var active_tween: Tween


func _ready() -> void:
	if adaptive_text_width > 0.0:
		minimum_size_changed.connect(_queue_fit_bubble)
	modulate.a = 0.0
	hide()


# 显示一句对白，淡入后停留一小段时间，再淡出。
func show_dialogue(speaker_name: String, text: String, duration: float = -1.0) -> void:
	if text.strip_edges().is_empty():
		return

	if active_tween != null and active_tween.is_running():
		active_tween.kill()

	if name_label != null:
		name_label.clear()
		name_label.append_text(speaker_name)
	if content_label != null:
		content_label.clear()
		content_label.append_text(text)
	if adaptive_text_width > 0.0:
		_fit_bubble_width(speaker_name, text)

	show()
	modulate.a = 0.0
	var stay_time := default_duration if duration < 0.0 else duration
	active_tween = create_tween()
	active_tween.tween_property(self, "modulate:a", 1.0, fade_time)
	active_tween.tween_interval(stay_time)
	active_tween.tween_property(self, "modulate:a", 0.0, fade_time)
	active_tween.tween_callback(_finish_dialogue)


func _fit_bubble_width(speaker_name: String, text: String) -> void:
	var text_font := content_label.get_theme_font("normal_font")
	var name_font := name_label.get_theme_font("normal_font")
	var font_size := content_label.get_theme_font_size("normal_font_size")
	var name_size := name_label.get_theme_font_size("normal_font_size")
	var widest := name_font.get_string_size(speaker_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
	for line: String in text.split("\n"):
		widest = maxf(widest, text_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	content_label.custom_minimum_size.x = clampf(ceilf(widest) + 3.0, 120.0, adaptive_text_width)
	_queue_fit_bubble()


func _queue_fit_bubble() -> void:
	# Rich text can reach its final height one layout pass after its width changes.
	reset_size.call_deferred()


func position_over_head(head: Vector2, canvas_rect: Rect2) -> void:
	var left := canvas_rect.position.x + 8.0
	var right := maxf(left, canvas_rect.end.x - size.x - 8.0)
	position = Vector2(clampf(head.x - size.x * 0.5, left, right), head.y - size.y - 7.0).round()
	if tail_anchor != null:
		tail_anchor.position.x = clampf(head.x - position.x, 12.0, maxf(12.0, size.x - 12.0))


# 需要等待对白播放完毕的流程（例如离开修整期）调用这个方法。
func show_dialogue_and_wait(speaker_name: String, text: String, duration: float = -1.0) -> void:
	show_dialogue(speaker_name, text, duration)
	if text.strip_edges().is_empty():
		return
	await dialogue_finished


## 顺序播放多段对白，上一段完全淡出后才会进入下一段。
func show_dialogue_sequence_and_wait(speaker_name: String, lines: Array[String], duration: float = -1.0) -> void:
	for dialogue_line: String in lines:
		if dialogue_line.strip_edges().is_empty():
			continue
		await show_dialogue_and_wait(speaker_name, dialogue_line, duration)


func _finish_dialogue() -> void:
	hide()
	dialogue_finished.emit()
