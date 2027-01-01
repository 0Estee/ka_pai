## 试卡用的本地沙盒。出牌、锦囊与战场效果仍由规则引擎结算。
class_name KPRangePage
extends "res://scripts/ui/kp_page.gd"

const KPGame := preload("res://scripts/engine/kp_game.gd")
const KPC := preload("res://scripts/engine/kp_constants.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")
const KPForge := preload("res://scripts/ui/kp_forge.gd")
const KPProfile := preload("res://scripts/ui/kp_profile.gd")

var game
var forge_mode := false
var factions := ["demon", "god"]
var difficulty := "normal"
var _range_seed := 713
var control_side := 0
var selected_iid := -1
var _busy := false
var _msg := "点选卡牌，再点亮起的格子"
var _filter := "单位牌"
var _page := 0
var _menu: Control
var _casting := false
var _cast_options := []
var _materials: Array = []


func _init() -> void:
	title_text = "靶 场"
	paper_page = true


func _ready() -> void:
	if forge_mode:
		title_text = "强化靶场"
	super._ready()


func _control(parent: Control, text: String, box: Rect2, cb: Callable, active := false, enabled := true) -> Button:
	var b := R.button(parent, text, box, cb, active, enabled)
	b.add_theme_font_size_override("font_size", 21)
	if not active:
		for key in ["font_color", "font_pressed_color", "font_hover_color", "font_disabled_color"]:
			b.add_theme_color_override(key, R.INK if enabled else Color("9c805f"))
		b.add_theme_constant_override("outline_size", 0)
	return b


func _fill() -> void:
	if game == null:
		_new_game()
	_control(body, "切换 · %s" % ("我方" if control_side == 0 else "对方"), Rect2(54, 0, 158, 58), _toggle_side, true)
	_control(body, DATA.faction_name(factions[control_side]) + " ▾", Rect2(214, 0, 115, 58), _pick_rules.bind(false))
	if forge_mode:
		_control(body, _difficulty_name(), Rect2(330, 0, 116, 58), _pick_rules.bind(true))
	else:
		R.caption(body, "无限费用", Rect2(330, 0, 116, 58), 20, R.INK, 0)
	_control(body, "清场", Rect2(451, 0, 94, 58), _clear_board)
	_control(body, "重置", Rect2(551, 0, 112, 58), _reset_range)
	R.picture(body, "arena", Rect2(54, 64, 612, 416))
	for i in 4:
		R.caption(body, KPC.LANE_NAME[KPC.LANES[i]], Rect2(54 + i * 153, 65, 153, 38), 20)
	var id := _selected_card_id()
	var def := DATA.card(id)
	var targets: Dictionary = game.card_target_uids(control_side, def) if not id.is_empty() else {}
	if def.get("type") == "spell":
		R.cancel_cast(body,_cancel_spell).position = Vector2(588,-81)
	for j in 4:
		var side := 1 if j < 2 else 0
		var row := "back" if j == 0 or j == 3 else "front"
		for i in 4:
			var lane := KPC.LANES[i]
			var unit = game.state.board[lane].units[side][row]
			var can := _can_play(side, lane, row, def, targets)
			var slot := Button.new()
			slot.size = Vector2(147, 89)
			slot.position = Vector2(57 + i * 153, 102 + j * 93 + (4 if side == 0 else 0))
			slot.pressed.connect(_play_to_cell.bind(side, lane, row))
			var border := Color("ffd272") if can else Color("ffb89a92" if side else "a6e3ff91")
			for state in ["normal", "hover", "pressed", "focus"]:
				slot.add_theme_stylebox_override(state, U.box(Color("ffd57739") if can else Color("321c2577"), 7, border, 3 if can else 1))
			body.add_child(slot)
			if unit != null:
				R.piece(slot, unit.cardId, {"atk": game.effective_atk(unit), "hp": unit.hp}, side == 0)
			elif can:
				R.caption(slot, "＋", Rect2(0, 0, 147, 89), 37)
			else:
				R.caption(slot, ("敌" if side else "我") + " · " + KPC.ROW_NAME[row], Rect2(0, 0, 147, 89), 18, Color("ffedc5bf"), 2)
	var hp := "%s ︱ %s" % [U.num(maxf(0, game.state.players[0].kingHp)), U.num(maxf(0, game.state.players[1].kingHp))]
	R.caption(body, "我方 %s 对方" % hp, Rect2(50, 483, 244, 52), 19, R.INK, 0)
	var spell: bool = def.get("type") == "spell"
	var king := bool(targets.get("king", false))
	var free_cast: bool = spell and targets.get("uids", []).is_empty() and not king and not game.is_trap_card(def) and game.spell_target_ok(control_side, def)
	if not _materials.is_empty():
		_control(body, "炼药 · %d" % _materials.size(), Rect2(295, 484, 180, 54), _brew, true, _materials.size() >= 2)
	else:
		_control(body, "目标国王" if king else "使用锦囊", Rect2(295, 484, 180, 54), _play_at_king, king or free_cast, king or free_cast)
	_control(body, "交战一次", Rect2(488, 484, 172, 54), _fight, true)
	var msg := R.caption(body, _msg, Rect2(56, 540, 608, 58), 16 if _msg.length() > 58 else 19, Color("84251b"), 0)
	msg.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	msg.clip_text = true
	msg.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	msg.max_lines_visible = 2
	var filters := ["单位牌", "锦囊牌", "超能力", "令牌", "手牌"]
	for i in filters.size():
		var kind: String = filters[i]
		var title := kind if kind != "手牌" else "手牌 %d" % game.state.players[control_side].hand.size()
		_control(body, title, Rect2(54 + i * 122, 600, 121, 56), _set_filter.bind(kind), kind == _filter)
	var hand := _filter == "手牌"
	var cards: Array = game.state.players[control_side].hand if hand else []
	if not hand:
		for key in DATA.catalog_ids():
			var c := DATA.card(key)
			if DATA.catalog_group(c) == _filter and DATA.catalog_faction(c) in ["", factions[control_side]]:
				cards.append({"cardId": key, "iid": -1})
	var pages := maxi(1, ceili(cards.size() / 5.0))
	_page = clampi(_page, 0, pages - 1)
	for i in mini(5, cards.size() - 5 * _page):
		var c: Dictionary = cards[i + _page * 5]
		var active := (int(c.iid) == selected_iid or _materials.has(int(c.iid))) if hand else id == str(c.cardId)
		var tile := R.tile(body, str(c.cardId), Vector2(116, 164), _pick_card.bind(int(c.iid)) if hand else _add_card.bind(str(c.cardId)), active)
		tile.position = Vector2(57 + i * 122, 664)
	if cards.is_empty():
		R.caption(body, "从上方分类中点选卡牌加入手牌", Rect2(60, 705, 600, 70), 23, R.INK, 0)
	_control(body, "‹ 上一页", Rect2(57, 830, 166, 54), _turn.bind(-1), false, _page > 0)
	R.caption(body, "%d / %d" % [_page + 1, pages], Rect2(223, 830, 274, 54), 20, R.INK, 0)
	_control(body, "下一页 ›", Rect2(497, 830, 166, 54), _turn.bind(1), false, _page + 1 < pages)


func _difficulty_name() -> String:
	for d in DATA.difficulties():
		if d.key == difficulty:
			return str(d.name)
	return "难度"


func _pick_rules(diff: bool) -> void:
	var choices: Array = DATA.difficulties() if diff else DATA.factions()
	var opts: Array = []
	for c in choices:
		opts.append({"label": c.name})
	_prompt("难度调整将重置靶场" if diff else "选择阵营", opts, _set_difficulty if diff else _set_faction, true)


func _prompt(title: String, options: Array, cb: Callable, cancel := false) -> void:
	_menu = ColorRect.new()
	_menu.set_meta("cancelable", cancel)
	_menu.color = Color("1f1017bf")
	_menu.size = DESIGN
	_frame.add_child(_menu)
	R.reveal(_menu, anim)
	var panel := R.folio(_menu, Rect2(54, 192, 612, 890), "请选择")
	if _casting:
		R.cancel_cast(panel,_cancel_spell)
	var label := R.caption(panel, title, Rect2(46, 70, 520, 100), 23, R.INK, 0)
	label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	var sc := ScrollContainer.new()
	sc.position = Vector2(54, 182)
	sc.size = Vector2(506, 580)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(sc)
	var list := VBoxContainer.new()
	sc.add_child(list)
	for i in options.size():
		var b := _control(list, str(options[i].get("label", "选项 %d" % (i + 1))), Rect2(0, 0, 480, 76), _resolve.bind(cb, i), true)
		b.custom_minimum_size = Vector2(480, 76)
		b.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	if cancel:
		_control(panel, "取消", Rect2(160, 782, 292, 76), R.dismiss.bind(_menu, anim))


func _resolve(cb: Callable, i: int) -> void:
	R.dismiss(_menu, anim)
	cb.call(i)


func _on_choice(req: Dictionary) -> void:
	var options: Array = req.get("options", [])
	if options.size() <= 1:
		game.resolve_choice.call_deferred({} if options.is_empty() else options[0])
		return
	_prompt(str(req.get("prompt", "选择目标")), options, func(i): game.resolve_choice(options[i]))


func _turn(delta: int) -> void:
	_page += delta
	_rebuild_contents()


func _set_filter(kind: String) -> void:
	_filter = kind
	_page = 0
	_rebuild_contents()


func _can_play(side: int, lane: String, row: String, def: Dictionary, targets: Dictionary) -> bool:
	if def.is_empty() or game.is_over():
		return false
	if def.type == "unit":
		var probe: Dictionary = game.probe_from_def(def)
		var merge: bool = game.has_kw(probe, "fuse") or game.has_kw(probe, "evolve")
		return game.can_place_in_lane(probe, lane) and game.can_place_unit(side, probe, lane, row, {"allowFuse": merge})
	if game.is_trap_card(def):
		return side == control_side
	var target = game.state.board[lane].units[side][row]
	return target != null and targets.get("uids", []).has(int(target.uid))


func _new_game() -> void:
	game = KPGame.create({
		"seed": _range_seed,
		"firstPlayer": 0,
		"deck": DATA.build_deck(80, _range_seed),
		"cardLib": DATA.lib(),
		"shuffleDeck": false,
		"factions": factions,
		"enhance": _enhance_pair() if forge_mode else null,
	})
	game.sandbox_enable()
	game.state["autoResolveChoices"] = false
	game.choice_needed.connect(_on_choice)
	selected_iid = -1
	_materials.clear()
	game.state["aiSides"] = []
	for side in 2:
		game.sandbox_refill_mana(side)
		game.sandbox_set_faction(side, factions[side])
		game.state.players[side].hand.clear()
		game.state.players[side].superpowers.clear()


func _enhance_pair() -> Array:
	var lib := DATA.lib()
	var foe_profile := KPForge.ai_forge(lib, _range_seed, difficulty)
	var foe := KPForge.build_side_enhance(lib, foe_profile)
	return KPForge.build_enhance_pair(lib, KPProfile.load_profile(), foe)


func _set_difficulty(idx: int) -> void:
	var next := str(DATA.difficulties()[idx].key)
	if next == difficulty:
		return
	difficulty = next
	_range_seed = int(Time.get_ticks_usec() % 1000000000)
	_msg = "难度已更新，靶场重置"
	_new_game()
	_rebuild_contents()


func _selected_card_id() -> String:
	for c in game.state.players[control_side].hand:
		if int(c.iid) == selected_iid:
			return str(c.cardId)
	return ""


func _toggle_side() -> void:
	control_side = 1 - control_side
	_materials.clear()
	_msg = "正在控制" + ("我方" if control_side == 0 else "对方")
	selected_iid = -1
	_rebuild_contents()


func _set_faction(idx: int) -> void:
	var key := str(DATA.factions()[idx].key)
	if key == factions[control_side]:
		return
	factions[control_side] = key
	_materials.clear()
	_msg = "已切换到" + DATA.faction_name(key) + ("，原料在令牌中" if key == "alchemy" else "")
	game.sandbox_set_faction(control_side, key)
	_page = 0
	selected_iid = -1
	_rebuild_contents()


func _clear_board() -> void:
	game.sandbox_clear_board()
	_materials.clear()
	selected_iid = -1
	_msg = "场地已清空，手牌保留"
	_rebuild_contents()


func _reset_range() -> void:
	control_side = 0
	selected_iid = -1
	_msg = "靶场已重置"
	_new_game()
	_rebuild_contents()


func _add_card(id: String) -> void:
	if _busy or id not in DATA.catalog_ids() or DATA.catalog_faction(DATA.card(id)) not in ["", factions[control_side]]:
		return
	var card = game.sandbox_add_card(control_side, id)
	if card != null:
		_pick_card(int(card.iid))


func _pick_card(iid: int) -> void:
	selected_iid = -1 if selected_iid == iid else iid
	var def := DATA.card(_selected_card_id())
	if def.get("rawMaterial", false):
		if iid in _materials:
			_materials.erase(iid)
		else:
			_materials.append(iid)
		selected_iid = -1
		_msg = "已选 %d 张原料，至少两张可炼药" % _materials.size()
	else:
		_materials.clear()
		_msg = "已取消选牌" if def.is_empty() else "「%s」%s" % [def.name, "点亮格放置" if def.type == "unit" else def.get("text", "选择目标")]
	_rebuild_contents()


func _play_to_cell(side: int, lane: String, row: String) -> void:
	if _busy:
		return
	var def := DATA.card(_selected_card_id())
	var target = game.state.board[lane].units[side][row]
	if selected_iid < 0:
		if target != null:
			_msg = "%s　%s" % [target.name, DATA.card(target.cardId).get("text", "")]
			_rebuild_contents()
		return
	var targets: Dictionary = game.card_target_uids(control_side, def)
	if not _can_play(side, lane, row, def, targets):
		_msg = "这里不能使用，请选择亮起的格子"
		_rebuild_contents()
		return
	var opts := {"lane": lane, "row": row, "placeSide": side}
	if def.type == "spell" and not game.is_trap_card(def):
		opts = {"targetUid": int(target.uid)}
	await _play(opts)


func _play_at_king() -> void:
	var def := DATA.card(_selected_card_id())
	if _busy or def.get("type") != "spell" or game.is_trap_card(def):
		return
	var t: Dictionary = game.card_target_uids(control_side, def)
	if t.king:
		await _play({"targetKing": true, "targetKingSide": 1 - control_side})
	elif t.uids.is_empty() and game.spell_target_ok(control_side, def):
		await _play({})
	else:
		_msg = "没有可选目标"
		_rebuild_contents()


func _cancel_spell() -> void:
	if _casting:
		R.dismiss(_menu,anim)
	_cast_options = []
	_casting = false
	_busy = false
	selected_iid = -1
	_msg = "已取消施放"
	_rebuild_contents()


func _select_effect(index: int, opts: Dictionary) -> void:
	_cast_options = []
	_casting = false
	if not opts.has("spellChoices"):
		opts["spellChoices"] = []
	opts.spellChoices.append(index)
	_play(opts)


func _play(opts: Dictionary) -> void:
	if game.is_over():
		return
	_busy = true
	if DATA.card(_selected_card_id()).get("type") == "spell":
		var req: Dictionary = await game.preview_spell(control_side, selected_iid, opts)
		if not req.is_empty() and int(req.side) == control_side and not req.options.is_empty():
			_casting = true
			_cast_options = req.options
			_prompt(str(req.prompt),req.options,_select_effect.bind(opts))
			return
	var ok: bool = await game.play_card(control_side, selected_iid, opts)
	game.sandbox_refill_mana(control_side)
	_busy = false
	_msg = "效果已结算" if ok else str(game.last_error)
	if ok:
		selected_iid = -1
	_rebuild_contents()


func _fight() -> void:
	if _busy or game.is_over():
		return
	_busy = true
	await game.run_combat()
	_busy = false
	_msg = "交战结束"
	_rebuild_contents()


func _brew() -> void:
	if _busy or _materials.size() < 2:
		return
	_busy = true
	var result: Dictionary = await game.brew(control_side, _materials)
	_busy = false
	game.sandbox_refill_mana(control_side)
	_materials.clear()
	_msg = str(result.get("error", "炼药完成，请查看手牌"))
	_set_filter("手牌")


func _rebuild_contents() -> void:
	if game.is_over():
		_msg = "国王已倒下，点重置重新布阵"
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	_fill()


func navigate_back() -> void:
	if _casting:
		_cancel_spell()
		return
	if is_instance_valid(_menu):
		if _menu.get_meta("cancelable", false):
			R.dismiss(_menu, anim)
		return
	super.navigate_back()
