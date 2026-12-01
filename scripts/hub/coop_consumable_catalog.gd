## 仅遍历调用者提供的可信资源；不扫描目录、不按网络字符串加载文件。
class_name CoopConsumableCatalog
extends RefCounted


static func icon_key(icon: Texture2D) -> String:
	if icon == null or icon.resource_path.is_empty(): return ""
	return "icon:" + icon.resource_path.sha256_text()


static func from_character(character: Character, statuses: Dictionary = {}) -> Dictionary:
	return from_equipment(character.start_equipment if character != null else null, statuses)


static func from_equipment(equipment: Equipment, statuses: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {"relics": {}, "statuses": {}, "icons": {}}
	var visited: Dictionary = {}
	_collect(equipment, result, visited, 0)
	for value: Variant in statuses.values():
		if value is StatusInstance:
			_collect((value as StatusInstance).status_data, result, visited, 0)
		elif value is StatusData:
			_collect(value, result, visited, 0)
	return result


## 同时收集升级效果、随机分支和动态状态使用的图标，循环资源只访问一次。
static func _collect(value: Variant, result: Dictionary, visited: Dictionary, depth: int) -> void:
	if depth > 24: return
	if value is Array:
		for child: Variant in value: _collect(child, result, visited, depth + 1)
		return
	if value is Dictionary:
		for child: Variant in value.values(): _collect(child, result, visited, depth + 1)
		return
	if not value is Resource or value is Script: return
	var resource: Resource = value as Resource
	if visited.has(resource.get_instance_id()): return
	visited[resource.get_instance_id()] = true
	if resource is Texture2D:
		var key: String = icon_key(resource as Texture2D)
		if not key.is_empty(): result["icons"][key] = resource
		return
	if resource is Relic:
		var relic: Relic = resource as Relic
		if not relic.id.is_empty(): result["relics"][relic.id] = relic
	if resource is StatusData:
		var status: StatusData = resource as StatusData
		if status.id != &"": result["statuses"][String(status.id)] = status
	for property: Dictionary in resource.get_property_list():
		if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) == 0: continue
		_collect(resource.get(property["name"]), result, visited, depth + 1)
