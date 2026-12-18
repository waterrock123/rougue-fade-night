extends CanvasLayer

const DURATION := 3.55
const Banter := preload("res://scripts/ui/boss_banter.gd")
const INK := Color("432e21")
const GOLD := Color("f1c17e")
var root := Control.new()
var intro := Control.new()
var paper := Panel.new()
var life := ColorRect.new()
var guard := ColorRect.new()
var phase_label: Label
var percentage: Label
var headline: Label
var ratio_mark := 0.0
var phase_two := false
var boss: Node2D
var remaining := 0.0
var intro_duration := DURATION
var shot: Camera2D
var original: Camera2D
var start := Vector2.ZERO
var focus := Vector2.ZERO
var single_scene: Node
var saved_mode := Node.PROCESS_MODE_INHERIT
var frame_sprite: AnimatedSprite2D
var sprite_mode := Node.PROCESS_MODE_INHERIT
var last_display := []


static func duration_for(count: int) -> float:
	return DURATION + 0.85 * clampi(count - 1, 0, 3)


func setup(target: Node2D, config: Node, duration: float, members: Array = [], roll_seed: int = 0) -> void:
	boss = target
	layer = 18
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.resized.connect(_layout)
	var title := str(config.get_meta("boss_title", "首领"))
	if "phase_two_health_ratio" in config:
		ratio_mark = clampf(float(config.get("phase_two_health_ratio")), 0.0, 1.0)
	_build_paper(title)
	_build_intro(title, str(config.get_meta("boss_epithet", "")))
	intro_duration = duration_for(members.size())
	if duration > 0:
		Banter.attach(intro, title, members, roll_seed)
	_layout()
	remaining = clampf(duration, 0.0, intro_duration)
	if remaining > 0.0:
		_begin_shot()
		_sample()
	else:
		_end_shot()


func _layout() -> void:
	var factor := minf(root.size.x / 1920.0, root.size.y / 1080.0)
	intro.scale = Vector2.ONE * factor
	intro.position = (root.size - intro.size * factor) * 0.5
	# 给左右两侧的战徽和菜单留出空间。
	paper.scale = Vector2.ONE * factor * 0.84
	paper.position.x = roundf((root.size.x - paper.size.x * paper.scale.x) * 0.5)
	paper.position.y = 18.0 * factor


func _put(host: Control, node: Control, rect: Rect2) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(node)
	node.position = rect.position
	node.size = rect.size


func _rect(host: Control, bounds: Rect2, color: Color) -> ColorRect:
	var box := ColorRect.new()
	box.color = color
	_put(host, box, bounds)
	return box


func _text(host: Control, caption: String, rect: Rect2, points: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", points)
	_put(host, label, rect)
	return label


func _build_paper(title: String) -> void:
	_put(root, paper, Rect2(0, 0, 684, 100))
	var style := StyleBoxFlat.new()
	style.bg_color = Color("fff2d2")
	style.border_color = Color("996538")
	style.border_width_bottom = 4
	style.set_corner_radius_all(7)
	style.shadow_size = 6
	style.shadow_color = Color(0.12, 0.07, 0.04, 0.4)
	paper.add_theme_stylebox_override("panel", style)
	_rect(paper, Rect2(21, 15, 6, 27), Color("577348"))
	var name_label := _text(paper, title, Rect2(37, 5, 245, 44), 30, INK)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	phase_label = _text(paper, "", Rect2(275, 7, 134, 40), 21, Color("85512e"))
	percentage = _text(paper, "", Rect2(434, 7, 228, 40), 22, INK)
	percentage.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_rect(paper, Rect2(21, 53, 642, 24), Color("56342d"))
	life = _rect(paper, Rect2(21, 53, 642, 24), Color("b53939"))
	if ratio_mark > 0.0:
		_rect(paper, Rect2(19 + roundf(642 * ratio_mark), 51, 4, 28), GOLD)
	guard = _rect(paper, Rect2(21, 81, 642, 7), Color("69564b"))
	_rect(guard, Rect2(0, 0, 642, 7), Color.WHITE)
	guard.hide()
	paper.hide()


func _build_intro(title: String, epithet: String) -> void:
	_put(root, intro, Rect2(0, 0, 1920, 1080))
	var shade := _rect(intro, Rect2(-1920, -1080, 5760, 3240), Color.WHITE)
	var fx := ShaderMaterial.new()
	fx.shader = Shader.new()
	fx.shader.code = """
	shader_type canvas_item;
	void fragment(){
		float vignette = smoothstep(0.10, 0.67, distance(SCREEN_UV, vec2(0.5,0.41)));
		float bottom = smoothstep(0.44,0.87,SCREEN_UV.y);
		float alpha = max(vignette * 0.87,bottom * 0.86);
		if (SCREEN_UV.y < 0.055 || SCREEN_UV.y > 0.945) alpha = 1.0;
		COLOR = vec4(0.075,0.04,0.034,alpha * COLOR.a);
	}"""
	shade.material = fx
	_text(intro, "首 领 现 身", Rect2(510, 661, 900, 48), 28, GOLD)
	headline = _text(intro, title, Rect2(360, 706, 1200, 129), 94, Color("fff3d6"))
	headline.add_theme_constant_override("outline_size", 7)
	headline.add_theme_color_override("font_outline_color", Color("34190f"))
	headline.pivot_offset = headline.size / 2.0
	_rect(intro, Rect2(595, 851, 730, 2), GOLD)
	_text(intro, epithet, Rect2(320, 866, 1280, 60), 32, GOLD)


# 临时镜头不修改跟随相机的缩放、震动或平滑配置。
func _begin_shot() -> void:
	original = get_viewport().get_camera_2d()
	if original == null:
		return
	start = original.get_screen_center_position()
	focus = boss.global_position
	frame_sprite = boss.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if frame_sprite != null:
		focus = frame_sprite.global_position
		sprite_mode = frame_sprite.process_mode
		frame_sprite.process_mode = Node.PROCESS_MODE_PAUSABLE
	shot = Camera2D.new()
	shot.process_mode = Node.PROCESS_MODE_PAUSABLE
	boss.get_parent().add_child(shot)
	shot.top_level = true
	shot.make_current()


func _sample() -> void:
	var t := 1.0 - remaining / intro_duration
	var weight := smoothstep(0, 0.28, t) * (1.0 - smoothstep(0.76, 1.0, t))
	intro.modulate.a = smoothstep(0, 0.16, t) * (1.0 - smoothstep(0.78, 1.0, t))
	headline.scale = Vector2.ONE * lerpf(1.14, 1.0, smoothstep(0.12, 0.36, t))
	headline.modulate.a = smoothstep(0.10, 0.27, t)
	if is_instance_valid(shot) and is_instance_valid(original):
		# 古树在生成下一帧才会选好安全落点。
		if is_instance_valid(boss):
			focus = frame_sprite.global_position if is_instance_valid(frame_sprite) else boss.global_position
		shot.zoom = original.zoom * (1.0 + 0.17 * weight)
		var lift := get_viewport().get_visible_rect().size.y * 0.09 / shot.zoom.y
		shot.global_position = start.lerp(focus + Vector2.DOWN * lift, weight)


func _end_shot() -> void:
	if is_instance_valid(shot):
		if is_instance_valid(original) and original.is_inside_tree() and shot.is_current():
			original.make_current()
		shot.queue_free()
		shot = null
	if is_instance_valid(frame_sprite):
		frame_sprite.process_mode = sprite_mode
		frame_sprite = null
	if is_instance_valid(single_scene):
		single_scene.process_mode = saved_mode
		single_scene = null
	intro.hide()
	layer = 0
	paper.show()


func _exit_tree() -> void:
	if remaining > 0.0:
		_end_shot()


func advance(seconds_left: float) -> void:
	if remaining <= 0.0:
		return
	remaining = clampf(seconds_left, 0.0, remaining)
	if remaining > 0:
		_sample()
	else:
		_end_shot()


func update_values(hp: float, maximum: float, poise: Node, phase := 0) -> void:
	if maximum <= 0 or hp <= 0:
		hide()
		return
	var ratio := clampf(hp / maximum, 0, 1)
	var broken := false
	var armor := -1.0
	if is_instance_valid(poise):
		broken = bool(poise.get("poise_break_active"))
		if poise.get("poise_active"):
			armor = clampf(float(poise.get("current_poise")) / maxf(0.001, poise.get("max_poise")), 0, 1)
	phase_two = phase_two or phase == 2 or (phase == 0 and ratio_mark > 0 and ratio <= ratio_mark)
	var display := [hp, maximum, armor, broken, phase_two]
	if display == last_display:
		return
	last_display = display
	life.size.x = roundf(642 * ratio)
	percentage.text = "%d / %d" % [ceili(hp), ceili(maximum)]
	guard.visible = armor >= 0
	(guard.get_child(0) as Control).size.x = roundf(642 * maxf(armor, 0))
	phase_label.text = "第二阶段" if phase_two else ("第一阶段" if ratio_mark > 0 else "首领")
	if broken:
		phase_label.text = "破韧"
	elif guard.visible:
		phase_label.text = "韧性"


func bind_single(scene: Node) -> void:
	single_scene = scene
	saved_mode = scene.process_mode
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	set_process(true)


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	if not is_instance_valid(boss) or boss.get("is_dead"):
		queue_free()
		return
	advance(remaining - delta)
	var phase := int(boss.call("get_encounter_phase")) if boss.has_method("get_encounter_phase") else 0
	update_values(boss.get("current_health"), boss.call("get_runtime_max_health"), boss.get("poise_controller"), phase)
