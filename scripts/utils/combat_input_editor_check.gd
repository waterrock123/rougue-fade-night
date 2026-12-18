extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const PLAYER_PATH := "res://scripts/entity/player.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path: String in [PLAYER_PATH, "res://scripts/utils/spell_button.gd", "res://scripts/hub/coop_departure_panel.gd"]:
		var script := load(path) as GDScript
		_check(script != null and script.reload(true) == OK, path)
	_check_actions()
	print("Combat input: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_actions() -> void:
	var source := """@tool
extends RefCounted
var _combat_presses := {}
var over := false
var down := false
var up := false
var calls := []
var previewing_ability: RefCounted = RefCounted.new()
var abilities := [previewing_ability]
func _pointer_over_ui(): return over
func can_act(): return true
func is_action_pressed(_action): return not up
func is_action_just_pressed(_action): return down
func is_action_just_released(_action): return up
func begin_ability_preview_by_idx(_idx): calls.append("press")
func trigger_held_ability_by_idx(_idx): calls.append("held")
func cancel_ability_preview(): calls.append("cancel")
func release_ability_preview_by_idx(_idx): calls.append("release")
func show_action_tip(_text, _key): pass
"""
	var handler := _function_source(PLAYER_PATH, "_handle_ability_action")
	source += handler.replace("Input.", "").replace("ability_controller.", "").replace("FloatText.", "")
	var script := _fixture(source.replace("\r", ""))
	if script == null: return
	var actor = script.new()
	var action := &"ability_1"
	actor.down = true
	actor._handle_ability_action(action, 0)
	actor.down = false
	actor._handle_ability_action(action, 0)
	_check(actor.calls.is_empty(), "GUI press and drag cannot start firing")
	actor._combat_presses[action] = true
	actor.down = true
	actor._handle_ability_action(action, 0)
	actor.down = false
	actor._handle_ability_action(action, 0)
	actor.over = true
	actor._handle_ability_action(action, 0)
	actor.up = true
	actor._handle_ability_action(action, 0)
	_check(actor.calls == ["press", "held", "cancel"], "Mouse release over UI cancels aim")
	_check(actor._combat_presses.is_empty(), "Release disarms input")
	actor._combat_presses[action] = false
	actor._handle_ability_action(action, 0)
	_check(actor.calls.back() == "release", "Keyboard release ignores pointer location")
