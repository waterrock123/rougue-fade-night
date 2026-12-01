## One host-side controller per battle; no global signals or permanent stats.
class_name CoopFormationController
extends RefCounted

const AURA: String = "coop_formation_aura"
const BONUS: String = "coop_formation_bonus"
const STATS: Array[StringName] = [&"strength", &"dexterity", &"speed"]
var model: CoopCombatState
var players: Dictionary = {}
var owners: Array[int] = []
var groups: Array = []
var rows: Dictionary = {}
var random: RandomNumberGenerator = RandomNumberGenerator.new()
var radius: float = 150.0
var reduction: float = 0.1
var duration: float = 10.0


func configure(state: CoopCombatState, actors: Dictionary, members: Dictionary) -> void:
	clear()
	model = state
	players = actors
	for id: int in members:
		for key: String in members[id].skill_progression.passives:
			var skill: Resource = CoopSkillProgression.passive(key)
			if skill == null: continue
			for effect: Resource in skill.get("effects"):
				if effect == null or effect.get_script() == null: continue
				if (effect.get_script() as Script).resource_path != "res://scripts/skill/passive_formation_effect.gd": continue
				if not owners.has(id): owners.append(id)
				radius = clampf(float(effect.get("radius")), 1.0, 1000.0)
				reduction = clampf(float(effect.get("reduction")), 0.0, 0.95)
				duration = clampf(float(effect.get("duration")), 0.1, 10.0)
	model.ability_committed.connect(on_cast)
	tick(0.0)


func _alive(id: int) -> bool:
	return players.has(id) and is_instance_valid(players[id]) and not players[id].is_dead and float(model.players.get(id, 0.0)) > 0.0 and is_instance_valid(players[id].body)


func _geometry() -> void:
	groups.clear()
	var covered: Dictionary = {}
	for owner: int in owners:
		if not _alive(owner): continue
		var group: Array[int] = [owner]
		for id: int in players:
			if id != owner and _alive(id) and players[owner].body.global_position.distance_to(players[id].body.global_position) <= radius: group.append(id)
		if group.size() < 2: continue
		groups.append(group)
		for id: int in group: covered[id] = true
	for id: int in players:
		if not rows.has(id): rows[id] = {"active": false, "remaining": 0.0, "counts": [0, 0, 0]}
		var active: bool = covered.has(id)
		if active != rows[id]["active"] and is_instance_valid(players[id]):
			if active:
				var modifiers: Array[Modifier] = [Modifier.create_flat(&"damage_reduction_rate", reduction)]
				players[id].stats_controller.set_effect_modifiers(AURA, modifiers)
			else: players[id].stats_controller.clear_effect_modifiers(AURA)
		rows[id]["active"] = active


func tick(delta: float) -> void:
	if model == null: return
	if not model.result.is_empty():
		clear()
		return
	_geometry()
	for id: int in rows:
		var row: Dictionary = rows[id]
		if row["remaining"] > 0.0:
			row["remaining"] = maxf(float(row["remaining"]) - maxf(delta, 0.0), 0.0)
			if row["remaining"] == 0.0 or not _alive(id):
				row["remaining"] = 0.0
				row["counts"] = [0, 0, 0]
				if is_instance_valid(players.get(id)): players[id].stats_controller.clear_effect_modifiers(BONUS)
	model.formations = rows.duplicate(true)


func on_cast(id: int, _slot: int) -> void:
	if model == null or not model.result.is_empty() or not _alive(id): return
	_geometry()
	var recipients: Dictionary = {}
	for group: Array in groups:
		if group.has(id):
			for peer: int in group: recipients[peer] = true
	for peer: int in recipients:
		var row: Dictionary = rows[peer]
		var stat: int = random.randi_range(0, 2)
		row["counts"][stat] = mini(int(row["counts"][stat]) + 1, 100000)
		row["remaining"] = duration
		var modifiers: Array[Modifier] = []
		for index: int in range(3): modifiers.append(Modifier.create_flat(STATS[index], row["counts"][index]))
		players[peer].stats_controller.set_effect_modifiers(BONUS, modifiers)
	model.formations = rows.duplicate(true)


func clear() -> void:
	if model != null:
		if model.ability_committed.is_connected(on_cast): model.ability_committed.disconnect(on_cast)
		model.formations.clear()
	for actor: Variant in players.values():
		if not is_instance_valid(actor) or not is_instance_valid(actor.stats_controller): continue
		actor.stats_controller.clear_effect_modifiers(AURA)
		actor.stats_controller.clear_effect_modifiers(BONUS)
	rows.clear()
	groups.clear()
	owners.clear()
	players = {}
	model = null
