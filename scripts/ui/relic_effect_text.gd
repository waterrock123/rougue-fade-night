extends RefCounted


## Only an explicit upgrade heading starts a separate section.
static func split_upgrade(raw_effect: String) -> PackedStringArray:
	var effect := raw_effect.strip_edges()
	var offset := 0
	for line: String in effect.split("\n"):
		var trimmed := line.strip_edges()
		if trimmed.begins_with("升级：") or trimmed.begins_with("升级:"):
			var marker := offset + line.find("升级")
			return PackedStringArray([effect.left(offset).strip_edges(), effect.substr(marker + 3).strip_edges()])
		offset += line.length() + 1
	return PackedStringArray([effect, ""])
