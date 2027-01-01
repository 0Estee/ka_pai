## 二级页面自检：设置 / 回放 / 联机 + 对局回放态
##
## 检查什么：
##   设置页 —— 点药丸真的落盘（user://settings.cfg）、重开能读回、恢复默认好用；
##   回放   —— 打完一局存一份，列表能列出来，重放同一份得到同一结果（胜者/回合/出牌数）；
##   联机   —— 页面能把本机地址亮出来，端口/按钮齐全，返回能关页；
##   对局回放态 —— KPBattle 在 replay_mode 下阶段栏标明回放，且不接受出牌输入。
##
## 用法：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path godot --script res://tests/ui_pages.gd
extends SceneTree

const SET := preload("res://scripts/ui/kp_settings.gd")
const REPLAY := preload("res://scripts/ui/kp_replay.gd")
const PAGE_SET := preload("res://scripts/ui/kp_settings_page.gd")
const PAGE_REPLAY := preload("res://scripts/ui/kp_replay_page.gd")
const PAGE_ONLINE := preload("res://scripts/ui/kp_online_page.gd")
const KPSession := preload("res://scripts/ui/kp_session.gd")
const KPBattle := preload("res://scripts/ui/kp_battle.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")
const UI := preload("res://scripts/ui/kp_ui.gd")

var problems: Array = []
var checks := 0


func _initialize() -> void:
	await process_frame
	await _check_settings()
	await _check_online()
	await _check_replay()
	if problems.is_empty():
		print("[ui_pages] checks=%d problems=0" % checks)
		quit(0)
	else:
		for p in problems:
			print("  PROBLEM %s" % p)
		print("[ui_pages] checks=%d problems=%d" % [checks, problems.size()])
		quit(1)


func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		problems.append(msg)


# ── 设置页 ───────────────────────────────────────────────────────────────────

func _check_settings() -> void:
	print("== 设置页")
	SET.reset()
	# 模拟从旧版本升级，保留其他设置，忽略已移除的选项。
	var old := ConfigFile.new()
	old.set_value(SET.SECTION, "fx_level", 2)
	old.set_value(SET.SECTION, SET.DECK_SIZE, 60)
	_expect(old.save(SET.PATH) == OK, "旧版设置写入失败")
	SET._loaded = false
	_expect(SET.deck_size() == 60 and not SET._data.has("fx_level"), "旧版设置迁移异常")
	var page = PAGE_SET.new()
	page.anim = 0.0
	root.add_child(page)
	page.size = page.DESIGN
	page._fit()
	await process_frame

	_expect(not _collect_text(page).contains("光球特效"), "设置页不应再显示光球特效")
	_expect(page._pills_anim.size() == 3, "动画速度应有 3 档，实得 %d" % page._pills_anim.size())
	_expect(page._pills_pace.size() == 3, "AI 停顿应有 3 档，实得 %d" % page._pills_pace.size())
	_expect(page._pills_diff.size() == DATA.difficulties().size(), "难度药丸数应等于难度数")
	_expect(page._pills_deck.size() == 3, "牌库应有 3 档")
	_expect(_collect_text(page).contains("单机牌库张数") and _collect_text(page).contains("房间对战固定 40 张"),
		"设置页应说明牌库选择只影响单机，房间牌库固定 40 张")

	# 点「动画速度 = 快」
	await _click(page._pills_anim[2])
	_expect(page._pills_anim[2].get_meta("slider") == page._pills_anim[1].get_meta("slider") and page._pills_anim[2].get_child(0).get_theme_color("font_color") == page.R.CREAM, "仅选中项使用共享红底和高亮字体")
	_expect(SET.anim_speed() == 2, "动画速度应 2，实得 %d" % SET.anim_speed())
	_expect(absf(page.anim - 0.7) < 0.001, "页面 anim 应变成 0.7，实得 %.2f" % page.anim)

	# 点「AI 停顿 = 无」
	await _click(page._pills_pace[0])
	_expect(SET.get_int(SET.AI_PACE) == 0, "AI 停顿应 0，实得 %d" % SET.get_int(SET.AI_PACE))

	# 点「难度 = 第三档之前找 hard」
	var dk := ""
	var ds: Array = DATA.difficulties()
	for i in ds.size():
		if str(ds[i].key) == "hard":
			dk = "hard"
			await _click(page._pills_diff[i])
	_expect(dk == "hard", "难度表里应有 hard")
	_expect(SET.difficulty() == "hard", "难度应落成 hard，实得 %s" % SET.difficulty())

	# 点「牌库 = 100」
	await _click(page._pills_deck[2])
	_expect(SET.deck_size() == 100, "牌库应 100，实得 %d" % SET.deck_size())

	# 落盘了没有：磁盘文件真的存在且写了值
	var cfg_path := ProjectSettings.globalize_path(SET.PATH)
	var f := FileAccess.open(SET.PATH, FileAccess.READ)
	_expect(f != null, "设置文件没写出来：%s" % cfg_path)
	var txt := "" if f == null else f.get_as_text()
	if f != null:
		f.close()
	_expect(not txt.contains("fx_level="), "不应再保存旧特效档位")
	_expect(txt.contains("difficulty=\"hard\""), "文件里应有 difficulty=hard")

	# 假装重开应用：清掉内存缓存，从磁盘读回
	SET._loaded = false
	SET._data = {}
	_expect(SET.difficulty() == "hard", "重读后难度应 hard，实得 %s" % SET.difficulty())
	_expect(SET.deck_size() == 100, "重读后牌库应 100，实得 %d" % SET.deck_size())

	# 恢复默认
	page._on_reset()
	_expect(SET.difficulty() == "normal", "恢复默认后难度应 normal，实得 %s" % SET.difficulty())
	_expect(SET.anim_speed() == 1, "恢复默认后动画应 1")
	_expect(SET.deck_size() == 80, "恢复默认后牌库应 80")
	var closed := [0]
	page.close_requested.connect(func(): closed[0] += 1)
	var back = _find_back(page)
	if back != null:
		await _click(back)
	_expect(closed[0] == 1, "设置页点返回应发 close_requested")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	page._unhandled_key_input(escape)
	_expect(closed[0] == 2, "设置页 Escape 应发 close_requested")
	print("  设置页 OK：药丸 %d 个 · 落盘 %s" % [page._pills_anim.size() + page._pills_pace.size() + page._pills_diff.size() + page._pills_deck.size(), cfg_path])

	page.queue_free()
	await process_frame


# ── 联机页 ───────────────────────────────────────────────────────────────────

func _check_online() -> void:
	print("== 联机页")
	var page = PAGE_ONLINE.new()
	page.anim = 0.0
	root.add_child(page)
	page.size = page.DESIGN
	page._fit()
	await process_frame

	_expect(page._nick_edit != null, "联机页应有昵称输入框")
	_expect(page._srv_edit != null and str(page._srv_edit.text) != "", "服务器地址不能是空的")
	_expect(page._code_edit != null and page._code_edit.max_length == 12, "联机页应有房号输入框")
	_expect(str(page.crumb_text) != "", "联机页应有副标题")
	page._view = "lobby"
	page._code = "ABCDEF"
	page._rebuild()
	await process_frame
	_expect(_collect_text(page).contains("双方使用基础卡牌属性") and _collect_text(page).contains("房间牌库固定 40 张"),
		"开局前的房间页应展示基础属性与 40 张牌库规则")

	# 返回按钮能关页
	var closed := [0]
	page.close_requested.connect(func(): closed[0] += 1)
	var back = _find_back(page)
	if back != null:
		await _click(back)
	_expect(closed[0] == 1, "点返回应发 1 次 close_requested，实得 %d" % closed[0])
	print("  联机页 OK：服务器和房号输入已检查，房间规则说明已检查")

	page.queue_free()
	await process_frame


func _find_back(page):
	return page._back


# ── 回放：录制 → 落盘 → 列表 → 重放同结果 ─────────────────────────────────────

func _check_replay() -> void:
	print("== 回放")
	# 旧记录仅保存种子。以下牌序取自扩池前的 126 张公共卡。
	var old = KPSession.new()
	await old.start_replay({"seed": 2002, "pace": 0.0, "actions": []})
	_expect(old.make_record().deck.slice(0, 8) == ["U26", "U37", "U280", "U02", "U31", "U142", "U390", "U384"], "旧回放牌序漂移")
	var before := REPLAY.count()

	var sess = KPSession.new()
	sess.pace = 0.0
	var cfg := {
		"seed": 3001,
		"difficulty": "normal",
		"humanFaction": "sword",
		"aiFaction": "frost",
		"deckSize": 60,
		"humanSide": 0,
	}
	await sess.start(cfg)
	var played := await _drive(sess)
	_expect(sess.is_over(), "直播那一局应走到终局")
	_expect(not sess.record.is_empty(), "应记下动作序列，实得 %d 条" % sess.record.size())
	var live: Dictionary = sess.game.state
	var live_winner = live.get("winner", null)
	var rec: Dictionary = sess.make_record()
	_expect(rec.get("deck", []) == DATA.build_deck(60, 3001), "回放未保存开局牌序")
	_expect(int(rec.get("seed", 0)) == 3001, "记录里的种子应 3001")
	_expect(rec.get("actions", []).size() == sess.record.size(), "记录动作数应与录制数一致")
	_expect(rec.get("result", {}).get("winner", null) != null or live_winner == null, "记录里应带结果")

	var path := REPLAY.save(rec)
	_expect(path != "", "回放没写进 user://replays")
	_expect(REPLAY.count() == before + 1, "落盘后回放数应 +1（%d → %d）" % [before, REPLAY.count()])
	var all: Array = REPLAY.list()
	_expect(all.size() > 0, "列表应为空")
	var head := ""
	var det := ""
	if all.size() > 0:
		_expect(int(all[0].rec.get("seed", 0)) == 3001, "最新一份应是刚才那局，实得种子 %d" % int(all[0].rec.get("seed", 0)))
		_expect(all[0].rec.get("deck") == rec.deck, "回放落盘后牌序变化")
		head = REPLAY.headline(all[0].rec)
		det = REPLAY.detail(all[0].rec)
		_expect(head.contains("种子 3001"), "摘要应写明种子：%s" % head)
		_expect(det.contains("我方"), "详情应写明阵营：%s" % det)

	# 回放页能列出来
	var page = PAGE_REPLAY.new()
	page.anim = 0.0
	root.add_child(page)
	page.size = page.DESIGN
	page._fit()
	await process_frame
	_expect(page.row_count() >= 1, "回放页应至少列出 1 行，实得 %d" % page.row_count())
	page.queue_free()
	await process_frame

	# 重放：同种子同动作 ⇒ 同结果（节奏归零，验的是结果不是演出时长）
	var sess2 = KPSession.new()
	sess2.combat_line_pause = 0.0
	rec["pace"] = 0.0
	sess2.start_replay(rec)
	var frames := 0
	while not sess2.is_over() and frames < 6000:
		frames += 1
		await process_frame
	_expect(sess2.is_over(), "重放应走到终局（跑了 %d 帧，阶段 %s）" % [frames, str(sess2.game.state.get("phase", "?"))])
	_expect(sess2.replay_mode, "重放会话应标 replay_mode")
	_expect(sess2.record.is_empty(), "重放不该再录一遍，实得 %d 条" % sess2.record.size())
	var st2: Dictionary = sess2.game.state
	_expect(st2.get("winner", null) == live_winner, "重放胜者应与直播一致（直播 %s / 重放 %s）" % [str(live_winner), str(st2.get("winner", null))])
	_expect(str(st2.get("winReason", "")) == str(live.get("winReason", "")), "重放胜因应一致")
	_expect(int(st2.get("turn", 0)) == int(live.get("turn", 0)), "重放回合应一致（%d / %d）" % [int(st2.get("turn", 0)), int(live.get("turn", 0))])
	_expect(int(st2.get("cardsPlayed", 0)) == int(live.get("cardsPlayed", 0)), "重放出牌数应一致")

	# 对局屏在回放态：阶段栏标明回放，出牌按钮换成「退出回放」，点手牌不出牌。
	# 这里用一局「活着但标了 replay_mode」的棋来量（真回放会自己往前跑，
	# 拿它量「点牌没推进」会跟回放本身的长势混在一起）。
	var sess3 = KPSession.new()
	sess3.combat_line_pause = 0.0
	sess3.pace = 0.0
	var battle = KPBattle.new()
	battle.session = sess3
	battle.anim = 0.0
	root.add_child(battle)
	await process_frame
	sess3.replay_mode = true
	sess3.record = rec.get("actions", []).duplicate(true)
	sess3.start({
		"seed": int(rec.get("seed", 0)),
		"difficulty": str(rec.get("difficulty", "normal")),
		"humanFaction": str(rec.get("humanFaction", "")),
		"aiFaction": str(rec.get("aiFaction", "")),
		"deckSize": int(rec.get("deckSize", 80)),
		"humanSide": int(rec.get("humanSide", 0)),
		"pace": 0.0,
	})
	for i in 6:
		await process_frame
	var my_bar = battle._life_refs["me"]
	var foe_bar = battle._life_refs["foe"]
	_expect(my_bar != null and foe_bar != null, "我方与对手血量条都应存在")
	_expect(my_bar.size.x >= 150.0 and foe_bar.size.x >= 150.0 and my_bar.size.y >= 14.0 and my_bar.size.y <= 20.0,
		"HP meter dimensions should be at least 150x14")
	_expect(my_bar.track_style is StyleBoxFlat and my_bar.fill_style is StyleBoxFlat,
		"血条应使用 StyleBoxFlat 样式")
	_expect(my_bar.track_style.corner_radius_top_left == 6 and my_bar.track_style.border_width_left == 1 and my_bar.fill_style.corner_radius_top_left == 6 and my_bar.track_style.border_color.r > 0.4,
		"HP meter should have a gold border and rounded corners")
	_expect(int(battle._life_refs["me_label"].get_theme_constant("outline_size")) == 2,
		"血条文字应有 2px 深色描边")
	my_bar.preview_ratio = 0.1
	_expect(is_equal_approx(my_bar.preview_rect().size.y, my_bar.size.y), "浅色预告段应与血条填充同高并紧贴填充右端")
	my_bar.preview_ratio = 0.0
	var hud_state: Dictionary = sess3.game.state
	var my_hp: float = float(hud_state.players[sess3.human_side].kingHp)
	var foe_hp: float = float(hud_state.players[sess3.ai_side].kingHp)
	_expect(battle._life_refs["me_label"].text == "%s / %s" % [UI.num(my_hp), UI.num(hud_state.players[sess3.human_side].kingMaxHp)], "我方血条文字应显示 kingHp / kingMaxHp")
	_expect(battle._life_refs["foe_label"].text == "%s / %s" % [UI.num(foe_hp), UI.num(hud_state.players[sess3.ai_side].kingMaxHp)], "对手血条文字应显示 kingHp / kingMaxHp")
	var info_text: String = battle._life_refs["details"].text
	var player: Dictionary = hud_state.players[sess3.human_side]
	_expect(info_text == "%s / %s" % [UI.num(player.mana), UI.num(player.manaCap)], "应显示可用费用和上限")
	var info_rect: Rect2 = battle._life_refs.details.get_global_rect()
	_expect(battle._life_strip.get_global_rect().encloses(info_rect) and not info_rect.intersects(battle._board.get_global_rect()), "费用应在战场下方")
	_expect(absf(my_bar.size.x - foe_bar.size.x) <= 2.0, "双方血条宽度差应不超过 2px")
	for side in ["me", "foe"]:
		var block: Dictionary = battle._top_refs[side]
		_expect(block.name.text.contains("先手") or block.name.text.contains("后手"), "头像旁应显示先后手")
		_expect(block.bits.text.contains("手牌"), "双方角色旁应有手牌数")
		_expect(block.meter.position.x >= block.avatar.get_rect().end.x - 1, "血条应在头像右侧")
	_expect(battle._r_top.size.y <= 130.0, "顶部整块高度应不超过 130px")
	var old_fill: float = my_bar.fill_ratio
	hud_state.players[sess3.human_side].kingHp = my_hp * 0.5
	battle._refresh()
	_expect(my_bar.fill_ratio < old_fill, "血量比例变化时血条填充长度应随之变短")
	hud_state.players[sess3.human_side].kingHp = my_hp
	battle._refresh()
	_expect(battle._top_refs.phase.text == "第 %d 回合" % hud_state.turn, "回合数错误")
	_expect(battle._top_refs.counts.text == str(hud_state.deck.size()), "共享牌堆数错误")
	_expect(battle._life_strip.get_rect().end.y <= battle._r_hand.position.y, "信息栏不得遮挡手牌")
	hud_state.players[sess3.human_side].kingHp = my_hp - 3
	hud_state.players[sess3.ai_side].kingHp = foe_hp - 2
	battle._refresh()
	_expect(battle._life_refs["me_label"].text == "%s / %s" % [UI.num(hud_state.players[sess3.human_side].kingHp), UI.num(hud_state.players[sess3.human_side].kingMaxHp)], "我方受伤后血条文字应实时更新")
	_expect(battle._life_refs["foe_label"].text == "%s / %s" % [UI.num(hud_state.players[sess3.ai_side].kingHp), UI.num(hud_state.players[sess3.ai_side].kingMaxHp)], "对手受伤后血条文字应实时更新")
	_expect(battle._replay(), "KPBattle 应认出这是回放")
	var banner_text: String = battle._top_refs.turn.text
	_expect(banner_text.contains("回放"), "回放态阶段栏应标明回放，实得「%s」" % banner_text)
	var action_text := _collect_text(battle._action)
	_expect(action_text.contains("退出回放"), "回放态行动区应有「退出回放」，实得「%s」" % action_text)
	_expect(not action_text.contains("献祭") and not action_text.contains("炼药"), "回放行动区不应显示阵营专属按钮")
	var hand_iid := -1
	var hand: Array = sess3.my_hand()
	if hand.size() > 0:
		hand_iid = int(hand[0].iid)
	var n_before: int = int(sess3.game.state.log.size())
	if hand_iid >= 0:
		battle._on_card_click(hand_iid)
		await process_frame
	_expect(int(sess3.game.state.log.size()) == n_before, "回放态点手牌不该推进引擎")
	battle.queue_free()
	await process_frame

	# 带界面的真回放也要走到终局
	var sess4 = KPSession.new()
	sess4.combat_line_pause = 0.0
	var battle4 = KPBattle.new()
	battle4.session = sess4
	battle4.anim = 0.0
	root.add_child(battle4)
	await process_frame
	var frames4 := 0
	sess4.start_replay(rec)
	while not sess4.is_over() and frames4 < 9000:
		frames4 += 1
		await process_frame
	_expect(sess4.is_over(), "带界面的重放也应走到终局（跑了 %d 帧，阶段 %s）" % [frames4, str(sess4.game.state.get("phase", "?"))])
	battle = battle4
	await process_frame
	print("  回放 OK：直播 %d 手 · 重放 %d 手 · 摘要「%s」" % [played, rec.get("actions", []).size(), head])

	REPLAY.remove(path)
	await process_frame


## 直播一局：轮到自己就出一张能出的牌，没牌可出就结束阶段，挂起就选第一个
func _drive(sess) -> int:
	var steps := 0
	var plays := 0
	var idle := 0
	while not sess.is_over() and steps < 4000:
		steps += 1
		await process_frame
		if sess.game == null:
			continue
		var pending = sess.pending()
		if pending != null:
			idle = 0
			var opts: Array = pending.get("options", [])
			sess.answer_choice(opts[0] if opts.size() > 0 else {})
			continue
		if sess.busy:
			idle = 0
			continue
		if not sess.is_my_turn():
			idle += 1
			if idle > 800:
				break
			await create_timer(0.004).timeout
			continue
		idle = 0
		var legal: Array = sess.legal_plays()
		if legal.is_empty():
			sess.end_phase()
			continue
		var pick: Dictionary = legal[plays % legal.size()]
		var opts2: Dictionary = {}
		var places: Array = pick.get("places", [])
		if places.size() > 0 and places[0] != null:
			opts2 = {"lane": places[0].lane, "row": places[0].row}
		sess.play_card(int(pick.iid), opts2)
		plays += 1
	return plays


func _collect_text(node) -> String:
	if node == null or not is_instance_valid(node):
		return ""
	var out := ""
	if node is Label or node is Button:
		out += str(node.text) + " "
	for c in node.get_children():
		out += _collect_text(c)
	return out


func _has_exact_label(node: Node, text: String) -> bool:
	if node is Label and node.text == text:
		return true
	for child in node.get_children():
		if _has_exact_label(child, text):
			return true
	return false


## 真点：走控件自己的 gui_input
func _click(node) -> void:
	if node == null or not is_instance_valid(node):
		problems.append("点了个空控件")
		return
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
