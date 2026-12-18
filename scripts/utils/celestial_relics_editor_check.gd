## Editor-only coverage. The fixtures do not start a battle or touch real saves.
extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const TARGETS := "res://scripts/relic/combat_relic_targets.gd"
const SUN := "res://scripts/ability/manifest/solar_bombardment_manifest.gd"
const STAR_SET := "res://relic_effect/battle_start_equipment_status_effect.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_check_resources()
	_check_targets()
	_check_bombardment()
	_check_kill_growth()
	print("Celestial relics: %d checks, %d failed." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_resources() -> void:
	var star := load("res://relics/level_5/211_星之环.tres") as Resource
	var moon := load("res://relics/level_5/212_月之珥.tres") as Resource
	var sun := load("res://relics/level_6/213_日之冕.tres") as Resource
	if star == null or moon == null or sun == null:
		_check(false, "All three relics load")
		return
	var star_effects: Array = star.get("effects")
	var moon_effects: Array = moon.get("effects")
	var sun_effects: Array = sun.get("effects")
	_check(star_effects[0].get("add_stats") == {"intelligence": 4, "charm": 2}, "Star static stats")
	_check(star_effects[1].get("radius") == 160.0 and star_effects[1].get("primary_stat_bonus") == 2.0, "Star aura settings")
	_check_star_set(star, moon, sun)
	_check(moon_effects[0].get("add_stats") == {"dexterity": 3, "strength": 3}, "Moon static stats")
	_check(moon_effects[1].get("add_derived_stats")["max_energy"] == {"type": "percent", "value": 0.5}, "Moon adds 50% maximum energy")
	_check(is_equal_approx(moon.get("great_effects")[0].get("base_crit_per_kill"), 0.002), "Moon kill bonus is 0.2 percentage points")
	_check(sun_effects[0].get("add_stats") == {"intelligence": 5, "strength": 5}, "Sun static stats")
	_check(sun_effects[1].get("add_derived_stats")["max_health"] == {"type": "percent", "value": 0.5}, "Sun adds 50% maximum health")
	var manifest := sun.get("great_effects")[0].get("manifest_scene") as PackedScene
	var zone := manifest.instantiate() if manifest != null else null
	_check(zone != null and zone.get("radius") == 96.0 and zone.get("field_seconds") == 5, "Upgraded Sun loads the tunable field scene")
	if zone != null:
		zone.free()


func _check_star_set(star: Resource, moon: Resource, sun: Resource) -> void:
	var upgrades: Array = star.get("great_effects")
	var upgrade_script := load(STAR_SET) as GDScript
	if upgrades.size() != 1 or upgrades[0].get_script() != upgrade_script:
		_check(false, "Star set bonus is registered as an upgrade")
		return
	var required_ids: Array[String] = upgrades[0].get("required_relic_ids")
	var status: Resource = upgrades[0].get("status_data")
	_check(required_ids == [moon.get("id"), sun.get("id")], "Star requires both matching relic IDs")
	_check(status.get("duration") < 0.0 and status.get("polarity") == 1, "Star set bonus is a positive battle-length status")
	_check(status.get("effects")[0].get("stat_values") == {
		"charm": 5, "constitution": 5, "dexterity": 5, "intelligence": 5,
		"luck": 5, "speed": 5, "strength": 5,
	}, "Star set bonus grants +5 to the seven primary stats")

	var predicate_source := _function_source(STAR_SET, "_has_required_equipment")
	predicate_source = predicate_source.replace("Array[Slot]", "Array").replace("slot: Slot", "slot")
	var script := _fixture("@tool\nextends RefCounted\nvar required_relic_ids: Array[String]\n" + predicate_source)
	if script == null:
		return
	var fixture: RefCounted = script.new()
	fixture.set("required_relic_ids", required_ids)
	var moon_slot := {"item": moon}
	var sun_slot := {"item": sun}
	var other_slot := {"item": star}
	_check(not fixture.call("_has_required_equipment", [null, {"item": null}]), "Empty equipment slots do not count")
	_check(not fixture.call("_has_required_equipment", [moon_slot, other_slot]), "Moon alone does not qualify")
	_check(not fixture.call("_has_required_equipment", [sun_slot, other_slot]), "Sun alone does not qualify")
	_check(fixture.call("_has_required_equipment", [sun_slot, null, moon_slot]), "Both relics qualify regardless of slot order")


func _check_targets() -> void:
	var target_source := FileAccess.get_file_as_string(TARGETS)
	var targets := _fixture("@tool\n" + target_source.replace("Entity", "Node2D"))
	var actor := _fixture("@tool\nextends Node2D\nvar is_dead := false\nvar stats_controller: Variant\nfunc is_player_side() -> bool:\n\treturn is_in_group(&\"player\") or is_in_group(&\"player_ally\")\nfunc is_enemy_side() -> bool:\n\treturn is_in_group(&\"enemy\")\n")
	if targets == null or actor == null:
		return
	var owner := _spawn_stub(actor, Vector2(10, 0), [&"player"])
	var query: RefCounted = targets.new()
	_check(query.call("nearest_enemy_position", owner) == owner.position, "Without enemies the strike targets the owner")
	_check(query.call("nearby_allies", owner, owner.position, 160.0, false).is_empty(), "Star cannot trigger from its own wearer")
	var neutral := _spawn_stub(actor, Vector2(12, 0), [])
	var ally := _spawn_stub(actor, Vector2(30, 0), [&"player_ally", &"summon_pet"])
	var enemy := _spawn_stub(actor, Vector2(62, 0), [&"enemy"])
	var distant := _spawn_stub(actor, Vector2(160, 0), [&"enemy"])
	_check(query.call("nearest_enemy_position", owner) == enemy.position, "Nearest living enemy wins over allies and map objects")
	_check(query.call("nearby_enemies", owner, owner.position, 96.0) == [enemy], "Only in-range enemies are damaged")
	_check(query.call("nearby_allies", owner, owner.position, 160.0, false) == [ally], "Nearby pets are counted once")
	_check(query.call("nearby_allies", owner, owner.position, 96.0) == [owner, ally], "Player and pet can both receive healing")
	enemy.set("is_dead", true)
	_check(query.call("nearest_enemy_position", owner) == distant.position, "Dead enemies are not targeted")
	for node: Node2D in [owner, neutral, ally, enemy, distant]:
		node.free()


func _spawn_stub(script: GDScript, location: Vector2, groups: Array[StringName]) -> Node2D:
	var node: Node2D = script.new()
	root.add_child(node)
	node.position = location
	for group: StringName in groups:
		node.add_to_group(group)
	return node


func _check_bombardment() -> void:
	var source := "@tool\nextends RefCounted\nvar base_damage := 50.0\nvar strength_multiplier := 2.0\nvar intelligence_multiplier := 2.0\nvar elapsed := 0.0\nvar warning_time := 0.35\nvar field_seconds := 5\nvar ticks := 0\nvar impacted := false\nvar impact_damage := 80.0\nvar impact_count := 0\nvar tick_count := 0\nvar expired := false\n"
	source += "func _battle_is_live() -> bool:\n\treturn true\nfunc _damage_enemies(_amount: float, _periodic: bool) -> void:\n\timpact_count += 1\nfunc _apply_field_tick() -> void:\n\ttick_count += 1\nfunc queue_free() -> void:\n\texpired = true\nfunc queue_redraw() -> void:\n\tpass\n"
	source += _function_source(SUN, "bombardment_damage") + "\n"
	source += _function_source(SUN, "_physics_process")
	var script := _fixture(source)
	if script != null:
		var zone: RefCounted = script.new()
		_check(zone.call("bombardment_damage", 10.0, 15.0) == 100.0, "Impact uses 50 + twice each stat")
		zone.call("_physics_process", 0.2)
		_check(zone.get("impact_count") == 0, "Warning precedes the hit")
		zone.call("_physics_process", 0.2)
		_check(zone.get("impact_count") == 1 and zone.get("tick_count") == 0, "One impact and no immediate periodic tick")
		zone.call("_physics_process", 5.0)
		_check(zone.get("tick_count") == 5 and zone.get("expired"), "Five one-second field ticks, then cleanup")
	var filter := _function_source("res://relic_effect/solar_bombardment_effect.gd", "_is_non_basic_active")
	var ability_script := _fixture("@tool\nextends RefCounted\n" + filter.replace("ability: Ability", "ability: Variant"))
	if ability_script != null:
		var ability_filter: RefCounted = ability_script.new()
		_check(not ability_filter.call("_is_non_basic_active", {"runtime_slot_index": 0, "skill_data": null}), "Basic attacks do not trigger")
		_check(ability_filter.call("_is_non_basic_active", {"runtime_slot_index": 2, "skill_data": {"is_basic_attack": false}}), "A slotted non-basic active triggers")


func _check_kill_growth() -> void:
	var body := _function_source("res://relic_effect/kill_permanent_crit_effect.gd", "_on_enemy_killed")
	body = body.replace("Entity", "Variant").replace("EventBus.is_battle_active", "true")
	body = body.replace("var controller :=", "var controller: Variant =").replace("var stats :=", "var stats: Variant =")
	# Synthetic objects expose only the fields used by the real kill callback.
	var handler := _fixture("@tool\nextends RefCounted\nvar callbacks := {\"slot\": true}\nvar base_crit_per_kill := 0.002\n" + body)
	var stats_script := _fixture("@tool\nextends RefCounted\nvar player_build: Dictionary\nvar stats_data: Dictionary\nfunc recompute_stats() -> void:\n\tpass\n")
	var actor_script := _fixture("@tool\nextends RefCounted\nvar is_dead := false\nvar stats_controller: RefCounted\nfunc is_enemy_side() -> bool:\n\treturn true\nfunc is_player_side() -> bool:\n\treturn false\n")
	if handler == null or stats_script == null or actor_script == null:
		return
	var owner: RefCounted = actor_script.new()
	var enemy: RefCounted = actor_script.new()
	var controller: RefCounted = stats_script.new()
	controller.set("player_build", {"player_stats": {"base_crit_chance": 0.05}})
	controller.set("stats_data", {"base_crit_chance": 0.05})
	owner.set("stats_controller", controller)
	var effect: RefCounted = handler.new()
	effect.call("_on_enemy_killed", enemy, enemy, owner, "slot")
	_check(controller.get("stats_data")["base_crit_chance"] == 0.05, "Other actors' kills do not grant crit")
	effect.call("_on_enemy_killed", enemy, owner, owner, "slot")
	_check(is_equal_approx(controller.get("stats_data")["base_crit_chance"], 0.052), "Owned kill updates runtime base crit")
	_check(is_equal_approx(controller.get("player_build")["player_stats"]["base_crit_chance"], 0.052), "Owned kill also updates persistent run stats")
