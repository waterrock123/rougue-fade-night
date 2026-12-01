## 房主使用原生受击/韧性组件；此适配层绝不扣血或附加状态。
class_name CoopEnemyFeedbackAdapter
extends Node

signal local_poise_broken(target: Entity, breaker: Entity, damage_data: DamageData)
signal action_interrupted

var proxy: Entity
var body: Node2D
var presenter: CoopEnemyFeedbackPresenter
var hit_reaction_controller: EnemyHitReactionController
var poise_controller: EnemyPoiseController
var authoritative: bool = true
var revision: int = 0
var hit_seq: int = 0
var break_seq: int = 0
var last_damage: WeakRef
var stopped: bool = false


## 先把适配器和 proxy 加入树，再配置。原配置只读取，父级可随后释放它。
func configure(new_proxy: Entity, new_body: Node, original_enemy_config: Node) -> void:
	assert(proxy == null, "每个适配器只能配置一次")
	assert(new_proxy != null and new_body is CharacterBody2D)
	proxy = new_proxy
	body = new_body as Node2D
	presenter = CoopEnemyFeedbackPresenter.new()
	add_child(presenter)
	presenter.configure(proxy, body, original_enemy_config)
	poise_controller = presenter.poise_controller
	hit_reaction_controller = EnemyHitReactionController.new()
	hit_reaction_controller.name = "HitReactionController"
	CoopEnemyFeedbackConfig.copy_properties(original_enemy_config, hit_reaction_controller, CoopEnemyFeedbackConfig.HIT)
	hit_reaction_controller.automatically_react_to_damage = false
	proxy.add_child(hit_reaction_controller)
	hit_reaction_controller.bind_target(proxy)
	presenter.authority_hit_controller = hit_reaction_controller if _is_host() else null
	hit_reaction_controller.set_process(_is_host())
	hit_reaction_controller.hit_stun_started.connect(_on_stun_started)
	# 原组件监听 proxy.damage_taken，再经本地出口进入唯一计算入口。
	poise_controller.local_damage_sink = on_damage
	poise_controller.local_break_event_sink = _on_break
	poise_controller.bind_target(proxy, hit_reaction_controller, presenter.health_bar)
	process_priority = -100


## 只允许已结算的本地 DamageData；通常由原组件自动调用，父级不要重复调用。
func on_damage(data: DamageData) -> void:
	if not _is_host() or stopped or not is_instance_valid(proxy) or data == null:
		return
	if data.target != proxy or not is_finite(data.final_damage) or data.final_damage <= 0.0:
		return
	if not is_finite(data.poise_damage) or not is_finite(data.poise_damage_multiplier):
		return
	if last_damage != null and last_damage.get_ref() == data:
		return
	last_damage = weakref(data)
	if proxy.is_dead or proxy.current_health <= 0.0:
		_stop()
		return
	# 不调用 Entity.apply_damage，不发送 damage_taken，也不应用任何状态。
	hit_seq += 1
	poise_controller.receive_damage(data)
	presenter.present_hit()


func _is_host() -> bool:
	return authoritative and is_inside_tree() and (not multiplayer.has_multiplayer_peer() or multiplayer.is_server())


func can_act() -> bool:
	return _is_host() and not stopped and is_instance_valid(proxy) and proxy.current_health > 0.0 and proxy.can_act()


func _process(_delta: float) -> void:
	if not is_instance_valid(proxy) or hit_reaction_controller == null:
		return
	if not _is_host() or not is_instance_valid(body) or proxy.is_dead or proxy.current_health <= 0.0:
		_stop()
		return
	proxy.global_position = body.global_position
	if hit_reaction_controller.hit_stun_active:
		(body as CharacterBody2D).velocity = Vector2.ZERO


func _on_stun_started(_duration: float) -> void:
	if is_instance_valid(body):
		(body as CharacterBody2D).velocity = Vector2.ZERO
	# 父级在这里取消尚未落地的近战前摇；不重复应用任何控制状态。
	action_interrupted.emit()


func _on_break(target: Entity, breaker: Entity, data: DamageData) -> void:
	break_seq += 1
	local_poise_broken.emit(target, breaker, data)


func _stop() -> void:
	if stopped:
		return
	stopped = true
	hit_reaction_controller.bind_target(null)
	hit_reaction_controller.set_process(false)
	poise_controller.bind_target(null, null, null)
	poise_controller.poise_active = false
	poise_controller.poise_state_changed.emit(false)
	presenter.presentation_stunned = false
	if is_instance_valid(poise_controller.poise_outline):
		poise_controller.poise_outline.set_poise(0.0, 0.0, false)


## 只包含原始标量；无节点、资源、颜色、位置或可执行事件。
func snapshot() -> Dictionary:
	if not _is_host() or not is_instance_valid(proxy) or hit_reaction_controller == null:
		return {}
	if proxy.is_dead or proxy.current_health <= 0.0:
		_stop()
	revision += 1
	var dead: bool = proxy.is_dead or proxy.current_health <= 0.0
	return {
		"v": 1, "revision": revision, "hit_seq": hit_seq, "break_seq": break_seq,
		"poise": poise_controller.current_poise, "max_poise": poise_controller.max_poise,
		"poise_active": poise_controller.poise_active and not dead,
		"broken": poise_controller.poise_break_active and not dead,
		"stunned": hit_reaction_controller.hit_stun_active and not dead,
		"stun_remaining": hit_reaction_controller.hit_stun_remaining if not dead else 0.0,
		"dead": dead, "hit_animation": String(hit_reaction_controller.hit_animation_name),
		"pause_fallback": hit_reaction_controller.pause_animation_without_hit_animation,
	}


func apply_presentation(data: Dictionary) -> bool:
	if _is_host() or presenter == null:
		return false
	return presenter.apply_presentation(data)


## 严格字段、标量类型、有限值、范围及状态一致性；拒绝额外字段及对象。
static func valid_snapshot(value: Variant) -> bool:
	return CoopEnemyFeedbackSnapshot.valid_snapshot(value)


func _exit_tree() -> void:
	if is_instance_valid(hit_reaction_controller):
		hit_reaction_controller.bind_target(null)
		hit_reaction_controller.queue_free()
	if is_instance_valid(poise_controller):
		poise_controller.local_damage_sink = Callable()
		poise_controller.local_break_event_sink = Callable()
		poise_controller.local_break_feedback_sink = Callable()
