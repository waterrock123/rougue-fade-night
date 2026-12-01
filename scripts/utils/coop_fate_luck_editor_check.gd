## Isolated host mechanics, no main scene or player save access.
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var script: GDScript = load("res://scripts/hub/coop_combat_controller.gd")
	_check(script != null and script.reload() == OK, "combat controller compiles")
	var f: Dictionary = _ranged_fixture(1, 4, true)
	var runtime: Node = f["runtime"]
	var model: CoopCombatState = f["model"]
	var wizard: Node = runtime.get("players")[22]
	var member: RefCounted = _make_member(f["viewport"])
	_check_luck(member, runtime, wizard, model)
	_check_fate(member, runtime, model)
	_check_pickup_packets(runtime, model)
	model.close_execution()
	f["viewport"].free()
	resources.clear()
	print("Coop fate and luck checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _make_member(parent: Node) -> RefCounted:
	var member: RefCounted = (load("res://scripts/hub/coop_run_member.gd") as Script).new()
	member.set("resource_cloner", func(value: Resource) -> Resource: return _executable_value(value.duplicate(true)))
	var character: Resource = _executable_value(CoopLobbyRules.get_character("wizard"))
	var config: Resource = (load("res://scripts/hub/coop_journey_config.gd") as Script).new()
	member.call("configure", character, 123, parent, config)
	return member


func _check_luck(member: RefCounted, runtime: Node, wizard: Node, model: CoopCombatState) -> void:
	var progress: CoopSkillProgression = CoopSkillProgression.new()
	progress.configure("warrior")
	_check(not progress.acquire("passive:046") and not progress.acquire("passive:047"), "only wizard learns new passives")
	var bag: Resource = member.get("inventory")
	var original: Resource = _executable_value(load("res://relics/special/214_一缕运气.tres"))
	for slot: Resource in bag.slots: slot.item = original
	member.get("stats").luck = 6
	_check(PrimaryStatRewardRules.apply_to(member.get("stats"), &"luck", 1.0), "base luck includes an upgrade reward")
	member.get("rewards").assign(["passive:046"])
	_check(not member.call("choose_reward", 0) and member.get("stats").luck == 7, "full bag cannot consume luck or reward")
	_check(not member.get("skill_progression").passives.has("046"), "full bag does not acquire passive")
	member.call("enter_rewards")
	_check(not member.get("rewards").has("passive:046"), "unpayable conversion is not offered")
	for slot: Resource in bag.slots: slot.item = null
	member.get("rewards").assign(["passive:046"])
	_check(member.call("choose_reward", 0), "choose real passive reward")
	_check(member.get("stats").luck == 0, "only base luck is set to zero")
	var items: Array[Resource] = []
	for slot: Resource in bag.slots:
		if slot.item != null: items.append(slot.item)
	_check(items.size() == 3 and items[0].leveltip == 1 and items[1].leveltip == 1 and items[2].leveltip == 0, "7 luck yields two upgraded and one regular")
	_check(items[0] != items[1] and items[0].sell_price == 2 and items[0].level == 3, "independent relics with correct price and tier")
	_check(member.get("preview").stats_controller.get_stat(&"luck") == 7.0, "bag relics contribute all seven luck")
	member.call("refresh_preview")
	_check(member.get("preview").stats_controller.get_stat(&"luck") == 7.0, "rebuilding preview never converts or stacks again")
	var gear: Resource = runtime.get("consumables")[22].equipment
	gear.equip_slots[0].item = items[0]
	bag.slots[0].item = null
	var scope: Script = load("res://scripts/hub/coop_luck_relic.gd")
	wizard.stats_controller.stats_data.luck = 0
	wizard.stats_controller.recompute_stats()
	scope.call("refresh", wizard, bag, gear)
	wizard.set("lethal_hit_guard", Callable(scope, "spend_upgrade").bind(wizard, bag, gear))
	var cap: float = wizard.get_runtime_max_health()
	wizard.call("set_combat_health", cap * 0.25)
	wizard.stats_controller.final_stats["dodge_rate"] = 0.0
	var hit: float = runtime.call("submit_hit", false, 0, 22, 10000.0, &"test", 0.0)
	_check(hit == 0.0 and not wizard.is_dead and is_equal_approx(float(model.players[22]), cap * 0.75), "lethal hit prevented, half max health restored")
	_check(bag.slots[1].item == null and gear.equip_slots[0].item != null and wizard.stats_controller.get_stat(&"luck") == 4.0, "bag upgrade consumed once; equipped upgrade retained")
	wizard.stats_controller.final_stats["dodge_rate"] = 0.0
	runtime.call("submit_hit", false, 0, 22, 10000.0, &"test", 0.0)
	_check(gear.equip_slots[0].item == null and wizard.stats_controller.get_stat(&"luck") == 1.0, "equipped upgrade lost from battle equipment")
	_check(bag.slots[2].item != null, "regular item cannot prevent lethal hits")
	wizard.set("lethal_hit_guard", Callable())


func _check_fate(member: RefCounted, runtime: Node, model: CoopCombatState) -> void:
	_check(member.get("skill_progression").acquire("passive:047"), "wizard can acquire shared fate")
	runtime.get("persistent_members")[22] = member
	var players: Dictionary = runtime.get("players")
	for id: int in players: players[id].call("set_combat_health", 5.0)
	runtime.call("apply_pickup", 1, 0)
	_check(model.players[1] == 10.0 and model.players[22] == 5.0, "non-owner does not share")
	model.players[24] = 0.0
	runtime.call("synchronize")
	var drops: RefCounted = (load("res://scripts/hub/coop_battle_pickups.gd") as Script).new()
	drops.get("rows")[0] = players[22].body.position + Vector2(0, 12)
	drops.call("step", 0.1, runtime, func(_a: Vector2, _b: Vector2) -> bool: return false)
	_check(not drops.get("rows").is_empty() and model.players[22] == 5.0, "walls block attraction and collection")
	var unobstructed: Callable = func(_a: Vector2, _b: Vector2) -> bool: return true
	drops.call("step", 0.1, runtime, unobstructed)
	_check(model.players[1] == 15.0 and model.players[22] == 10.0 and model.players[23] == 10.0 and model.players[24] == 0.0, "owner collection heals all living members only")
	drops.call("step", 0.1, runtime, unobstructed)
	_check(drops.get("rows").is_empty() and model.players[1] == 15.0, "consumed pickup cannot pay twice")
	for id: int in players: model.skills.energy[id] = 0.0
	runtime.call("synchronize")
	runtime.call("apply_pickup", 22, 1)
	_check(model.skills.energy[1] == 5.0 and model.skills.energy[22] == 5.0 and model.skills.energy[23] == 5.0 and model.skills.energy[24] == 0.0, "blue star syncs each living member's energy")


func _check_pickup_packets(runtime: Node, model: CoopCombatState) -> void:
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", model)
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	controller.get("pickups").rows[0] = Vector2(10, 20)
	var packet: Dictionary = controller.call("_snapshot")
	var ids: Array = model.players.keys()
	_check(packet.get("pickups") == {0: Vector2(10, 20)} and CoopCombatState.valid_snapshot(packet, ids, model.expected_loadouts), "production pickup snapshot accepted")
	packet["pickups"][2] = Vector2.ZERO
	_check(not CoopCombatState.valid_snapshot(packet, ids, model.expected_loadouts), "unknown pickup kind rejected")
	packet["pickups"] = {0: Vector2(NAN, 0)}
	_check(not CoopCombatState.valid_snapshot(packet, ids, model.expected_loadouts), "nonfinite coordinate rejected")
	controller.free()
