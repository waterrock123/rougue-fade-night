## 房主/客户端共用敌人纯表现。配置只从本地原敌人读取，节点不承担任何伤害或状态。
class_name CoopEnemyCuePresenter
extends Node

var world: Node2D
var source: Node
var body: Node2D
var visuals: Dictionary = {}
var play_sounds: bool = true
var audio_receiver: Callable
var last_sound_serial: int = 0


func push(rows: Array) -> void:
	if not CoopEnemyCueState.valid(rows) or not is_instance_valid(source) or not is_instance_valid(world): return
	var seen: Dictionary = {}
	for row: Dictionary in rows:
		if row["kind"] == "sound":
			_sound(row)
			continue
		var id: int = int(row["serial"])
		seen[id] = true
		if not visuals.has(id): _create(row)
		if visuals.has(id):
			visuals[id]["elapsed"] = maxf(float(visuals[id]["elapsed"]), float(row["elapsed"]))
			_sample(visuals[id])
	for id: int in visuals.keys():
		if not seen.has(id): _remove(id)


func _create(row: Dictionary) -> void:
	var component: Node = _component(row)
	var visual: Node2D
	var duration: float = 0.0
	if row["kind"] == "telegraph" and component is AbilityEnemyTelegraph:
		visual = _warning(component)
		duration = component.warning_duration
	elif row["kind"] == "encounter_warning" and (component is AbilitySectorWarning or component is AbilityRadialGapVolley or component is AbilityRelocateToAnchor):
		var warning: EncounterWarning = EncounterWarning.new()
		warning.shape = row["shape"] as EncounterWarning.Shape
		warning.radius = row["radius"]
		warning.inner_radius = row["inner"]
		warning.angle_degrees = row["width"]
		warning.gap_degrees = row["width"]
		warning.duration = row["lifetime"]
		warning.z_index = -2
		visual = warning
		duration = warning.duration
		if component is AbilityRelocateToAnchor: duration += component.reappear_duration
	elif row["kind"] == "afterimage" and component is AbilitySpawnAfterimage:
		visual = _afterimage(component, row)
		duration = component.lifetime
	elif row["kind"] == "manifest" and component is AbilitySpawnManifest and component.presentation_only and component.manifest_scene != null:
		visual = CoopManifestVisual.create(component.manifest_scene)
		if visual != null:
			duration = CoopManifestVisual.duration(visual)
			visual.scale *= component.scale_multiplier
	if visual == null: return
	var parent: Node2D = body if row["kind"] == "manifest" and component.set_as_child and is_instance_valid(body) else world
	parent.add_child(visual)
	if row["kind"] == "encounter_warning": visual.set_process(false)
	visual.global_position = row["position"]
	if row["kind"] in ["telegraph", "encounter_warning"] or (row["kind"] == "manifest" and component.rotate_to_direction): visual.global_rotation = row["direction"].angle()
	if row["kind"] == "manifest":
		visual.global_position += component.spawn_offset
		if component.use_directional_offset:
			var direction: Vector2 = row["direction"]
			visual.global_position += direction * component.forward_offset + Vector2(-direction.y, direction.x) * component.side_offset
	visuals[row["serial"]] = {"node": visual, "component": component, "kind": row["kind"], "duration": maxf(duration, 0.01), "elapsed": float(row["elapsed"]), "initial_scale": visual.scale}


func _component(row: Dictionary) -> Node:
	var controller: Node = source.get_node_or_null("AbilityController")
	var slot: int = int(row["slot"])
	if controller == null or slot >= controller.get_child_count(): return null
	return controller.get_child(slot).get_node_or_null(NodePath(row["component"]))


## 音效只能从本地原组件取；保留高水位，即使提示过期或旧快照重发也不能重播。
func _sound(row: Dictionary) -> void:
	var serial: int = int(row["serial"])
	if serial <= last_sound_serial: return
	last_sound_serial = serial
	if not play_sounds or float(row["elapsed"]) > 0.35: return
	var component: Node = _component(row)
	if not component is AbilityPlaySound or component.audio_config == null: return
	if not audio_receiver.is_null():
		if audio_receiver.is_valid(): audio_receiver.call(component.audio_config, row["position"])
		return
	AudioController.play(component.audio_config, row["position"])


func _afterimage(component: AbilitySpawnAfterimage, row: Dictionary) -> Sprite2D:
	var enemy: CoopCombatEnemy = body as CoopCombatEnemy
	if enemy == null or not source is Entity: return null
	var frames: SpriteFrames = enemy.sprite.sprite_frames
	var animation: StringName = StringName(row["animation"])
	if frames == null or not frames.has_animation(animation) or int(row["frame"]) >= frames.get_frame_count(animation): return null
	var texture: Texture2D = frames.get_frame_texture(animation, int(row["frame"]))
	if texture == null: return null
	var visual: Sprite2D = component._create_afterimage_sprite(source as Entity, enemy.sprite, texture)
	visual.flip_h = bool(row["left"])
	return visual


func _warning(component: AbilityEnemyTelegraph) -> Node2D:
	var root: Node2D = Node2D.new()
	root.z_index = 0
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = component._build_shape_points()
	polygon.color = component.fill_color
	root.add_child(polygon)
	var border: Line2D = Line2D.new()
	border.points = polygon.polygon
	border.closed = true
	border.width = component.border_width
	border.default_color = component.border_color
	root.add_child(border)
	return root


func _sample(row: Dictionary) -> void:
	var node: Node2D = row["node"]
	var ratio: float = clampf(float(row["elapsed"]) / float(row["duration"]), 0.0, 1.0)
	if row["kind"] == "manifest":
		CoopManifestVisual.sample(node, ratio)
	elif row["kind"] == "encounter_warning":
		var warning: EncounterWarning = node as EncounterWarning
		warning.elapsed = row["elapsed"]
		warning.visible = warning.elapsed < warning.duration
		warning.queue_redraw()
		if row["component"] is AbilityRelocateToAnchor:
			var fade: float = 1.0 - warning.elapsed / warning.duration
			if warning.elapsed >= warning.duration:
				fade = (warning.elapsed - warning.duration) / maxf(float(row["component"].reappear_duration), 0.01)
			_set_relocation_alpha(clampf(fade, 0.0, 1.0))
	elif row["kind"] == "afterimage":
		var component: AbilitySpawnAfterimage = row["component"]
		node.scale = row["initial_scale"] * lerpf(1.0, component.end_scale_multiplier, ratio)
		(node.material as ShaderMaterial).set_shader_parameter("dissolve_amount", ratio)
		(node.material as ShaderMaterial).set_shader_parameter("alpha_multiplier", lerpf(component.start_alpha, component.end_alpha, ratio))
	else:
		var component: AbilityEnemyTelegraph = row["component"]
		node.modulate.a = clampf(float(row["elapsed"]) / maxf(component.fade_in_time, 0.001), 0.0, 1.0)
		if component.pulse: node.scale = Vector2.ONE * lerpf(1.0, component.pulse_scale, sin(ratio * PI * 0.5))


func _process(delta: float) -> void:
	for id: int in visuals.keys():
		var row: Dictionary = visuals[id]
		row["elapsed"] += maxf(delta, 0.0)
		if not is_instance_valid(row["node"]) or row["elapsed"] >= row["duration"]:
			# 保留序号至下一次权威快照，避免晚到的同一提示重新播放。
			if is_instance_valid(row["node"]): row["node"].hide()
			if is_instance_valid(row["component"]) and row["component"] is AbilityRelocateToAnchor: _set_relocation_alpha(1.0)
		else: _sample(row)


func _remove(id: int) -> void:
	if is_instance_valid(visuals[id]["component"]) and visuals[id]["component"] is AbilityRelocateToAnchor: _set_relocation_alpha(1.0)
	if is_instance_valid(visuals[id]["node"]): visuals[id]["node"].queue_free()
	visuals.erase(id)


func _set_relocation_alpha(alpha: float) -> void:
	if is_instance_valid(body) and body is CoopCombatEnemy: body.sprite.self_modulate.a = alpha


func _exit_tree() -> void:
	for id: int in visuals.keys(): _remove(id)
