## Check modal layout and input without starting the hub or a run.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const PROMPT_SCENE := "res://scenes/ui/return_prompt.tscn"
const PROMPT_SCRIPT := "res://scripts/ui/return_prompt.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	await _check_shared_prompt()
	_check_run_layer()
	print("Return prompt: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_shared_prompt() -> void:
	var packed := load(PROMPT_SCENE) as PackedScene
	var prompt := packed.instantiate() as Control
	var script := _fixture(FileAccess.get_file_as_string(PROMPT_SCRIPT).replace("class_name ReturnPrompt", "@tool"))
	if script == null:
		prompt.free()
		return
	prompt.set_script(script)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	viewport.add_child(prompt)
	var safe := prompt.get_node("%SafeButton") as Button
	var leave := prompt.get_node("%ReturnButton") as Button
	var outcomes: Array[String] = []
	prompt.connect("canceled", func() -> void: outcomes.append("cancel"))
	prompt.connect("confirmed", func() -> void: outcomes.append("confirm"))
	prompt.call("open", false)
	await process_frame
	await process_frame
	_check_layout(viewport, prompt, safe, leave)
	_check(not prompt.get_node("%Shade").visible, "Battle does not apply a second dimmer")
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	prompt.call("_input", escape)
	_check(not prompt.visible and outcomes == ["cancel"], "Esc closes the prompt without triggering return")
	prompt.call("set_copy", "大厅", "离开大厅", "是否返回主菜单？", "留在大厅", "返回主菜单")
	prompt.call("open")
	_check(prompt.get_node("%Shade").visible, "Hub dims the background once")
	_check(safe.text == "留在大厅" and leave.text == "返回主菜单", "Hub retains separate stay and return actions")
	leave.pressed.emit()
	_check(not prompt.visible and outcomes == ["cancel", "confirm"], "Return only fires from the exit button")
	viewport.free()


func _check_layout(viewport: SubViewport, prompt: Control, safe: Button, leave: Button) -> void:
	var card := prompt.get_node("Center/Card") as PanelContainer
	var rect := card.get_global_rect()
	_check(rect.get_center().distance_to(Vector2(viewport.size) / 2.0) <= 1.0, "Card is centered")
	var style := card.get_theme_stylebox("panel") as StyleBoxFlat
	_check(style.bg_color.a == 1.0, "Parchment remains readable over the open bag")
	_check(rect.encloses(safe.get_global_rect()) and rect.encloses(leave.get_global_rect()), "Actions are inside the card")
	_check(not safe.get_global_rect().intersects(leave.get_global_rect()), "Resume and return cannot overlap")
	_check(viewport.gui_get_focus_owner() == safe, "Default keyboard focus is on the safe action")
	_check(safe.get_node(safe.focus_next) == prompt.get_node("%CloseButton"), "Tab remains within the modal")


func _check_run_layer() -> void:
	var run := (load("res://scenes/run/run.tscn") as PackedScene).instantiate()
	var layer := run.get_node("PauseLayer") as CanvasLayer
	var menu := layer.get_node("PauseMenu") as Control
	var top := run.get_node("TopBar") as CanvasLayer
	_check(layer.layer > top.layer, "Pause is above the inventory and top bar")
	_check(menu.process_mode == Node.PROCESS_MODE_ALWAYS and not menu.visible, "Pause starts hidden but keeps accepting input while paused")
	run.free()
