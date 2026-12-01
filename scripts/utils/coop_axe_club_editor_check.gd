## Editor-only production runtime checks; no main scene or player save access.
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var entry: CoopSkillDefinition = CoopSkillCatalog.definition(&"axe_club")
	entry.cached_source = _executable_value(entry.source_data())
	var data: Resource = entry.source_data()
	_check(entry.valid() and entry.cost() == 15.0 and entry.cooldown_seconds() == 10.0, "confirmed cost and cooldown")
	_check(data.get("stock_limit") == 32 and data.get("coop_only"), "32 cap and coop exclusive")
	var progress: CoopSkillProgression = CoopSkillProgression.new()
	progress.configure("warrior")
	_check(progress.acquire("active:axe_club"), "warrior can learn axe club")
	progress.configure("wizard")
	_check(not progress.acquire("active:axe_club"), "other role cannot learn axe club")
	var f: Dictionary = _empty_runtime(4)
	var model: CoopCombatState = f["model"]
	var runtime: Node = f["runtime"]
	var stock: RefCounted = runtime.get("axe_stock")
	var manifests: RefCounted = runtime.get("manifests")
	manifests.set("profile_factory", _instantiate_editor_scene)
	var actor: Node = runtime.get("players")[1]
	actor.stats_controller.final_stats["strength"] = 9.0
	actor.stats_controller.final_stats["dexterity"] = 6.0
	_check(stock.call("amount", 1, data) == 2, "paired strength and dexterity use smaller count")
	var layout: Dictionary = model.skills.loadouts[1].duplicate()
	layout[1] = &"axe_club"
	model.skills.loadouts[1] = layout
	model.expected_loadouts[1] = layout.duplicate()
	model.skills.cooldown_provider = Callable()
	model.skills.cooldown_reduction[1] = 0.0
	var before: float = model.skills.energy[1]
	var other_energy: float = model.skills.energy[22]
	_check(model.request_action(1, 1, 1, Vector2.RIGHT, Vector2.ZERO), "actual shared component cast succeeds")
	_check(model.skills.energy[1] == before - 15.0 and model.skills.times(1)[1] == 10.0, "only successful caster pays confirmed cost")
	_check(model.skills.energy[22] == other_energy and model.skills.times(1)[22] == 0.0, "teammate pays no cooldown or energy")
	_check(model.axe_stock == {1: 2, 22: 2, 23: 2, 24: 2}, "all four living members get equal stock")
	_check(manifests.get("rows").is_empty(), "skill cast does not launch axes")
	await process_frame
	_check(not model.request_action(1, 1, 2, Vector2.RIGHT, Vector2.ZERO) and model.axe_stock[1] == 2, "cooldown prevents repeat grant")
	_check(model.request_action(22, 0, 1, Vector2.UP, Vector2.ZERO), "teammate basic input accepted")
	_check(manifests.get("rows").is_empty() and model.axe_stock[22] == 2, "input alone cannot consume stock")
	_check(model.consume_attack(22) == Vector2.UP, "successful basic releases queued direction")
	_check(model.axe_stock[22] == 0 and model.axe_stock[1] == 2 and manifests.get("rows").size() == 2, "only attacker's entire stock released")
	for row: Dictionary in manifests.get("rows").values():
		_check(row["context"].caster == runtime.get("players")[22] and row["direction"] == Vector2.UP and row["ability_id"] == &"127", "recipient owns damage and exact basic aim")
	var cached: Dictionary = stock.get("profile")
	_check(cached.get("damage") == 15 and cached.get("speed") == 200 and cached.get("max_distance") == 200 and cached.get("is_penetrate"), "reuse original axe damage flight and penetration")
	_check(model.consume_attack(22).is_zero_approx() and manifests.get("rows").size() == 2, "consumed input cannot release twice")
	var shots: Array = manifests.call("snapshot", runtime.get("players"))
	_check(CoopManifestProfile.valid_snapshot(shots, [1, 22, 23, 24]) and shots[0]["owner"] == 22, "replicated axe owner and kind accepted")
	shots[0]["owner"] = -1
	_check(not CoopManifestProfile.valid_snapshot(shots, [1, 22, 23, 24]), "enemy cannot forge club axe ownership")
	manifests.get("rows").clear()
	for index: int in range(30): stock.call("grant", 1, data)
	_check(model.axe_stock == {1: 32, 22: 32, 23: 32, 24: 32}, "repeated grants cap each member at 32")
	model.skills.times(1)[1] = 0.0
	model.skills.energy[1] = 30.0
	_check(not model.request_action(1, 1, 3, Vector2.RIGHT, Vector2.ZERO), "full team rejects cast")
	_check(model.skills.energy[1] == 30.0 and model.skills.times(1)[1] == 0.0, "full team rejection charges nothing")
	for index: int in range(33): manifests.get("rows")[index] = {}
	stock.call("release", 1, Vector2.LEFT)
	_check(model.axe_stock[1] == 32 and manifests.get("rows").size() == 33, "insufficient pool preserves entire volley")
	manifests.get("rows").clear()
	stock.call("release", 1, Vector2.ZERO)
	_check(model.axe_stock[1] == 32, "zero direction preserves stock")
	stock.call("release", 1, Vector2.LEFT)
	_check(model.axe_stock[1] == 0 and manifests.get("rows").size() == 32, "next release launches all 32 together")
	model.players[23] = 0.0
	stock.call("tick")
	_check(model.axe_stock[23] == 0 and model.axe_stock[24] == 32, "downing clears only own stock")
	stock.call("grant", 1, data)
	_check(model.axe_stock[23] == 0 and model.axe_stock[1] == 2, "downed member receives no grant")
	actor.stats_controller.final_stats["strength"] = 2.0
	_check(not model.request_action(1, 1, 4, Vector2.RIGHT, Vector2.ZERO) and model.skills.energy[1] == 30.0, "insufficient paired stats costs nothing")
	_check(CoopAxeStockSnapshot.valid(model.axe_stock, [1, 22, 23, 24]), "stock snapshot valid")
	_check(not CoopAxeStockSnapshot.valid({1: 33}, [1, 22]), "oversized stock rejected")
	_check(not CoopAxeStockSnapshot.valid({999: 1}, [1, 22]), "unknown peer rejected")
	_check(not CoopAxeStockSnapshot.valid({1: 2.5}, [1, 22]), "fractional stock rejected")
	var world: Node2D = Node2D.new()
	f["viewport"].add_child(world)
	var presenter: RefCounted = (load("res://scripts/ui/coop_axe_stock_presenter.gd") as Script).new()
	presenter.call("refresh", model.axe_stock, runtime.get("avatars"), world, 0.1)
	var views: Dictionary = presenter.get("views")
	_check(views.size() == 3 and views[24].get_child_count() == 9, "visual nodes bounded independently of stock")
	_check(views[24].get_child(8).text.ends_with("32"), "visual counter shows real stock")
	var position: Vector2 = views[24].global_position
	runtime.get("avatars")[24].position.x += 100.0
	presenter.call("refresh", model.axe_stock, runtime.get("avatars"), world, 0.01)
	_check(views[24].global_position.x > position.x and views[24].global_position.x < position.x + 100.0, "floating axes follow with damping")
	model.result = "胜利"
	stock.call("tick")
	_check(model.axe_stock.is_empty() and stock.get("counts").is_empty(), "battle end clears inventories")
	_check(not model.basic_released.is_connected(stock.release), "cleanup disconnects basic event")
	_check(not cached.is_empty() and not manifests.get("rows").values()[0]["profile"].is_empty(), "clearing cache does not mutate existing projectile profiles")
	presenter.call("refresh", model.axe_stock, runtime.get("avatars"), world, 0.1)
	_check(not views[24].visible, "ended stock visuals hidden")
	model.close_execution()
	f["viewport"].free()
	resources.clear()
	print("Coop axe club checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)
