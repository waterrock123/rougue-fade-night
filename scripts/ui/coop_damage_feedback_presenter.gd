## 消费已结算反馈；数字放在当前战斗World，玩家闪白不写入伤害、速度或动作锁。
class_name CoopDamageFeedbackPresenter
extends Node

var world: Node2D
var avatars: Dictionary = {}
var last_id: int = 0
var flashes: Dictionary = {}
var popup_receiver: Callable
var enemy_targets: Dictionary = {}


func configure(root: Node2D, players: Dictionary) -> void:
	world = root
	avatars = players
	var source: Node = (load("res://scenes/player.tscn") as PackedScene).instantiate()
	var original: AnimatedSprite2D = source.get_node("AnimatedSprite2D") as AnimatedSprite2D
	for actor: Variant in avatars.values():
		if not is_instance_valid(actor): continue
		var sprite: AnimatedSprite2D = _sprite_for(actor)
		if sprite != null:
			var material: Material = sprite.material if sprite.material != null else original.material
			if material != null: sprite.material = material.duplicate()
			if sprite.material is ShaderMaterial and sprite.material.shader != null and sprite.material.shader.code.contains("is_hurt"):
				sprite.material.set_shader_parameter("is_hurt", false)
	source.free()


func push(data: Array, enemies: Array) -> void:
	if not CoopDamageFeedbackState.valid(data, avatars.keys(), enemies) or not is_instance_valid(world): return
	for row: Dictionary in data:
		if row["id"] <= last_id: continue
		last_id = row["id"]
		if row["elapsed"] > 0.35: continue
		if row["kind"] == "heal": _show_heal(row)
		if row.has("impact"): _show_impact(row)
		if not popup_receiver.is_null():
			if popup_receiver.is_valid(): popup_receiver.call(row["text"], row["position"], row["color"])
		elif not Engine.is_editor_hint():
			FloatText.show_damage_text(row["text"], row["position"], row["color"], world, row.get("impact", "") == "critical_hit")
		if row["flash"] and avatars.has(row["target"]) and row["elapsed"] < 0.2:
			flashes[row["target"]] = float(row["elapsed"])


## 使用实际受治疗实体脚部位置；+0也可能是真实的小数恢复，不能从文案过滤。
func _show_heal(row: Dictionary) -> void:
	var id: int = int(row["target"])
	var actor: Node2D = avatars.get(id) as Node2D if id >= 0 else enemy_targets.get(-id - 1) as Node2D
	if not is_instance_valid(actor): return
	if actor is CoopMapPlayer and (actor as CoopMapPlayer).downed: return
	PixelfxFeedbackVisual.heal(actor, float(row["elapsed"]))


func _process(delta: float) -> void:
	for id: int in flashes.keys():
		var actor: Variant = avatars.get(id)
		if not is_instance_valid(actor):
			flashes.erase(id)
			continue
		var sprite: AnimatedSprite2D = _sprite_for(actor)
		flashes[id] += maxf(delta, 0.0)
		var material: ShaderMaterial = sprite.material as ShaderMaterial if sprite != null else null
		if material != null and material.shader != null and material.shader.code.contains("is_hurt"):
			material.set_shader_parameter("is_hurt", CoopDamageFeedbackState.flash_on(flashes[id]) and not bool(actor.get("downed")))
		if flashes[id] >= 0.2: flashes.erase(id)


func _exit_tree() -> void:
	for actor: Variant in avatars.values():
		if not is_instance_valid(actor): continue
		var sprite: AnimatedSprite2D = _sprite_for(actor)
		if sprite != null and sprite.material is ShaderMaterial and sprite.material.shader != null and sprite.material.shader.code.contains("is_hurt"):
			sprite.material.set_shader_parameter("is_hurt", false)


func _sprite_for(actor: Variant) -> AnimatedSprite2D:
	if not is_instance_valid(actor): return null
	var sprite: Variant = actor.get("animated_sprite")
	return sprite as AnimatedSprite2D if is_instance_valid(sprite) else null


## 使用原反馈ID去重，只播放本地图集，绝不重新提交命中。
func _show_impact(row: Dictionary) -> void:
	var id: int = int(row["target"])
	var actor: Node2D = avatars.get(id) as Node2D if id >= 0 else enemy_targets.get(-id - 1) as Node2D
	var point: Vector2 = actor.global_position if is_instance_valid(actor) else row["position"]
	PixelfxFeedbackVisual.play(world, row["impact"], point, float(row["elapsed"]), int(row["facing"]))
