## 只在编辑器中检查背包控件、生命能量和槽位状态，不进入游戏。
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const STYLE_SCRIPT := "res://scripts/ui/traveler_pack_style.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path: String in ["res://scenes/ui/attributes_panel.gd", "res://scripts/utils/skill_overview_panel.gd", "res://scripts/utils/skill_loadout_slot.gd", "res://scripts/ui/coop_bag_panel.gd", "res://scripts/run/run.gd"]:
		var script := load(path) as GDScript
		_check(script != null and script.reload(true) == OK, "脚本解析：" + path)
	var source := FileAccess.get_file_as_string(STYLE_SCRIPT)
	var style := _fixture(source.replace("class_name TravelerPackStyle", "@tool"))
	if style != null:
		await _check_bag_header()
		_check_vitals(style)
		_check_skill_tiles(style)
	_check(checks >= 20, "背包布局、生命能量和技能槽测试均执行完成")
	print("旅人行囊编辑器检查：%d 项，失败 %d 项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_bag_header() -> void:
	var scene := load("res://scenes/package/package_ui.tscn") as PackedScene
	var bag := scene.instantiate() as Control
	bag.set_script(null)
	root.add_child(bag)
	bag.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	bag.size = Vector2(732, 610)
	await process_frame
	await process_frame
	var body := bag.get_node("PanelContainer/MarginContainer/VBoxContainer")
	var title := body.get_node("BagHeader") as HBoxContainer
	var grid := body.get_node("BagScroll/BagSlotContainer") as GridContainer
	var rightmost := grid.get_child(grid.columns - 1) as Control
	_check(absf(title.get_global_rect().end.x - rightmost.get_global_rect().end.x) <= 1.0, "容量数字与物品格右缘对齐")
	_check(title.get_global_rect().end.x < bag.get_global_rect().end.x, "容量数字不贴背包外框")
	bag.free()


func _check_vitals(style: GDScript) -> void:
	var scene := load("res://scenes/ui/attributes_panel.tscn") as PackedScene
	var panel := scene.instantiate() as Control
	var body := panel.get_node("Panel/MarginContainer/VBoxContainer")
	var vitals := body.get_node("PackVitals") as VBoxContainer
	var original := body.get_node("PlayerHealthBar") as Control
	_check(not vitals.visible and original.visible, "其他界面仍使用原血条")
	var view: RefCounted = style.new()
	view.call("apply_attributes", panel)
	_check(vitals.visible and not original.visible, "背包换成双条形进度条")
	_check(not body.has_node("Header/Subtitle"), "属性面板无英文副标题")
	var life := vitals.get_node("Life") as ProgressBar
	var energy := vitals.get_node("Energy") as ProgressBar
	view.call("update_meter", life, "生命", 37.0, 45.0)
	view.call("update_meter", energy, "能量", 12.0, 30.0)
	_check(life.value == 37.0 and life.max_value == 45.0 and life.get_node("Label").text == "生命 37 / 45", "生命条与数值同步")
	_check(energy.value == 12.0 and energy.max_value == 30.0 and energy.get_node("Label").text == "能量 12 / 30", "能量条与数值同步")
	view.call("update_meter", energy, "能量", 5.0, 0.0)
	_check(energy.value == 0.0 and energy.get_node("Label").text == "能量 0 / 0", "零容量安全显示")
	panel.free()


func _check_skill_tiles(style: GDScript) -> void:
	var view: RefCounted = style.new()
	var scene := load("res://scenes/ui/skill_loadout_slot.tscn") as PackedScene
	var tile := scene.instantiate() as PanelContainer
	var marker := tile.get_node("Tile/LockedMark") as Label
	view.call("configure_loadout_tile", tile, null, 3, false, false)
	var carried_size := tile.custom_minimum_size
	_check(tile.get_node("Tile/Number").text == "3" and not marker.visible, "可用携带槽有编号而无叉号")
	view.call("configure_loadout_tile", tile, null, 0, false, true)
	var side_size := tile.custom_minimum_size
	_check(side_size.x > carried_size.x and marker.visible and marker.text == "×", "未解锁侧栏格更大且显示叉号")
	view.call("configure_loadout_tile", tile, null, 0, false, false)
	_check(not marker.visible and tile.custom_minimum_size == side_size, "解锁后去叉，侧栏格大小保持一致")
	_check(view.call("visible_side_slots", 2, 0) == 4, "两个默认可用位对应四格底板")
	_check(view.call("visible_side_slots", 5, 0) == 5, "容量提升能增加可见槽")
	_check(view.call("visible_side_slots", 2, 6) == 6, "不会藏起已拥有的未携带技能")
	var slot_source := FileAccess.get_file_as_string("res://scripts/utils/skill_loadout_slot.gd")
	var slot_script := _fixture(slot_source.replace("class_name SkillLoadoutSlot", "@tool"))
	if slot_script != null:
		tile.set_script(slot_script)
		var entry: Resource = (load("res://scripts/skill/skill_entry.gd") as GDScript).new()
		var drag := {"type": "skill_loadout", "entry": entry}
		tile.call("setup", null, false, false, 0, true, false)
		_check(not bool(tile.call("_can_drop_data", Vector2.ZERO, drag)), "锁槽拒绝拖放")
		tile.call("setup", null, false)
		_check(bool(tile.call("_can_drop_data", Vector2.ZERO, drag)), "可用未携带槽仍接受拖放")
	tile.free()
