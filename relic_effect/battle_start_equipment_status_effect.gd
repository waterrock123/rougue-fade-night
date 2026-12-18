class_name BattleStartEquipmentStatusEffect
extends RelicEffect

@export var required_relic_ids: Array[String] = []
@export var status_data: StatusData

var _pending_callbacks: Dictionary = {}


func on_activate(context: RelicContext, effect_key) -> void:
	if context == null or not (context.owner is Entity) or context.relic_controller == null:
		return
	if EventBus.is_battle_active or status_data == null or required_relic_ids.is_empty():
		return

	var key := _make_key(context, effect_key)
	if _pending_callbacks.has(key):
		return
	var callback := _on_battle_started.bind(context.owner, context.relic_controller, key, context.own_relic)
	_pending_callbacks[key] = callback
	EventBus.battle_started.connect(callback, CONNECT_ONE_SHOT)


func on_deactivate(context: RelicContext, effect_key) -> void:
	if context == null or not is_instance_valid(context.owner):
		return
	var key := _make_key(context, effect_key)
	if not _pending_callbacks.has(key):
		return
	var callback: Callable = _pending_callbacks[key]
	if EventBus.battle_started.is_connected(callback):
		EventBus.battle_started.disconnect(callback)
	_pending_callbacks.erase(key)


func _on_battle_started(owner: Entity, relic_controller: RelicController, key: String, item: Relic) -> void:
	_pending_callbacks.erase(key)
	if not is_instance_valid(owner) or owner.is_dead or not is_instance_valid(relic_controller):
		return
	var equipment := relic_controller.equipment_inventory
	if equipment == null or not _has_required_equipment(equipment.equip_slots):
		return
	var status_controller := owner.get_status_controller()
	if status_controller == null or status_controller.has_status(status_data.id):
		return

	# Snapshot the loadout once. The combat actor owns the buff, not the equipment slot.
	if status_controller.add_status(status_data, owner, status_data.id, 1, INF, false, false) != null:
		EventBus.combat_item_triggered.emit(owner, item)


func _has_required_equipment(equip_slots: Array[Slot]) -> bool:
	var equipped_ids: Dictionary = {}
	for slot: Slot in equip_slots:
		if slot != null and slot.item != null:
			equipped_ids[slot.item.id] = true
	for relic_id: String in required_relic_ids:
		if not equipped_ids.has(relic_id):
			return false
	return not required_relic_ids.is_empty()


func _make_key(context: RelicContext, effect_key) -> String:
	return "%d:%s" % [context.owner.get_instance_id(), str(effect_key)]
