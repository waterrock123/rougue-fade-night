## Isolated editor transactions and native bag UI; no main game or player saves.
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	root.add_child(journey)
	journey.set("resource_cloner", _copy_resource)
	_check(journey.call("configure", [{"peer_id": 1, "character_id": "warrior", "name": "A"}, {"peer_id": 22, "character_id": "wizard", "name": "B"}], 12345), "initialize journey")
	var shared: RefCounted = journey.get("shared_inventory")
	_check(shared.get("slots").size() == 9 and shared.get("version") == 1, "nine initially empty slots")
	for slot: Resource in shared.get("slots"): _check(slot.get("item") == null, "initial empty slot")
	_check_rewards(journey)
	var first: RefCounted = journey.call("get_member", 1)
	var second: RefCounted = journey.call("get_member", 22)
	var item: Resource = _copy_resource(first.get("shop").current_slot[0].item)
	first.get("inventory").slots[0].item = item
	_check(journey.call("act", 1, 11, first.get("version"), "shared_put", 0, 1) == "", "deposit")
	_check(first.get("inventory").slots[0].item == null and shared.get("slots")[0].item == item, "move exact instance without cloning")
	_check(journey.call("act", 22, 11, second.get("version"), "shared_take", 0, 1) != "", "stale global revision rejected")
	for slot: Resource in second.get("inventory").slots: slot.set("item", null)
	_check(journey.call("act", 22, 11, second.get("version"), "shared_take", 0, 2) == "", "teammate withdraws")
	_check(second.get("inventory").slots[0].item == item and shared.get("slots")[0].item == null, "ownership transferred once")
	_check(journey.call("act", 1, 11, first.get("version"), "shared_take", 0, 2) != "", "second claimant cannot duplicate item")
	_check_limits(journey, first, shared, item)
	_check_host_request(journey, first, shared, item)
	await _check_shared_ui(journey, item)
	journey.get("flow").set_ready(1, true)
	journey.get("flow").set_ready(22, true)
	_check(journey.call("advance") and shared.get("slots")[0].item != null, "shared items survive rest departure")
	journey.free()
	resources.clear()
	print("Shared inventory checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_limits(journey: Node, member: RefCounted, shared: RefCounted, item: Resource) -> void:
	var inventory: Resource = member.get("inventory")
	for slot: Resource in shared.get("slots"): slot.set("item", _copy_resource(item))
	inventory.slots[0].item = item
	var version: int = member.get("version")
	_check(journey.call("act", 1, 11, version, "shared_put", 0, shared.get("version")) != "" and inventory.slots[0].item == item and member.get("version") == version, "full shared storage is atomic")
	for slot: Resource in inventory.slots: slot.set("item", item)
	_check(journey.call("act", 1, 11, version, "shared_take", 0, shared.get("version")) != "" and shared.get("slots")[0].item != null, "full private inventory cannot lose shared item")
	shared.get("slots")[0].item = null
	var temporary: Resource = _copy_resource(item)
	temporary.set("is_temporary", true)
	inventory.slots[0].item = temporary
	_check(journey.call("act", 1, 11, version, "shared_put", 0, shared.get("version")) != "", "temporary items rejected")
	journey.get("flow").set_ready(1, true)
	_check(journey.call("act", 1, 11, version, "shared_put", 0, shared.get("version")) != "", "ready players cannot transfer")
	journey.get("flow").set_ready(1, false)
	var snapshot: Dictionary = journey.call("snapshot_for", 22)
	_check(CoopJourneySnapshot.valid(snapshot, [1, 22], 22), "shared rest snapshot accepted")
	snapshot["shared_inventory"].pop_back()
	_check(not CoopJourneySnapshot.valid(snapshot, [1, 22], 22), "wrong capacity rejected")
	snapshot = journey.call("snapshot_for", 22)
	snapshot["shared_version"] = -1
	_check(not CoopJourneySnapshot.valid(snapshot, [1, 22], 22), "bad shared revision rejected")
	var revision: int = shared.get("version")
	journey.get("flow").in_rest = false
	_check(journey.call("act", 1, 11, member.get("version"), "shared_take", 1, revision) != "" and shared.get("version") == revision, "outside rest rejected")
	journey.get("flow").in_rest = true


func _check_shared_ui(journey: Node, item: Resource) -> void:
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	session.get("departure").phase = CoopDepartureState.Phase.INTERMISSION
	var panel: Node = (load("res://scripts/ui/coop_bag_panel.gd") as Script).new()
	panel.set("session", session)
	panel.set("keyword_database", _executable_value(load("res://custom_resource/default_keyword_database.tres")))
	panel.set("catalog_provider", func() -> Array: return [item])
	root.add_child(panel)
	panel.show()
	var snapshot: Dictionary = journey.call("bag_for", 1, false)
	snapshot["message"] = ""
	snapshot["can_sell"] = true
	panel.call("refresh", snapshot)
	panel.get("shared_button").pressed.emit()
	await process_frame
	_check(panel.get("shared_grid").columns == 3 and panel.get("shared_grid").get_child_count() == 9, "native three by three shared UI")
	_check(panel.get("shared_visual").visible and not panel.get("skills_visual").visible, "shared UI replaces skills without overlap")
	_check(not panel.get("shared_visual").get_global_rect().intersects(panel.get("visual").get_global_rect()), "public and private bag panels do not overlap")
	_check(panel.get("shared_grid").get_child(0).has_node("SlotBackground"), "reuse original bag slot visuals")
	panel.get("shared_button").pressed.emit()
	_check(not panel.get("shared_visual").visible and panel.get("skills_visual").visible, "return to skills")
	_check(checks >= 40, "UI and transaction suite completed without interruption")
	panel.free()
	session.free()


func _check_host_request(journey: Node, member: RefCounted, shared: RefCounted, item: Resource) -> void:
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	root.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	session.set("journey", journey)
	for id: int in [1, 22]: session.get("state").add_player(id, str(id), "warrior")
	session.get("departure").phase = CoopDepartureState.Phase.INTERMISSION
	session.get("departure").ticket = 11
	member.get("inventory").slots[0].item = item
	shared.set("version", 150)
	_check(not session.call("_accept_journey_action", 999, 11, "shared_put", 0, member.get("version"), 150), "unregistered sender rejected")
	_check(session.call("_accept_journey_action", 1, 11, "shared_put", 0, member.get("version"), 150), "host accepts shared revision above slot index bound")
	_check(shared.get("version") == 151 and shared.get("slots")[0].item == item, "host broadcasts committed result")
	session.set("journey", null)
	session.free()
