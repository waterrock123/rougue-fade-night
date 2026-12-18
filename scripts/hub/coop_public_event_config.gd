## 首批公共事件配置；网络只传稳定事件编号，不接收客户端资源路径。
@tool
class_name CoopPublicEventConfig
extends Resource

@export var enabled: bool = true
@export var title: String = "守门人的宝库"
@export_multiline var description: String = "你们进入了一座神秘的宝库。守门人说：「每个人都可以挑一件宝物，但每件宝物只有一份。」"
@export var options: Array[Dictionary] = []
@export_file("*.png") var background_path: String = "res://assets/ai art/宝藏.png"


func has_valid_options() -> bool:
	if options.size() < CoopLobbyRules.MAX_PLAYERS or options.size() > CoopPublicEventState.MAX_OPTIONS: return false
	var ids: Dictionary = {}
	for option: Dictionary in options:
		var key: Variant = option.get("id")
		if not key is String or key.is_empty() or ids.has(key): return false
		ids[key] = true
		for field: String in ["title", "text", "icon"]:
			if not option.get(field) is String or option[field].strip_edges().is_empty(): return false
	return true
