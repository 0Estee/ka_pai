## 仅解释公开的结算日志。回放跳转后按当前日志重建，绝不读取对手手牌。
extends RefCounted

const KPC := preload("res://scripts/engine/kp_constants.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")
const U := preload("res://scripts/ui/kp_ui.gd")

static func track(units: Dictionary, e: Dictionary) -> Dictionary:
	if e.get("uid") == null:
		return {}
	var id := int(e.uid)
	var pos: Dictionary = units.get(id, {}).duplicate()
	if e.type in ["deploy","summon","rebirth","destroy","damage","vanish"]:
		if e.has("side") and e.has("lane") and e.has("row"):
			pos.merge({"lane":e.lane,"row":e.row,"side":e.side},true)
		if e.has("cardId"):
			pos.name = e.get("name", DATA.card(e.cardId).get("name","单位"))
	elif e.type == "move":
		pos.merge({"lane":e.to,"row":e.row},true)
	elif e.type == "control":
		pos = {"lane":e.to.lane,"row":e.to.row,"side":1-int(e.from.side),"name":e.name}
	if not pos.has("side"):
		return {}
	units[id] = pos
	return pos


static func effect(e: Dictionary) -> String:
	match e.type:
		"buff-atk", "buff-maxhp", "debuff-maxhp":
			var value := float(e.amount)
			if e.type == "debuff-maxhp":
				value = -absf(value)
			return ("攻击" if e.type == "buff-atk" else "生命上限") + ("+" if value >= 0 else "") + U.num(value)
		"grant-keyword": return "获得" + DATA.keyword_name(e.keyword)
		"revoke-keyword": return "失去" + DATA.keyword_name(e.keyword)
		"set-stats","stat-step": return "攻血变为 %s/%s" % [U.num(e.atk),U.num(e.hp)]
		"freeze": return "冻结"
		"freeze-skip": return "冻结停攻"
		"burn-applied": return "灼烧"
		"poison-applied": return "中毒"
		"disease-applied": return "染病"
		"control": return "转移控制权"
		"seal": return "封印"
		"rebirth": return "复生"
		"untargetable": return "不可选中"
		"effect-attached": return "附加效果"
	return ""


static func who(side: int, me: int) -> String:
	if me < 0:
		return "玩家%d" % (side + 1)
	return "我方" if side == me else "敌方"


static func unit(pos: Dictionary, me: int) -> String:
	if pos.is_empty():
		return "单位"
	var team := who(int(pos.side), me)
	if pos.get("king", false):
		return team + "国王"
	return "%s%s · %s%s" % [team,pos.get("name","单位"),KPC.LANE_NAME.get(pos.lane,""),KPC.ROW_NAME.get(pos.row,"")]


static func rows(log_entries: Array, me: int, turn: int) -> Array:
	var units := {}
	var out := []
	for e in log_entries:
		var pos := track(units,e)
		if maxi(1,int(e.turn)) != turn:
			continue
		var team := who(int(e.get("side",e.get("kingSide",0))),me)
		var name := unit(pos,me)
		var line := ""
		var strong := false
		var side := int(pos.get("side",e.get("side",-1)))
		match e.type:
			"deploy","summon":
				line = name + (" 登场" if e.type == "deploy" else " 被召唤")
				strong = true
			"cast":
				line = team + "施放「%s」" % e.name
				var hits := PackedStringArray()
				for t in e.get("targets",[]):
					hits.append(unit(t,me))
				if not hits.is_empty():
					line += "\n→ " + "、".join(hits)
				strong = true
			"king-damage","damage":
				var src = e.get("source")
				var from := unit(units[src],me) + " → " if src != null and units.has(src) else ""
				line = from + (team + "国王" if e.type == "king-damage" else name) + " 受伤 " + U.num(e.amount) + "，剩余 " + U.num(maxf(0,e.hp))
			"heal","king-heal":
				line = (team + "国王" if e.type == "king-heal" else name) + " 恢复 " + U.num(e.to-e.from)
			"king-shield": line = team + "国王抵挡 " + U.num(e.blocked)
			"king-invincible": line = team + "国王获得无敌"
			"destroy": line = name + " 阵亡"
			"move": line = name + " 从" + str(KPC.LANE_NAME.get(e.from,"")) + "移入"
			"draw":
				if e.count > 0: line = team + "抽牌 × " + str(e.count)
			"brew": line = team + "完成炼药"
			"trap-placed": line = team + "在" + str(KPC.LANE_NAME.get(e.lane,"")) + "布置陷阱"
			"trap-triggered": line = team + "触发「" + str(DATA.card(e.cardId).get("name","陷阱")) + "」"
			"combat-start": line = "开战"
			"game-over": line = str(e.reason)
			_:
				var status := effect(e)
				if not status.is_empty():
					line = (team + "国王" if e.has("kingSide") else name) + " " + status
		if not line.is_empty():
			out.append({"text":line,"strong":strong,"side":side})
	return out
