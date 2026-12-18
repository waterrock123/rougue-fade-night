## 候选特效离线预览，必须在固定pixelfx上游工程执行，不接入技能。
extends SceneTree

const OUT := "C:/Users/32945/.codex/visualizations/2026/11/25/01a211c1-4c70-7043-8edc-f3edb5985a1f/candidates_20261208/"


func _initialize() -> void:
	if not ResourceLoader.exists("res://addons/pixelfx/bake/baker.gd"):
		push_error("仅限隔离pixelfx工具工程。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	var baker: Script = load("res://addons/pixelfx/bake/baker.gd")
	var specs: Array = [["shield", "holy/divine-shield", 2.4, Vector2i(120, 140)], ["ice_lance", "ice/ice-lance", 0.8, Vector2i(190, 90)], ["charge", "arcane/spell-charge", 1.6, Vector2i(105, 125)]]
	for spec: Array in specs:
		var track: Variant = baker.track(load("res://addons/pixelfx/fx/%s.gd" % spec[1]), {})
		for index: int in range(96):
			var age: float = fmod(float(index) / 20.0, float(spec[2]))
			var effect: Image = track.get_frame(roundi(age * 30.0))[2]
			var frame: Image = Image.create_empty(240, 180, false, Image.FORMAT_RGBA8)
			frame.fill(Color("242532"))
			frame.blend_rect(effect, Rect2i(Vector2i.ZERO, effect.get_size()), spec[3] - Vector2i(track.origin))
			frame.resize(480, 360, Image.INTERPOLATE_NEAREST)
			assert(frame.save_png(OUT + "%s_%03d.png" % [spec[0], index]) == OK)
		print("PREVIEW ", spec[0], ": 96 frames at 20fps")
	quit()
