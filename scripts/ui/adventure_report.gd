extends CenterContainer

signal home_requested
signal restart_requested

const Paper := preload("res://scripts/ui/traveler_pack_style.gd")
const RUST := Color("#903f2e")
var pages: Array[ScrollContainer] = []
var tabs: Array[Button] = []
var accent := Paper.ACCENT


func setup(stats: RunStats, won: bool, kept: Array[Relic], effects: Array[Dictionary], recovery: String) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = preload("res://scenes/ui/parchment_command_theme.tres")
	accent = Paper.ACCENT if won else RUST
	# Keep the character artwork behind the paper, never over the text.
	if stats.picked_character != null and stats.picked_character.background != null:
		var backdrop := TextureRect.new()
		add_sibling(backdrop)
		get_parent().move_child(backdrop, get_index())
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		backdrop.texture = stats.picked_character.background
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.self_modulate = Color(0.30, 0.30, 0.28)
		visibility_changed.connect(func() -> void: backdrop.visible = visible)
	var sheet := _panel(self, Paper.PAPER, 32)
	sheet.custom_minimum_size = Vector2(1340, 870)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 18)
	sheet.add_child(stack)
	_header(stack, stats, won)
	var navigation := _row(stack)
	var overview := _page(stack, navigation, "冒险总览")
	var build := _page(stack, navigation, "最终构筑")
	var route := _page(stack, navigation, "行进路线")
	_overview(overview, stats, kept, recovery)
	_build_page(build, stats.player_build, effects)
	_route_page(route, stats)
	_show_page(0)
	var actions := _row(stack)
	_text(actions, "从本次继续起记录" if stats.adventure_record.partial else "冒险记录  /  已结束", 19, Paper.MUTED)
	if not won:
		_button(actions, "重新开始", restart_requested.emit)
	_button(actions, "返回大厅", home_requested.emit).theme_type_variation = &"ParchmentPrimary"


func _header(stack: VBoxContainer, stats: RunStats, won: bool) -> void:
	var row := _row(stack)
	var character := stats.picked_character
	if character != null and character.visual_data != null:
		_icon(row, character.visual_data.portrait, 94)
	var title := VBoxContainer.new()
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(title)
	_text(title, "旅途凯旋" if won else "旅途止步", 42, accent)
	var name_text := character.character_name if character != null else "旅人"
	_text(title, "%s    /    冒险时长  %s    /    种子  %s" % [name_text, _time(stats.adventure_record.seconds), str(RunRng.seed_value)], 21, Paper.MUTED)
	var battles := stats.adventure_record.battles
	if not battles.is_empty():
		var last: Dictionary = battles.back()
		var last_info := VBoxContainer.new()
		row.add_child(last_info)
		_text(last_info, "%s    %s" % [last.floor, last.room], 22, Paper.INK)
		var fatal := str(last.get("fatal", ""))
		_text(last_info, "最终首领已击败" if won else ("致命一击：%s" % fatal if not fatal.is_empty() else "致命来源未记录"), 20, accent)


func _overview(parent: VBoxContainer, stats: RunStats, kept: Array[Relic], recovery: String) -> void:
	var data := stats.adventure_record.totals()
	var metrics := _row(parent)
	for pair: Array in [["击杀敌人", str(int(data.kills))], ["累计伤害", "%.1f" % data.damage],
			["平均秒伤", "%.1f" % data.dps], ["实际承伤", "%.1f" % data.taken], ["破韧次数", str(int(data.breaks))]]:
		var tile := _panel(metrics, Paper.OCCUPIED, 16)
		var box := VBoxContainer.new()
		tile.add_child(box)
		_text(box, pair[0], 20, Paper.MUTED)
		_text(box, pair[1], 33, accent)
	_text(parent, "战斗记录", 25, accent)
	_text(parent, "共 %d 场    ·    有效战斗 %s    ·    普攻 %d 次    ·    主动技能 %d 次" % [stats.adventure_record.battles.size(), _time(data.seconds), int(data.basic), int(data.active)], 22, Paper.INK)
	var ratio: float = data.direct / data.damage if data.damage > 0 else 0.0
	var bar := ProgressBar.new()
	bar.custom_minimum_size.y = 13
	bar.show_percentage = false
	bar.value = ratio * 100
	bar.add_theme_stylebox_override("fill", Paper.frame(Paper.ACCENT, Paper.ACCENT))
	var base := Color("#c79753") if data.damage > 0 else Paper.WELL
	bar.add_theme_stylebox_override("background", Paper.frame(base, base))
	parent.add_child(bar)
	_text(parent, "本体输出  %.1f（%.1f%%）       召唤物输出  %.1f（%.1f%%）" % [data.direct, ratio * 100, data.summon, (1.0 - ratio) * 100 if data.damage > 0 else 0.0], 20, Paper.MUTED)
	_text(parent, "带回仓库    /    %d 件" % kept.size(), 25, accent)
	if kept.is_empty():
		_text(parent, recovery if not recovery.is_empty() else "本次没有带回装备。", 21, Paper.MUTED)
	else:
		var grid := _grid(parent)
		for relic: Relic in kept:
			_relic(grid, relic)


func _build_page(parent: VBoxContainer, build: PlayerBuild, effects: Array[Dictionary]) -> void:
	if build == null:
		_text(parent, "没有角色构筑记录", 21, Paper.MUTED)
		return
	for group: Array in [["主动技能", build.owned_active_skills], ["被动技能", build.owned_passive_skills]]:
		_text(parent, group[0], 24, accent)
		var skills := _grid(parent)
		for entry: SkillEntry in group[1]:
			if entry != null and entry.skill_data != null:
				var suffix := "（备用）" if entry.skill_data is ActiveSkillData and not entry.is_equipped else ""
				_chip(skills, entry.skill_data.icon, entry.skill_data.skill_name + suffix)
		_empty(skills)
	_text(parent, "套装效果", 24, accent)
	var sets := _grid(parent)
	for snapshot: Dictionary in effects:
		if snapshot.is_active or snapshot.is_completed:
			_chip(sets, snapshot.effect.icon, str(snapshot.name) + ("（已触发）" if snapshot.is_completed else ""))
	_empty(sets)
	if build.player_equipment != null:
		_slots(parent, "穿戴装备", build.player_equipment.equip_slots)
	if build.player_inventory != null:
		_slots(parent, "背包物品", build.player_inventory.slots)


func _slots(parent: Control, caption: String, slots: Array) -> void:
	_text(parent, caption, 24, accent)
	var grid := _grid(parent)
	for slot: Slot in slots:
		if slot != null and slot.item != null:
			_relic(grid, slot.item)
	_empty(grid)


func _route_page(parent: VBoxContainer, stats: RunStats) -> void:
	var previous := ""
	var grid: GridContainer
	for step: Dictionary in stats.adventure_record.route:
		if grid == null or previous != step.floor:
			previous = step.floor
			_text(parent, previous, 24, accent)
			grid = _grid(parent)
		_chip(grid, null, "第%d列 · 位置%d    %s" % [int(step.row), int(step.column), step.type])
	_text(parent, "逐场战况", 24, accent)
	for battle: Dictionary in stats.adventure_record.battles:
		var line := _row(parent)
		_text(line, "%s   %s" % [battle.floor, battle.room], 19, Paper.INK)
		_text(line, "%s   ·   %s   ·   %d 击杀   ·   %.1f 输出   ·   %.1f 承伤" % [battle.result, _time(battle.seconds), int(battle.kills), battle.direct + battle.summon, battle.taken], 19, Paper.MUTED)


func _page(stack: VBoxContainer, navigation: HBoxContainer, caption: String) -> VBoxContainer:
	var scroller := ScrollContainer.new()
	scroller.size_flags_vertical = SIZE_EXPAND_FILL
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stack.add_child(scroller)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 16)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroller.add_child(list)
	var tab := _button(navigation, caption, _show_page.bind(pages.size()))
	tab.size_flags_horizontal = SIZE_EXPAND_FILL
	tabs.append(tab)
	pages.append(scroller)
	return list


func _show_page(index: int) -> void:
	for i in range(pages.size()):
		pages[i].visible = i == index
		tabs[i].theme_type_variation = &"ParchmentPrimary" if i == index else &"Button"


func _panel(parent: Control, tint: Color, padding: int) -> PanelContainer:
	var panel := PanelContainer.new()
	var frame := Paper.frame(tint, Paper.EDGE, 2).duplicate() as StyleBoxFlat
	frame.set_content_margin_all(padding)
	panel.add_theme_stylebox_override("panel", frame)
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(panel)
	return panel


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	parent.add_child(row)
	return row


func _grid(parent: Control) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)
	return grid


func _empty(grid: GridContainer) -> void:
	if grid.get_child_count() == 0:
		_text(grid, "暂无", 19, Paper.MUTED)


func _relic(grid: GridContainer, item: Relic) -> void:
	_chip(grid, item.icon, "%d阶  %s%s" % [item.level, item.relic_name, " +" if item.leveltip == Relic.LevelTip.LEVELUP else ""])


func _chip(grid: GridContainer, texture: Texture2D, caption: String) -> void:
	var tile := _panel(grid, Paper.OCCUPIED, 10)
	tile.custom_minimum_size = Vector2(292, 64)
	var row := _row(tile)
	_icon(row, texture, 44)
	var label := _text(row, caption, 19, Paper.INK)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _icon(parent: Control, texture: Texture2D, side: int) -> void:
	if texture == null:
		return
	var artwork := TextureRect.new()
	artwork.custom_minimum_size = Vector2(side, side)
	artwork.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	artwork.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	artwork.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	artwork.texture = texture
	parent.add_child(artwork)


func _text(parent: Control, caption: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(label)
	return label


func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(180, 58)
	button.add_theme_font_size_override("font_size", 23)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _time(seconds: float) -> String:
	return "%02d:%02d" % [int(seconds / 60.0), int(seconds) % 60]
