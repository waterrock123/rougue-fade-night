extends SceneTree

## 将本脚本复制到固定提交的上游godot目录执行；主工程不加载第三方运行时。
var baker: Script
const OUT = "F:/GODOTPROJECT/类吸血鬼幸存者/"

func _initialize() -> void:
	if not ResourceLoader.exists("res://addons/pixelfx/bake/baker.gd"):
		push_error("仅在隔离的pixelfx上游工具工程运行此导出器。")
		quit(1)
		return
	baker = load("res://addons/pixelfx/bake/baker.gd")
	var records: Array = []
	var specs: Array = [
		{"key": "hit_spark", "id": "impacts/hit-spark", "count": 11, "end": 0.5, "duration": 0.35, "divisor": 2, "fade": 0.7},
		{"key": "fireball_explosion", "id": "explosions/small-explosion", "count": 11, "end": 0.8, "duration": 0.35, "divisor": 2, "fade": 0.6},
		{"key": "heal", "id": "holy/heal-aoe", "count": 18, "end": 2.9, "duration": 0.6, "divisor": 4, "fade": 0.85}]
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if not args.is_empty(): specs = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	for spec: Dictionary in specs: records.append(export_one(spec))
	var record_path: String = args[1] if args.size() > 1 else ("docs/pixelfx_第二批生成记录_20261125.json" if not args.is_empty() else "docs/pixelfx_生成记录_20261125.json")
	var file := FileAccess.open(OUT + record_path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"repository": "https://github.com/winkidney/pixelfx-godot", "commit": "620f7556f13be39724998ef5cb2157074d5940c1", "engine": Engine.get_version_info(), "exporter": "scripts/utils/pixelfx_offline_export.gd (run in isolated upstream godot directory)", "effects": records}, "\t"))
	quit()

func export_one(spec: Dictionary) -> Dictionary:
	var started := Time.get_ticks_msec()
	var mod: Script = _load_effect(spec)
	var track: Variant = baker.track(mod, spec.get("options", {}))
	var size := Vector2i(track.w / int(spec.divisor), track.h / int(spec.divisor))
	var pivot := Vector2(track.origin) / float(spec.divisor)
	var sheet := Image.create_empty(size.x * 6, size.y * ceili(float(spec.count) / 6.0), false, Image.FORMAT_RGBA8)
	var preview := Image.create_empty(size.x * 6, size.y * ceili(float(spec.count) / 6.0), false, Image.FORMAT_RGBA8)
	preview.fill(Color("242532"))
	var entries := ""
	var atlas_defs := ""
	for index: int in range(spec.count):
		var img: Image = _render_frame(track, spec, size, index)
		var pos := Vector2i((index % 6) * size.x, floori(float(index) / 6.0) * size.y)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, size), pos)
		preview.blend_rect(img, Rect2i(Vector2i.ZERO, size), pos)
		atlas_defs += '[sub_resource type="AtlasTexture" id="Frame%d"]\natlas = ExtResource("1")\nregion = Rect2(%d, %d, %d, %d)\n\n' % [index, pos.x, pos.y, size.x, size.y]
		entries += '{"duration": 1.0, "texture": SubResource("Frame%d")},\n' % index
	var base: String = "pixelfx_" + spec.key
	assert(sheet.save_png(OUT + "assets/" + base + ".png") == OK)
	preview.save_png("res://" + base + "_preview.png")
	var tres := '[gd_resource type="SpriteFrames" format=3]\n\n[ext_resource type="Texture2D" path="res://assets/%s.png" id="1"]\n\n' % base
	tres += atlas_defs + '[resource]\nanimations = [{"frames": [%s], "loop": false, "name": &"%s", "speed": %s}]\n' % [entries, str(spec.get("animation", "default")), str(float(spec.count) / float(spec.duration))]
	var file := FileAccess.open(OUT + "sprite_frames/" + base + ".tres", FileAccess.WRITE)
	if spec.get("loop", false): tres = tres.replace('"loop": false', '"loop": true')
	file.store_string(tres)
	spec["frame_size"] = [size.x, size.y]
	spec["pivot"] = [pivot.x, pivot.y]
	spec["seed"] = mod.meta.options.seed
	spec["palette"] = mod.meta.options.palette
	spec["sheet_sha256"] = FileAccess.get_sha256(OUT + "assets/" + base + ".png")
	spec["export_ms"] = Time.get_ticks_msec() - started
	print("EXPORTED ", spec)
	return spec


func _render_frame(track: Variant, spec: Dictionary, size: Vector2i, index: int) -> Image:
	var progress: float = float(index) / float(spec.count - 1)
	var sample_progress: float = float(index) / float(spec.count) if spec.get("loop", false) else progress
	var source_frame: int = roundi(lerpf(float(spec.get("start", 0.0)), float(spec.end), sample_progress) * track.fps)
	var img: Image = track.get_frame(source_frame)[2].duplicate()
	img.resize(size.x, size.y, Image.INTERPOLATE_NEAREST)
	var alpha: float = 1.0 if spec.get("loop", false) else 1.0 - smoothstep(float(spec.fade), 1.0, progress)
	for y: int in range(size.y):
		for x: int in range(size.x):
			var c: Color = img.get_pixel(x, y)
			c.a *= alpha
			img.set_pixel(x, y, c)
	return img


## 灼烧原素材会绘出演示人物闪白和衣服焦痕；只在隔离工具副本去掉该段。
func _load_effect(spec: Dictionary) -> Script:
	var path: String = "res://addons/pixelfx/fx/" + str(spec.id) + ".gd"
	var source: String = FileAccess.get_file_as_string(path)
	if spec.key == "burning":
		var start: int = source.find("\t# the tick: the body")
		var end: int = source.find("\t# the hot spots:", start)
		if start >= 0 and end > start:
			source = source.substr(0, start) + source.substr(end)
	if spec.key == "rune_circle":
		# 在离线绘制时改为俯视圆；扩大画布，避免上下被裁切。
		source = source.replace("const SY := 0.3", "const SY := 1.0").replace('"size": [136, 100]', '"size": [136, 160]').replace('"origin": [68, 80]', '"origin": [68, 100]')
	if spec.key == "blink_out":
		source = _remove_between(source, "\t# the afterimage it leaves,", "\tvar k := (t - POP)")
		source = _remove_between(source, "\tif t < OUT:\n\t\t# the body", "\tif t >= POP and t < POP + 0.22:")
	if spec.key == "blink_in":
		source = _remove_between(source, "\telif t >= LINE + GROW and t < ARRIVE:", "\tif t >= ARRIVE and t < ARRIVE + 0.2:")
	if spec.key == "poisoned": source = _remove_between(source, "\t# the body, swaying,", "\t# toxic sweat:")
	if spec.key == "freeze_shell": source = source.replace("\tdrawCharacter(p)", "\t# Omit the upstream stand-in character.")
	if spec.key == "bleeding": source = _remove_between(source, "\tif hurt > 0.0:", "\tfor w: Dictionary in W:")
	if spec.key == "sidestep_wind":
		source = _remove_between(source, "\t# three after-images", "\t# speed lines")
		source = _remove_between(source, "\t# the leading edge catches the wind:", "\tlines(p, C, a, t, seed_(o), true)")
	if spec.key == "revive_wings":
		source = source.replace("\tbody(p)", "\t# Omit the demo body.")
		var draw_start: int = source.find("\nfunc draw(p:")
		if draw_start >= 0: source = source.substr(0, draw_start) + _remove_between(source.substr(draw_start), "\t\tfor xy: Array in S.out:", "\t\tp.glow(0.0, -34.0")
	FileAccess.open(path, FileAccess.WRITE).store_string(source)
	return load(path) as Script


func _remove_between(source: String, begin: String, end: String) -> String:
	var first: int = source.find(begin)
	var last: int = source.find(end, first)
	if first >= 0 and last > first: return source.substr(0, first) + source.substr(last)
	return source
