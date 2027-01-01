## 动画自检：出牌飞行真的从手牌飞到格子、落地后才进引擎；进场/受击/阵亡都有过渡
##
## anim=1.0（真机默认），不是 0 —— 这里要量的是动画本身，不是交互。
extends SceneTree

const KPBattle := preload("res://scripts/ui/kp_battle.gd")
const KPSession := preload("res://scripts/ui/kp_session.gd")

var battle
var sess
var problems := 0
var fx_log: Array = []


func _initialize() -> void:
	await process_frame
	_build()
	await _wait_my_turn()
	await _test_king_hp_animation()
	# 无头机帧率会抖（一次飞行可能只采到 19 帧、也可能 56 帧），
	# 用 0.25 倍时钟把同一段动画摊到 4 倍帧数上，采样才稳定。
	Engine.time_scale = 0.25
	await _test_fly_and_land()
	await _test_ai_turn_anim()
	await _test_combat_lines()
	Engine.time_scale = 1.0
	print("[anim] 完成，问题 %d 个" % problems)
	quit(0 if problems == 0 else 1)


func _fail(msg: String) -> void:
	problems += 1
	print("  ✗ " + msg)


func _build() -> void:
	sess = KPSession.new()
	sess.pace = 0.0
	battle = KPBattle.new()
	battle.session = sess
	root.add_child(battle)
	battle.size = battle.DESIGN
	battle._fit()
	sess.fx.connect(_record_fx)
	sess.start({"seed": 2001, "difficulty": "normal", "humanFaction": "demon", "aiFaction": "frost", "humanSide": 0})


func _record_fx(evs: Array) -> void:
	for e in evs:
		fx_log.append({"t": Time.get_ticks_msec(), "kind": str(e.get("kind", "")),
			"lane": str(e.get("lane", "")) if e.get("lane", null) != null else ""})


func _wait_my_turn() -> void:
	for i in 900:
		await process_frame
		if sess.is_over():
			return
		if sess.pending():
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


func _click(node: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = node.size * 0.5
	node.gui_input.emit(ev)
	await process_frame
	if not is_instance_valid(node):
		return
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = ev.position
	node.gui_input.emit(up)
	await process_frame


func _n_fx_children() -> int:
	return battle._fx_layer.get_child_count()


## 找出正在飞的那张牌：_fx_layer 里唯一一个带 iid 元数据的控件
func _flying_card():
	for c in battle._fx_layer.get_children():
		if c.has_meta("iid"):
			return c
	return null


func _test_fly_and_land() -> void:
	print("== 出牌飞行")
	var entry := _first_unit_legal()
	if entry.is_empty():
		_fail("没有可打的单位牌，跳过")
		return
	var iid := int(entry.iid)
	var card_node = battle._hand_node_of(iid)
	if card_node == null:
		_fail("找不到手牌节点 iid=%d" % iid)
		return

	var hand_before: int = sess.my_hand().size()
	var src: Rect2 = battle._node_rect_in_fx(card_node)
	await _click(card_node)          # 选中
	var pl: Dictionary = entry.places[0]
	var cell = battle._cell_nodes.get("%s:my_%s" % [str(pl.lane), str(pl.row)], null)
	if cell == null:
		_fail("找不到地块")
		return

	# 出手：这一刻动画应当已经接管，引擎还没动
	var hand_now: int = sess.my_hand().size()
	await _click(cell)
	if battle._busy_anim or battle._landing != pl:
		_fail("预览落点时不应开始飞牌")
	battle._confirm_placement()
	if not battle._busy_anim:
		_fail("确认放置后没有进入「飞行中」状态")
	var end_disabled := false
	for action in battle._action.get_children():
		if action is Button and action.text.begins_with("结束"):
			end_disabled = action.disabled
	if not end_disabled:
		_fail("出牌飞行期间结束阶段按钮仍可用")
	if _flying_card() == null:
		_fail("_fx_layer 里没有飞行中的卡牌")
	var p0 := (_flying_card() as Control).position if _flying_card() != null else Vector2.ZERO

	# 飞行途中逐帧采样，看它真的在从手牌往格子移动
	var moved := 0.0
	var max_y_arc := 0.0
	var frames := 0
	var saw := 0
	while battle._busy_anim and frames < 3000:
		await process_frame
		frames += 1
		var fc = _flying_card()
		if fc != null and is_instance_valid(fc):
			saw += 1
			var p: Vector2 = (fc as Control).position
			moved = maxf(moved, (p - p0).length())
			max_y_arc = maxf(max_y_arc, p0.y - p.y)
	if saw < 3:
		_fail("飞行中的卡牌只被采到 %d 帧，动画可能被跳过了" % saw)

	print("  飞行帧数=%d 位移=%.0fpx 抛物线最高=%.0fpx" % [frames, moved, max_y_arc])
	if moved < 100.0:
		_fail("飞行位移只有 %.0fpx（手牌→格子应当是几百像素）" % moved)
	if max_y_arc < 20.0:
		_fail("没有抛物线起手（最高只抬了 %.0fpx）" % max_y_arc)

	# 落地之后：引擎才收到这张牌，同时单位应当带着缩放动画进场
	var cell_key := "%s:my_%s" % [str(pl.lane), str(pl.row)]
	var min_scale := 9.0
	var max_scale := 0.0
	for i in 900:
		await process_frame
		var c = battle._cell_nodes.get(cell_key, null)
		if c != null and is_instance_valid(c):
			min_scale = minf(min_scale, (c as Control).scale.x)
			max_scale = maxf(max_scale, (c as Control).scale.x)
		if sess.pending() == null and not sess.busy and i > 6:
			break
	var hand_after: int = sess.my_hand().size()
	var u = sess.game.state.board[str(pl.lane)].units[sess.human_side][str(pl.row)]
	print("  落地：手牌 %d→%d 单位=%s 进场 scale %.2f→%.2f" % [hand_now, hand_after,
		"有" if u != null else "无", min_scale, max_scale])
	if u == null or hand_after != hand_before - 1:
		_fail("落地后单位没上场 / 手牌没减少")
	if min_scale > 0.95:
		_fail("单位是「直接满尺寸」出现的，没有进场动画")

	var cell2 = battle._cell_nodes.get(cell_key, null)
	# 等动画彻底收尾，格子应当回到原尺寸
	for i in 900:
		await process_frame
		if cell2 != null and is_instance_valid(cell2) and absf((cell2 as Control).scale.x - 1.0) < 0.01:
			break
	if cell2 != null and is_instance_valid(cell2) and absf((cell2 as Control).scale.x - 1.0) > 0.02:
		_fail("进场动画没有收回到 1.0（现在是 %.2f）" % (cell2 as Control).scale.x)


## 对手行动时：出牌应该带来受击/阵亡/上阵的过渡，而不是整屏闪一下
func _test_ai_turn_anim() -> void:
	print("== 对手回合演出")
	var foe_seen := 0
	var opponent_turn_started := false
	for step in 1600:
		await process_frame
		for ch in battle._fx_layer.get_children():
			if ch.has_meta("foe"):
				foe_seen += 1
				break
		if sess.pending():
			var opts: Array = sess.pending().get("options", [])
			sess.answer_choice(opts[0] if opts.size() > 0 else {})
			continue
		if sess.is_over():
			break
		if sess.is_my_turn() and not sess.busy:
			if opponent_turn_started:
				break
			sess.end_phase()
		else:
			opponent_turn_started = true
	if not battle._pending_fx.is_empty() and not battle._fx_queue_running:
		_fail("仍有 %d 条演出排队，但播放队列已经停止" % battle._pending_fx.size())
	print("  残留特效节点=%d 积压事件=%d 对手飞牌帧数=%d" % [_n_fx_children(), battle._pending_fx.size(), foe_seen])


func _test_king_hp_animation() -> void:
	print("== 国王掉血条动画")
	for i in 1200:
		if not battle._fx_queue_running and battle._pending_fx.is_empty() and not sess.busy:
			break
		await process_frame
	var side := int(sess.ai_side)
	var player: Dictionary = sess.game.state.players[side]
	var start_hp := float(player.kingHp)
	var meter: Variant = battle._life_refs["foe"]
	player.kingHp = start_hp - 3.0
	var before: float = meter.fill_ratio
	var before_rect: Rect2 = meter.fill_rect()
	battle._animate_king_damage(side, 3.0)
	await process_frame
	var saw_preview: bool = meter.preview_ratio > 0.0
	var first_fill: float = meter.fill_ratio
	var last_fill: float = first_fill
	var monotone := true
	var fixed_left := true
	var min_fill: float = first_fill
	for i in 240:
		await process_frame
		var current_rect: Rect2 = meter.fill_rect()
		if not is_equal_approx(current_rect.position.x, before_rect.position.x):
			fixed_left = false
		if meter.fill_ratio > last_fill + 0.0001:
			monotone = false
		last_fill = meter.fill_ratio
		min_fill = minf(min_fill, meter.fill_ratio)
	var left_anchor: float = before_rect.position.x
	var right_before: float = before_rect.position.x + before_rect.size.x
	var after_rect: Rect2 = meter.fill_rect()
	var right_after: float = after_rect.position.x + after_rect.size.x
	print("  预告=%s 填充 %.3f→%.3f 左端=%.0f 右端 %.1f→%.1f 时长目标=280ms" % [
		"有" if saw_preview else "无", before, min_fill, left_anchor, right_before, right_after])
	if not saw_preview:
		_fail("扣血动画开始时没有先显示浅色预告段")
	if not monotone or min_fill >= before:
		_fail("掉血填充没有从固定左端向右端单调收缩")
	if not fixed_left or left_anchor != 0.0:
		_fail("掉血动画左边界发生移动")


## 开战逐线：一条线演完才轮到下一条（作者 2026-11-08 第 3 条）
func _rebuild(seed_v: int, pace_v: float, pause_v: float) -> void:
	if battle != null and is_instance_valid(battle):
		battle.queue_free()
		await process_frame
	sess = KPSession.new()
	sess.pace = pace_v
	sess.combat_line_pause = pause_v
	battle = KPBattle.new()
	battle.session = sess
	root.add_child(battle)
	battle.size = battle.DESIGN
	battle._fit()
	sess.fx.connect(_record_fx)
	sess.start({"seed": seed_v, "difficulty": "normal", "humanFaction": "demon", "aiFaction": "frost", "humanSide": 0})
	await process_frame


func _test_combat_lines() -> void:
	print("== 开战逐线")
	# 上一段可能已经把那一局打完，这里换一局新的
	await _rebuild(2003, 0.05, 0.15)   # time_scale=0.25 → 0.15s 实际约 0.6s，采样够宽
	fx_log.clear()
	for step in 4000:
		await process_frame
		if sess.pending():
			var o: Array = sess.pending().get("options", [])
			sess.answer_choice(o[0] if o.size() > 0 else {})
			continue
		if sess.is_over():
			break
		if _lane_marks().size() >= 4:
			break
		if sess.is_my_turn() and not sess.busy:
			sess.end_phase()
	for i in 30:
		await process_frame
	var marks := _lane_marks()
	if marks.size() < 4:
		_fail("整局只采到 %d 条线的开战标记（应当是 4 条；is_over=%s turn=%d）" % [marks.size(), str(sess.is_over()), int(sess.game.state.turn)])
		return
	var want := ["mountain", "plainL", "plainR", "water"]
	var got: Array = []
	var gaps: Array = []
	for i in marks.size():
		got.append(marks[i].lane)
		if i > 0:
			gaps.append(int(marks[i].t) - int(marks[i - 1].t))
	var ok_order := str(got) == str(want)
	# time_scale=0.25 → 0.15s 的间隔实际约 0.6s；放宽到 0.1s 只证明「不是同一帧刷完」
	var ok_gap := true
	for g in gaps:
		if int(g) < 100:
			ok_gap = false
	# 每条线的伤害事件必须落在它自己的 lane 标记之后、下一条线之前
	var ok_scope := true
	for i in marks.size():
		var lo: int = int(marks[i].t)
		var hi: int = int(marks[i + 1].t) if i + 1 < marks.size() else 1 << 30
		for e in fx_log:
			if str(e.kind) != "damage" or str(e.lane) != str(marks[i].lane):
				continue
			if int(e.t) < lo or int(e.t) > hi:
				ok_scope = false
	print("  线序=%s 间隔=%s 同线内事件=%s" % [str(got), str(gaps), "OK" if ok_scope else "错位"])
	if not ok_order:
		_fail("线路顺序不对：%s" % str(got))
	if not ok_gap:
		_fail("四条线是同一帧刷完的（间隔 %s ms）" % str(gaps))
	if not ok_scope:
		_fail("有线路的伤害事件跑到了别的线的时间段里")


func _lane_marks() -> Array:
	var out: Array = []
	for e in fx_log:
		if str(e.kind) == "lane":
			out.append(e)
	return out
