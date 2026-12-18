## 轻量赏金瞄准标记，只负责视觉，不产生碰撞或伤害；无需额外美术API。
class_name BountyMarkVisual
extends Node2D

var anchor: Node2D
var elapsed: float = 0.0


func _ready() -> void:
	z_index = 110
	anchor = get_parent() as Node2D
	top_level = true
	if is_instance_valid(anchor): global_transform = Transform2D(0.0, anchor.global_position + Vector2(0, -18))


func _process(delta: float) -> void:
	if not is_instance_valid(anchor):
		queue_free()
		return
	if ("is_dead" in anchor and anchor.get("is_dead")) or ("health" in anchor and float(anchor.get("health")) <= 0.0):
		queue_free()
		return
	elapsed += maxf(delta, 0.0)
	global_position = anchor.global_position + Vector2(0, -18)
	queue_redraw()


func _draw() -> void:
	var gold := Color("ffcf62")
	var radius: int = 18 + roundi(sin(elapsed * TAU / 1.6))
	for x: int in [-1, 1]:
		for y: int in [-1, 1]:
			var corner := Vector2i(x * radius, y * radius)
			draw_rect(Rect2(Vector2(corner + Vector2i(-7 if x > 0 else 0, 0)), Vector2(8, 2)), gold)
			draw_rect(Rect2(Vector2(corner + Vector2i(0, -7 if y > 0 else 0)), Vector2(2, 8)), gold)
	for y: int in range(-5, 6):
		var span: int = 5 - absi(y)
		for x: int in range(-span, span + 1):
			draw_rect(Rect2(Vector2(x, -radius - 12 + y), Vector2.ONE), Color("fff3bf") if absi(x) + absi(y) < 3 else gold)
