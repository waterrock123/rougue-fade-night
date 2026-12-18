class_name ReturnPrompt
extends Control

signal confirmed
signal canceled

@onready var shade: ColorRect = %Shade
@onready var safe_button: Button = %SafeButton
@onready var return_button: Button = %ReturnButton


func _ready() -> void:
	var close_button: Button = %CloseButton
	safe_button.pressed.connect(_dismiss)
	close_button.pressed.connect(_dismiss)
	return_button.pressed.connect(_confirm_return)
	var controls: Array[Button] = [close_button, return_button, safe_button]
	for index: int in range(controls.size()):
		var button := controls[index]
		button.focus_next = button.get_path_to(controls[(index + 1) % controls.size()])
		button.focus_previous = button.get_path_to(controls[posmod(index - 1, controls.size())])


func set_copy(context: String, heading: String, detail: String, safe_text: String, return_text: String) -> void:
	(%Context as Label).text = context
	(%Heading as Label).text = heading
	(%Detail as Label).text = detail
	safe_button.text = safe_text
	return_button.text = return_text


func open(dim_background: bool = true) -> void:
	shade.visible = dim_background
	show()
	safe_button.grab_focus()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		_dismiss()


func _dismiss() -> void:
	hide()
	canceled.emit()


func _confirm_return() -> void:
	hide()
	confirmed.emit()
