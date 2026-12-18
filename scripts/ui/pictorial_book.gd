class_name PictorialBook
extends Control

signal closed

## 从大厅打开时由大厅自行回收；从主菜单打开时维持原本的返回主菜单行为。
@export var return_to_home_on_exit: bool = true

enum BookType {
	EQUIPMENT,
	ACTIVE_SKILL,
	PASSIVE_SKILL,
	EVENT_RECORD,
}

const EQUIPMENT_ITEM_SCENE := preload("res://scenes/ui/pictorial_equipment_ui.tscn")
const ACTIVE_SKILL_ITEM_SCENE := preload("res://scenes/ui/pictorial_active_skill_ui.tscn")
const PASSIVE_SKILL_ITEM_SCENE := preload("res://scenes/ui/pictorial_passive_skill_ui.tscn")
const EQUIPMENT_DETAIL_SCENE := preload("res://scenes/ui/equipment_book_detail_ui.tscn")
const ACTIVE_SKILL_DETAIL_SCENE := preload("res://scenes/ui/active_skill_book_detail.tscn")
const PASSIVE_SKILL_DETAIL_SCENE := preload("res://scenes/ui/passive_skill_book_detail.tscn")

@export var relic_root_folder: String = "res://relics"
@export var active_skill_folder: String = "res://activate_skill"
@export var passive_skill_folder: String = "res://passive_skill"

@onready var chapter_tabs: HBoxContainer = %ChapterTabs
@onready var index_title: Label = %IndexTitle
@onready var index_count: Label = %IndexCount
@onready var item_scroll: ScrollContainer = %PictorialBookBar
@onready var item_list: VBoxContainer = %ItemList
@onready var detail_container: MarginContainer = %DetailContainer
@onready var exit_button: Button = %ExitButton
@onready var skill_tree_button: Button = %SkillTreeButton
@onready var skill_tree_panel: SkillTreePanel = $SkillTreePanel

var current_type: int = BookType.EQUIPMENT
var relics: Array[Relic] = []
var active_skills: Array[ActiveSkillData] = []
var passive_skills: Array[PassiveSkillData] = []
var current_items: Array[Control] = []


func _ready() -> void:
	_connect_buttons()
	_load_all_data()
	if skill_tree_panel != null:
		skill_tree_panel.setup(active_skills, passive_skills)
		if not skill_tree_panel.closed.is_connected(_on_skill_tree_closed):
			skill_tree_panel.closed.connect(_on_skill_tree_closed)
	_show_type(BookType.EQUIPMENT)


func _connect_buttons() -> void:
	for type: int in BookType.values():
		var tab := chapter_tabs.get_child(type) as Button
		tab.pressed.connect(_on_chapter_pressed.bind(type))
	if exit_button != null and not exit_button.pressed.is_connected(_on_exit_button_pressed):
		exit_button.pressed.connect(_on_exit_button_pressed)
	if skill_tree_button != null and not skill_tree_button.pressed.is_connected(_on_skill_tree_button_pressed):
		skill_tree_button.pressed.connect(_on_skill_tree_button_pressed)


# 图鉴只读取静态资源，不依赖 Run，因此主菜单也可以直接打开。
func _load_all_data() -> void:
	relics = _load_relics()
	active_skills = _load_active_skills()
	passive_skills = _load_passive_skills()


func _show_type(type: int) -> void:
	current_type = type
	_refresh_tabs()
	_clear_list()
	_clear_detail()
	item_scroll.scroll_vertical = 0

	match current_type:
		BookType.EQUIPMENT:
			_build_relic_list()
		BookType.ACTIVE_SKILL:
			_build_active_skill_list()
		BookType.PASSIVE_SKILL:
			_build_passive_skill_list()
		BookType.EVENT_RECORD:
			_build_event_record_list()

	var tab := chapter_tabs.get_child(current_type) as Button
	index_title.text = tab.text
	index_count.text = "%d 条" % current_items.size()
	_select_first_item()


func _build_relic_list() -> void:
	for relic in relics:
		var item := EQUIPMENT_ITEM_SCENE.instantiate() as PictorialEquipmentUI
		item_list.add_child(item)
		item.setup(relic)
		item.selected.connect(_on_relic_selected)
		current_items.append(item)


func _build_active_skill_list() -> void:
	for skill_data in active_skills:
		var item := ACTIVE_SKILL_ITEM_SCENE.instantiate() as PictorialSkillUI
		item_list.add_child(item)
		item.setup(skill_data)
		item.selected.connect(_on_skill_selected)
		current_items.append(item)


func _build_passive_skill_list() -> void:
	for skill_data in passive_skills:
		var item := PASSIVE_SKILL_ITEM_SCENE.instantiate() as PictorialSkillUI
		item_list.add_child(item)
		item.setup(skill_data)
		item.selected.connect(_on_skill_selected)
		current_items.append(item)


## 只展示已经完成的局外事件，让“收录”成为可见的长期进度。
func _build_event_record_list() -> void:
	var completed_events: Array[ProfileEventData] = ProfileManager.get_completed_events()
	if completed_events.is_empty():
		var empty_label := Label.new()
		empty_label.text = "尚未收录任何事件记录。\n\n在大厅与可交互 NPC 对话后，新的记录会出现在这里。"
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_label.add_theme_font_size_override("font_size", 26)
		item_list.add_child(empty_label)
		return
	for event_data: ProfileEventData in completed_events:
		var record_button := Button.new()
		record_button.text = "记录 · %s" % event_data.display_name
		record_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		record_button.custom_minimum_size.y = 78.0
		record_button.toggle_mode = true
		record_button.theme_type_variation = &"ArchiveRow"
		record_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		record_button.add_theme_font_size_override("font_size", 24)
		item_list.add_child(record_button)
		record_button.pressed.connect(_on_event_record_selected.bind(record_button, event_data))
		current_items.append(record_button)


func _on_event_record_selected(record_button: Button, event_data: ProfileEventData) -> void:
	_set_selected_item(record_button)
	_clear_detail()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_container.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 20)
	scroll.add_child(content)
	var title := Label.new()
	title.text = event_data.display_name
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 42)
	content.add_child(title)
	var detail_label := Label.new()
	detail_label.text = event_data.description
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.add_theme_font_size_override("font_size", 28)
	content.add_child(detail_label)


func _select_first_item() -> void:
	if current_items.is_empty():
		return

	var first_item := current_items[0]
	match current_type:
		BookType.EQUIPMENT:
			var equipment_item := first_item as PictorialEquipmentUI
			if equipment_item != null:
				_on_relic_selected(equipment_item, equipment_item.relic)
		BookType.EVENT_RECORD:
			var record_button := first_item as Button
			var completed_events: Array[ProfileEventData] = ProfileManager.get_completed_events()
			if record_button != null and not completed_events.is_empty():
				_on_event_record_selected(record_button, completed_events[0])
		_:
			var skill_item := first_item as PictorialSkillUI
			if skill_item != null:
				_on_skill_selected(skill_item, skill_item.skill_data)


func _on_relic_selected(ui: PictorialEquipmentUI, relic: Relic) -> void:
	_set_selected_item(ui)
	_clear_detail()
	var detail := EQUIPMENT_DETAIL_SCENE.instantiate() as PictorialEquipmentBookDetail
	detail_container.add_child(detail)
	detail.setup(relic)


func _on_skill_selected(ui: PictorialSkillUI, skill_data: SkillData) -> void:
	_set_selected_item(ui)
	_clear_detail()

	var detail_scene := ACTIVE_SKILL_DETAIL_SCENE if skill_data is ActiveSkillData else PASSIVE_SKILL_DETAIL_SCENE
	var detail := detail_scene.instantiate() as PictorialSkillBookDetail
	detail_container.add_child(detail)
	detail.setup(skill_data)


func _set_selected_item(selected_item: Control) -> void:
	for item in current_items:
		if item is PictorialEquipmentUI:
			(item as PictorialEquipmentUI).set_selected(item == selected_item)
		elif item is PictorialSkillUI:
			(item as PictorialSkillUI).set_selected(item == selected_item)
		elif item is Button:
			(item as Button).set_pressed_no_signal(item == selected_item)


func _on_chapter_pressed(type: int) -> void:
	if type == current_type:
		_refresh_tabs()
		return
	_show_type(type)


func _on_exit_button_pressed() -> void:
	if return_to_home_on_exit:
		ResourceLocator.go_to_home_scene()
		return
	closed.emit()
	queue_free()


func _on_skill_tree_button_pressed() -> void:
	# 等当前按钮释放鼠标后再打开子页面，避免打开瞬间沿用旧点击事件。
	call_deferred("_open_skill_tree_panel")


func _open_skill_tree_panel() -> void:
	if skill_tree_panel != null:
		# 技能树是图鉴上的子页面，打开时保留图鉴数据和当前分类。
		skill_tree_panel.open_panel()


func _on_skill_tree_closed() -> void:
	# 关闭技能树后显式恢复图鉴主体，避免被当成退出图鉴处理。
	show()


func _refresh_tabs() -> void:
	for type: int in BookType.values():
		var tab := chapter_tabs.get_child(type) as Button
		tab.set_pressed_no_signal(type == current_type)


func _clear_list() -> void:
	current_items.clear()
	for child in item_list.get_children():
		item_list.remove_child(child)
		child.queue_free()


func _clear_detail() -> void:
	if detail_container == null:
		return

	for child in detail_container.get_children():
		detail_container.remove_child(child)
		child.queue_free()


func _load_relics() -> Array[Relic]:
	var resources: Array[Resource] = []
	_collect_resources(relic_root_folder, resources)

	var result: Array[Relic] = []
	for resource in resources:
		if resource is Relic:
			result.append(resource as Relic)

	result.sort_custom(Callable(self, "_sort_relics"))
	return result


func _load_active_skills() -> Array[ActiveSkillData]:
	var resources: Array[Resource] = []
	_collect_resources(active_skill_folder, resources)

	var result: Array[ActiveSkillData] = []
	for resource in resources:
		if resource is ActiveSkillData:
			result.append(resource as ActiveSkillData)

	result.sort_custom(Callable(self, "_sort_skills"))
	return result


func _load_passive_skills() -> Array[PassiveSkillData]:
	var resources: Array[Resource] = []
	_collect_resources(passive_skill_folder, resources)

	var result: Array[PassiveSkillData] = []
	for resource in resources:
		if resource is PassiveSkillData:
			result.append(resource as PassiveSkillData)

	result.sort_custom(Callable(self, "_sort_skills"))
	return result


# 递归扫描资源文件夹，后续新增资源只要放进对应目录就会进入图鉴。
func _collect_resources(folder_path: String, result: Array[Resource]) -> void:
	var dir := DirAccess.open(folder_path)
	if dir == null:
		return

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while not file_name.is_empty():
		if file_name.begins_with("."):
			file_name = dir.get_next()
			continue

		var full_path := folder_path.path_join(file_name)
		if dir.current_is_dir():
			_collect_resources(full_path, result)
		elif _is_resource_file(file_name):
			var resource := load(full_path) as Resource
			if resource != null:
				result.append(resource)

		file_name = dir.get_next()
	dir.list_dir_end()


func _is_resource_file(file_name: String) -> bool:
	var extension := file_name.get_extension().to_lower()
	return extension == "tres" or extension == "res"


func _sort_relics(a: Relic, b: Relic) -> bool:
	if a.level != b.level:
		return a.level < b.level
	return _resource_sort_key(a.id, a.relic_name) < _resource_sort_key(b.id, b.relic_name)


func _sort_skills(a: SkillData, b: SkillData) -> bool:
	return _resource_sort_key(String(a.id), a.skill_name) < _resource_sort_key(String(b.id), b.skill_name)


func _resource_sort_key(id_text: String, fallback_name: String) -> String:
	if not id_text.is_empty():
		return id_text
	return fallback_name
