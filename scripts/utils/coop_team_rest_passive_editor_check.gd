## Editor-only four-member reward/rest fixtures, no player saves or main scene.
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_ownership()
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	root.add_child(journey)
	journey.set("resource_cloner", _copy_resource)
	var roster: Array = []
	for id: int in [1, 22, 23, 24]:
		roster.append({"peer_id": id, "character_id": "scount" if id in [22, 23] else "warrior", "name": str(id)})
	_check(journey.call("configure", roster, 12345), "four independent members")
	_check(journey.get("flow").finish_battle(11), "begin reward barrier")
	for id: int in [1, 22, 23, 24]:
		var member: RefCounted = journey.call("get_member", id)
		member.get("rewards").assign(["passive:044" if id in [22, 23] else "strength"])
		_check(journey.call("act", id, 11, member.get("version"), "reward", 0) == "", "choose reward")
		if id != 24:
			for peer: RefCounted in journey.get("members").values(): _check(peer.get("free_refresh_count") == 0, "no grant before all members finish")
	for member: RefCounted in journey.get("members").values():
		_check(member.get("free_refresh_count") == 2 and member.call("refresh_price") == 0, "two owners grant two free refreshes to everyone")
		member.call("refresh_preview")
		_check(member.get("free_refresh_count") == 2, "preview rebuild cannot grant again")
	journey.call("_grant_team_rest_bonuses")
	for member: RefCounted in journey.get("members").values(): _check(member.get("free_refresh_count") == 2, "same rest ticket is idempotent")
	var first: RefCounted = journey.call("get_member", 1)
	first.set("gold", 0)
	_check(journey.call("act", 1, 11, first.get("version"), "refresh", 0) == "" and first.get("free_refresh_count") == 1 and first.get("gold") == 0, "real refresh spends one charge without gold")
	var snapshot: Dictionary = journey.call("snapshot_for", 1)
	_check(snapshot["free_refresh_count"] == 1 and CoopJourneySnapshot.valid(snapshot, [1, 22, 23, 24], 1), "existing UI snapshot carries correct remaining charges")
	for id: int in [1, 22, 23, 24]: journey.get("flow").set_ready(id, true)
	_check(journey.call("advance"), "leave rest")
	_check(journey.get("flow").finish_battle(12), "next battle reward barrier")
	for member: RefCounted in journey.get("members").values(): member.get("rewards").assign(["strength"])
	for id: int in [1, 22, 23, 24]:
		var member: RefCounted = journey.call("get_member", id)
		_check(journey.call("act", id, 12, member.get("version"), "reward", 0) == "", "next reward")
	_check(first.get("free_refresh_count") == 3, "next rest adds two and preserves unspent charges")
	journey.free()
	resources.clear()
	print("Coop team rest passive checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_ownership() -> void:
	var scout: CoopSkillProgression = CoopSkillProgression.new()
	scout.configure("scount")
	var warrior: CoopSkillProgression = CoopSkillProgression.new()
	warrior.configure("warrior")
	_check(scout.acquire("passive:044"), "scout can acquire new passive")
	_check(not scout.acquire("passive:044"), "duplicate passive rejected")
	_check(not warrior.acquire("passive:044"), "other character cannot acquire it")
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	for index: int in range(10): _check(not warrior.options(0, random, 5).has("passive:044"), "other character reward pool excludes it")
	var skill: Resource = _executable_value(load("res://passive_skill/044_well_connected.tres"))
	var reward: Resource = (load("res://scripts/level_up/reward_grant_passive_skill.gd") as Script).new()
	reward.set("skill_data", skill)
	_check(not reward.call("is_available", null), "single player reward pool rejects coop-only passive")
