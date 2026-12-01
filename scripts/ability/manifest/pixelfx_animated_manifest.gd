## 纯视觉动画沿用原Manifest生命周期，只增加本地图集开关。
class_name PixelfxAnimatedManifest
extends AnimatedAbilityManifest

@export var effect_key: String = "parry"


func _activate(context: AbilityContext) -> void:
	if not PixelfxLibrary.enabled(effect_key):
		queue_free()
		return
	super._activate(context)
