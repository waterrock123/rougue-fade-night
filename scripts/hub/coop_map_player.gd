## 共斗地图的轻量物理角色：复用角色视觉与玩家身体尺寸，不运行单人Player的战斗逻辑。
class_name CoopMapPlayer
extends HubPlayer

var peer_id: int = 0
var is_authority_body: bool = false
var is_local_player: bool = false
var facing: int = 1
var render_position: Vector2
var visual_origin: Vector2
var label_origin: Vector2
var last_pose_ms: int = 0
var configured: bool = false
var downed: bool = false
var downed_animation: StringName = &""
var downed_elapsed: float = 0.0
var control_animation_paused: bool = false
@onready var name_label: Label = $NameLabel
@onready var camera: Camera2D = $Camera2D


func _ready() -> void:
	# 不调用HubPlayer._ready，避免加入单人player组并被大厅交互、装备或全局效果选中。
	move_speed = CoopMapMotionState.MOVE_SPEED


func configure(entry: Dictionary, local: bool, authoritative: bool) -> void:
	peer_id = int(entry["peer_id"])
	is_local_player = local
	is_authority_body = authoritative
	set_character(CoopLobbyRules.get_character(str(entry["character_id"])) as Character)
	visual_origin = animated_sprite.position
	label_origin = name_label.position
	name_label.text = str(entry["name"]) + (" · 你" if local else "")
	name_label.modulate = Color(1, 0.86, 0.5) if local else Color(0.78, 0.9, 1)
	camera.enabled = local
	if local:
		camera.make_current()
	reset_pose(entry["position"])
	configured = true


func reset_pose(value: Vector2) -> void:
	position = value
	render_position = value
	velocity = Vector2.ZERO
	_update_visual_offset()


func _physics_process(_delta: float) -> void:
	# 输入由界面采集，移动由房主世界推进；绝不能执行HubPlayer的自动本机输入。
	pass


func step_authority(direction: Vector2, delta: float, on_frost_ice: bool = false) -> void:
	if not is_authority_body or downed:
		velocity = Vector2.ZERO
		return
	var step: float = clampf(delta, 0.0001, 0.05)
	var before: Vector2 = position
	var movement_velocity: Vector2 = direction.limit_length(1.0) * move_speed
	if on_frost_ice:
		movement_velocity = Entity.step_terrain_velocity(
			velocity, movement_velocity, step,
			BattleMap.ICE_ACCELERATION, BattleMap.ICE_FRICTION, BattleMap.ICE_TURN_CONTROL
		)
	var motion: Vector2 = movement_velocity * step
	# 与正式实体相同，使用CharacterBody2D滑动碰撞，不直接改坐标穿墙。
	for slide: int in range(3):
		if motion.is_zero_approx():
			break
		var hit: KinematicCollision2D = move_and_collide(motion)
		if hit == null:
			break
		motion = hit.get_remainder().slide(hit.get_normal())
	velocity = (position - before) / step
	if not is_zero_approx(direction.x):
		facing = -1 if direction.x < 0.0 else 1


func motion_snapshot() -> Dictionary:
	return {"peer_id": peer_id, "position": position, "velocity": velocity, "facing": facing, "sliding": velocity.length() > move_speed + 0.1, "move_speed": move_speed}


func apply_authority_pose(entry: Dictionary) -> void:
	if is_authority_body:
		return
	position = entry["position"]
	last_pose_ms = Time.get_ticks_msec()
	velocity = entry["velocity"]
	move_speed = float(entry.get("move_speed", move_speed))
	facing = int(entry["facing"])
	if render_position.distance_squared_to(position) > 4096.0:
		render_position = position


func _process(delta: float) -> void:
	if not configured:
		return
	if is_authority_body:
		render_position = position
	else:
		if Time.get_ticks_msec() - last_pose_ms > CoopLobbyRules.INPUT_TIMEOUT_MS:
			velocity = Vector2.ZERO
		var rate: float = 30.0 if is_local_player else 18.0
		var next: Vector2 = render_position.lerp(position, 1.0 - exp(-rate * maxf(delta, 0.0)))
		var from: Transform2D = global_transform
		var parent_world: Node2D = get_parent() as Node2D
		from.origin = parent_world.to_global(render_position)
		# 平滑只作用于显示；插值线段切过墙角时贴回房主合法位置，不让显示一直卡在墙里。
		var motion: Vector2 = parent_world.to_global(next) - from.origin
		render_position = position if test_move(from, motion, null, 0.02) else next
	_update_visual_offset()
	_update_character_animation(delta)
	if character != null and character.visual_data != null:
		animated_sprite.flip_h = (facing < 0) != character.visual_data.default_facing_left


func _update_visual_offset() -> void:
	var offset: Vector2 = render_position - position
	animated_sprite.position = visual_origin + offset
	name_label.position = label_origin + offset
	camera.position = offset


func _update_character_animation(delta: float) -> void:
	if downed:
		control_animation_paused = false
		_update_downed_animation(delta)
		return
	if bool(get_meta("coop_frozen", false)):
		control_animation_paused = true
		animated_sprite.pause()
		return
	if control_animation_paused:
		control_animation_paused = false
		animated_sprite.play()
	downed_animation = &""
	downed_elapsed = 0.0
	if str(get_meta("coop_cast_phase", "")) == "cast" and animated_sprite.sprite_frames != null:
		var animation: StringName = StringName(get_meta("shared_cast_animation", ""))
		if animation == &"": animation = &"cast" if animated_sprite.sprite_frames.has_animation(&"cast") else &"thrown"
		if animated_sprite.sprite_frames.has_animation(animation):
			if animated_sprite.animation != animation: animated_sprite.play(animation)
			return
	if str(get_meta("coop_cast_phase", "")) == "attack" and animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation(&"attack"):
		var serial: int = int(get_meta("coop_basic_serial", 0))
		if int(get_meta("coop_played_basic_serial", -1)) != serial:
			animated_sprite.play(&"attack")
			animated_sprite.set_frame_and_progress(0, 0.0)
			set_meta("coop_played_basic_serial", serial)
		return
	if str(get_meta("coop_cast_phase", "")) == "shoot" and animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation(&"cast"):
		if animated_sprite.animation != &"cast" or not animated_sprite.is_playing():
			animated_sprite.play(&"cast")
		return
	_update_animation(velocity)


## 手动推进一次倒地动画，兼容资源误设循环；不修改共享SpriteFrames，也不依赖结束信号。
func _update_downed_animation(delta: float) -> void:
	var frames: SpriteFrames = animated_sprite.sprite_frames
	if frames == null:
		return
	if downed_animation == &"":
		for candidate: StringName in [&"die", &"death", &"defeat", &"dead"]:
			if frames.has_animation(candidate) and frames.get_frame_count(candidate) > 0:
				downed_animation = candidate
				break
		if downed_animation == &"":
			animated_sprite.pause()
			return
		animated_sprite.animation = downed_animation
		animated_sprite.set_frame_and_progress(0, 0.0)
		downed_elapsed = 0.0
	animated_sprite.pause()
	var count: int = frames.get_frame_count(downed_animation)
	var speed: float = frames.get_animation_speed(downed_animation)
	if speed <= 0.0:
		animated_sprite.set_frame_and_progress(count - 1, 1.0)
		return
	downed_elapsed += maxf(delta, 0.0)
	var frame: int = animated_sprite.frame
	var duration: float = frames.get_frame_duration(downed_animation, frame) / speed
	while frame < count - 1 and downed_elapsed >= duration:
		downed_elapsed -= duration
		frame += 1
		duration = frames.get_frame_duration(downed_animation, frame) / speed
	animated_sprite.set_frame_and_progress(frame, 1.0 if frame == count - 1 else clampf(downed_elapsed / maxf(duration, 0.0001), 0.0, 1.0))
