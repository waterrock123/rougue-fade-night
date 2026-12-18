class_name PauseMenu
extends ReturnPrompt

func _ready() -> void:
	super._ready()
	canceled.connect(_on_resume_btn_pressed)
	confirmed.connect(_on_exit_btn_pressed)


func _on_resume_btn_pressed() -> void:
	EventBus.game_paused.emit(false)
	EventBus.change_bag.emit()
	get_tree().paused = false


func _on_exit_btn_pressed() -> void:
	get_tree().paused = false
	ResourceLocator.go_to_hub_scene()
