extends SceneTree


func _initialize() -> void:
	call_deferred("_check")


func _check() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2).timeout
	var scene = load("res://prototype_3d/meadow.tscn").instantiate()
	var view := SubViewport.new()
	root.add_child(view)
	view.add_child(scene)
	scene.point = Vector2(2,2)
	scene.walk(Vector2(0,.35))
	var blocked: bool = scene.point == Vector2(2,2)
	scene.point = Vector2.ZERO
	scene.strike()
	await create_timer(.08).timeout
	var moved: bool = scene.targets[0].position.x > 1 and scene.targets[1].position.x == 3
	scene.update_pose(.016,true)
	var passed: bool = blocked and moved and scene.hero.position == Vector3.ZERO
	print("MEADOW_CHECK ",passed," blocked=",blocked," strike=",moved)
	view.free()
	quit(0 if passed else 1)
