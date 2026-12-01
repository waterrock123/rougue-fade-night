## Host-only shared skill grant, independently owned and released by each player.
class_name CoopAxeStock
extends RefCounted

const LIMIT: int = 32
var model: CoopCombatState
var players: Dictionary = {}
var manifests: CoopManifestRuntime
var counts: Dictionary = {}
var profile: Dictionary = {}
var axe_scene: PackedScene


func configure(state: CoopCombatState, actors: Dictionary, runtime: CoopManifestRuntime) -> void:
	clear()
	model = state
	players = actors
	manifests = runtime
	for id: int in players: counts[id] = 0
	model.basic_released.connect(release)
	_publish()


func _alive(id: int) -> bool:
	return players.has(id) and is_instance_valid(players[id]) and not players[id].is_dead and float(model.players.get(id, 0.0)) > 0.0


func amount(id: int, data: Resource) -> int:
	if model == null or not model.result.is_empty() or not _alive(id): return 0
	var divisor: float = maxf(float(data.get("points_per_axe")), 1.0)
	var stats: StatsController = players[id].stats_controller
	return mini(LIMIT, maxi(floori(minf(stats.get_stat("strength"), stats.get_stat("dexterity")) / divisor), 0))


func can_grant(id: int, data: Resource) -> bool:
	if amount(id, data) <= 0 or data.get("stock_manifest") == null: return false
	var limit: int = clampi(int(data.get("stock_limit")), 1, LIMIT)
	for peer: int in players:
		if _alive(peer) and int(counts.get(peer, 0)) < limit: return true
	return false


func grant(id: int, data: Resource) -> void:
	if not can_grant(id, data): return
	axe_scene = data.get("stock_manifest") as PackedScene
	var count: int = amount(id, data)
	var limit: int = clampi(int(data.get("stock_limit")), 1, LIMIT)
	for peer: int in players:
		if _alive(peer): counts[peer] = mini(int(counts.get(peer, 0)) + count, limit)
	_publish()


func release(id: int, aim: Vector2) -> void:
	if model == null or not model.result.is_empty() or not _alive(id) or axe_scene == null: return
	var count: int = int(counts.get(id, 0))
	if count <= 0 or aim.is_zero_approx() or manifests.normal_count() + count > CoopManifestRuntime.LIMIT: return
	if profile.is_empty(): profile = CoopManifestProfile.build(axe_scene, {}, 1.0, manifests.profile_factory)
	if profile.is_empty(): return
	var actor: CoopAuthorityEntity = players[id]
	actor.global_position = actor.body.global_position
	var context: AbilityContext = AbilityContext.new(actor, null)
	context.bind_execution_scope(model.execution_scopes[id])
	context.input_snapshot = SkillInputSnapshot.from_directions(actor.global_position, aim.normalized(), Vector2.ZERO)
	var created: Array[int] = []
	for index: int in range(count):
		if not manifests.launch(axe_scene, context, actor.global_position, aim.normalized(), 1.0, {}, profile):
			for serial: int in created: manifests.rows.erase(serial)
			return
		created.append(manifests.serial)
		manifests.rows[manifests.serial]["ability_id"] = &"127"
	counts[id] = 0
	_publish()


func tick() -> void:
	if model == null: return
	if not model.result.is_empty():
		clear()
		return
	for id: int in counts:
		if not _alive(id): counts[id] = 0
	_publish()


func _publish() -> void:
	model.axe_stock = counts.duplicate()


func clear() -> void:
	if model != null:
		if model.basic_released.is_connected(release): model.basic_released.disconnect(release)
		model.axe_stock.clear()
	model = null
	players = {}
	counts.clear()
	profile = {}
	axe_scene = null
