## 编辑器隔离检查，不进入游戏、修整期或读写存档。
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const SHOP_CARD_SCRIPT := "res://scripts/rest_period/shop_keeper_card.gd"
const SPELL_SCRIPT := "res://scripts/level_up/spell_ui.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path: String in [SHOP_CARD_SCRIPT, SPELL_SCRIPT, "res://scripts/ui/reward_archive_view.gd"]:
		var script := load(path) as GDScript
		_check(script != null and script.reload(true) == OK, "脚本解析：" + path)
	_check_keeper_binding()
	await _check_skill_icon_bounds()
	_check(checks >= 14, "两条回归链路均执行完成")
	print("战后奖励与商人卡片检查：%d 项，失败 %d 项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _tool_copy(path: String, class_declaration: String) -> GDScript:
	var source := FileAccess.get_file_as_string(path)
	return _fixture(source.replace(class_declaration, "@tool"))


func _check_keeper_binding() -> void:
	var script := _tool_copy(SHOP_CARD_SCRIPT, "class_name ShopKeeperCard")
	if script == null:
		return
	var scene := load("res://scenes/rest_period/shop_keeper_token.tscn") as PackedScene
	var card := scene.instantiate() as Control
	var renderer: RefCounted = script.new()
	var label := card.get_node("PanelContainer/VBoxContainer/KeeperName") as Label
	var portrait := card.get_node("PanelContainer/VBoxContainer/Portrait/ShopKeeperTexture") as TextureRect
	var keeper: Resource = (load("res://scripts/rest_period/shop_keeper.gd") as GDScript).new()
	keeper.set("name", "回归测试商人")
	keeper.set("texture", GradientTexture2D.new())
	renderer.call("show_keeper", card, null)
	_check(label.text.is_empty() and portrait.texture == null, "绑定前清空商人占位")
	renderer.call("show_keeper", card, keeper)
	_check(label.text == keeper.get("name") and portrait.texture == keeper.get("texture"), "空值缓存过渡到真实商人")
	renderer.call("show_keeper", card, keeper)
	_check(label.text == keeper.get("name"), "同一商人可重复刷新")
	renderer.call("show_keeper", card, null)
	_check(label.text.is_empty() and portrait.texture == null, "真实商人切回空值时正常清理")
	renderer.call("show_keeper", card, keeper)
	_check(label.text == keeper.get("name"), "重新绑定商人正常显示")
	card.free()


func _check_skill_icon_bounds() -> void:
	var script := _tool_copy(SPELL_SCRIPT, "class_name SpellUI")
	if script == null:
		return
	var grid := GridContainer.new()
	grid.columns = 2
	root.add_child(grid)
	var scene := load("res://scenes/ui/spell_ui.tscn") as PackedScene
	var sample := GradientTexture2D.new()
	sample.width = 512
	sample.height = 256
	# Only load gameplay script classes after editor initialization registers the autoloads.
	for path: String in ["res://scripts/skill/active_skill_data.gd", "res://scripts/skill/passive_skill_data.gd"]:
		var skill: Resource = (load(path) as GDScript).new()
		skill.set("skill_name", "一条较长的技能名称，用来检查名称和图标边界")
		skill.set("icon", sample)
		var entry: Resource = (load("res://scripts/skill/skill_entry.gd") as GDScript).new()
		entry.set("skill_data", skill)
		var chip := scene.instantiate() as Control
		chip.set_script(script)
		grid.add_child(chip)
		chip.call("setup", entry)
	await process_frame
	await process_frame
	for chip: Control in grid.get_children():
		var icon := chip.get_node("TextureRect") as TextureRect
		var label := chip.get_node("SkillName") as Label
		var icon_size_ok := icon.size.is_equal_approx(Vector2(37, 37))
		_check(icon.texture == sample and icon_size_ok, "大素材仍限制为 37×37")
		_check(chip.get_rect().has_area() and Rect2(Vector2.ZERO, chip.size).encloses(icon.get_rect()), "技能图标位于卡片内部")
		_check(not label.text.is_empty() and label.position.x > icon.get_rect().end.x and not chip.tooltip_text.is_empty(), "技能名不重叠，保留 tooltip 入口")
	grid.free()
