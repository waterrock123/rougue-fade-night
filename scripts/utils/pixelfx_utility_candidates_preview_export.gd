## 仅在隔离上游工程导出候选；生产状态、装备和技能均不接入。
extends SceneTree

const OUT := "C:/Users/32945/.codex/visualizations/2026/11/25/01a211c1-4c70-7043-8edc-f3edb5985a1f/utility_candidates_20261209/"
const CENTER := Vector2i(120, 140)


func _initialize() -> void:
	if not ResourceLoader.exists("res://addons/pixelfx/bake/baker.gd"):
		push_error("仅限pixelfx隔离工具工程。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	var baker: Script = load("res://addons/pixelfx/bake/baker.gd")
	var bleeding: Variant = baker.track(_bleed_module(), {})
	var power: Variant = baker.track(load("res://addons/pixelfx/fx/lightning/charge-up.gd"), {})
	for key: String in ["bleeding", "power_gain", "bounty"]:
		for index: int in range(96):
			var time: float = float(index) / 20.0
			var frame: Image = Image.create_empty(240, 180, false, Image.FORMAT_RGBA8)
			frame.fill(Color("242532"))
			if key == "bleeding": _blend(frame, bleeding, fmod(time, 2.4), false)
			elif key == "power_gain":
				var age: float = fmod(time, 1.6)
				if age < 0.45: _blend(frame, power, 1.6 + age / 0.45 * 1.1, true)
			else: _mark(frame, time)
			frame.resize(480, 360, Image.INTERPOLATE_NEAREST)
			assert(frame.save_png(OUT + "%s_%03d.png" % [key, index]) == OK)
		print("UTILITY_PREVIEW ", key, " 96 frames at 20fps")
	quit()


func _blend(frame: Image, track: Variant, time: float, half: bool) -> void:
	var image: Image = track.get_frame(roundi(time * 30.0))[2].duplicate()
	var origin := Vector2i(track.origin)
	if half:
		image.resize(int(image.get_width() * 0.5), int(image.get_height() * 0.5), Image.INTERPOLATE_NEAREST)
		origin = Vector2i(Vector2(origin) * 0.5)
	frame.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), CENTER - origin)


func _bleed_module() -> Script:
	var path := "res://addons/pixelfx/fx/status/bleeding.gd"
	var source: String = FileAccess.get_file_as_string(path)
	var first: int = source.find("\tif hurt > 0.0:", source.find("static func draw(p:"))
	var last: int = source.find("\tfor w: Dictionary in W:", first)
	assert(first >= 0 and last > first)
	source = source.substr(0, first) + source.substr(last)
	var target := "res://addons/pixelfx/fx/status/bleeding_preview_only.gd"
	FileAccess.open(target, FileAccess.WRITE).store_string(source)
	return load(target)


func _mark(frame: Image, time: float) -> void:
	var gold := Color("ffcf62")
	var light := Color("fff3bf")
	var radius: int = 18 + roundi(sin(time * TAU / 1.6))
	var center := CENTER + Vector2i(0, -18)
	for x: int in [-1, 1]:
		for y: int in [-1, 1]:
			var corner := center + Vector2i(x * radius, y * radius)
			frame.fill_rect(Rect2i(corner + Vector2i(-7 if x > 0 else 0, 0), Vector2i(8, 2)), gold)
			frame.fill_rect(Rect2i(corner + Vector2i(0, -7 if y > 0 else 0), Vector2i(2, 8)), gold)
	# 小型像素菱形作为赏金标识，围住目标而不覆盖角色中心。
	for y: int in range(-5, 6):
		var span: int = 5 - absi(y)
		for x: int in range(-span, span + 1):
			frame.set_pixelv(center + Vector2i(x, -radius - 12 + y), light if absi(x) + absi(y) < 3 else gold)
