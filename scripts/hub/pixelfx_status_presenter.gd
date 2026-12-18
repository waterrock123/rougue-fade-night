## 各端以同一标记维护状态视觉；重复快照复用节点，移除/死亡即清理，不执行状态规则。
class_name PixelfxStatusPresenter
extends Node

var views: Dictionary = {}


func push(data: Dictionary, players: Dictionary, enemies: Dictionary) -> void:
	if not PixelfxStatusSnapshot.valid(data, players.keys(), enemies.keys()): return
	var keep: Dictionary = {}
	for id: int in data:
		var target: Node2D = players.get(id) as Node2D if id >= 0 else enemies.get(-id - 1) as Node2D
		if not is_instance_valid(target): continue
		for index: int in range(7):
			if not (int(data[id]) & (1 << index)): continue
			var effect: String = ["burning", "root_snare", "divine_shield", "spell_charge", "poisoned", "freeze_shell", "bleeding"][index]
			if not PixelfxLibrary.enabled(effect): continue
			var key: String = "%d_%s" % [id, effect]
			keep[key] = true
			if is_instance_valid(views.get(key)): continue
			var scene: PackedScene = load("res://scenes/entity_aura_vfx/pixelfx_%s.tscn" % effect)
			var visual: Node2D = scene.instantiate() as Node2D
			target.add_child(visual)
			views[key] = visual
	for key: String in views.keys():
		if not keep.has(key):
			if is_instance_valid(views[key]):
				if key.ends_with("_freeze_shell") and views[key].has_method("finish_vfx"): views[key].finish_vfx()
				else: views[key].queue_free()
			views.erase(key)


func _exit_tree() -> void:
	for visual: Variant in views.values():
		if is_instance_valid(visual): visual.queue_free()
	views.clear()
