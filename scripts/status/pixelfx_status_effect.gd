## 单人复用原状态视觉生命周期；联机在可见身体上消费状态表现快照，房主不重复生成。
class_name PixelfxStatusEffect
extends StatusVisualEffect


func on_apply(instance: StatusInstance) -> void:
	if instance == null or not is_instance_valid(instance.target) or "body" in instance.target: return
	super.on_apply(instance)
