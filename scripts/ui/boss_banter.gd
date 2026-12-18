@tool
extends RefCounted

const LINES := {
	"菌冠古树": {
		"scount": [
			"这首领跟咱们的画风差得也太远了吧！",
			"它一片叶子的像素都比我整个人多。",
			"这单得加钱。委托书上画的是朵菇。",
			"别动，我找找它身上哪一笔是弱点。",
		],
		"warrior": [
			"它长这么细致，砍坏了要赔吗？",
			"说好练木桩，谁把木桩养大了？",
			"斧子带了。锅呢？",
			"好家伙，光这树皮就够我砍一下午。",
		],
		"wizard": [
			"失礼了，请问您是从哪幅画里来的？",
			"它的光影有七层。我只有两层。",
			"占卜说今天宜采蘑菇。没说要爬树。",
			"如此精美的笔触，偏偏用来画孢子。",
		],
	},
	"骷髅将军": {
		"scount": [
			"悬赏按人头算。它叫来的也算吧？",
			"没口袋？那我的赏金放哪儿了？",
			"这位将军，您这身盔甲收二手吗？",
			"先说好，散架了也算我拿下的。",
		],
		"warrior": [
			"好硬的骨头！正好试试新磨的刃。",
			"别急着叫人，先跟我单挑！",
			"我一拳下去，得算打中了几根？",
			"将军，接招！下巴掉了可别赖我。",
		],
		"wizard": [
			"亡灵也要点卯？军纪真严。",
			"容我算算，他到底欠了多少年军饷。",
			"连死后都得带兵。真令人同情。",
			"这阵风不错，正好吹散他的队形和肋骨。",
		],
	},
}


static func choose(title: String, members: Array, roll_seed: int) -> Array[String]:
	var rng := RandomNumberGenerator.new()
	rng.seed = roll_seed
	var lines: Dictionary = LINES.get(title, {})
	var pools := {}
	var result: Array[String] = []
	for member in members:
		var role := str(member["character_id"])
		if not pools.has(role) or pools[role].is_empty():
			pools[role] = lines.get(role, ["来大活了！", "我先上？", "小心点。", "回去记得加餐。"]).duplicate()
		var pool: Array = pools[role]
		result.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	return result


static func attach(host: Control, title: String, members: Array, roll_seed: int) -> void:
	if members.is_empty():
		return
	var lines := choose(title, members, roll_seed)
	var step := floorf(minf(680.0, 1856.0 / members.size()))
	var start := (1920.0 - step * members.size()) * 0.5
	for i in members.size():
		var member: Dictionary = members[i]
		var hero := CoopLobbyRules.get_character(str(member["character_id"])) as Character
		if hero == null:
			continue
		var row := Control.new()
		row.name = "Banter%d" % i
		_place(host, row, Rect2(start + i * step + 8, 934, step - 16, 116))
		var portrait := hero.visual_data.portrait if hero.visual_data else null
		var frame := _panel(row, Rect2(0, 15, 86, 86), Color("342724"))
		var icon := TextureRect.new()
		icon.texture = portrait if portrait else hero.background
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_place(frame, icon, Rect2(4, 4, 78, 78))
		var speaker := str(hero.character_name)
		if members.size() > 1:
			speaker += " · " + str(member.get("name", "")).replace("\n", " ")
		_bubble(row, speaker, lines[i])


static func _bubble(row: Control, speaker: String, line: String) -> void:
	var paper := Color("fff1d2")
	var box := _panel(row, Rect2(104, 0, row.size.x - 104, 116), paper)
	var tail := Polygon2D.new()
	tail.polygon = PackedVector2Array([Vector2(-12, 58), Vector2(4, 47), Vector2(4, 69)])
	tail.color = paper
	box.add_child(tail)
	var heading := Label.new()
	heading.text = speaker
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_theme_font_size_override("font_size", 20)
	heading.add_theme_color_override("font_color", Color("924723"))
	_place(box, heading, Rect2(16, 7, box.size.x - 32, 30))
	var body := Label.new()
	body.text = line
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.add_theme_font_size_override("font_size", 24)
	body.add_theme_color_override("font_color", Color("32251c"))
	_place(box, body, Rect2(16, 36, box.size.x - 32, 70))


static func _panel(host: Control, rect: Rect2, color: Color) -> Panel:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("c39458")
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", style)
	_place(host, panel, rect)
	return panel


static func _place(host: Control, child: Control, rect: Rect2) -> void:
	child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(child)
	child.position = rect.position
	child.size = rect.size
