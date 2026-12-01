## 权威提交边界：等待动作版本及环境守卫均有效时，才允许适配器执行一次命中。
## 返回true表示已交给结算入口，不表示一定扣血（闪避、免疫也属于有效提交）。
@tool
class_name SkillDamageSubmission
extends RefCounted

var scope: SkillExecutionScope
var version: int = 0
var action_guard: Callable
var receiver: Callable
var submitted: Dictionary = {}


func submit(request: SkillDamageRequest) -> bool:
	if request == null or not request.is_valid(): return false
	if scope != null and not scope.allows(version): return false
	if not action_guard.is_valid() or not receiver.is_valid(): return false
	if not bool(action_guard.call()): return false
	if submitted.has(request): return false
	# 在回调前占位，阻止伤害信号重入重复提交；请求随这次施法的提交器一起释放。
	submitted[request] = true
	return bool(receiver.call(request))
