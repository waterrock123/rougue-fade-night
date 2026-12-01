## 私人背包快照，不携带Resource/路径；客户端只发操作意图，不能写入物品或属性。
@tool
class_name CoopBagSnapshot
extends RefCounted


static func valid(data: Variant, peer: int, ticket: int) -> bool:
	if not data is Dictionary or data.get("peer") != peer or data.get("ticket") != ticket: return false
	if not CoopJourneySnapshot.valid_shared(data): return false
	if data.has("display_stats") and not CoopJourneySnapshot.valid_display_stats(data["display_stats"]): return false
	if data.has("max_health") and (not CoopJourneySnapshot.number(data["max_health"], 1.0, 100000000.0) or not CoopJourneySnapshot.number(data.get("health"), 0.0, data["max_health"])): return false
	if not CoopJourneySnapshot.integer(data.get("serial"), 1, 2147483647) or not CoopJourneySnapshot.integer(data.get("version"), 1, 2147483647): return false
	if not data.get("locked") is bool or not data.get("message") is String or data["message"].length() > 160: return false
	if data.has("can_sell") and not data["can_sell"] is bool: return false
	return CoopJourneySnapshot._slots(data.get("inventory")) and CoopJourneySnapshot._slots(data.get("equipment")) and CoopJourneySnapshot.valid_skills(data.get("skills"))
