## 纯显示的范围脉冲/本机瞄准指示，不进行碰撞或伤害。
class_name CoopAreaSkillVisual
extends Node2D

var remaining: float = 0.35
var kind: String = "explosion"
var aim: Vector2 = Vector2.RIGHT
var manifest: Node2D
var hit_facing: int = 1


func set_manifest(scene: PackedScene, scale_multiplier: float = 0.8) -> void:
	manifest = CoopManifestVisual.create(scene)
	if manifest != null:
		manifest.scale = Vector2.ONE * scale_multiplier
		add_child(manifest)


func refresh() -> void:
	# 以受击位置为镜像轴，左右两侧命中的图集原点始终一致。
	if kind == "slash_hit": scale.x = -1.0 if hit_facing < 0 else 1.0
	if is_instance_valid(manifest):
		CoopManifestVisual.sample(manifest, 1.0 - remaining / 0.35)
	queue_redraw()


func _draw() -> void:
	if is_instance_valid(manifest): return
	if kind == "slash_hit": return
	if kind == "shock_aim":
		draw_circle(Vector2.ZERO, 80.0, Color(1, 0.85, 0.3, 0.10))
		draw_arc(Vector2.ZERO, 80.0, 0, TAU, 64, Color(1, 0.85, 0.3, 0.5), 1.0)
		return
	if kind == "aim":
		draw_set_transform(Vector2.ZERO, aim.angle())
		draw_rect(Rect2(0, -7, 600, 14), Color(1, 0.5, 0.15, 0.10))
		draw_line(Vector2.ZERO, Vector2(600, 0), Color(1, 0.7, 0.3, 0.5), 1.0)
		return
	var progress: float = clampf(1.0 - remaining / 0.35, 0.0, 1.0)
	var radius: float = 80.0 if kind == "shockwave" else 90.0
	var tint: Color = Color(1, 0.85, 0.3, 1.0 - progress) if kind == "shockwave" else Color(1, 0.4, 0.1, 1.0 - progress)
	draw_circle(Vector2.ZERO, radius * progress, Color(tint, tint.a * 0.12))
	draw_arc(Vector2.ZERO, radius * progress, 0, TAU, 64, tint, 1.2)
