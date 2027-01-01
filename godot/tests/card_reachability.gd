## 用实战组牌、抽取和效果处理函数检查卡牌入口。定向效果用固定场面，禁止靶场发牌。
## node tools/godot.mjs --headless --path godot --script res://tests/card_reachability.gd
extends SceneTree

const D := preload("res://scripts/ui/kp_data.gd")
const G := preload("res://scripts/engine/kp_game.gd")
const FORGE := preload("res://scripts/ui/kp_forge.gd")
const BLANKS := ["W01", "W02", "W03", "W04"]
const S := preload("res://scripts/ui/kp_settings.gd")
var routes := {}
var old_cards := {}
var random_seeds := {}
var problems := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		problems += 1
		push_error(message)


func _mark(id: String, route: String) -> void:
	_check(D.lib().has(id) and not D.card(id).get("legacy", false), "异常产出 " + id)
	routes[id] = route


func _game(faction: String, seed_v := 1) -> KPGame:
	return G.create({"seed": seed_v, "firstPlayer": seed_v % 2, "cardLib": D.lib(),
		"deck": D.build_deck(80, seed_v), "factions": [faction, "god"]})


func _pools() -> void:
	var catalog := D.catalog_ids()
	var sandbox := _game("god")
	sandbox.sandbox_enable()
	for id in D.lib():
		var c := D.card(id)
		_check(bool(c.get("legacy", false)) == (id in BLANKS), "白板标记 " + id)
		_check(catalog.has(id) == (id not in BLANKS), "图鉴 " + id)
		if id.left(1) in ["W", "K", "E"]:
			_check((sandbox.sandbox_add_card(0, id) != null) == (id not in BLANKS), "靶场 " + id)
			_check(FORGE.is_forgeable(c) == (id not in BLANKS), "工坊 " + id)
			if id not in BLANKS:
				old_cards[id] = true
				if c.has("effects"):
					_check(not c.get("text", "").is_empty(), "缺少效果说明 " + id)
				var stats := FORGE.stats_for(c, {"lvl": 1})
				_check(stats.atk > c.atk and stats.hp > c.hp, "强化未生效 " + id)
	_check(old_cards.size() == 19, "旧卡应启用 19 张")
	for count in [40] + S.DECK_CHOICES:
		var seen := {}
		for n in range(1, 65):
			var deck := D.build_deck(count, n)
			_check(deck.size() == count, "组牌张数错误")
			for id in deck:
				seen[id] = true
		for id in D.lib():
			var c := D.card(id)
			var eligible: bool = not c.get("legacy", false) and not c.get("token", false) and c.get("faction") == null
			_check(seen.has(id) == eligible, "%d 张牌库异常 %s" % [count, id])
		for id in seen:
			_mark(id, "公共牌库")
		print("deck ", count, " unique=", seen.size())
	for f in D.factions():
		var g := _game(f.key)
		await g.start_game()
		g.state.players[0].kingHp = 2
		g.check_superpower_thresholds(0)
		for id in g.state.players[0].superpowers:
			_check(D.card(id).get("faction") == f.key, "阵营不符 " + id)
			_mark(id, f.name + "阵营抽取")
	print("deck + factions=", routes.size())


# 只从实战牌库抽牌。每张旧卡在独立场面用引擎给出的合法位置部署。
func _old_cards() -> void:
	var played := {}
	for n in range(2, 130, 2):
		var g := _game("god", n)
		g.state.phase = "DEPLOY_FIRST"
		g.state.turn = 10
		g.state.players[0].mana = 10
		g.state.aiSides = [0, 1]
		g.draw_cards(0, g.state.deck.size() - 1)
		for move in g.get_legal_plays(0):
			var id: String = move.cardId
			if old_cards.has(id) and not played.has(id):
				var ok := await g.play_card(0, move.iid, move.places[0])
				_check(ok, "旧卡无法打出 " + id + " " + g.last_error)
				if ok:
					played[id] = n
					var place: Dictionary = move.places[0]
					var unit = g.state.board[place.lane].units[0][place.row]
					_check(unit != null and unit.cardId == id, "旧卡未上场 " + id)
					if id == "E01":
						_check(g.state.deck.is_empty(), "斥候未抽牌")
					elif id == "E02":
						var hp: float = g.state.players[1].kingHp
						g.destroy_unit(unit)
						await g.flush_triggers()
						_check(g.state.players[1].kingHp == hp - 2, "复仇亡魂伤害异常")
					elif id == "E03":
						var target = g.summon_token(1, "W05", "plainR", "front")
						g.deal_damage(unit, {"kind": "unit", "unit": target}, 1)
						await g.flush_triggers()
						_check(target.hp == 2, "淬毒蜘蛛追伤异常")
				break
		if played.size() == old_cards.size():
			break
	for id in old_cards:
		_check(played.has(id), "未抽取并部署 " + id)
	print("restored=", played.size(), " seeds=", JSON.stringify(played))


# 为触发条件提供足够费用和合法目标。只对已验证能入手的来源牌执行出牌。
func _fixture(faction: String) -> KPGame:
	var g := _game(faction, 2)
	g.state.aiSides = [0, 1] # 自动选择召唤格与目标，避免等待真人输入。
	g.state.turn = 10
	g.state.phase = "SPELL_FIRST"
	g.state.players[0].mana = 10
	return g


func _play(g: KPGame, id: String) -> void:
	_check(routes.has(id), "未验证来源 " + id)
	var unit: bool = D.card(id).type == "unit"
	g.state.phase = "DEPLOY_FIRST" if unit else "SPELL_FIRST"
	g.give_card_to_hand(0, id)
	var iid: int = g.state.players[0].hand.back().iid
	var opts := {"lane": "plainL", "row": "front"} if unit else {}
	var ok := await g.play_card(0, iid, opts)
	_check(ok, id + " 无法打出 " + g.last_error)


func _direct() -> void:
	for id in ["U208", "U372", "U396", "U400", "U403", "U409", "U420", "U445", "U448",
			"U451", "U453", "U458", "U465", "U472", "U479"]:
		var c := D.card(id)
		var g := _fixture(c.get("faction", "god"))
		g.summon_token(1, "U12", "plainL", "front")
		g.summon_token(0, "U12", "plainR", "front")
		await _play(g, id)
		if id in ["U372", "U396", "U465"]:
			g.destroy_unit(g.state.board.plainL.units[0].front)
			await g.flush_triggers()
		if not g.state.delayedSummons.is_empty():
			g.state.turn += 1
			await g.enter_phase("TURN_START")
		var found := false
		for entry in g.state.log:
			if entry.type not in ["summon-to-hand", "summon", "transform"]:
				continue
			var result: String = entry.get("toCardId", entry.get("cardId", ""))
			if D.card(result).get("token", false):
				found = true
				_mark(result, id + " " + c.name)
		_check(found, "效果未产生令牌 " + id)


func _alchemy() -> void:
	for recipe in G.RAW_COMBOS:
		var g := _fixture("alchemy")
		g.draw_cards(0, g.ensure_raw_pile(0).size())
		var ids := []
		var needed: Array = Array(recipe.split("+"))
		for hc in g.state.players[0].hand:
			if D.card(hc.cardId).get("rawMaterial", false):
				_mark(hc.cardId, "炼金原料堆")
				if hc.cardId in needed:
					needed.erase(hc.cardId)
					ids.append(hc.iid)
		var result := await g.brew(0, ids)
		_check(needed.is_empty() and result.get("token") == G.RAW_COMBOS[recipe], "炼金失败 " + recipe)
		if result.get("token") != null:
			_mark(result.token, "炼金 " + recipe)


func _flame() -> void:
	var g := _fixture("flame")
	await _play(g, "U474")
	for i in G.FLAME_IDS.size():
		g.destroy_unit(g.summon_token(1, "U12", "plainL", "front"))
		await g.flush_triggers()
	# 焚决和五张异火共需 11 费，异火在下一轮使用。
	g.state.turn += 1
	await g.enter_phase("TURN_START")
	await g.enter_phase("SPELL_FIRST")
	g.summon_token(0, "U12", "plainR", "front")
	g.summon_token(1, "U12", "plainL", "front")
	for hc in g.state.players[0].hand.duplicate():
		if g.is_flame_card(D.card(hc.cardId)):
			_mark(hc.cardId, "U474 焚决抽异火")
			var ok := await g.play_card(0, hc.iid)
			_check(ok, hc.cardId + " " + g.last_error)
	for hc in g.state.players[0].hand:
		if hc.cardId == G.FLAME_LOTUS_ID:
			_mark(hc.cardId, "异火堆和手牌中异火耗尽")


# 真实开局抽到惊喜后施放，记录每张令牌首次出现的随机种子。
func _surprise() -> void:
	for n in range(1, 1025):
		var g := _game("party", n)
		await g.start_game()
		var player: Dictionary = g.state.players[0]
		if "U463" not in player.superpowers:
			continue
		await g.enter_phase("SPELL_FIRST" if n % 2 == 0 else "SPELL_SECOND")
		for hc in player.hand.duplicate():
			if hc.cardId == "U463":
				var ok := await g.play_card(0, hc.iid)
				_check(ok, "惊喜施放失败")
				var id: String = player.hand.back().cardId
				_check(D.card(id).get("token", false), "随机召唤未生成令牌")
				if not random_seeds.has(id):
					random_seeds[id] = n
				if not routes.has(id):
					_mark(id, "仅 U463 惊喜随机生成")
	print("random=", random_seeds.size(), " seeds=", JSON.stringify(random_seeds))


func _initialize() -> void:
	await process_frame
	await _pools()
	await _old_cards()
	await _direct()
	await _alchemy()
	await _flame()
	print("before random=", routes.size())
	await _surprise()
	var legacy := 0
	for id in D.lib():
		if D.card(id).get("legacy", false):
			legacy += 1
		else:
			_check(routes.has(id), "没有对局入口 " + id + " " + D.card(id).name)
	if "--details" in OS.get_cmdline_user_args():
		print("routes=", JSON.stringify(routes))
	print("[card_reachability] total=", D.lib().size(), " covered=", routes.size(), " legacy=", legacy, " problems=", problems)
	quit(0 if problems == 0 else 1)
