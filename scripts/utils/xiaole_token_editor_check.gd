## Check the merge with synthetic profiles; never open the player's saves.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_check_rewards()
	_check_legacy_records()
	print("Xiaole token: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_rewards() -> void:
	var database := load("res://resource/profile/profile_modifier_database.tres") as ProfileModifierDatabase
	var matches: Array[ProfileModifierData] = []
	for modifier: ProfileModifierData in database.modifiers:
		if modifier.modifier_id in [&"xiaole_mark", &"antique_departure_grant"]:
			matches.append(modifier)
	_check(matches.size() == 1 and matches[0].modifier_id == &"xiaole_mark", "Only the canonical token is registered")
	if matches.size() == 1:
		_check(matches[0].amount == 3.0 and matches[0].modifier_type == ProfileModifierData.ModifierType.STARTING_GOLD, "The token grants 3 starting gold")
		_check(matches[0].activation_mode == ProfileModifierData.ActivationMode.EQUIPPABLE_TOKEN, "The reward must be equipped")
	for id: String in ["met_antique_clerk", "appetite_without_end"]:
		var event := load("res://resource/profile/events/%s.tres" % id) as ProfileEventData
		_check(event.unlock_modifier_ids == [&"xiaole_mark"], id + " unlocks the same token")


func _check_legacy_records() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/profile/profile_data.gd")
	var profile_script := _fixture(source.replace("class_name ProfileData", "@tool"))
	if profile_script == null:
		return
	var profile: Resource = profile_script.new()
	profile.call("load_from_dictionary", {
		"unlocked_modifier_ids": ["antique_departure_grant"],
		"equipped_token_modifier_ids": ["antique_departure_grant"],
	})
	_check(profile.get("unlocked_modifier_ids") == [&"xiaole_mark"], "Old unlock survives")
	_check(profile.get("equipped_token_modifier_ids") == [&"xiaole_mark"], "Old equipped choice survives")
	profile.call("load_from_dictionary", {
		"completed_event_ids": ["met_antique_clerk", "appetite_without_end"],
		"unlocked_modifier_ids": ["antique_departure_grant", "xiaole_mark", "other_token"],
		"equipped_token_modifier_ids": ["antique_departure_grant", "other_token", "xiaole_mark"],
	})
	_check(profile.get("unlocked_modifier_ids") == [&"xiaole_mark", &"other_token"], "Duplicate unlocks merge")
	_check(profile.get("equipped_token_modifier_ids") == [&"xiaole_mark", &"other_token"], "Duplicate slots merge without altering other choices")
	_check(profile.call("has_completed_event", &"met_antique_clerk") and profile.call("has_completed_event", &"appetite_without_end"), "Both event records survive")
	_check(not profile.call("unlock_modifier", &"xiaole_mark"), "Completing another event cannot grant a second copy")
	var snapshot: Dictionary = profile.call("to_dictionary")
	_check(snapshot["equipped_token_modifier_ids"] == ["xiaole_mark", "other_token"], "Next save only writes the canonical ID")
	profile.call("load_from_dictionary", {"unlocked_modifier_ids": ["antique_departure_grant"]})
	_check(profile.get("equipped_token_modifier_ids").is_empty(), "An unlocked but unequipped token is not auto-equipped")
