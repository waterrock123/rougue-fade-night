## 骷髅Boss美术与原剑气、命中盒、瞬移斩一并隔离验证。
extends "res://scripts/utils/coop_sword_manifest_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_blade_visuals()
	_check_flash_cue()
	_check_profiles()
	await _check_hitbox()
	await _check_wave()
	await _check_wave_wall()
	await _check_super_slash()
	await _check_slash_wave_graph()
	await _check_flash(false)
	await _check_flash(true)
	resources.clear()
	print("SKELETON_BLADE: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_blade_visuals() -> void:
	for name: String in ["skeleton_slash_wave", "skeleton_slash_manifest", "skeleton_flash_blade_visual"]:
		var scene: PackedScene = load("res://scenes/ability/manifest/%s.tscn" % name)
		var visual: Node2D = CoopManifestVisual.create(scene)
		var sprite: AnimatedSprite2D = visual.get_node("AnimatedSprite2D")
		_check(sprite.material is ShaderMaterial, name + " 幽蓝刀锋材质")
		_check((sprite.material as ShaderMaterial).shader.resource_path == "res://shaders/skeleton_blade.gdshader", name + " 统一纯表现着色器")
		_check(visual.get_script() == null and not visual.has_node("Area2D"), name + " 联机剥离所有业务与碰撞")
		CoopManifestVisual.sample(visual, 0.5)
		_check(sprite.frame >= 0, name + " 可由同步进度采样")
		visual.free()
	var ability: Node = (load("res://scenes/ability/skeleton_flash_slash.tscn") as PackedScene).instantiate()
	var component: Node = ability.get_node("FlashSlashDamageGroup/BladeVisual")
	_check(component.get("presentation_only") and component.get("exec_delay") == 0.0, "刀光走原纯表现提示，无额外延迟")
	_check(ability.get_node("FlashSlashDamageGroup/AbilityDealDamage").get("damage") == 34.0, "瞬移斩34伤害不变")
	ability.free()
	var preview: Node = _instantiate_editor_scene(load("res://scenes/ability/skeleton_blade_preview.tscn"))
	root.add_child(preview)
	_check(preview.get("rows").size() == 3, "隔离预览三个表现")
	preview.free()


func _check_flash_cue() -> void:
	var host: Node2D = Node2D.new()
	root.add_child(host)
	var source: Node = Node.new()
	var controller: Node = Node.new()
	controller.name = "AbilityController"
	source.add_child(controller)
	controller.add_child(_instantiate_editor_scene(load("res://scenes/ability/skeleton_flash_slash.tscn")))
	var presenter: Node = (load("res://scripts/hub/coop_enemy_cue_presenter.gd") as GDScript).new()
	presenter.set("source", source)
	presenter.set("world", host)
	host.add_child(presenter)
	var state: CoopEnemyCueState = CoopEnemyCueState.new()
	state.record(&"manifest", "FlashSlashDamageGroup/BladeVisual", 0, {"position": Vector2(50, 60), "direction": Vector2.LEFT}, 0.35)
	_check(CoopEnemyCueState.valid(state.snapshot()), "新刀光通过原提示校验")
	presenter.call("push", state.snapshot())
	_check(presenter.get("visuals").size() == 1, "接收端创建纯刀光")
	var node: Node2D = presenter.get("visuals")[1]["node"]
	_check(node.get_script() == null and node.global_position == Vector2(22, 60), "左向刀光使用原方向偏移且无业务脚本")
	presenter.call("push", state.snapshot())
	_check(presenter.get("visuals")[1]["node"] == node, "重复快照复用同一刀光")
	presenter.call("push", [])
	_check(presenter.get("visuals").is_empty(), "权威移除后清理刀光")
	host.free()
	source.free()
