## 房主技能执行器：物理滑步与分段射击，不使用协程，切场景时无异步残留。
@tool
class_name CoopSidestepRunner
extends RefCounted


func step(delta: float, actors: Dictionary, combat: CoopCombatState, fire: Callable) -> void:
	for id: int in combat.sidestep.casts.keys():
		if not combat.result.is_empty() or float(combat.players.get(id, 0.0)) <= 0.0 or not is_instance_valid(actors.get(id)):
			combat.sidestep.cancel(id)
			continue
		var event: Dictionary = combat.sidestep.advance(id, delta)
		var actor: CharacterBody2D = actors[id]
		var motion: Vector2 = event["motion"]
		if not motion.is_zero_approx():
			if _move(actor, motion, delta):
				combat.sidestep.stop_slide(id)
		for shot: int in range(int(event["shots"])):
			fire.call(id, actor.position, event["aim"])


## 使用身体扫掠，遇墙即停，不沿墙滑动，也不能直接把位置改到墙外。
func _move(actor: CharacterBody2D, motion: Vector2, delta: float) -> bool:
	var before: Vector2 = actor.position
	var hit: KinematicCollision2D = actor.move_and_collide(motion)
	actor.velocity = (actor.position - before) / maxf(delta, 0.0001)
	return hit != null
