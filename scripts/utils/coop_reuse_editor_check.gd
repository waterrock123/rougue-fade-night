## 单人视觉复用回归：双人能量条绑定、信号隔离、Manifest逐帧视觉与既有战斗检查。
extends "res://scripts/utils/coop_actives_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	var scene: PackedScene = load("res://scenes/ability/manifest/shock_wave_manifest.tscn") as PackedScene
	var visual: Node2D = CoopManifestVisual.create(scene)
	_check(visual != null and visual.get_script() == null, "复用原震荡波场景但不运行原伤害脚本")
	if visual == null: return
	var sprite: AnimatedSprite2D = visual.get_node("AnimatedSprite2D") as AnimatedSprite2D
	_check(sprite.get_script() == null and sprite.sprite_frames.get_frame_count(sprite.animation) > 1, "保留原逐帧动画及美术配置")
	CoopManifestVisual.sample(visual, 0.0)
	_check(sprite.frame == 0 and not sprite.is_playing(), "从同步进度首帧开始，不由本地时钟另播一次")
	CoopManifestVisual.sample(visual, 1.0)
	_check(sprite.frame == sprite.sprite_frames.get_frame_count(sprite.animation) - 1, "同步进度可以到达原动画最后一帧")
	_check(visual.get_groups().is_empty(), "视觉不加入单人实体分组")
	visual.free()


func _check_hud_values(hud: Control, local_bar: TextureProgressBar, team_bar: TextureProgressBar, attack: TextureButton) -> void:
	super._check_hud_values(hud, local_bar, team_bar, attack)
	var local_energy: TextureProgressBar = hud.get("local_energy")
	var team_energy: TextureProgressBar = hud.get("team_energy")
	_check(local_energy.get_script() == null and team_energy.get_script() == null, "能量条解除单人全局信号脚本")
	_check(local_energy.texture_progress != null and local_energy.texture_over != null, "本机复用单人能量条贴图而非临时平条")
	_check(team_energy.texture_progress == local_energy.texture_progress, "队友沿用同一套单人能量条美术")
	var model: CoopCombatState = _model()
	model.skills.energy[1] = 21.0
	model.skills.energy[22] = 6.0
	hud.call("refresh_loadout", model.skill_snapshot(), 22, false)
	_check((local_energy.get_node("Label") as Label).text == "6/30", "本机能量数字按本机身份绑定")
	_check((team_energy.get_node("Label") as Label).text == "21/30", "队友能量独立绑定")
	_check(is_equal_approx(local_energy.value, lerpf(local_energy.min_value, local_energy.max_value, 0.2)), "原能量条非零起点正确映射百分比")
	hud.call("refresh_loadout", model.skill_snapshot(), 1, false)
	_check((local_energy.get_node("Label") as Label).text == "21/30" and (team_energy.get_node("Label") as Label).text == "6/30", "房主与客户端交换身份后两条能量不会混用")


func _check_hud_layout(hud: Control, size: Vector2) -> void:
	super._check_hud_layout(hud, size)
	_check(Rect2(Vector2.ZERO, size).encloses((hud.get_node("TeamCard") as Control).get_rect()), "队友双条面板不超出窗口")
