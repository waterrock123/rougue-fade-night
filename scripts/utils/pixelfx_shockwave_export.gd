## 将已批准的定制圆环离线绘制成图集；主战斗不进行逐像素生成。
extends SceneTree

const OUT := "F:/GODOTPROJECT/类吸血鬼幸存者/"


func _initialize() -> void:
	var sheet := Image.create_empty(1344, 672, false, Image.FORMAT_RGBA8)
	var definitions: String = ""
	var frames: String = ""
	for index: int in range(17):
		var age: float = float(index) / 16.0 * 0.5
		var progress: float = clampf(age / 0.4, 0.0, 1.0)
		var extent: float = 8.0 + 92.0 * (1.0 - pow(1.0 - progress, 2.0))
		var fade: float = 1.0 - age / 0.5
		var origin := Vector2i((index % 6) * 224, floori(float(index) / 6.0) * 224)
		for y: int in range(-108, 109):
			for x: int in range(-108, 109):
				var point := Vector2(x, y)
				var d: float = point.length()
				var alpha: float = 0.0
				if absf(d - extent) < 1.3: alpha = 0.95 * fade
				elif absf(d - extent + 4.0) < 1.0: alpha = 0.4 * fade
				if d > extent and d < extent + 6.0 and absf(sin(point.angle() * 12.0)) < 0.13: alpha = 0.8 * fade
				if alpha > 0.0: sheet.set_pixelv(origin + Vector2i(112 + x, 112 + y), Color(0.788, 0.957, 1.0, alpha))
		definitions += '[sub_resource type="AtlasTexture" id="F%d"]\natlas = ExtResource("1")\nregion = Rect2(%d, %d, 224, 224)\n\n' % [index, origin.x, origin.y]
		frames += '{"duration":1.0,"texture":SubResource("F%d")},' % index
	assert(sheet.save_png(OUT + "assets/pixelfx_shockwave.png") == OK)
	var text := '[gd_resource type="SpriteFrames" format=3]\n[ext_resource type="Texture2D" path="res://assets/pixelfx_shockwave.png" id="1"]\n' + definitions
	text += '[resource]\nanimations = [{"frames":[' + frames + '],"loop":false,"name":&"default","speed":34.0}]\n'
	FileAccess.open(OUT + "sprite_frames/pixelfx_shockwave.tres", FileAccess.WRITE).store_string(text)
	print("SHOCKWAVE_EXPORTED 17 frames, radius100 x component0.8 =80")
	quit()
