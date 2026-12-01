## Prepare trusted local variants without entering the single-player scene tree.
@tool
class_name CoopEnemySource
extends RefCounted


static func prepare(source: Node, factory: Callable = Callable()) -> bool:
	if not source.has_method("get_combat_ability_scenes"): return true
	var scenes: Array = source.call("get_combat_ability_scenes")
	if scenes.is_empty(): return true
	var controller: Node = source.get_node_or_null("AbilityController")
	if controller == null: return false
	var replacements: Array[Ability] = []
	for scene: PackedScene in scenes:
		var node: Node = (factory.call(scene) if factory.is_valid() else scene.instantiate()) if scene != null else null
		if not node is Ability:
			if is_instance_valid(node): node.free()
			for ability: Ability in replacements: ability.free()
			return false
		var ability: Ability = node as Ability
		ability.scene_file_path = scene.resource_path
		ability.id = StringName(scene.resource_path.get_file().get_basename())
		replacements.append(ability)
	for child: Node in controller.get_children():
		if child is Ability:
			controller.remove_child(child)
			child.free()
	for ability: Ability in replacements: controller.add_child(ability)
	source.call("prepare_combat_visuals")
	return true
