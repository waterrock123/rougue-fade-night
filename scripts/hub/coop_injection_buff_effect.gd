extends StatusAddStatsEffect


func on_apply(instance: StatusInstance) -> void:
	var actor: CoopAuthorityEntity = instance.target as CoopAuthorityEntity if is_instance_valid(instance.target) else null
	var health: float = actor.current_health if is_instance_valid(actor) else 0.0
	super.on_apply(instance)
	# Constitution raises the ceiling, not the amount healed by the shot.
	if is_instance_valid(actor): actor.set_combat_health(health)


func on_remove(instance: StatusInstance) -> void:
	var actor: CoopAuthorityEntity = instance.target as CoopAuthorityEntity if is_instance_valid(instance.target) else null
	var health: float = actor.current_health if is_instance_valid(actor) else 0.0
	if is_instance_valid(actor) and instance.remaining_duration == 0.0 and not actor.health_loss_blocked:
		health *= 0.5
	super.on_remove(instance)
	if is_instance_valid(actor): actor.set_combat_health(health)
