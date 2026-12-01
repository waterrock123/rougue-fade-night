## 一次战斗环境的执行权限与取消版本；不依赖Entity、EventBus或网络单例。
## 延迟动作捕获version后调用allows；取消、重开或退出场景后旧版本不可继续结算。
@tool
class_name SkillExecutionScope
extends RefCounted

var active: bool = true
var authoritative: bool = true
var version: int = 0


func allows(captured_version: int) -> bool:
	return active and authoritative and captured_version == version


func cancel() -> void:
	version += 1


func close() -> void:
	active = false
	cancel()
