## 两端使用同一个原Manifest的美术树；不运行其碰撞脚本、不在客户端计算伤害。
class_name CoopManifestPresenter
extends Node

var world: Node2D
var views: Dictionary = {}
var profiles: Dictionary = {}
var rows: Dictionary = {}
var audio_receiver: Callable
var last_sound_id: int = 0


## 房主与客户端均由表现端播放一次；重复或过期快照不会补播。
func push_sounds(data: Array) -> void:
	if not CoopManifestProfile.valid_sound_snapshot(data): return
	for row: Dictionary in data:
		if row["id"] <= last_sound_id: continue
		last_sound_id = row["id"]
		if row["elapsed"] > 0.35: continue
		var kind: int = row["kind"]
		if not profiles.has(kind): profiles[kind] = CoopManifestProfile.build(load(CoopManifestProfile.SCENES[kind]))
		var config: AudiioConfig = profiles[kind].get("hit_sound") as AudiioConfig
		if config == null: continue
		if not audio_receiver.is_null():
			if audio_receiver.is_valid(): audio_receiver.call(config, row["position"])
		else: AudioController.play(config, row["position"])


func push(data: Array) -> void:
	var present: Dictionary = {}
	for row: Dictionary in data:
		var id: int = row["id"]
		present[id] = true
		if not views.has(id):
			var scene: PackedScene = load(CoopManifestProfile.SCENES[row["kind"]]) as PackedScene
			var visual: Node2D = CoopManifestVisual.create(scene)
			if visual == null: continue
			world.add_child(visual)
			visual.global_position = row["position"]
			views[id] = visual
			if not profiles.has(row["kind"]): profiles[row["kind"]] = CoopManifestProfile.build(scene)
			if row["kind"] == CoopManifestProfile.LANDING_SPORE:
				var warning: EncounterWarning = EncounterWarning.new()
				warning.name = "LandingMarker"
				warning.radius = profiles[row["kind"]].get("radius", 0.0)
				warning.top_level = true
				warning.z_index = -2
				visual.add_child(warning)
				warning.set_process(false)
				warning.global_position = row["target"]
			elif row["kind"] == CoopManifestProfile.RING_SPORE:
				var sprite: Sprite2D = visual.get_node_or_null("Sprite2D") as Sprite2D
				if sprite != null and sprite.texture == null:
					var marker: EncounterWarning = EncounterWarning.new()
					marker.radius = (profiles[row["kind"]]["shape"] as CircleShape2D).radius
					marker.color = Color(0.78, 1.0, 0.3, 0.95)
					marker.z_index = 1
					visual.add_child(marker)
					marker.set_process(false)
		rows[id] = row.duplicate()
		if row.has("scale"): (views[id] as Node2D).scale = row["scale"]
	for id: int in views.keys():
		if not present.has(id):
			(views[id] as Node).queue_free()
			views.erase(id)
			rows.erase(id)


func _process(delta: float) -> void:
	for id: int in views:
		var node: Node2D = views[id]
		var row: Dictionary = rows[id]
		var profile: Dictionary = profiles[row["kind"]]
		node.global_position = node.global_position.lerp(row["position"], 1.0 - exp(-35.0 * delta))
		node.visible = row["phase"] == "fly" or profile.get("animated_projectile", false)
		row["elapsed"] += delta
		if row["kind"] == CoopManifestProfile.LANDING_SPORE:
			node.visible = true
			_sample_landing(node, row, profile)
		elif row["kind"] == 1:
			var pivot: Node2D = node.get_node_or_null("VisualPivot") as Node2D
			if pivot != null:
				var progress: float = clampf(row["elapsed"] / maxf(profile.get("flight_time", 0.45), 0.01), 0, 1)
				pivot.position.y = -sin(progress * PI) * profile.get("arc_height", 56.0)
		else:
			node.rotation = (row["direction"] as Vector2).angle()
			if profile.get("is_rotate", false): node.rotation += row["elapsed"] * profile.get("rotate_speed", 0.0)
			if row["kind"] == 7: node.rotation += float(id % 32) * 0.73
		_sample_animation(node, profile, row)
		if row["kind"] == 2:
			var lance: AnimatedSprite2D = node.get_node_or_null("PixelfxIceLance") as AnimatedSprite2D
			var original: AnimatedSprite2D = node.get_node("AnimatedSprite2D") as AnimatedSprite2D
			if lance != null:
				lance.visible = row["phase"] == "fly" and PixelfxLibrary.enabled("ice_lance")
				original.self_modulate.a = 0.0 if lance.visible else 1.0
				CoopManifestVisual.sample(lance, fmod(float(row["elapsed"]), 0.8) / 0.8)


func _sample_landing(node: Node2D, row: Dictionary, profile: Dictionary) -> void:
	var flying: bool = row["phase"] == "fly"
	var pivot: Node2D = node.get_node("VisualPivot") as Node2D
	var area: Node2D = node.get_node("AreaVisual") as Node2D
	var warning: EncounterWarning = node.get_node_or_null("LandingMarker") as EncounterWarning
	if warning == null: return
	pivot.visible = flying
	area.visible = not flying
	warning.duration = maxf(profile.get("flight_time" if flying else "area_duration", 1.0), 0.01)
	warning.elapsed = row["elapsed"]
	warning.color = Color(1.0, 0.21, 0.07, 0.25) if flying else LandingStatusAreaManifest.HAZARD_FILL
	warning.outline_color = LandingStatusAreaManifest.HAZARD_OUTLINE
	warning.outline_width = 0.7 if flying else 1.5
	warning.modulate.a = 1.0 if flying else clampf((warning.duration - warning.elapsed) / 0.24, 0.0, 1.0)
	if not flying: node.global_position = row["target"]
	warning.queue_redraw()
	pivot.position.y = -sin(clampf(warning.elapsed / warning.duration, 0.0, 1.0) * PI) * profile.get("arc_height", 0.0)
	area.modulate.a = warning.modulate.a


func _sample_animation(node: Node, profile: Dictionary, row: Dictionary) -> void:
	var sprite: AnimatedSprite2D = node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null: return
	var timelines: Dictionary = profile.get("timelines", {})
	var animation: StringName = profile.get("default_animation", sprite.animation)
	var time: float = maxf(float(row["elapsed"]), 0.0)
	var loop: bool = false
	if row["kind"] == 4: animation = profile.get("animation_name", &"default")
	elif row["phase"] == "hit": animation = profile.get("hit_animation", &"hit")
	elif profile.get("animated_projectile", false):
		animation = profile.get("start_animation", &"start")
		var duration: float = timelines.get(animation, {}).get("duration", 0.0)
		if time >= duration:
			time -= duration
			animation = profile.get("repeat_animation", &"repeatable")
			loop = true
	else: loop = sprite.sprite_frames.get_animation_loop(animation)
	_sample_timeline(sprite, animation, timelines.get(animation, {}), time, loop)


## 按缓存的帧末时间二分取帧；收尾停在最后一帧，只有飞行循环会回绕。
func _sample_timeline(sprite: AnimatedSprite2D, animation: StringName, timeline: Dictionary, elapsed: float, loop: bool) -> void:
	var ends: Array = timeline.get("ends", [])
	var duration: float = timeline.get("duration", 0.0)
	if ends.is_empty() or duration <= 0.0 or not sprite.sprite_frames.has_animation(animation): return
	var time: float = fposmod(elapsed, duration) if loop else clampf(elapsed, 0.0, duration)
	var index: int = mini(ends.bsearch(time, false), ends.size() - 1)
	var start: float = float(ends[index - 1]) if index > 0 else 0.0
	sprite.animation = animation
	sprite.set_frame_and_progress(index, clampf((time - start) / maxf(float(ends[index]) - start, 0.001), 0.0, 1.0))


func _exit_tree() -> void:
	for visual: Node in views.values():
		if is_instance_valid(visual): visual.queue_free()
