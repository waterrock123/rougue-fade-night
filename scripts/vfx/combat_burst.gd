extends Node2D

var elapsed := 0.0
var lifetime := 0.36
var radius := 26.0
var tint := Color("c2f6ff")
var shards := 9


# 挂在世界而不是死者身上，不延长敌人生命周期，也不消耗战斗随机数。
static func play(actor: Node2D, defeat := false, boss := false) -> void:
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return
	var world := actor.get_tree().current_scene
	if not is_instance_valid(world) or actor.get_viewport() != world.get_viewport():
		world = actor.get_viewport()
	if actor.get_tree().get_node_count_in_group(&"combat_burst") >= 16:
		return
	var burst := new()
	if defeat:
		burst.radius = 64.0 if boss else 39.0
		burst.lifetime = 0.72 if boss else 0.52
		burst.shards = 18 if boss else 12
		burst.tint = Color("ffcb65")
	world.add_child(burst)
	burst.add_to_group(&"combat_burst")
	burst.top_level = true
	burst.z_index = 12
	burst.global_position = actor.global_position + Vector2.UP * (18 if boss else 8)


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= lifetime:
		queue_free()
	else:
		queue_redraw()


func _draw() -> void:
	var t := elapsed / lifetime
	var distance := radius * (1.0 - pow(1.0 - t, 3))
	draw_arc(Vector2.ZERO, distance * 0.8 + 1, 0, TAU, 32, Color(tint, 0.85 * (1.0 - t)), 1.2)
	for i in shards:
		var direction := Vector2.from_angle(TAU * i / shards + 0.16 * (i % 3))
		var tip := direction * distance * (1.0 - 0.11 * (i % 3))
		var base := tip - direction * (1.0 - t) * (5 + i % 5)
		var side := direction.orthogonal() * 1.6 * (1.0 - t)
		draw_colored_polygon(PackedVector2Array([tip, base + side, base - side]),
			Color(tint if i % 2 else Color.WHITE, 1.0 - t))
