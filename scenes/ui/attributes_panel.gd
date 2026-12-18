class_name AttributesPanel
extends Control

var stats_controller: StatsController
var attributes_ui: Array[AttributeUI] = []

@onready var primary_grid: GridContainer = $Panel/MarginContainer/VBoxContainer/PrimaryGrid
@onready var combat_grid: GridContainer = $Panel/MarginContainer/VBoxContainer/CombatGrid
@onready var player_health_bar: PlayerHealthBar = $Panel/MarginContainer/VBoxContainer/PlayerHealthBar
@onready var pack_vitals: VBoxContainer = %PackVitals


## 绑定 StatsController，并让一级属性和派生战斗属性使用同一套刷新链路。
func setup() -> void:
	if stats_controller == null:
		return

	_collect_attribute_ui()
	for attribute_ui in attributes_ui:
		attribute_ui.setup(stats_controller)
		if not EventBus.attribute_update.is_connected(attribute_ui.update_value):
			EventBus.attribute_update.connect(attribute_ui.update_value)

	if pack_vitals.visible:
		_bind_pack_vitals()
	elif player_health_bar != null:
		player_health_bar.setup(stats_controller)


func _bind_pack_vitals() -> void:
	_refresh_pack_vitals()
	if not EventBus.player_health_changed.is_connected(_update_pack_health):
		EventBus.player_health_changed.connect(_update_pack_health)
	if not EventBus.player_energy_changed.is_connected(_update_pack_energy):
		EventBus.player_energy_changed.connect(_update_pack_energy)
	if not EventBus.attribute_update.is_connected(_refresh_pack_vitals):
		EventBus.attribute_update.connect(_refresh_pack_vitals)


func _refresh_pack_vitals() -> void:
	if not is_instance_valid(stats_controller):
		return
	_update_pack_health(stats_controller.current_health, stats_controller.get_stat(&"max_health"))
	_update_pack_energy(stats_controller.current_energy, stats_controller.get_stat(&"max_energy"))


func _update_pack_health(current: float, maximum: float) -> void:
	TravelerPackStyle.update_meter(pack_vitals.get_node("Life") as ProgressBar, "生命", current, maximum)


func _update_pack_energy(current: float, maximum: float) -> void:
	TravelerPackStyle.update_meter(pack_vitals.get_node("Energy") as ProgressBar, "能量", current, maximum)


func open_panel() -> void:
	show()


func close_panel() -> void:
	hide()


func _collect_attribute_ui() -> void:
	attributes_ui.clear()
	for child: Node in primary_grid.get_children():
		if child is AttributeUI:
			attributes_ui.append(child as AttributeUI)
	for child: Node in combat_grid.get_children():
		if child is AttributeUI:
			attributes_ui.append(child as AttributeUI)
