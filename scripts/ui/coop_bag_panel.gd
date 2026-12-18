## 私人背包适配：复用PackageUI外壳及原装备tooltip，不连接单人EventBus、不暂停SceneTree。
class_name CoopBagPanel
extends Control

var session: CoopLobbySession
var data: Dictionary = {}
var catalog: Dictionary = {}
var catalog_provider: Callable
var keyword_database: KeywordDatabase = preload("res://custom_resource/default_keyword_database.tres")
var column: VBoxContainer
var caption: Label
var grid: GridContainer
var equipment: HBoxContainer
var skill_list: VBoxContainer
var selected: int = -1
var selected_item: int = -1
var selected_is_equipment: bool = false
var sell_button: Button
var timer: float = 0.0
var signature: String = ""
var design: Control
var visual: Control
var blocker: ColorRect
var selected_version: int = -1
var attributes: Control
var skills_visual: Control
var shared_button: Button
var shared_visual: Control
var shared_grid: GridContainer
var shared_mode: bool = false
var shared_signature: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	blocker = ColorRect.new()
	blocker.color = Color(0, 0, 0, 0.65)
	add_child(blocker)
	blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	design = Control.new()
	design.mouse_filter = Control.MOUSE_FILTER_IGNORE
	design.size = Vector2(1920, 1080)
	add_child(design)
	visual = (load("res://scenes/package/package_ui.tscn") as PackedScene).instantiate() as Control
	_strip(visual)
	design.add_child(visual)
	visual.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	visual.position = Vector2(500, 135)
	visual.size = Vector2(732, 610)
	column = visual.get_node("PanelContainer/MarginContainer/VBoxContainer") as VBoxContainer
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_contents()
	_build_shared_inventory()
	attributes = CoopSceneVisual.create("res://scenes/ui/attributes_panel.tscn")
	design.add_child(attributes)
	attributes.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	attributes.position = Vector2(120, 135)
	attributes.size = Vector2(360, 500)
	TravelerPackStyle.apply_attributes(attributes)
	resized.connect(_fit)
	_fit()
	var items: Array = catalog_provider.call() if catalog_provider.is_valid() else CoopJourneyCatalog.all_relics()
	for item: Relic in items: catalog[item.id] = item
	session.bag_changed.connect(refresh)
	hide()


func _build_contents() -> void:
	var header: HBoxContainer = HBoxContainer.new()
	design.add_child(header)
	header.position = Vector2(500, 66)
	header.size = Vector2(732, 62)
	caption = Label.new()
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(caption)
	sell_button = Button.new()
	sell_button.text = "出售选中物品"
	sell_button.pressed.connect(_sell_selected)
	header.add_child(sell_button)
	shared_button = Button.new()
	shared_button.text = "公共背包"
	shared_button.pressed.connect(func() -> void:
		shared_mode = not shared_mode
		selected_item = -1
		refresh(data))
	header.add_child(shared_button)
	var close: Button = Button.new()
	close.text = "关闭背包"
	close.pressed.connect(hide)
	header.add_child(close)
	skills_visual = CoopSceneVisual.create("res://scenes/ui/skill_overview_panel.tscn")
	design.add_child(skills_visual)
	skills_visual.position = Vector2(1252, 135)
	skills_visual.size = Vector2(544, 475)
	equipment = column.get_node("RelicContainer") as HBoxContainer
	grid = column.get_node("BagScroll/BagSlotContainer") as GridContainer
	_clear(equipment)
	_clear(grid)
	(column.get_node("BagScroll") as ScrollContainer).mouse_filter = Control.MOUSE_FILTER_PASS
	skill_list = skills_visual.get_node("MarginContainer/VBoxContainer")
	for path in ["CarriedScroll", "UncarriedSkillScroll", "PassiveScroll"]:
		(skill_list.get_node(path) as ScrollContainer).mouse_filter = Control.MOUSE_FILTER_PASS


## 同一1920设计坐标用于背包、技能区和商店，避免各自按不同基准拉伸。
func _fit() -> void:
	if design == null: return
	var factor: float = maxf(minf(size.x / 1920.0, size.y / 1080.0), 0.01)
	design.scale = Vector2.ONE * factor
	design.position = (size - Vector2(1920, 1080) * factor) * 0.5


func open() -> void:
	show()
	signature = ""
	caption.text = "读取我的背包……"
	session.request_bag()


func _process(delta: float) -> void:
	if not visible: return
	sell_button.visible = data.get("can_sell", false)
	sell_button.disabled = selected_item < 0
	timer += delta
	if timer >= 1.0:
		timer = 0.0
		session.request_bag()


func refresh(value: Dictionary) -> void:
	data = value
	if not visible: return
	_refresh_shared_inventory()
	CoopCharacterView.refresh(attributes, data)
	blocker.visible = not data.get("can_sell", false)
	if selected_version != int(data["version"]):
		selected_item = -1
		selected = -1
	caption.text = "我的背包 · " + ("战斗/准备期间仅可查看" if data["locked"] else "点击装备格选替换位置；右键背包装备穿戴，右键已穿戴装备卸下")
	if shared_mode: caption.text = "公共背包 · 右键背包装备存入；点击公共装备取出"
	if shared_mode and data["locked"]: caption.text = "公共背包 · 已准备，仅可查看；取消准备后可存取"
	if not str(data["message"]).is_empty(): caption.text += "\n" + data["message"]
	var next_signature: String = str([data["inventory"], data["equipment"], data["skills"], data["locked"], selected, selected_item, selected_is_equipment])
	if signature == next_signature: return
	signature = next_signature
	_clear(equipment)
	_clear(grid)
	_add_items("equipment", equipment)
	_add_items("inventory", grid)
	_refresh_bag_capacity()
	_build_skills()


func _refresh_bag_capacity() -> void:
	var inventory: Array = data.get("inventory", [])
	var used := 0
	for row: Dictionary in inventory:
		if not str(row.get("id", "")).is_empty():
			used += 1
	(column.get_node("BagHeader/BagCapacity") as Label).text = "%d / %d" % [used, inventory.size()]


func _build_skills() -> void:
	var skills: Dictionary = data["skills"]
	var carried: HBoxContainer = skill_list.get_node("CarriedScroll/CarriedSkillContainer")
	var reserve: HBoxContainer = skill_list.get_node("UncarriedSkillScroll/UncarriedSkillContainer")
	var passive_box: HBoxContainer = skill_list.get_node("PassiveScroll/PassiveSkillContainer")
	for container: Node in [carried, reserve, passive_box]: _clear(container)
	var layout: Dictionary = CoopSkillCatalog.character_loadout(data.get("character_id", ""))
	if layout.has(0): _add_skill(carried, String(layout[0]), -1, -1, "固定", 1)
	for index: int in range(CoopSkillProgression.ACTIVE_EQUIPPED_LIMIT):
		var key: String = skills["equipped"][index] if index < skills["equipped"].size() else ""
		_add_skill(carried, key, skills["owned"].find(key), index, "空技能位" if key.is_empty() else "已携带", index + 2)
	for key: String in skills["owned"]:
		if not skills["equipped"].has(key): _add_skill(reserve, key, skills["owned"].find(key), -1, "未携带")
	var granted: Array = skills.get("extra", [])
	for key: String in granted: _add_skill(carried, key, -1, -1, "装备额外", carried.get_child_count() + 1)
	var reserve_limit := CoopSkillProgression.ACTIVE_OWNED_LIMIT - CoopSkillProgression.ACTIVE_EQUIPPED_LIMIT
	var available := maxi(reserve_limit, reserve.get_child_count())
	while reserve.get_child_count() < TravelerPackStyle.visible_side_slots(reserve_limit, available):
		_add_skill_card(reserve, null, "", -1, -1, 0, reserve.get_child_count() >= available)
	var passives: Array = skills["passives"]
	var passive_limit := CoopSkillProgression.PASSIVE_LIMIT
	for index: int in range(TravelerPackStyle.visible_side_slots(passive_limit, passives.size())):
		var source := CoopSkillProgression.passive(passives[index]) if index < passives.size() else null
		_add_skill_card(passive_box, source, "被动", -1, -1, 0, index >= maxi(passive_limit, passives.size()))


func _skill_section(title: String) -> HFlowContainer:
	var label: Label = Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_list.add_child(label)
	var row: HFlowContainer = HFlowContainer.new()
	skill_list.add_child(row)
	return row


func _add_skill(parent: Node, key: String, index: int, target: int, state: String, number: int = 0) -> void:
	var entry: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(key))
	_add_skill_card(parent, entry.source_data() if entry != null else null, state, index, target, number)


func _add_skill_card(parent: Node, source: Resource, state: String, index: int, target: int, number: int, unavailable: bool = false) -> void:
	var card: CoopSkillCard = CoopSkillCard.new()
	card.source = source
	card.description = _skill_hint(card.source)
	card.caption = (str(source.get("skill_name")) + "\n" if source != null else "") + state
	card.slot_number = number
	card.fixed = number > 0 and source != null and index < 0
	card.unavailable = unavailable
	card.owned_index = index
	card.target_slot = target
	card.editable = not data["locked"] and not unavailable
	card.drag_token = get_instance_id()
	card.toggled_skill.connect(func(value: int) -> void: _send("skill_toggle", value))
	card.moved_skill.connect(func(value: int, position: int) -> void: session.request_bag_action("skill_move", value, int(data["version"]), position))
	parent.add_child(card)


func _skill_hint(source: Resource) -> String:
	return KeywordTextFormatter.format_text_plain(str(source.get("desc")), keyword_database) if source != null else ""


func _add_items(location: String, parent: Node) -> void:
	var slot_width := TravelerPackStyle.SLOT_SIDE
	if location == "equipment":
		var count: int = data[location].size()
		var gap: int = 8 if count > 7 else 10
		equipment.add_theme_constant_override("separation", gap)
		slot_width = minf(slot_width, floorf((PackageUI.EQUIPMENT_ROW_WIDTH - gap * (count - 1)) / maxi(count, 1)))
	for index: int in range(data[location].size()):
		var row: Dictionary = data[location][index]
		var slot_scene: String = "equipment_button" if location == "equipment" else "slot_button"
		var native: Control = CoopSceneVisual.create("res://scenes/package/%s.tscn" % slot_scene)
		var card: CoopJourneyItemCard = CoopJourneyItemCard.new()
		for child: Node in native.get_children():
			_strip(child)
			native.remove_child(child)
			card.add_child(child)
		card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		native.free()
		card.row = row
		var original: Relic = catalog.get(row["id"])
		card.relic = original.duplicate(true) as Relic if original != null else null
		if card.relic != null and row["upgraded"]: card.relic.leveltip = Relic.LevelTip.LEVELUP
		card.custom_minimum_size = Vector2(slot_width, TravelerPackStyle.SLOT_SIDE)
		card.caption = "已穿戴" if location == "equipment" else ("临时溢出" if row["locked"] else "背包")
		card.selected = selected_is_equipment == (location == "equipment") and selected_item == index
		card.drag_context = {"owner": get_instance_id(), "version": int(data["version"]), "location": location, "index": index}
		card.editable = not data["locked"]
		card.item_dropped.connect(_drop_item)
		card.pressed.connect(_click_item.bind(location, index))
		card.gui_input.connect(_item_input.bind(location, index))
		parent.add_child(card)


func _click_item(location: String, index: int) -> void:
	if selected_item >= 0 and not data["locked"]:
		var source: Dictionary = {"version": selected_version, "location": "equipment" if selected_is_equipment else "inventory", "index": selected_item}
		_drop_item(source, location, index)
		return
	selected_item = index
	selected_version = int(data["version"])
	selected_is_equipment = location == "equipment"
	selected = index if selected_is_equipment else -1
	refresh(data)


func _drop_item(source: Dictionary, location: String, index: int) -> void:
	if data.is_empty() or data["locked"] or int(source["version"]) != int(data["version"]): return
	var from_gear: bool = source["location"] == "equipment"
	var to_gear: bool = location == "equipment"
	var operation: String = ("equipment_swap" if from_gear else "equip") if to_gear else ("unequip_to" if from_gear else "bag_swap")
	session.request_bag_action(operation, int(source["index"]), int(source["version"]), index)
	selected_item = -1
	selected = -1
	signature = ""
	refresh(data)


func _item_input(event: InputEvent, location: String, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if shared_mode and location == "inventory": _shared_request("shared_put", index)
		else: _send("unequip" if location == "equipment" else "equip", index)
		get_viewport().set_input_as_handled()


func _send(operation: String, index: int) -> void:
	if data.is_empty(): return
	session.request_bag_action(operation, index, int(data["version"]), selected if operation == "equip" else -1)


func _sell_selected() -> void:
	if data.is_empty() or not data.get("can_sell", false) or selected_item < 0: return
	session.request_bag_action("sell", selected_item, int(data["version"]), 1 if selected_is_equipment else 0)
	selected_item = -1
	selected = -1
	refresh(data)


func _strip(node: Node) -> void:
	node.owner = null
	for event: Dictionary in node.get_signal_list():
		for connection: Dictionary in node.get_signal_connection_list(event["name"]):
			# 仅移除场景中持久化的业务回调，保留Container自身管理布局的原生连接。
			if int(connection["flags"]) & Object.CONNECT_PERSIST: node.disconnect(event["name"], connection["callable"])
	node.set_script(null)
	for child: Node in node.get_children(): _strip(child)


func _clear(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _exit_tree() -> void:
	if is_instance_valid(session) and session.bag_changed.is_connected(refresh): session.bag_changed.disconnect(refresh)


func _build_shared_inventory() -> void:
	shared_visual = CoopSceneVisual.create("res://scenes/package/package_ui.tscn")
	design.add_child(shared_visual)
	shared_visual.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	shared_visual.position = Vector2(1252, 135)
	shared_visual.size = Vector2(390, 460)
	var contents: VBoxContainer = shared_visual.get_node("PanelContainer/MarginContainer/VBoxContainer")
	_clear(contents)
	var title: Label = Label.new()
	title.text = "全队公共背包（9格）\n修整期共享 · 点击装备取出"
	title.add_theme_font_size_override("font_size", 22)
	contents.add_child(title)
	shared_grid = GridContainer.new()
	shared_grid.columns = 3
	contents.add_child(shared_grid)
	shared_visual.hide()


func _refresh_shared_inventory() -> void:
	var resting: bool = data.has("shared_inventory") and session.departure.phase == CoopDepartureState.Phase.INTERMISSION
	shared_button.visible = resting
	if not resting: shared_mode = false
	shared_visual.visible = shared_mode
	skills_visual.visible = not shared_mode
	shared_button.text = "返回技能面板" if shared_mode else "公共背包"
	var next: String = str([data.get("shared_inventory", []), data.get("shared_version", 0), data.get("locked", true)])
	if next == shared_signature: return
	shared_signature = next
	_clear(shared_grid)
	for index: int in range(data.get("shared_inventory", []).size()):
		var row: Dictionary = data["shared_inventory"][index]
		var native: Control = CoopSceneVisual.create("res://scenes/package/slot_button.tscn")
		var card: CoopJourneyItemCard = CoopJourneyItemCard.new()
		for child: Node in native.get_children():
			_strip(child)
			native.remove_child(child)
			card.add_child(child)
		native.free()
		card.row = row
		var original: Relic = catalog.get(row["id"])
		card.relic = original.duplicate(true) as Relic if original != null else null
		if card.relic != null and row["upgraded"]: card.relic.leveltip = Relic.LevelTip.LEVELUP
		card.custom_minimum_size = Vector2.ONE * TravelerPackStyle.SLOT_SIDE
		card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		card.disabled = data.get("locked", true) or row["id"].is_empty()
		card.pressed.connect(_shared_request.bind("shared_take", index))
		shared_grid.add_child(card)


func _shared_request(operation: String, index: int) -> void:
	if data.is_empty() or data.get("locked", true) or not shared_mode: return
	session.request_journey_action(operation, index, int(data["version"]), int(data["shared_version"]))
