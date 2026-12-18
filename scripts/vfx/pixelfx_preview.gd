## 隔离美术预览，只采样图集，不创建角色业务、伤害、状态或网络。
extends Node2D

@export var third_batch: bool = false
@export var guard_ice_charge: bool = false
@export var combat_batch: bool = false
var clock: float = 0.0
var rows: Array[Dictionary] = []


func _ready() -> void:
	var background: ColorRect = ColorRect.new()
	background.size = Vector2(1920, 1080)
	background.color = Color("242532")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var specs: Array = [["parry", "精准格挡"], ["ground_slam", "跃地重斩"], ["muzzle", "枪口闪光"], ["bullet_impact", "子弹命中"], ["zap_hit", "闪电箭命中"], ["frost_nova", "寒星环"], ["root_snare", "束缚根须"], ["burning", "灼烧状态"]]
	if third_batch: specs = [["flamethrower", "喷射火焰"], ["rune_circle", "雷电法阵（俯视圆）"], ["blink_out", "秘法折跃：起点"], ["blink_in", "秘法折跃：落点"]]
	if guard_ice_charge: specs = [["divine_shield", "护盾咒"], ["ice_lance", "冰锥飞行"], ["spell_charge", "吟唱蓄能"]]
	if combat_batch: specs = [["fireball_explosion", "双相：火相素材"], ["paralysis_strike", "双相：雷相素材"], ["critical_hit", "暴击星芒"], ["revive_wings", "复活光翼"]]
	for index: int in range(specs.size()): _add_preview(specs[index], index)


func _add_preview(spec: Array, index: int) -> void:
	var point: Vector2 = Vector2(270 + (index % 4) * 440, 420 + floori(float(index) / 4.0) * 430)
	var label: Label = Label.new()
	label.text = spec[1]
	label.position = point + Vector2(-140, -220)
	label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
	label.add_theme_font_size_override("font_size", 28)
	add_child(label)
	var pivot: Node2D = Node2D.new()
	pivot.position = point
	add_child(pivot)
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.sprite_frames = PixelfxLibrary.frames(spec[0])
	sprite.animation = &"active" if sprite.sprite_frames.has_animation(&"active") else &"default"
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.position = PixelfxLibrary.offset(spec[0])
	var factor: float = 1.0 if spec[0] in ["ground_slam", "frost_nova"] else 3.0
	if spec[0] in ["flamethrower", "rune_circle"]: factor = 1.6
	pivot.scale = PixelfxLibrary.visual_scale(spec[0]) * factor
	pivot.add_child(sprite)
	rows.append({"sprite": sprite, "duration": float(PixelfxLibrary.definition(spec[0])["duration"])})


func _process(delta: float) -> void:
	clock += maxf(delta, 0.0)
	for row: Dictionary in rows:
		var sprite: AnimatedSprite2D = row["sprite"]
		var duration: float = row["duration"]
		var age: float = fmod(clock, duration + (0.0 if sprite.sprite_frames.get_animation_loop(sprite.animation) else 0.8))
		var count: int = sprite.sprite_frames.get_frame_count(sprite.animation)
		sprite.frame = clampi(int(age / duration * count), 0, count - 1)
