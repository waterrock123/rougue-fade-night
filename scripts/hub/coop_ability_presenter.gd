## 只消费技能提示：配置来自本地同一Ability场景，Manifest入树前剥离业务、碰撞和分组。
class_name CoopAbilityPresenter
extends Node

var source: Ability
var source_path: String = ""
var world: Node2D
var avatars: Dictionary = {}
var visuals: Array[Dictionary] = []
var sources: Dictionary = {}


func configure(root: Node2D, actors: Dictionary, scene: PackedScene = null) -> void:
	world = root
	avatars = actors
	if scene != null:
		source = scene.instantiate() as Ability
		source_path = scene.resource_path


func present(data: Dictionary) -> void:
	if not AbilityCueRules.valid(data, avatars.keys()): return
	var template: Ability = _source_for(StringName(data["skill"]))
	if template == null: return
	var component: Node = template.get_node_or_null(NodePath(data["component"]))
	var actor: Node = avatars.get(data["peer"])
	if not is_instance_valid(actor): return
	match data["kind"]:
		"animation":
			if component is AbilityAnimationRunner:
				actor.set_meta("shared_cast_animation", component.animation_name)
				if actor is CoopMapPlayer and not is_zero_approx(data["direction"].x): actor.facing = -1 if data["direction"].x < 0 else 1
		"sound":
			if component is AbilityPlaySound and component.audio_config != null: AudioController.play(component.audio_config, data["position"])
		"manifest":
			if component is AbilitySpawnManifest and component.presentation_only: _manifest(component, data)


## 只从本地登记表取场景，网络不能提供资源路径。模板不入树，不运行业务组件。
func _source_for(key: StringName) -> Ability:
	if sources.has(key): return sources[key] as Ability
	var definition: CoopSkillDefinition = CoopSkillCatalog.definition(key)
	var packed: PackedScene = definition.ability_scene() if definition != null else null
	if packed == null: return null
	if packed.resource_path == source_path and is_instance_valid(source): return source
	var instance: Node = packed.instantiate()
	if not instance is Ability:
		instance.free()
		return null
	sources[key] = instance
	return instance as Ability


func _manifest(component: AbilitySpawnManifest, data: Dictionary) -> void:
	if component.manifest_scene == null: return
	var visual: Node2D = CoopManifestVisual.create(component.manifest_scene)
	if visual == null: return
	var direction: Vector2 = data["direction"]
	var offset: Vector2 = component.spawn_offset
	if component.use_directional_offset: offset += direction * component.forward_offset + Vector2(-direction.y, direction.x) * component.side_offset
	if component.set_as_child: (avatars[data["peer"]] as Node).add_child(visual)
	else: world.add_child(visual)
	visual.global_position = data["position"] + offset
	if component.rotate_to_direction: visual.rotation = direction.angle()
	visual.scale *= component.scale_multiplier
	CoopManifestVisual.sample(visual, 0.0)
	visuals.append({"node": visual, "elapsed": 0.0, "duration": _duration(visual)})


func _duration(node: Node) -> float:
	var duration: float = 0.01
	if node is AnimatedSprite2D:
		var sprite: AnimatedSprite2D = node
		var frames: SpriteFrames = sprite.sprite_frames
		if frames != null and frames.has_animation(sprite.animation):
			var length: float = 0.0
			for index: int in range(frames.get_frame_count(sprite.animation)): length += frames.get_frame_duration(sprite.animation, index)
			duration = length / maxf(frames.get_animation_speed(sprite.animation), 0.01)
	for child: Node in node.get_children(): duration = maxf(duration, _duration(child))
	return duration


func _process(delta: float) -> void:
	for index: int in range(visuals.size() - 1, -1, -1):
		var row: Dictionary = visuals[index]
		row["elapsed"] += delta
		if not is_instance_valid(row["node"]) or row["elapsed"] >= row["duration"]:
			if is_instance_valid(row["node"]): row["node"].queue_free()
			visuals.remove_at(index)
		else: CoopManifestVisual.sample(row["node"], row["elapsed"] / row["duration"])


func _exit_tree() -> void:
	if is_instance_valid(source): source.free()
	for template: Ability in sources.values():
		if is_instance_valid(template): template.free()
	sources.clear()
	for row: Dictionary in visuals:
		if is_instance_valid(row["node"]): row["node"].queue_free()
