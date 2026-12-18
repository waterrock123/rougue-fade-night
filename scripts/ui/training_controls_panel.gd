class_name TrainingControlsPanel
extends PanelContainer

signal infinite_health_toggled(enabled: bool)
signal infinite_energy_toggled(enabled: bool)
signal short_cooldown_toggled(enabled: bool)
signal dummy_reset_requested(health: float, armor: int, poise: float)
signal training_reset_requested()

const STYLE := preload("res://scripts/ui/traveler_pack_style.gd")

@onready var body: VBoxContainer = %Settings
@onready var fold_button: Button = %Fold
@onready var health_field: SpinBox = %HealthField
@onready var armor_field: SpinBox = %ArmorField
@onready var poise_field: SpinBox = %PoiseField


func _ready() -> void:
	var input_style := STYLE.frame(STYLE.OCCUPIED, STYLE.EDGE).duplicate() as StyleBoxFlat
	input_style.content_margin_left = 8.0
	input_style.content_margin_right = 8.0
	for field: SpinBox in [health_field, armor_field, poise_field]:
		var edit := field.get_line_edit()
		edit.add_theme_stylebox_override("normal", input_style)
		edit.add_theme_color_override("font_color", STYLE.INK)
		edit.add_theme_color_override("caret_color", STYLE.INK)
		edit.select_all_on_focus = true
	fold_button.toggled.connect(_set_expanded)
	_bind_toggle(%InfiniteHealth, "无限生命", infinite_health_toggled)
	_bind_toggle(%InfiniteEnergy, "无限能量", infinite_energy_toggled)
	_bind_toggle(%ShortCooldown, "冷却 0.1 秒", short_cooldown_toggled)
	%Apply.pressed.connect(_apply_dummy_settings)
	%Reset.pressed.connect(training_reset_requested.emit)


func setup(health: float, armor: int, poise: float, infinite_health: bool, infinite_energy: bool, short_cooldown: bool) -> void:
	health_field.value = health
	armor_field.value = armor
	poise_field.value = poise
	_set_toggle(%InfiniteHealth, "无限生命", infinite_health)
	_set_toggle(%InfiniteEnergy, "无限能量", infinite_energy)
	_set_toggle(%ShortCooldown, "冷却 0.1 秒", short_cooldown)


func _bind_toggle(button: Button, caption: String, toggle_signal: Signal) -> void:
	button.toggled.connect(func(enabled: bool) -> void:
		_set_toggle(button, caption, enabled)
		toggle_signal.emit(enabled)
	)


func _set_toggle(button: Button, caption: String, enabled: bool) -> void:
	button.set_pressed_no_signal(enabled)
	button.text = "%s · %s" % [caption, "开" if enabled else "关"]
	button.theme_type_variation = &"ParchmentPrimary" if enabled else &"Button"


func _set_expanded(expanded: bool) -> void:
	body.visible = expanded
	fold_button.text = "收起" if expanded else "展开"
	# Fit only the visible content so the folded panel does not block the map below.
	set_size.call_deferred(Vector2(size.x, 0.0))


func _apply_dummy_settings() -> void:
	# Apply typed changes even if the player clicks the button without pressing Enter.
	for field: SpinBox in [health_field, armor_field, poise_field]:
		field.apply()
	dummy_reset_requested.emit(health_field.value, int(armor_field.value), poise_field.value)
