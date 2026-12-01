## Normalize authored SpawnPoints paths; never traverse outside the battle world.
@tool
class_name CoopEnemySpawnAnchor
extends RefCounted


static func marker(world: Node, path: NodePath) -> Node2D:
	if path.is_absolute() or path.get_subname_count() > 0: return null
	var names: PackedStringArray = path.get_concatenated_names().split("/")
	var start: int = names.find("SpawnPoints")
	if start < 0: return null
	var normalized: String = "SpawnPoints"
	for index: int in range(start + 1, names.size()):
		if names[index] in ["", ".", ".."]: return null
		normalized += "/" + names[index]
	return world.get_node_or_null(NodePath(normalized)) as Node2D
