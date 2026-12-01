## 房主战斗实体适配层：真正使用Entity/StatsController/StatusController，身体移动由现有物理角色承担。
## 不加入单人全局组、不绑定PlayerBuild、不发送单人击杀/奖励/UI事件。
class_name CoopAuthorityEntity
extends Entity

var body: CharacterBody2D
var player_side: bool = false
var resolved: Callable
var facing: Vector2 = Vector2.RIGHT
var resource_updated: Callable
var ability_modifier_port: Node
var passive_controller: Node
var damage_feedback_receiver: Callable
var heal_feedback_receiver: Callable
var lethal_hit_guard: Callable
var combat_facing_enabled: bool = false
var facing_turn_speed: float = 0.0
var facing_lock_remaining: float = 0.0
var guarded_status_id: StringName = &""
var anchored: bool = false
var encounter_phase: int = 1
var popup_height_override: float = 0.0


func turn_combat_facing(direction: Vector2, delta: float) -> void:
	if not combat_facing_enabled or facing_lock_remaining > 0.0 or direction.is_zero_approx(): return
	var angle: float = direction.angle() if facing_turn_speed <= 0.0 else rotate_toward(facing.angle(), direction.angle(), facing_turn_speed * delta)
	facing = Vector2.RIGHT.rotated(angle)


func lock_combat_facing(direction: Vector2, duration: float) -> void:
	if not direction.is_zero_approx(): facing = direction.normalized()
	facing_lock_remaining = maxf(facing_lock_remaining, duration)


func cancel_active_actions() -> void:
	super.cancel_active_actions()
	facing_lock_remaining = 0.0
	if guarded_status_id != &"" and is_instance_valid(status_controller): status_controller.remove_status(guarded_status_id)
	if guarded_status_id != &"" and is_instance_valid(body) and body is CoopCombatEnemy:
		(body as CoopCombatEnemy).show_guard(false)


func get_ability_modifier_port() -> Node:
	return ability_modifier_port if is_instance_valid(ability_modifier_port) else null


func configure(actor: CharacterBody2D, data: StatsData, side: bool, receiver: Callable) -> void:
	body = actor
	player_side = side
	resolved = receiver
	collision_layer = 0
	collision_mask = 0
	enable_depth_sorting = false
	var stats: StatsController = StatsController.new()
	stats.name = "StatsController"
	stats.stats_data = data
	stats.global_events_enabled = false
	stats.resource_sync_enabled = true
	add_child(stats)
	var statuses: StatusController = StatusController.new()
	statuses.name = "StatusController"
	statuses.global_events_enabled = false
	add_child(statuses)


func synchronize(health: float) -> void:
	if not is_instance_valid(body): return
	global_position = body.global_position
	current_health = health
	stats_controller.current_health = health
	if health <= 0.0 and not is_dead: _die()


func apply_runtime_stats(_values: Dictionary) -> void:
	if resource_updated.is_valid(): resource_updated.call()


func apply_heal(amount: float, show_text: bool = true, color: Color = Color.TRANSPARENT) -> float:
	var healed: float = super.apply_heal(amount, show_text, color)
	if resource_updated.is_valid(): resource_updated.call()
	return healed


## Direct health changes bypass attack and healing modifiers, but still reach the host model.
func set_combat_health(health: float, show_heal: bool = false) -> void:
	if is_dead or current_health <= 0.0: return
	var previous: float = current_health
	current_health = clampf(health, 0.0, get_runtime_max_health())
	stats_controller.current_health = current_health
	stats_controller.sync_runtime_resources()
	if resource_updated.is_valid(): resource_updated.call()
	if show_heal: show_heal_popup(current_health - previous)


## apply_heal已经完成治疗；此处只报告实际恢复量，不能再调用单人全局飘字。
func show_heal_popup(amount: float, color: Color = Color.TRANSPARENT) -> void:
	if not is_finite(amount) or amount <= 0.0: return
	if heal_feedback_receiver.is_valid():
		heal_feedback_receiver.call(amount, heal_text_color if color == Color.TRANSPARENT else color)


func is_player_side() -> bool:
	return player_side


func _try_prevent_lethal_hit() -> bool:
	return lethal_hit_guard.is_valid() and bool(lethal_hit_guard.call())


func is_enemy_side() -> bool:
	return not player_side


func get_facing_direction() -> Vector2:
	return facing


func move_direct_with_physics(motion: Vector2, _inertia: bool = false) -> Vector2:
	if anchored or not is_instance_valid(body): return Vector2.ZERO
	var before: Vector2 = body.global_position
	body.move_and_collide(motion)
	global_position = body.global_position
	return global_position - before


func get_encounter_phase() -> int:
	return encounter_phase


func get_height() -> float:
	return popup_height_override if popup_height_override > 0.0 else super.get_height()


func _notify_damage_applied(data: DamageData, amount: float, lost: float) -> void:
	if resolved.is_valid(): resolved.call(lost)
	if amount <= 0.0: return
	show_damage_popup(data)
	damage_taken.emit(data)
	if is_instance_valid(data.source): data.source.damage_dealt.emit(data)


func show_damage_popup(data: DamageData) -> void:
	if damage_feedback_receiver.is_valid(): damage_feedback_receiver.call(data)


func _die() -> void:
	if is_dead: return
	is_dead = true
	cancel_active_actions()
	# 致命伤可能发生在AI本帧更新之后或最后一击时，不能等下一帧AI才启动死亡表现。
	if not player_side and is_instance_valid(body) and body is CoopCombatEnemy:
		(body as CoopCombatEnemy).display(0.0, &"die")
	died.emit(self)
