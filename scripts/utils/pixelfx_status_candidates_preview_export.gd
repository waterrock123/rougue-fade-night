## 在隔离上游工程导出控制/状态候选，仅生成预览，不修改生产状态。
extends SceneTree

const OUT := "C:/Users/32945/.codex/visualizations/2026/11/25/01a211c1-4c70-7043-8edc-f3edb5985a1f/status_candidates_20261208/"


func _initialize() -> void:
	if not ResourceLoader.exists("res://addons/pixelfx/bake/baker.gd"):
		push_error("仅限隔离pixelfx工程。")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	var baker: Script = load("res://addons/pixelfx/bake/baker.gd")
	var specs: Array = [["poison", "status/poisoned", 1.6, true], ["freeze", "ice/freeze", 4.0, false], ["lightning", "lightning/lightning-strike", 2.8, false]]
	for spec: Array in specs:
		var mod: Script = _preview_module(spec[1])
		var track: Variant = baker.track(mod, {})
		for index: int in range(96):
			var age: float = fmod(float(index) / 20.0, float(spec[2]) + (0.0 if spec[3] else 0.8))
			var height: int = 280 if spec[0] == "lightning" else 180
			var frame: Image = Image.create_empty(240, height, false, Image.FORMAT_RGBA8)
			frame.fill(Color("242532"))
			if age < float(spec[2]):
				var effect: Image = track.get_frame(roundi(age * 30.0))[2]
				frame.blend_rect(effect, Rect2i(Vector2i.ZERO, effect.get_size()), Vector2i(120, height - 36) - Vector2i(track.origin))
			frame.resize(480, height * 2, Image.INTERPOLATE_NEAREST)
			assert(frame.save_png(OUT + "%s_%03d.png" % [spec[0], index]) == OK)
		print("STATUS_PREVIEW ", spec[0], " 96 frames")
	quit()


func _preview_module(id: String) -> Script:
	var path: String = "res://addons/pixelfx/fx/" + id + ".gd"
	var source: String = FileAccess.get_file_as_string(path)
	if id == "status/poisoned":
		var first: int = source.find("\t# the body, swaying,")
		var last: int = source.find("\t# toxic sweat:", first)
		assert(first >= 0 and last > first)
		source = source.substr(0, first) + source.substr(last)
	if id == "ice/freeze": source = source.replace("\tdrawCharacter(p)", "\t# Preview omits the stand-in character.")
	# 新文件放原模块同目录，保留相对依赖和版权头，不覆盖原模块。
	var preview_path: String = path.trim_suffix(".gd") + "_preview_only.gd"
	FileAccess.open(preview_path, FileAccess.WRITE).store_string(source)
	return load(preview_path)
