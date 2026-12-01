@tool
extends EditorScript
## 仅验证纯标量协议，不启动游戏、不创建战斗实体、不调用任何自动加载单例。


func _run() -> void:
	var data: Dictionary = _fixture()
	assert(CoopEnemyFeedbackSnapshot.valid_snapshot(data))
	for field: String in data:
		var missing: Dictionary = data.duplicate()
		missing.erase(field)
		assert(not CoopEnemyFeedbackSnapshot.valid_snapshot(missing), field)
	_check_invalid("extra", 1)
	_check_invalid("v", 2)
	_check_invalid("revision", 1.0)
	_check_invalid("hit_seq", -1)
	_check_invalid("break_seq", 2)
	_check_invalid("poise", NAN)
	_check_invalid("poise", INF)
	_check_invalid("poise", 11.0)
	_check_invalid("max_poise", -1.0)
	_check_invalid("stun_remaining", 3601.0)
	_check_invalid("stunned", 1)
	_check_invalid("hit_animation", NodePath("hit"))
	_check_invalid("hit_animation", Resource.new())
	_check_invalid("hit_animation", "x".repeat(65))
	_check_invalid("poise_active", true)
	data["poise_active"] = true
	data["max_poise"] = 10.0
	data["poise"] = 5.0
	assert(CoopEnemyFeedbackSnapshot.valid_snapshot(data))
	data["poise_active"] = false
	data["poise"] = 0.0
	data["broken"] = true
	data["stunned"] = true
	data["stun_remaining"] = 1.0
	assert(CoopEnemyFeedbackSnapshot.valid_snapshot(data))
	data["dead"] = true
	assert(not CoopEnemyFeedbackSnapshot.valid_snapshot(data))
	assert(not CoopEnemyFeedbackSnapshot.valid_snapshot(null))
	assert(not CoopEnemyFeedbackSnapshot.valid_snapshot([]))
	print("联机敌人反馈快照协议检查通过")


func _check_invalid(field: String, value: Variant) -> void:
	var data: Dictionary = _fixture()
	data[field] = value
	assert(not CoopEnemyFeedbackSnapshot.valid_snapshot(data), field)


func _fixture() -> Dictionary:
	return {
		"v": 1, "revision": 1, "hit_seq": 1, "break_seq": 0,
		"poise": 0.0, "max_poise": 0.0, "poise_active": false,
		"broken": false, "stunned": false, "stun_remaining": 0.0,
		"dead": false, "hit_animation": "hit", "pause_fallback": true,
	}
