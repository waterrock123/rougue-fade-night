class_name CoopBattlePickups
extends RefCounted

const RADIUS: float = 42.0
const COLLECT_DISTANCE: float = 10.0
const MAGNET_SPEED: float = 150.0

var rows: Dictionary = {}


func step(delta: float, runtime: CoopSharedAbilityRuntime, clear_line: Callable) -> void:
	for kind: int in rows.keys():
		var point: Vector2 = rows[kind]
		var nearest: int = -1
		var best: float = RADIUS * RADIUS
		for id: int in runtime.players:
			var actor: CoopAuthorityEntity = runtime.players[id]
			if not is_instance_valid(actor) or not is_instance_valid(actor.body) or not runtime.can_collect_pickup(id): continue
			var target: Vector2 = actor.body.position
			var distance: float = point.distance_squared_to(target)
			if distance > best or (distance == best and nearest >= 0 and id > nearest): continue
			if distance > 0.0 and not clear_line.call(point, target): continue
			nearest = id
			best = distance
		if nearest < 0: continue
		var destination: Vector2 = runtime.players[nearest].body.position
		point = point.move_toward(destination, MAGNET_SPEED * delta)
		rows[kind] = point
		if point.distance_squared_to(destination) > COLLECT_DISTANCE * COLLECT_DISTANCE: continue
		# Remove before dispatch. A shared effect is not a second collection.
		rows.erase(kind)
		runtime.apply_pickup(nearest, kind)
