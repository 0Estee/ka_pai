## 交互自检：真的往界面上「点」，看有没有走通 手牌 → 选中 → 地块 → 出牌
extends SceneTree

const KPBattle := preload("res://scripts/ui/kp_battle.gd")
const KPSession := preload("res://scripts/ui/kp_session.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")

var battle
var sess
var checks := 0
var problems: Array[String] = []


func _initialize() -> void:
	await process_frame
	_build()
	await process_frame
	_expect(battle._hand_flying, "开局发牌时手牌应处于飞入锁定")
	if not sess.my_hand().is_empty():
		battle._on_card_click(int(sess.my_hand()[0].iid))
	_expect(battle._selected_iid < 0, "手牌飞入期间点击不应选中卡牌")
	while battle._hand_flying:
		await process_frame
	battle.anim = 0.0
	await _wait_my_turn()
	_expect(_find_action_button("献祭") == null, "恶魔阵营没有场上单位时不应显示献祭按钮")
	if not await _ensure_playable_unit():
		print("BLOCKED: 没有可打的单位牌，无法测放置流程")
		quit(2)
		return
	await _test_place()
	await _test_sacrifice()
	await _test_drag_place()
	await _test_drag_spell()
	await _test_spell()
	await _test_unlimited_hand()
	await _test_brew()
	_release_session(sess)
	if problems.is_empty():
		print("[ui_input] checks=%d problems=0" % checks)
		quit(0)
	else:
		for problem in problems:
			print("  PROBLEM %s" % problem)
		print("[ui_input] checks=%d problems=%d" % [checks, problems.size()])
		quit(1)


func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		problems.append(message)


func _find_action_button(text: String):
	for child in battle._action.get_children():
		if child is Button and child.text == text:
			return child
	return null


func _owned_unit() -> Dictionary:
	for lane in battle.KPC.LANES:
		for row in battle.KPC.ROWS:
			var unit = sess.game.state.board[lane].units[int(sess.human_side)][row]
			if unit != null:
				return {"lane": str(lane), "row": str(row), "uid": int(unit.uid)}
	return {}


func _board_state(target) -> Array[String]:
	var state: Array[String] = []
	for lane in battle.KPC.LANES:
		for side in 2:
			for row in battle.KPC.ROWS:
				var unit = target.game.state.board[lane].units[side][row]
				if unit != null:
					state.append("%s:%d:%s:%s:%d" % [str(lane), side, str(row), str(unit.cardId), int(unit.uid)])
	state.sort()
	return state


func _release_session(target) -> void:
	if target == null or target.game == null:
		return
	var callback := Callable(target, "_on_choice_needed")
	if target.game.choice_needed.is_connected(callback):
		target.game.choice_needed.disconnect(callback)
	target.game.combat_lane_hook = Callable()


func _test_sacrifice() -> void:
	await _wait_my_turn()
	var spot := _owned_unit()
	_expect(_find_action_button("献祭") != null, "恶魔阵营行动条应显示献祭")
	if spot.is_empty():
		var entry := _first_unit_legal()
		if not entry.is_empty():
			var places: Array = entry.get("places", [])
			var place: Dictionary = places[0]
			await sess.play_card(int(entry.iid), {"lane": place.lane, "row": place.row})
			await _wait_my_turn()
			spot = _owned_unit()
	if spot.is_empty():
		_expect(false, "献祭交互测试需要我方场上单位")
		return
	var button: Button = _find_action_button("献祭")
	if button == null:
		return
	button.pressed.emit()
	await process_frame
	_expect(battle._sacrifice_mode and battle._hint.text == "点我方单位献祭", "按献祭后应进入点选模式并显示提示")
	var key := "%s:%s" % [spot.lane, "my_front" if spot.row == "front" else "my_back"]
	var cell = battle._cell_nodes.get(key, null)
	if cell != null:
		await _click(cell)
	for i in 12:
		await process_frame
	_expect(sess.game.find_unit(int(spot.uid)) == null, "献祭后该单位应离开棋盘")
	_expect(not battle._sacrifice_mode, "献祭完成后应退出点选模式")
	var sacrifice_record: Dictionary = sess.make_record()
	_expect(not sacrifice_record.actions.is_empty() and str(sacrifice_record.actions.back().get("t", "")) == "sacrifice",
		"献祭动作应记入回放")
	var replay = KPSession.new()
	replay.combat_line_pause = 0.0
	replay.start_replay(sacrifice_record)
	var replay_frames := 0
	while replay_frames < 6000:
		replay_frames += 1
		await process_frame
		if replay.game != null and replay._replay_i >= sacrifice_record.actions.size() and (replay.is_over() or replay.is_my_turn()):
			break
	_expect(replay._replay_i == sacrifice_record.actions.size(), "献祭回放应消费完整动作序列")
	_expect(_board_state(sess) == _board_state(replay), "献祭回放结束棋盘应与录制时一致")
	_release_session(replay)
	var old_faction: String = str(sess.game.state.players[sess.human_side].faction)
	sess.game.state.players[sess.human_side].faction = "frost"
	battle._refresh()
	_expect(_find_action_button("献祭") == null, "非恶魔阵营不应显示献祭按钮")
	sess.game.state.players[sess.human_side].faction = old_faction
	battle._refresh()


func _test_brew() -> void:
	battle.queue_free()
	await process_frame
	_release_session(sess)
	sess = KPSession.new()
	sess.pace = 0.0
	battle = KPBattle.new()
	battle.session = sess
	battle.anim = 0.0
	root.add_child(battle)
	battle.size = battle.DESIGN
	battle._fit()
	sess.start({"seed": 7001, "difficulty": "normal", "humanFaction": "alchemy", "aiFaction": "frost", "humanSide": 0})
	await _wait_my_turn()
	var raw_ids: Array[String] = []
	for card_id in DATA.lib():
		if bool(DATA.card(card_id).get("rawMaterial", false)):
			raw_ids.append(str(card_id))
		if raw_ids.size() == 2:
			break
	var p: Dictionary = sess.game.state.players[sess.human_side]
	p.mana = 99.0
	var iid_start := 90000
	for i in raw_ids.size():
		p.hand.append({"iid": iid_start + i, "cardId": raw_ids[i]})
	battle._refresh()
	_expect(_find_action_button("炼药") != null, "炼金阵营手持两张原料时应显示炼药")
	var button: Button = _find_action_button("炼药")
	if button == null or raw_ids.size() < 2:
		return
	button.pressed.emit()
	await process_frame
	_expect(battle._brew_mode and battle._hint.text.begins_with("炼药："), "按炼药后应进入选料模式")
	var blank_cell = battle._cell_nodes.get("mountain:my_front", null)
	if blank_cell != null:
		await _click(blank_cell)
	_expect(not battle._brew_mode and battle._brew_selected.is_empty(), "选料模式点击空白地块应退出")
	button = _find_action_button("炼药")
	button.pressed.emit()
	await process_frame
	var hand_before: int = p.hand.size()
	var pile_before: int = sess.game.raw_pile_of(sess.human_side).size()
	for iid in [iid_start, iid_start + 1]:
		var card = _hand_node_for(int(iid))
		if card != null:
			await _click(card)
	_expect(battle._brew_selected.size() == 2, "两张原料应显示为已选")
	_expect(battle._hint.text.contains("已选 2 张，花费"), "炼药提示应实时显示张数和费用")
	var settle_button: Button = _find_action_button("结算炼药")
	if settle_button != null:
		settle_button.pressed.emit()
	for i in 100:
		await process_frame
		if not sess.busy:
			break
	var hand_after: int = p.hand.size()
	var pile_after: int = sess.game.raw_pile_of(sess.human_side).size()
	_expect(hand_after < hand_before, "炼药结算后原料应从手牌移除或生成令牌")
	_expect(not _hand_has_iid(p.hand, iid_start) and not _hand_has_iid(p.hand, iid_start + 1), "炼药应移除选中的两张原料")
	_expect(pile_after >= pile_before + 2, "消耗的原料应返回原料堆")
	_expect(not battle._brew_mode and battle._brew_selected.is_empty(), "炼药结算后应退出选料模式")
	var brew_record: Dictionary = sess.make_record()
	_expect(not brew_record.actions.is_empty() and str(brew_record.actions.back().get("t", "")) == "brew",
		"炼药动作应记入回放")
	await _check_brew_replay(brew_record, raw_ids, iid_start)
	p.hand = p.hand.filter(func(hc): return int(hc.iid) < iid_start)
	battle._refresh()
	_expect(_find_action_button("炼药") == null, "原料不足两张时炼药按钮不应出现")
	battle.queue_free()
	await process_frame


func _check_brew_replay(rec: Dictionary, raw_ids: Array[String], iid_start: int) -> void:
	var replay = KPSession.new()
	replay.combat_line_pause = 0.0
	var injected := [false]
	var inject := func():
		if injected[0] or replay.game == null or not replay.replay_mode or not replay.is_my_turn():
			return
		var player: Dictionary = replay.game.state.players[replay.human_side]
		player.mana = 99.0
		for i in raw_ids.size():
			player.hand.append({"iid": iid_start + i, "cardId": raw_ids[i]})
		injected[0] = true
	replay.changed.connect(inject)
	replay.start_replay(rec)
	var frames := 0
	while frames < 5000:
		frames += 1
		await process_frame
		if replay.game != null and replay._replay_i >= rec.actions.size() and (replay.is_over() or replay.is_my_turn()):
			break
	_expect(injected[0], "炼药回放应恢复测试原料")
	_expect(replay._replay_i == rec.actions.size(), "炼药回放应消费完整动作序列")
	var live_player: Dictionary = sess.game.state.players[sess.human_side]
	var replay_player: Dictionary = replay.game.state.players[replay.human_side]
	_expect(_sorted_hand(live_player.hand) == _sorted_hand(replay_player.hand), "炼药回放后的手牌应与录制局一致")
	_expect(live_player.rawPile == replay_player.rawPile, "炼药回放后的原料堆应与录制局一致")
	_expect(is_equal_approx(float(live_player.mana), float(replay_player.mana)), "炼药回放后的费用应与录制局一致")
	replay.changed.disconnect(inject)
	_release_session(replay)


func _sorted_hand(hand: Array) -> Array[String]:
	var ids: Array[String] = []
	for hc in hand:
		ids.append(str(hc.cardId))
	ids.sort()
	return ids


func _hand_has_iid(hand: Array, iid: int) -> bool:
	for hc in hand:
		if int(hc.iid) == iid:
			return true
	return false


func _build() -> void:
	sess = KPSession.new()
	sess.pace = 0.0
	battle = KPBattle.new()
	battle.session = sess
	battle.anim = 1.0
	root.add_child(battle)
	battle.size = battle.DESIGN
	battle._fit()
	sess.start({"seed": 2001, "difficulty": "normal", "humanFaction": "demon", "aiFaction": "frost", "humanSide": 0})


func _wait_my_turn() -> void:
	for i in 900:
		await process_frame
		if sess.is_over():
			return
		if sess.pending():          # 提问一律选第一项，别卡住
			var opts: Array = sess.pending().get("options", [])
			sess.answer_choice(opts[0] if opts.size() > 0 else {})
			continue
		if sess.is_my_turn() and not battle._legal.is_empty():
			return


func _first_unit_legal() -> Dictionary:
	for iid in battle._legal.keys():
		var entry: Dictionary = battle._legal[iid]
		var places: Array = entry.get("places", [])
		if places.size() > 0 and places[0] != null:
			return entry
	return {}


func _ensure_playable_unit():
	for i in 40:
		var entry := _first_unit_legal()
		if not entry.is_empty():
			return true
		if sess.is_over():
			return false
		if sess.pending():
			var opts: Array = sess.pending().get("options", [])
			sess.answer_choice(opts[0] if opts.size() > 0 else {})
			await process_frame
			continue
		if sess.is_my_turn():
			sess.end_phase()
		await _wait_my_turn()
		await process_frame
	return false


## 点一个控件：走它自己的 gui_input（和真机触摸同一条路），坐标给全局矩形中心
func _click(node: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = node.size * 0.5
	node.gui_input.emit(ev)
	await process_frame
	# 点击常常会触发重绘，旧节点可能已经被释放
	if not is_instance_valid(node):
		return
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = ev.position
	node.gui_input.emit(up)
	await process_frame


func _hand_node_for(iid: int):
	for c in battle._hand_row.get_children():
		if c.has_meta("iid") and int(c.get_meta("iid", -1)) == iid:
			return c
	return null


## 设计稿坐标 → 某个手牌节点的本地坐标（拖拽松手事件要按节点的 position 传）
func _frame_to_local(node: Control, p: Vector2) -> Vector2:
	return node.get_global_transform().affine_inverse() * (_battle_frame_xform() * p)


func _battle_frame_xform() -> Transform2D:
	return battle._frame.get_global_transform()


func _cell_center(lane: String, row: String, side: int) -> Vector2:
	var half := ("my_" if side == int(sess.human_side) else "foe_") + row
	var lanes: Array = battle.KPC.LANES
	for i in lanes.size():
		if str(lanes[i]) == lane:
			return battle._board.position + battle._cell_rect(i, battle.HALVES.find(half)).get_center()
	return Vector2.ZERO


## 拖拽：按住 → 拖出 18px 进入拖拽 → 松手落在自家空地
func _test_drag_place() -> void:
	if not await _ensure_playable_unit():
		return
	var entry := _first_unit_legal()
	var iid := int(entry.iid)
	var node = _hand_node_for(iid)
	if node == null:
		print("FAIL 拖拽：找不到手牌节点 iid=%d" % iid)
		return
	var before: int = sess.my_hand().size()
	var cp0: int = int(sess.game.state.stats.cardsPlayed)
	var pl: Dictionary = entry.places[0]
	var target := _cell_center(str(pl.lane), str(pl.row), int(sess.human_side))
	_press(node)
	await create_timer(0.30).timeout
	_expect(battle._drag_iid == iid and _art_id(battle._drag_ghost) == str(entry.cardId), "静止长按保留插画")
	var cancel := InputEventScreenTouch.new()
	cancel.canceled = true
	battle._input(cancel)
	await process_frame
	_expect(battle._drag_iid == -1 and battle._drag_ghost == null and battle._drag_marks.is_empty() and node.modulate.a == 1.0 and sess.my_hand().size() == before, "取消拖牌恢复原位")
	_press(node)
	await process_frame
	var mid := _frame_to_local(node, target)
	var mv := InputEventMouseMotion.new()
	mv.position = mid
	node.gui_input.emit(mv)
	for i in 3:
		await process_frame
	var dragging: int = int(battle._drag_iid)
	_expect(battle._drag_ghost != null and battle._drag_ghost.get_rect().get_center().distance_to(target) < 6, "拖牌跟随移动")
	_expect(_art_id(battle._drag_ghost) == str(entry.cardId), "拖牌副本必须保留所选卡牌的专属插画")
	_release(node, mid)
	_expect(sess.my_hand().size() == before and int(sess.game.state.stats.cardsPlayed) == cp0, "拖放预览不应直接出牌")
	_confirm_landing(pl)
	for i in 90:
		await process_frame
		if sess.pending() == null and not sess.busy:
			break
	var u = sess.game.state.board[str(pl.lane)].units[int(sess.human_side)][str(pl.row)]
	var after: int = sess.my_hand().size()
	# 出牌后 AI 会立刻接着走（pace=0），单位可能已经被打掉、手牌也可能补回 6 张，
	# 所以判定看「出牌计数 +1」，不看场面
	var played: int = int(sess.game.state.stats.cardsPlayed) - cp0
	var ok: bool = dragging == iid and played >= 1
	print("DRAG_PLACE drag_iid=%d expect=%d lane=%s row=%s cardsPlayed+%d %s" % [int(dragging), iid, pl.lane, pl.row, played, "OK" if ok else "FAIL"])


## 拖拽：指向性锦囊拖到敌方单位 / 敌方国王（会自己把阶段推到锦囊阶段）
func _test_drag_spell() -> void:
	for i in 14:
		if sess.is_over():
			return
		if sess.pending():
			var opts: Array = sess.pending().get("options", [])
			sess.answer_choice(opts[0] if opts.size() > 0 else {})
		elif sess.is_my_turn():
			if await _try_drag_spell():
				return
			sess.end_phase()
		await _wait_my_turn()
	var probe: Dictionary = sess.drag_targets("U01")
	print("DRAG_SPELL 本轮没有可拖的指向性锦囊；查询 U01 king=%s" % str(probe.get("king", false)))


func _try_drag_spell() -> bool:
	for iid in battle._legal.keys():
		var card_id: String = battle._card_id_of(int(iid))
		if str(battle.DATA.card(card_id).get("type", "")) != "spell":
			continue
		var tgt: Dictionary = sess.drag_targets(card_id)
		var uids: Array = tgt.get("uids", [])
		var king := bool(tgt.get("king", false))
		if uids.is_empty() and not king:
			continue
		var node = _hand_node_for(int(iid))
		if node == null:
			continue
		var target: Vector2 = battle.KING_TARGET.get_center()
		var want := "国王"
		if not uids.is_empty():
			var uid := int(uids[0])
			for lane in battle.KPC.LANES:
				for side in [0, 1]:
					for row in ["front", "back"]:
						var u = sess.game.state.board[str(lane)].units[int(side)][str(row)]
						if u != null and int(u.uid) == uid:
							target = _cell_center(str(lane), str(row), int(side))
							want = "uid=%d %s/%s" % [uid, lane, row]
		var cp0: int = int(sess.game.state.stats.cardsPlayed)
		_press(node)
		await process_frame
		var mid := _frame_to_local(node, target)
		var mv := InputEventMouseMotion.new()
		mv.position = mid
		node.gui_input.emit(mv)
		for k in 3:
			await process_frame
		_release(node, mid)
		for k in 90:
			await process_frame
			if sess.pending() == null and not sess.busy:
				break
		var played: int = int(sess.game.state.stats.cardsPlayed) - cp0
		print("DRAG_SPELL card=%s → %s cardsPlayed+%d %s" % [card_id, want, played, "OK" if played >= 1 else "FAIL"])
		if sess.pending() != null:
			var o: Array = sess.pending().get("options", [])
			sess.answer_choice(o[0] if o.size() > 0 else {})
		return true
	return false


func _press(node: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = node.size * 0.5
	node.gui_input.emit(ev)


func _release(node: Control, local: Vector2) -> void:
	if not is_instance_valid(node):
		return
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = false
	ev.position = local
	node.gui_input.emit(ev)


func _confirm_landing(pl: Dictionary) -> void:
	_expect(battle._landing == pl, "预览落点错误")
	var button = _find_action_button("确认放置")
	_expect(button != null and not button.disabled, "确认放置按钮应可点击")
	if button != null:
		button.pressed.emit()


func _test_place() -> void:
	var entry := _first_unit_legal()
	var iid := int(entry.iid)
	var card_node = _hand_node_for(iid)
	if card_node == null:
		print("FAIL 找不到手牌节点 iid=%d" % iid)
		return
	var before_hand: int = sess.my_hand().size()
	await _click(card_node)
	print("CLICK_CARD selected=%d expect=%d" % [int(battle._selected_iid), iid])
	var pl: Dictionary = entry.places[0]
	var half := "my_%s" % str(pl.row)
	var cell = battle._cell_nodes.get("%s:%s" % [str(pl.lane), half], null)
	if cell == null:
		print("FAIL 找不到地块 %s:%s" % [pl.lane, half])
		return
	var before_mana: float = sess.game.state.players[sess.human_side].mana
	await _click(cell)
	_expect(sess.my_hand().size() == before_hand and sess.game.state.players[sess.human_side].mana == before_mana,
		"预览不应消耗手牌或费用")
	_confirm_landing(pl)
	for i in 60:
		await process_frame
		if sess.pending() == null and not sess.busy:
			break
	var u = sess.game.state.board[str(pl.lane)].units[sess.human_side][str(pl.row)]
	var after_hand: int = sess.my_hand().size()
	print("PLACE lane=%s row=%s unit=%s hand %d→%d" % [pl.lane, pl.row, "有" if u != null else "无", before_hand, after_hand])
	if u == null or after_hand != before_hand - 1:
		print("FAIL 放置没生效")


func _test_spell() -> void:
	# 按「结束阶段」把阶段推到锦囊阶段，然后点一张锦囊
	for i in 12:
		if sess.is_over():
			return
		for iid in battle._legal.keys():
			var card_id: String = battle._card_id_of(int(iid))
			if str(battle.DATA.card(card_id).get("type", "")) == "spell":
				var node = _hand_node_for(int(iid))
				if node == null:
					continue
				var hand_before: int = sess.my_hand().size()
				var pile_before: int = int(sess.game.state.discard.size())
				await _click(node)
				for j in 90:
					await process_frame
					if sess.pending() == null and not sess.busy:
						break
				var hand_after: int = sess.my_hand().size()
				print("SPELL card=%s hand %d→%d 弃牌 %d→%d %s" % [card_id, hand_before, hand_after,
					pile_before, int(sess.game.state.discard.size()),
					"OK" if hand_after == hand_before - 1 or pile_before != int(sess.game.state.discard.size()) else "FAIL"])
				if sess.pending() != null:
					var o: Array = sess.pending().get("options", [])
					sess.answer_choice(o[0] if o.size() > 0 else {})
				return
		if sess.pending():
			var opts: Array = sess.pending().get("options", [])
			sess.answer_choice(opts[0] if opts.size() > 0 else {})
		elif sess.is_my_turn():
			sess.end_phase()
		await _wait_my_turn()
	print("NOTE 本轮没遇到可打出的锦囊，跳过")

## 手牌超过视口时完整渲染，由横向滚动条访问后续卡牌。
func _test_unlimited_hand() -> void:
	var p: Dictionary = sess.game.state.players[int(sess.human_side)]
	var sample: Dictionary = p.hand[0].duplicate(true)
	var base_iid := 50000
	for i in 12:
		var hc: Dictionary = sample.duplicate(true)
		hc.iid = base_iid + i
		p.hand.append(hc)
	battle._build_hand(p)
	var rendered := 0
	for child in battle._hand_row.get_children():
		if child.has_meta("iid"):
			rendered += 1
	await process_frame
	var bar: HScrollBar = battle._hand_scroll.get_h_scroll_bar()
	var scroll_width: float = battle._hand_row.size.x
	var viewport_width: float = battle._hand_scroll.size.x
	_expect(rendered == p.hand.size() and rendered > 5, "应渲染全部手牌并保留第六张之后的牌")
	if rendered <= 5:
		return
	bar.value = 0.0
	await process_frame
	var first_card: Control = battle._hand_row.get_child(0)
	var swipe_before: int = battle._selected_iid
	_press(first_card)
	var swipe := InputEventScreenDrag.new()
	swipe.position = battle._frame.get_global_transform_with_canvas() * (battle._press_pos - Vector2(140, 5))
	battle._input(swipe)
	var release := InputEventScreenTouch.new()
	release.position = swipe.position
	release.pressed = false
	battle._input(release)
	_expect(bar.value >= 139 and battle._selected_iid == swipe_before and battle._drag_iid == -1, "横滑应翻牌并避免拖放")
	bar.value = 0.0
	await process_frame
	var first_peek := _hand_x_span(5).intersection(Rect2(0, 0, viewport_width, 1)).size.x
	var right_edge: TextureRect = battle._hand_edge_right
	var left_edge: TextureRect = battle._hand_edge_left
	_expect(first_peek >= 10.0 and first_peek <= 24.0, "滚动起点第六张应露出 10–24px，实测 %.2fpx" % first_peek)
	_expect(right_edge.visible and not left_edge.visible, "滚动起点应只显示右缘渐隐")
	var gradient := (right_edge.texture as GradientTexture2D).gradient
	_expect(gradient.sample(0.0).a < 0.01 and gradient.sample(1.0).a >= 0.8 and right_edge.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"右缘遮罩应朝外渐深且允许触及下方的牌")
	bar.value = (bar.max_value - bar.page) * 0.5
	await process_frame
	_expect(right_edge.visible and left_edge.visible, "滚动中段应显示两侧渐隐")
	bar.value = bar.max_value
	await process_frame
	var last: Rect2 = _hand_x_span(rendered - 1)
	var last_peek := _hand_x_span(rendered - 6).intersection(Rect2(0, 0, viewport_width, 1)).size.x
	_expect(last.position.x >= 0.0 and last.end.x <= viewport_width,
		"滚动到末端后最后一张牌应完整在视口内")
	_expect(last_peek > 0.0 and last_peek <= 24.0 and absf(first_peek - last_peek) <= 1.0,
		"末端左侧露边应与起点对称，实测 %.2f / %.2fpx" % [first_peek, last_peek])
	_expect(left_edge.visible and not right_edge.visible, "滚动末端应只显示左缘渐隐")
	gradient = (left_edge.texture as GradientTexture2D).gradient
	_expect(gradient.sample(1.0).a < 0.01 and gradient.sample(0.0).a >= 0.8 and left_edge.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"左缘遮罩应朝外渐深且允许触及下方的牌")
	_expect(scroll_width > viewport_width and battle._hand_scroll.scroll_horizontal > 0, "第六张之后应能横向滚动")
	print("[ui_input] 手牌=%d 起点右露边=%.2f 末端左露边=%.2f" % [rendered, first_peek, last_peek])
	bar.value = 0.0
	var selected_before: int = battle._selected_iid
	battle._hand_flying = true
	battle._on_card_click(int(p.hand[0].iid))
	battle._hand_flying = false
	_expect(battle._selected_iid == selected_before, "手牌飞入期间点击不应选中卡牌")


func _hand_x_span(index: int) -> Rect2:
	var card: Control = battle._hand_row.get_child(index)
	var scroll: ScrollContainer = battle._hand_scroll
	var to_view := scroll.get_global_transform().affine_inverse() * card.get_global_transform()
	var left := to_view.origin.x
	var right := left
	for point in [Vector2(card.size.x, 0), card.size, Vector2(0, card.size.y)]:
		var x: float = (to_view * point).x
		left = minf(left, x)
		right = maxf(right, x)
	return Rect2(left, 0, right - left, 1)

func _art_id(node: Node) -> String:
	if not is_instance_valid(node):
		return ""
	if node.get_script() == preload("res://scripts/ui/kp_card_art.gd"):
		return node.card_id
	for child in node.get_children():
		var id := _art_id(child)
		if not id.is_empty():
			return id
	return ""
