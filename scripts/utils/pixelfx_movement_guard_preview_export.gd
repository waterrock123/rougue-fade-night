## 下一批纯表现候选；隔离pixelfx工程导出，不接入移动、击退或防御规则。
extends SceneTree

const OUT := "C:/Users/32945/.codex/visualizations/2026/11/25/01a211c1-4c70-7043-8edc-f3edb5985a1f/movement_guard_candidates_20261214/"


func _initialize() -> void:
	if not ResourceLoader.exists("res://addons/pixelfx/bake/baker.gd"):
		push_error("仅限隔离上游工具工程。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	var baker: Script = load("res://addons/pixelfx/bake/baker.gd")
	var wind: Variant = baker.track(_wind_module(), {})
	var guard: Variant = baker.track(load("res://addons/pixelfx/fx/impacts/shield-block.gd"), {})
	for key: String in ["sidestep", "shockwave", "guard"]:
		for index: int in range(96):
			var age: float = fmod(float(index) / 20.0, 1.2)
			var frame: Image = Image.create_empty(240, 180, false, Image.FORMAT_RGBA8)
			frame.fill(Color("242532"))
			if key == "sidestep" and age < 0.2:
				_blend(frame, wind, age * 4.0, Vector2i(65 + roundi(age / 0.2 * 90.0), 140))
			elif key == "guard" and age < 0.28: _blend(frame, guard, age / 0.28 * 1.1, Vector2i(85, 140))
			elif key == "shockwave" and age < 0.4: _shockwave(frame, age / 0.4)
			frame.resize(480, 360, Image.INTERPOLATE_NEAREST)
			assert(frame.save_png(OUT + "%s_%03d.png" % [key, index]) == OK)
		print("MOVEMENT_GUARD_PREVIEW ", key, " 96 frames at 20fps")
	quit()


func _blend(frame: Image, track: Variant, age: float, point: Vector2i) -> void:
	var effect: Image = track.get_frame(roundi(age * 30.0))[2]
	frame.blend_rect(effect, Rect2i(Vector2i.ZERO, effect.get_size()), point - Vector2i(track.origin))


func _wind_module() -> Script:
	var source: String = FileAccess.get_file_as_string("res://addons/pixelfx/fx/status/haste.gd")
	var first: int = source.find("\t# three after-images")
	var last: int = source.find("\t# speed lines", first)
	assert(first >= 0 and last > first)
	source = source.substr(0, first) + source.substr(last)
	first = source.find("\t# the leading edge catches the wind:")
	last = source.find("\tlines(p, C, a, t, seed_(o), true)", first)
	assert(first >= 0 and last > first)
	source = source.substr(0, first) + source.substr(last)
	var path := "res://addons/pixelfx/fx/status/haste_wind_preview_only.gd"
	FileAccess.open(path, FileAccess.WRITE).store_string(source)
	return load(path)


func _shockwave(frame: Image, progress: float) -> void:
	var center := Vector2i(120, 110)
	var extent: float = 8.0 + 52.0 * (1.0 - pow(1.0 - progress, 2.0))
	var fade: float = 1.0 - progress
	for y: int in range(-64, 65):
		for x: int in range(-64, 65):
			var point := Vector2(x, y)
			var distance: float = point.length()
			var alpha: float = 0.0
			if absf(distance - extent) < 1.3: alpha = 0.95 * fade
			elif absf(distance - extent + 4.0) < 1.0: alpha = 0.4 * fade
			if distance > extent and distance < extent + 6.0 and absf(sin(point.angle() * 12.0)) < 0.13: alpha = 0.8 * fade
			if alpha <= 0.0: continue
			var pos: Vector2i = center + Vector2i(x, y)
			frame.set_pixelv(pos, frame.get_pixelv(pos).lerp(Color("c9f4ff"), alpha))
