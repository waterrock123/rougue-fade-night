extends ProjectileManifest

@export var enemy_poison: StatusData
@export var ally_boost: StatusData
@export var poison_stacks: int = 10
@export var ally_heal: float = 20.0


static func apply(shooter: Entity, target: CoopAuthorityEntity, profile: Dictionary) -> void:
	if target == shooter or target.is_dead or target.health_loss_blocked or target.current_health <= 0.0:
		return
	if target.is_enemy_side():
		target.set_combat_health(target.get_runtime_max_health(), true)
		target.status_controller.add_status(profile["enemy_poison"], shooter, &"instant_injection", profile["poison_stacks"], INF, true)
		return
	var boost_data: StatusData = profile["ally_boost"]
	var boost: StatusInstance = target.status_controller.get_status(boost_data.id)
	if boost == null:
		target.status_controller.add_status(boost_data, shooter, &"instant_injection", 1, INF, false, false)
	else:
		boost.refresh_duration()
	target.apply_heal(profile["ally_heal"])
