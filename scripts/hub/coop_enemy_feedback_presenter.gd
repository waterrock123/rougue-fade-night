## 客户端只播放原生韧性反馈，不接收伤害、不推进韧性、不获取动作锁。
class_name CoopEnemyFeedbackPresenter
extends Node

var proxy: Entity
var body: Node2D
var sprite: AnimatedSprite2D
var poise_controller: EnemyPoiseController
var feedback_controller: EnemyPoiseFeedbackController
var health_bar: TextureProgressBar
var break_label: Label
var hit_remaining: float = 0.0
var label_remaining: float = 0.0
var last_revision: int = -1
var last_hit: int = 0
var last_break: int = 0
var last_state: Dictionary = {}
var owns_proxy: bool = false
var presentation_stunned: bool = false
var saved_speed: float = 1.0
var visual_paused: bool = false
var authority_hit_controller: EnemyHitReactionController
var source_bar: TextureProgressBar
var remote_frozen: bool = false
var freeze_paused: bool = false
var freeze_saved_speed: float = 1.0
var freeze_saved_color: Color = Color.WHITE
var always_show_health: bool = false


## 必须先加入场景树；原配置应为未加入树的 skeleton 场景根节点。
func configure(new_proxy: Entity, new_body: Node, original_enemy_config: Node) -> void:
	assert(proxy == null, "每个表现器只能配置一次")
	body = new_body as Node2D
	assert(body != null and original_enemy_config != null)
	proxy = new_proxy
	if proxy == null:
		proxy = Entity.new()
		proxy.enable_depth_sorting = false
		proxy.collision_layer = 0
		proxy.collision_mask = 0
		proxy.set_process(false)
		proxy.set_physics_process(false)
		add_child(proxy)
		owns_proxy = true
	sprite = CoopEnemyFeedbackConfig.bind_visual(proxy, body, original_enemy_config)
	assert(sprite != null, "请先配置联机敌人 body.sprite")
	proxy.global_position = body.global_position
	source_bar = original_enemy_config.get_node_or_null("EnemyHealthBar") as TextureProgressBar
	always_show_health = original_enemy_config is AnchoredEncounterBoss and not original_enemy_config.hide_health_bar_when_full
	_setup_local_ui()
	source_bar = null
	poise_controller = EnemyPoiseController.new()
	poise_controller.name = "PoiseController"
	CoopEnemyFeedbackConfig.copy_properties(original_enemy_config, poise_controller, CoopEnemyFeedbackConfig.POISE)
	proxy.add_child(poise_controller)
	poise_controller.bind_target(null, null, health_bar)
	poise_controller.local_break_feedback_sink = present_break_feedback
	feedback_controller = EnemyPoiseFeedbackController.new()
	feedback_controller.name = "PoiseFeedbackController"
	CoopEnemyFeedbackConfig.copy_properties(original_enemy_config, feedback_controller, CoopEnemyFeedbackConfig.FEEDBACK)
	proxy.add_child(feedback_controller)
	feedback_controller.bind_target(proxy, poise_controller)


func _setup_local_ui() -> void:
	health_bar = TextureProgressBar.new()
	health_bar.name = "CoopFeedbackHealthBar"
	health_bar.position = Vector2(-16.0, -19.0)
	health_bar.size = Vector2(32.0, 4.0)
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if source_bar != null:
		health_bar.texture_under = source_bar.texture_under
		health_bar.texture_progress = source_bar.texture_progress
		health_bar.texture_over = source_bar.texture_over
		if always_show_health:
			health_bar.position = source_bar.position
			if int(body.get_meta("kind", -1)) == CoopEnemyCatalog.ANCIENT_TREE:
				health_bar.position.y *= CoopCombatEnemy.TREE_VISUAL_SCALE
			health_bar.size = source_bar.size
			health_bar.nine_patch_stretch = source_bar.nine_patch_stretch
	body.add_child(health_bar)
	break_label = Label.new()
	break_label.position = Vector2(-18.0, -36.0)
	break_label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
	break_label.add_theme_font_size_override("font_size", 10)
	break_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	break_label.hide()
	body.add_child(break_label)


func _process(delta: float) -> void:
	if not is_instance_valid(body) or not is_instance_valid(proxy):
		return
	proxy.global_position = body.global_position
	_refresh_health_bar()
	if float(body.get("health")) <= 0.0:
		_clear_defeat_overrides()
		return
	hit_remaining = maxf(0.0, hit_remaining - delta)
	label_remaining = maxf(0.0, label_remaining - delta)
	if is_instance_valid(break_label):
		break_label.visible = label_remaining > 0.0
	var material: ShaderMaterial = feedback_controller.visual_material if feedback_controller != null else null
	if material != null and material.shader.code.contains("is_hurt"):
		material.set_shader_parameter("is_hurt", hit_remaining > 0.0 and CoopDamageFeedbackState.flash_on(0.2 - hit_remaining))
	# 父级应在 body.display() 后调用 refresh_animation，防止基础动画覆盖受击表现。
	refresh_animation()


func _refresh_health_bar() -> void:
	var health: float = float(body.get("health"))
	var maximum: float = float(body.get("maximum_health"))
	if not owns_proxy:
		health = proxy.current_health
		maximum = proxy.get_runtime_max_health()
	health_bar.max_value = maxf(maximum, 1.0)
	health_bar.value = health
	health_bar.visible = health > 0.0 and (always_show_health or health < maximum or poise_controller.poise_active or label_remaining > 0.0)


func present_hit() -> void:
	hit_remaining = 0.2


func present_break_feedback() -> void:
	label_remaining = poise_controller.break_ui_feedback_duration
	break_label.text = poise_controller.break_text
	break_label.modulate = poise_controller.break_text_color
	if poise_controller.poise_outline != null:
		poise_controller.poise_outline.play_break_feedback(label_remaining)


## 同一快照重复或乱序到达不重放闪光、音效、震屏；首帧只恢复持续状态。
func apply_presentation(data: Dictionary) -> bool:
	if not CoopEnemyFeedbackSnapshot.valid_snapshot(data) or proxy == null:
		return false
	if is_instance_valid(authority_hit_controller):
		return false
	if int(data["revision"]) <= last_revision:
		return false
	if int(data["hit_seq"]) < last_hit or int(data["break_seq"]) < last_break:
		return false
	var initial: bool = last_revision < 0
	var active: bool = data["poise_active"]
	if poise_controller.poise_active != active:
		poise_controller.poise_active = active
		poise_controller.poise_state_changed.emit(active)
	if last_state.is_empty() or data["poise"] != last_state["poise"] or active != last_state["poise_active"]:
		poise_controller.poise_outline.set_poise(float(data["poise"]), float(data["max_poise"]), active)
	presentation_stunned = data["stunned"] and not data["dead"]
	if not initial and not data["dead"]:
		if int(data["hit_seq"]) > last_hit:
			present_hit()
		if int(data["break_seq"]) > last_break:
			poise_controller.poise_broken.emit(float(data["stun_remaining"]))
			present_break_feedback()
	last_revision = data["revision"]
	last_hit = data["hit_seq"]
	last_break = data["break_seq"]
	last_state = data.duplicate()
	poise_controller.current_poise = float(data["poise"])
	poise_controller.max_poise = float(data["max_poise"])
	poise_controller.poise_break_active = data["broken"]
	refresh_animation()
	return true


func refresh_animation() -> void:
	if not is_instance_valid(sprite):
		return
	if is_instance_valid(body) and float(body.get("health")) <= 0.0:
		_clear_defeat_overrides()
		return
	if _refresh_freeze(): return
	if is_instance_valid(authority_hit_controller):
		var name_to_play: StringName = authority_hit_controller.hit_animation_name
		if authority_hit_controller.hit_stun_active and sprite.sprite_frames != null:
			if sprite.sprite_frames.has_animation(name_to_play) and sprite.animation != name_to_play:
				sprite.play(name_to_play)
		return
	if last_state.is_empty():
		return
	var hit_name: StringName = StringName(last_state["hit_animation"])
	var has_hit: bool = sprite.sprite_frames != null and sprite.sprite_frames.has_animation(hit_name)
	if presentation_stunned and has_hit:
		if sprite.animation != hit_name:
			sprite.play(hit_name)
	var pause: bool = presentation_stunned and not has_hit and bool(last_state["pause_fallback"])
	if pause and not visual_paused:
		saved_speed = sprite.speed_scale
		sprite.speed_scale = 0.0
	elif not pause and visual_paused:
		sprite.speed_scale = saved_speed
	visual_paused = pause


## 死亡优先于受击、破韧和冰冻；只解除表现覆盖，不在客户端清状态或重算伤害。
func _clear_defeat_overrides() -> void:
	hit_remaining = 0.0
	label_remaining = 0.0
	presentation_stunned = false
	if is_instance_valid(break_label): break_label.hide()
	if is_instance_valid(sprite):
		if visual_paused or freeze_paused: sprite.speed_scale = 1.0
		if freeze_paused: sprite.self_modulate = freeze_saved_color
	visual_paused = false
	freeze_paused = false
	remote_frozen = false
	var material: ShaderMaterial = feedback_controller.visual_material if is_instance_valid(feedback_controller) else null
	if material != null and material.shader != null and material.shader.code.contains("is_hurt"):
		material.set_shader_parameter("is_hurt", false)


## 冰冻只同步表现，客户端不添加状态或获取动作锁；解冻恢复原动画速度。
func _refresh_freeze() -> bool:
	var frozen: bool = remote_frozen if owns_proxy else not proxy.animation_pause_sources.is_empty()
	if frozen and not freeze_paused:
		freeze_saved_speed = sprite.speed_scale
		freeze_saved_color = sprite.self_modulate
	if frozen:
		# 房主的原生状态已经管理动画暂停，不能再次保存/恢复它的零速快照。
		if owns_proxy: sprite.speed_scale = 0.0
		sprite.self_modulate = Color(0.7, 0.88, 1.0)
	elif freeze_paused:
		if owns_proxy: sprite.speed_scale = freeze_saved_speed
		sprite.self_modulate = freeze_saved_color
	freeze_paused = frozen
	return frozen


func _exit_tree() -> void:
	if is_instance_valid(sprite) and freeze_paused:
		if owns_proxy: sprite.speed_scale = freeze_saved_speed
		sprite.self_modulate = freeze_saved_color
	if is_instance_valid(sprite) and visual_paused:
		sprite.speed_scale = saved_speed
	if is_instance_valid(sprite) and is_instance_valid(proxy):
		if sprite.animation_finished.is_connected(proxy.on_animation_finished):
			sprite.animation_finished.disconnect(proxy.on_animation_finished)
		if proxy.animated_sprite == sprite:
			proxy.animated_sprite = null
	if is_instance_valid(health_bar):
		health_bar.queue_free()
	if is_instance_valid(break_label):
		break_label.queue_free()
	if is_instance_valid(feedback_controller):
		feedback_controller.bind_target(null, null)
		feedback_controller.queue_free()
	if is_instance_valid(poise_controller):
		poise_controller.bind_target(null, null, null)
		poise_controller.queue_free()
