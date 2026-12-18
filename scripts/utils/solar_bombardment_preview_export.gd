## 只在固定版本pixelfx隔离工程运行，输出预览帧；不引用或执行装备业务。
extends SceneTree

const OUT := "C:/Users/32945/.codex/visualizations/2026/11/25/01a211c1-4c70-7043-8edc-f3edb5985a1f/solar_preview_20261208/"
const CENTER := Vector2i(192, 212)


func _initialize() -> void:
	if not ResourceLoader.exists("res://addons/pixelfx/bake/baker.gd"):
		push_error("只允许在隔离上游工具工程导出。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	var baker: Script = load("res://addons/pixelfx/bake/baker.gd")
	var smite: Variant = baker.track(load("res://addons/pixelfx/fx/holy/smite.gd"), {})
	var sun: Variant = baker.track(load("res://addons/pixelfx/fx/holy/sunburst.gd"), {})
	for index: int in range(124):
		var time: float = float(index) / 20.0
		var frame: Image = Image.create_empty(384, 344, false, Image.FORMAT_RGBA8)
		frame.fill(Color("20232e"))
		_field(frame, time)
		if time < 5.35:
			var source_time: float = time / 0.35 * 0.54 if time < 0.35 else time - 0.35 + 0.54
			if source_time <= 2.8:
				var impact: Image = smite.get_frame(roundi(source_time * 30.0))[2]
				frame.blend_rect(impact, Rect2i(Vector2i.ZERO, impact.get_size()), CENTER - Vector2i(112, 148))
			if time < 0.8:
				var crown: Image = sun.get_frame(roundi(time * 30.0))[2].duplicate()
				crown.resize(64, 64, Image.INTERPOLATE_NEAREST)
				frame.blend_rect(crown, Rect2i(0, 0, 64, 64), Vector2i(160, 28))
		assert(frame.save_png(OUT + "frame_%03d.png" % index) == OK)
	print("SOLAR_PREVIEW: 124 frames, 20fps; warning .35, radius 96, field 5; no gameplay executed")
	quit()


func _field(frame: Image, time: float) -> void:
	if time >= 5.35: return
	var age: float = time - 0.35
	var fade: float = clampf((5.35 - time) / 0.3, 0.0, 1.0)
	var pulse: float = pow(maxf(1.0 - fmod(maxf(age, 0.0), 1.0) / 0.23, 0.0), 2.0) if age >= 1.0 else 0.0
	for y: int in range(-99, 100):
		for x: int in range(-99, 100):
			var radius: float = Vector2(x, y).length()
			if radius > 98.0: continue
			var angle: float = atan2(float(y), float(x))
			var alpha: float = 0.0
			if absf(radius - 96.0) < 1.2: alpha = 0.7
			if age < 0.0:
				if absf(radius - lerpf(96.0, 12.0, time / 0.35)) < 1.0: alpha = 0.65
			else:
				alpha = maxf(alpha, 0.035 + 0.06 * pulse)
				if absf(radius - 86.0) < 0.8: alpha = 0.28
				if radius > 87.0 and radius < 93.0 and absf(sin(angle * 12.0)) < 0.13: alpha = 0.75
				if absf(radius - (14.0 + fmod(age, 1.0) * 80.0)) < 1.0: alpha = maxf(alpha, 0.28 * pulse)
			var pos: Vector2i = CENTER + Vector2i(x, y)
			var color: Color = Color("ffca5b")
			frame.set_pixelv(pos, frame.get_pixelv(pos).lerp(color, alpha * fade))
