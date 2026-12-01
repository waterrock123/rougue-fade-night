## 只平滑客户端弹丸显示，不预测碰撞、不施加伤害；缺包时停在最后确认的位置。
@tool
class_name CoopProjectilePresenter
extends RefCounted

const MAX_INTERVAL: float = 0.1
var tracks: Dictionary = {}
var last_packet_time: float = -1.0
var elapsed: float = 0.0
var interval: float = 0.05


func push(rows: Dictionary, now_seconds: float) -> void:
	interval = clampf(now_seconds - last_packet_time, 1.0 / 60.0, MAX_INTERVAL) if last_packet_time >= 0.0 else 0.05
	last_packet_time = now_seconds
	elapsed = 0.0
	# 房主删除弹丸就立即删除显示，不能插值出一次额外命中或穿墙轨迹。
	for id: int in tracks.keys():
		if not rows.has(id):
			tracks.erase(id)
	for id: int in rows.keys():
		var row: Dictionary = rows[id]
		var point: Vector2 = row["position"]
		var start: Vector2 = tracks[id]["position"] if tracks.has(id) else point
		tracks[id] = {"start": start, "target": point, "position": start, "direction": row["direction"], "kind": int(row.get("kind", 0)), "owner": int(row.get("owner", 0)), "distance": float(row.get("distance", 0.0))}


func sample(delta: float) -> Dictionary:
	elapsed += maxf(delta, 0.0)
	var weight: float = clampf(elapsed / interval, 0.0, 1.0)
	for id: int in tracks.keys():
		var track: Dictionary = tracks[id]
		var start: Vector2 = track["start"]
		track["position"] = start.lerp(track["target"], weight)
	# 调用方只读显示字段，复用追踪字典，避免每个渲染帧为所有弹丸重新分配字典。
	return tracks


func clear() -> void:
	tracks.clear()
	last_packet_time = -1.0
	elapsed = 0.0
	interval = 0.05
