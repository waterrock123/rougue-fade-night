## 保留原脉冲及0.35秒生命周期为回退；逐帧节点也可被联机安全剥离并采样。
class_name PixelfxVisualManifest
extends RadialPulseVisualManifest

@export var effect_key: String = "fireball_explosion"


func _activate(context: AbilityContext) -> void:
	$AnimatedSprite2D.visible = PixelfxLibrary.enabled(effect_key)
	super._activate(context)


func _update_pulse(value: float) -> void:
	super._update_pulse(value)
	CoopManifestVisual.sample($AnimatedSprite2D, value)


func _draw() -> void:
	if $AnimatedSprite2D.visible: return
	super._draw()
