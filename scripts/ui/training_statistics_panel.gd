extends PanelContainer

const Model := preload("res://scripts/hub/training_statistics.gd")
const PaperStyle := preload("res://scripts/ui/traveler_pack_style.gd")
var stats := Model.new()
var _state := Label.new()
var _body := VBoxContainer.new()
var _metrics := GridContainer.new()
var _rows := VBoxContainer.new()
var _counts := Label.new()
var _refresh_time := 0.0


func _ready() -> void:
	theme = preload("res://scenes/ui/parchment_command_theme.tres")
	var paper := PaperStyle.frame(PaperStyle.PAPER, PaperStyle.EDGE, 2).duplicate() as StyleBoxFlat
	paper.set_content_margin_all(14)
	add_theme_stylebox_override("panel", paper)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	add_child(stack)
	var header := HBoxContainer.new()
	stack.add_child(header)
	_label(header, "战斗分析", PaperStyle.INK, 23)
	_state.add_theme_color_override("font_color", PaperStyle.ACCENT)
	header.add_child(_state)
	var fold := Button.new()
	fold.text = "收起"
	fold.custom_minimum_size = Vector2(66, 34)
	header.add_child(fold)
	fold.pressed.connect(func() -> void:
		_body.visible = not _body.visible
		fold.text = "收起" if _body.visible else "展开"
		set_size.call_deferred(Vector2(size.x, 0))
	)
	stack.add_child(_body)
	_body.add_theme_constant_override("separation", 9)
	_metrics.columns = 2
	_metrics.add_theme_constant_override("h_separation", 10)
	_body.add_child(_metrics)
	for i in range(6):
		_label(_metrics, "", PaperStyle.INK, 17)
	_label(_body, "伤害来源", PaperStyle.ACCENT, 18)
	_body.add_child(_rows)
	for i in range(5):
		_add_row()
	_counts.add_theme_color_override("font_color", PaperStyle.MUTED)
	_body.add_child(_counts)
	_add_reset()
	_refresh()


func _label(parent: Control, caption: String, tint: Color, font_size: int) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", tint)
	label.add_theme_font_size_override("font_size", font_size)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label


func _add_row() -> void:
	var row := HBoxContainer.new()
	_rows.add_child(row)
	var caption := _label(row, "", PaperStyle.INK, 16)
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(100, 9)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", PaperStyle.frame(PaperStyle.WELL, PaperStyle.WELL))
	bar.add_theme_stylebox_override("fill", PaperStyle.frame(PaperStyle.ACCENT, PaperStyle.ACCENT))
	row.add_child(bar)
	var percent := _label(row, "", PaperStyle.MUTED, 16)
	percent.size_flags_horizontal = Control.SIZE_SHRINK_END
	percent.custom_minimum_size.x = 70
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _add_reset() -> void:
	var reset := Button.new()
	reset.text = "重置统计"
	reset.custom_minimum_size.y = 36
	reset.pressed.connect(func() -> void:
		stats = Model.new()
		_refresh()
	)
	_body.add_child(reset)


func _process(delta: float) -> void:
	stats.advance(delta)
	_refresh_time += delta
	if _refresh_time >= 0.2 and is_visible_in_tree() and stats.hits > 0:
		_refresh_time = 0.0
		_refresh()


func _refresh() -> void:
	_state.text = stats.state_text()
	var values := [
		"训练时长  %.1f 秒" % stats.elapsed, "累计伤害  %.1f" % stats.total,
		"平均秒伤  %.1f" % stats.average(), "峰值秒伤  %.1f" % stats.peak,
		"最大单次  %.1f" % stats.largest, "命中  %d 次" % stats.hits,
	]
	for i in range(values.size()):
		(_metrics.get_child(i) as Label).text = values[i]
	_counts.text = "暴击  %d 次        破韧  %d 次" % [stats.crits, stats.breaks]
	var names := stats.sources.keys()
	names.sort_custom(func(a, b): return stats.sources[a] > stats.sources[b])
	var remaining := stats.total
	for i in range(_rows.get_child_count()):
		var row := _rows.get_child(i) as HBoxContainer
		row.visible = i < names.size() or i == 0
		if not row.visible:
			continue
		# Group overflow without dropping damage from the denominator.
		var overflow := i == 4 and names.size() > 5
		var caption: String = "暂无伤害" if names.is_empty() else names[i]
		var amount: float = remaining if overflow else stats.sources.get(caption, 0.0)
		remaining -= amount
		var ratio := amount * 100.0 / stats.total if stats.total > 0 else 0.0
		(row.get_child(0) as Label).text = "其余来源" if overflow else caption
		(row.get_child(1) as ProgressBar).value = ratio
		(row.get_child(2) as Label).text = "%.1f%%" % ratio
		row.tooltip_text = "累计伤害 %.1f" % amount
