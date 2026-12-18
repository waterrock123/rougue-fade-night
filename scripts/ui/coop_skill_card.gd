## 私人技能图标。拖放只提交索引意图，锁定、容量、归属仍由房主验证。
class_name CoopSkillCard
extends Button

signal toggled_skill(index: int)
signal moved_skill(index: int, target: int)
var owned_index: int = -1
var target_slot: int = -1
var editable: bool = false
var drag_token: int = 0
var source: Resource
var caption: String = ""
var description: String = ""
var slot_number: int = 0
var fixed: bool = false
var unavailable: bool = false


func _ready() -> void:
	custom_minimum_size = TravelerPackStyle.CARRIED_SKILL_SIZE if slot_number > 0 else TravelerPackStyle.RESERVE_SKILL_SIZE
	focus_mode = Control.FOCUS_NONE
	var native := CoopSceneVisual.create("res://scenes/ui/skill_loadout_slot.tscn") as PanelContainer
	add_child(native)
	native.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var texture := source.get("icon") as Texture2D if source != null else null
	TravelerPackStyle.configure_loadout_tile(native, texture, slot_number, fixed, unavailable)
	tooltip_text = " " if source != null else ("技能槽尚未解锁" if unavailable else "")
	pressed.connect(func() -> void:
		if editable and owned_index >= 0: toggled_skill.emit(owned_index))


func _make_custom_tooltip(_text: String) -> Object:
	if source == null:
		var hint := Label.new()
		hint.text = _text
		return hint
	var entry: SkillEntry = SkillEntry.new()
	entry.skill_data = source
	var tooltip: SkillToolTipPanel = FloatText.SKILL_TOOL_TIP_PANEL.instantiate()
	tooltip.set_skill(entry)
	return tooltip


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if editable and owned_index >= 0: toggled_skill.emit(owned_index)
		accept_event()


func _get_drag_data(_position: Vector2) -> Variant:
	if not editable or owned_index < 0: return null
	var hint: Label = Label.new()
	hint.text = caption
	set_drag_preview(hint)
	return {"kind": "coop_skill", "owner": drag_token, "index": owned_index}


func _can_drop_data(_position: Vector2, data: Variant) -> bool:
	return editable and target_slot >= 0 and data is Dictionary and data.get("kind") == "coop_skill" and data.get("owner") == drag_token and data.get("index") is int


func _drop_data(_position: Vector2, data: Variant) -> void:
	if _can_drop_data(_position, data): moved_skill.emit(data["index"], target_slot)
