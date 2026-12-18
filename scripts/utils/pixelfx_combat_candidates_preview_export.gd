## 新候选预览：只在固定pixelfx隔离工程运行，不接入生产技能。
extends SceneTree

const OUT := "C:/Users/32945/.codex/visualizations/2026/11/25/01a211c1-4c70-7043-8edc-f3edb5985a1f/combat_candidates_20261209/"
const CENTER := Vector2i(140, 170)
var baker: Script


func _initialize() -> void:
	if not ResourceLoader.exists("res://addons/pixelfx/bake/baker.gd"):
		push_error("仅限隔离上游工程。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	baker = load("res://addons/pixelfx/bake/baker.gd")
	var fire: Variant = baker.track(load("res://addons/pixelfx/fx/explosions/small-explosion.gd"), {})
	var lightning: Variant = baker.track(load("res://addons/pixelfx/fx/lightning/lightning-strike.gd"), {})
	var crit: Variant = baker.track(load("res://addons/pixelfx/fx/impacts/crit-hit.gd"), {})
	var revive: Variant = baker.track(_revive_module(), {})
	for key: String in ["biphasic", "critical", "revive"]:
		for index: int in range(108):
			var time: float = float(index) / 20.0
			var frame: Image = Image.create_empty(280, 240, false, Image.FORMAT_RGBA8)
			frame.fill(Color("242532"))
			if key == "biphasic":
				var age: float = fmod(time, 1.8)
				if age < 0.3: _blend(frame, fire, age / 0.3 * 0.8, 2)
				if age >= 0.4 and age < 0.64: _blend(frame, lightning, 0.76 + age - 0.4, 2)
				if age < 0.8: _range_ring(frame, age >= 0.4)
			elif key == "critical":
				var age: float = fmod(time, 1.08)
				if age < 0.35: _blend(frame, crit, age / 0.35 * 0.9, 1)
			elif time < 4.8: _blend(frame, revive, time, 1)
			frame.resize(560, 480, Image.INTERPOLATE_NEAREST)
			assert(frame.save_png(OUT + "%s_%03d.png" % [key, index]) == OK)
		print("COMBAT_PREVIEW ", key, " 108 frames at 20fps")
	quit()


func _blend(frame: Image, track: Variant, time: float, divisor: int) -> void:
	var effect: Image = track.get_frame(roundi(time * 30.0))[2].duplicate()
	effect.resize(int(float(effect.get_width()) / divisor), int(float(effect.get_height()) / divisor), Image.INTERPOLATE_NEAREST)
	frame.blend_rect(effect, Rect2i(Vector2i.ZERO, effect.get_size()), CENTER - Vector2i(Vector2(track.origin) / divisor))


func _range_ring(frame: Image, electric: bool) -> void:
	for y: int in range(-61, 62):
		for x: int in range(-61, 62):
			if absf(Vector2(x, y).length() - 60.0) < 0.7:
				frame.set_pixelv(CENTER + Vector2i(x, y), Color("8d9ffc") if electric else Color("cb783f"))


func _revive_module() -> Script:
	var path: String = "res://addons/pixelfx/fx/holy/resurrection.gd"
	var source: String = FileAccess.get_file_as_string(path).replace("\tbody(p)", "\t# Omit the demo body.")
	var first: int = source.find("\t\tfor xy: Array in S.out:", source.find("func draw(p:"))
	var last: int = source.find("\t\tp.glow(0.0, -34.0", first)
	assert(first >= 0 and last > first)
	source = source.substr(0, first) + source.substr(last)
	var preview_path := "res://addons/pixelfx/fx/holy/resurrection_preview_only.gd"
	FileAccess.open(preview_path, FileAccess.WRITE).store_string(source)
	return load(preview_path)
