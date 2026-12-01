## Check production session and journey transitions with isolated host state and client payload validation.
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var test_script: GDScript = _session_script()
	for count: int in [2, 4]:
		for preset: int in [0, 1, 2, 3]:
			_check_checkpoint(test_script, preset, count)
	resources.clear()
	print("Coop acceptance checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _session_script() -> GDScript:
	var script: GDScript = GDScript.new()
	script.source_code = """@tool
extends "res://scripts/hub/coop_lobby_session.gd"
var cloner: Callable
func _initialize_journey() -> bool:
	_clear_journey()
	journey = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	add_child(journey)
	journey.set("resource_cloner", cloner)
	return journey.call("configure", departure.payload["players"], departure.payload["seed"])
"""
	_check(script.reload() == OK, "production session and editor resource fixture compile")
	return script


func _check_checkpoint(script: GDScript, preset: int, count: int) -> void:
	if not script.can_instantiate(): return
	var host: Node = script.new()
	host.set("cloner", _copy_resource)
	root.add_child(host)
	var lobby: CoopLobbyState = host.get("state")
	var gate: CoopDepartureState = host.get("departure")
	for index: int in range(count):
		var id: int = index + 1
		lobby.add_player(id, "Peer%d" % id, ["warrior", "wizard", "scount"][index % 3])
	host.set("mode", CoopLobbySession.Mode.CONNECTED)
	_check(not host.call("set_acceptance_preset", preset), "only host can set checkpoint")
	host.set("mode", CoopLobbySession.Mode.HOSTING)
	_check(not host.call("set_acceptance_preset", 4), "unregistered checkpoint rejected")
	_check(host.call("set_acceptance_preset", preset), "valid checkpoint accepted in lobby")
	_check(not host.call("start_departure"), "cannot skip readiness")
	for id: int in lobby.players: lobby.set_ready(id, true)
	var started: bool = host.call("start_departure")
	_check(started and gate.phase == CoopDepartureState.Phase.STARTING, "opens actual skill selection")
	if not started:
		host.free()
		return
	_check(not host.call("set_acceptance_preset", 0), "cannot change an active checkpoint")
	var client: CoopDepartureState = CoopDepartureState.new()
	_check(client.accept(gate.payload, lobby, 100), "opening header can be accepted by client")
	var corrupt: Dictionary = gate.payload.duplicate(true)
	corrupt["qa_preset"] = "res://bad.tres"
	_check(not client.valid_payload(corrupt, lobby), "reject string preset or resource path")
	if preset != 0:
		corrupt = gate.payload.duplicate(true)
		corrupt["seed"] += 1
		_check(not client.valid_payload(corrupt, lobby), "QA header requires deterministic seed")
	var journey: Node = host.get("journey")
	var original_ticket: int = gate.ticket
	var last_id: int = count
	for id: int in lobby.players:
		var member: RefCounted = journey.call("get_member", id)
		_check(host.call("_accept_journey_action", id, original_ticket, "reward", 0, member.get("version"), -1), "accept first real active skill")
		if id < last_id: _check(gate.phase == CoopDepartureState.Phase.STARTING, "wait until every player chooses")
	var route: CoopRouteState = host.get("route")
	if preset == 0:
		_check(gate.phase == CoopDepartureState.Phase.ROUTE and route.committed == -1 and not gate.payload.has("qa_preset"), "normal runs still start at the ordinary route")
	else:
		_check(gate.phase == CoopDepartureState.Phase.LOADING and gate.ticket == original_ticket and gate.loaded.is_empty(), "checkpoint goes through normal load barrier")
		_check(CoopRouteState.valid(host.get("route_snapshot"), lobby.players.keys()), "committed checkpoint is a valid route")
		var selected: Resource = CoopCampaignRules.battle(route.floor_index, route.step, int(gate.payload.get("battle_index", -1)))
		_check(selected != null and selected.resource_path == CoopAcceptancePresets.PRESETS[preset]["path"], "selected checkpoint uses exact original battle")
		client.phase = CoopDepartureState.Phase.ROUTE
		_check(client.accept_route_loading(gate.payload, lobby, 125), "client can load the same checkpoint header")
		for id: int in lobby.players: gate.acknowledge(id, original_ticket)
		_check(gate.activate(original_ticket), "first combat begins only after load acknowledgments")
		_check(not route.find(route.committed).has("event"), "checkpoint cannot become a public event")
		_check(journey.get("flow").round_index == 1, "skipped rooms never generate rewards or advance progression")
		_finish_checkpoint(host, journey, gate, lobby, preset)
	host.call("_return_to_lobby", "test cleanup")
	_check(gate.payload.is_empty() and host.get("journey") == null, "exit discards temporary journey and QA payload")
	host.free()


func _finish_checkpoint(host: Node, journey: Node, gate: CoopDepartureState, lobby: CoopLobbyState, preset: int) -> void:
	# Stage a completed fight to exercise the real reward/rest exit without running or modifying a battle.
	var flow: CoopJourneyFlow = journey.get("flow")
	flow.finish_battle(gate.ticket)
	gate.phase = CoopDepartureState.Phase.INTERMISSION
	for id: int in lobby.players:
		var member: RefCounted = journey.call("get_member", id)
		member.call("enter_rewards")
		_check(host.call("_accept_journey_action", id, gate.ticket, "reward", 0, member.get("version"), -1), "checkpoint grants normal in-run reward")
	_check(gate.phase == CoopDepartureState.Phase.INTERMISSION, "reward choosing does not auto-advance rest")
	var ticket: int = gate.ticket
	for id: int in lobby.players:
		var member: RefCounted = journey.call("get_member", id)
		_check(host.call("_accept_journey_action", id, ticket, "ready", 1, member.get("version"), -1), "normal rest readiness")
	if preset == 3:
		_check(gate.phase == CoopDepartureState.Phase.COMPLETED, "frost boss checkpoint ends at campaign completion")
	else:
		var route: CoopRouteState = host.get("route")
		_check(gate.phase == CoopDepartureState.Phase.ROUTE and route.floor_index == 1 and route.step == 0, "grass boss checkpoint advances to real frost route")
		_check(gate.ticket == ticket + 1 and not gate.payload.has("battle_index") and not gate.payload.has("room_id"), "frost route cannot inherit skipped checkpoint battle")
	_check(gate.payload.get("qa_preset") == preset, "QA marker survives post-boss transitions")
