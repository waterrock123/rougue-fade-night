class_name TagEffectUI
extends PanelContainer

const TAG_EFFECT_TOOLTIP_SCENE := preload("res://scenes/ui/tag_effect_tooltip.tscn")

@onready var item_container: VBoxContainer = %ItemList

var bound_controller: TagEffectController
var wants_open := false


func _ready() -> void:
	close_panel()


func bind_controller(controller: TagEffectController) -> void:
	if is_instance_valid(bound_controller) and bound_controller.tag_effects_changed.is_connected(refresh):
		bound_controller.tag_effects_changed.disconnect(refresh)
	bound_controller = controller
	if is_instance_valid(bound_controller):
		bound_controller.tag_effects_changed.connect(refresh)
		refresh(bound_controller.get_snapshots())
	else:
		refresh([])


func open_panel() -> void:
	wants_open = true
	_apply_visibility()


func close_panel() -> void:
	wants_open = false
	_apply_visibility()


func refresh(snapshots: Array) -> void:
	for child in item_container.get_children():
		item_container.remove_child(child)
		child.queue_free()

	for snapshot: Variant in snapshots:
		# Possession alone is not activation; the authoritative snapshot decides.
		if not snapshot is Dictionary or not bool(snapshot.get("is_active", false)):
			continue
		var item := TAG_EFFECT_TOOLTIP_SCENE.instantiate() as TagEffectTooltip
		item_container.add_child(item)
		item.setup(snapshot as Dictionary)
	_apply_visibility()


func _apply_visibility() -> void:
	visible = wants_open and item_container.get_child_count() > 0
