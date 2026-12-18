class_name ShopEquipButton
extends "res://scripts/rest_period/shop_card_view.gd"

signal purchase_requested(slot_index: int)
signal purchase_focus_requested(slot_index: int)

var slot_: Slot
var slot_index: int = -1


func _ready() -> void:
	super._ready()
	button_mask = MOUSE_BUTTON_MASK_LEFT
	set_slot(slot_)


func set_slot(new_slot: Slot, free_choice: bool = false) -> void:
	slot_ = new_slot
	if is_empty():
		display_item(null, 0, 0)
		set_purchase_pending(false)
		set_payment(0)
		set_owned_match_highlight(false)
		return

	var item := get_item()
	item.initialize_shop_price_reference()
	display_item(item, maxi(item.price, 0), item.get_shop_original_price(), free_choice)


func clear_relic() -> void:
	if slot_ != null:
		slot_.item = null
	set_slot(slot_)


func is_empty() -> bool:
	return get_item() == null


func get_item() -> Relic:
	return slot_.item if slot_ != null else null


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if disabled or click == null or click.button_index != MOUSE_BUTTON_LEFT or not click.pressed:
		return

	accept_event()
	if is_purchase_pending and not is_empty() and can_afford():
		purchase_requested.emit(slot_index)
	else:
		purchase_focus_requested.emit(slot_index)
