## 界面截图：把首页与对局屏真的画出来存成 png（窗口模式 + 离屏 720×1280 视口）
##
## --headless 是 dummy 渲染，截不到画面；必须开窗口跑：
##   Godot_v4.7.2-stable_win64_console.exe --path godot --resolution 720x1280 \
##     --script res://tests/ui_shots.gd -- --out E:/ka_pai/shots
## 画面画在一个 720×1280 的 SubViewport 里，所以截图尺寸永远等于设计稿，不受窗口大小影响。
extends SceneTree

const KPHome := preload("res://scripts/ui/kp_home.gd")
const KPBattle := preload("res://scripts/ui/kp_battle.gd")
const KPSession := preload("res://scripts/ui/kp_session.gd")
const PAGE_SET := preload("res://scripts/ui/kp_settings_page.gd")
const PAGE_REPLAY := preload("res://scripts/ui/kp_replay_page.gd")
const PAGE_ONLINE := preload("res://scripts/ui/kp_online_page.gd")
const PAGE_TODO := preload("res://scripts/ui/kp_todo_page.gd")
const PAGE_FORGE := preload("res://scripts/ui/kp_forge_page.gd")
const PAGE_LOGIN := preload("res://scripts/ui/kp_login_page.gd")
const CLOUD := preload("res://scripts/ui/kp_cloud.gd")
const KPProfile := preload("res://scripts/ui/kp_profile.gd")
const KPData := preload("res://scripts/ui/kp_data.gd")
const REPLAY := preload("res://scripts/ui/kp_replay.gd")

var out_dir := "user://"
var only_home := false
var only_pages := false
var only_alchemy := false
var only_battle_shots := false
var vp: SubViewport
var battle = null
var session = null


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			out_dir = args[i + 1]
		if args[i] == "--only-home":
			only_home = true
		if args[i] == "--only-pages":
			only_pages = true
		if args[i] == "--only-alchemy":
			only_alchemy = true
		if args[i] == "--only-battle-shots":
			only_battle_shots = true
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _run() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(720, 1280)
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	await process_frame

	if only_battle_shots:
		await _open_battle()
		var mid_ok := await _mid_shot()
		var arc_ok := await _hand_arc_shot()
		battle.queue_free()
		print("[shots] 对局截图输出目录 %s" % out_dir)
		quit(0 if mid_ok and arc_ok else 1)
		return

	if only_alchemy:
		await _alchemy_battle_shot()
		battle.queue_free()
		print("[shots] 完成（只截炼药对局），输出目录 %s" % out_dir)
		quit(0)
		return

	if only_pages:
		await _shot_pages()
		print("[shots] 完成（只截三页），输出目录 %s" % out_dir)
		quit(0)
		return
	await _shot_home()
	if only_home:
		print("[shots] 完成（只截首页），输出目录 %s" % out_dir)
		quit(0)
		return
	await _open_battle(true)
	battle._opening_hand_done = false
	battle._animate_opening_hand()
	for i in 5:
		await process_frame
	await _shot("refactor-godot-hand-flyin-a", 0)
	for i in 6:
		await process_frame
	await _shot("refactor-godot-hand-flyin-b", 0)
	for i in 7:
		await process_frame
	await _shot("refactor-godot-hand-flyin-c", 0)
	while battle._hand_flying:
		await process_frame
	await _shot("refactor-godot-hand-flyin")
	await _shot("refactor-godot-battle")
	await _shot("refactor-godot-battle-demon")
	battle.queue_free()
	await process_frame
	await _alchemy_battle_shot()
	battle.queue_free()
	await process_frame
	await _open_battle()
	await _fly_shot()
	await _mid_shot()
	await _hand_arc_shot()
	var hp_side := int(session.ai_side)
	var hp_player: Dictionary = session.game.state.players[hp_side]
	var hp_meter = battle._life_refs["foe"]
	var hp_before: float = hp_meter.fill_ratio
	var hp_after := maxf(0.0, hp_before - 4.0 / maxf(1.0, float(hp_player.get("kingMaxHp", 1))))
	battle._show_hp_preview(hp_side, 4.0)
	await _shot("refactor-godot-hp-preview-a")
	hp_meter.preview_ratio = 0.0
	hp_meter.fill_ratio = lerpf(hp_before, hp_after, 0.56)
	hp_meter.queue_redraw()
	await _shot("refactor-godot-hp-preview-b")
	hp_meter.fill_ratio = hp_after
	hp_meter.queue_redraw()
	await _shot("refactor-godot-hp-preview-c")
	await _shot("refactor-godot-hp-preview")
	await _select_first_card()
	await _shot("refactor-godot-battle-select")
	await _fake_choice()
	await _shot("refactor-godot-choice")
	await _answer_fake()
	await _open_detail()
	await _shot("refactor-godot-card-detail")
	await _close_detail()
	await _drive_to_end()
	await _shot("refactor-godot-result")
	await _shot_pages()
	print("[shots] 完成，输出目录 %s" % out_dir)
	quit(0)


func _shot(name: String, settle_frames: int = 4) -> bool:
	for i in settle_frames:
		await process_frame
	var img: Image = vp.get_texture().get_image()
	if img == null:
		print("!! %s 截不到图" % name)
		return false
	var path := out_dir.path_join(name + ".png")
	var err := img.save_png(path)
	print("shot %s → %s (%s) %dx%d" % [name, path, "ok" if err == OK else str(err), img.get_width(), img.get_height()])
	return err == OK


func _shot_home() -> void:
	var home := KPHome.new()
	vp.add_child(home)
	home.start_requested.connect(func(_cfg): pass)
	await _home_settle(home)
	await _shot("refactor-godot-home")

	await _click(_home_find(home, "level", "setup"))
	await _home_settle(home)
	await _shot("refactor-godot-home-setup")
	await _click(_home_find(home, "pick_faction", "sword"))
	await _click(_home_find(home, "pick_difficulty", "hard"))
	await _shot("refactor-godot-home-selected")
	home._back()

	# 「更多」二级环（回放 / 联机 / 强化 / 登录 / 靶场 / 观战）
	await _home_settle(home)
	var more = _home_find(home, "level", "more")
	if more != null:
		_click(more)
		for i in 500:
			await process_frame
			if home._level == "more" and home._ready_level and not home._busy:
				break
		await _shot("refactor-godot-home-more")

	vp.remove_child(home)
	home.queue_free()


func _home_settle(home) -> void:
	for i in 400:
		await process_frame
		if home._ready_level and not home._busy:
			break
	for i in 24:
		await process_frame


func _home_find(home, action: String, payload: String):
	for it in home._items:
		if it == null or not is_instance_valid(it):
			continue
		if str(it.action) == action and str(it.payload) == payload:
			return it
	return null


func _open_battle(with_hand_flyin: bool = false) -> void:
	session = KPSession.new()
	session.pace = 0.02
	battle = KPBattle.new()
	battle.session = session
	battle.anim = 1.0 if with_hand_flyin else 0.0
	battle.back_to_home.connect(func(): pass)
	battle.restart_requested.connect(func(): pass)
	vp.add_child(battle)
	session.start({
		"seed": 2001,
		"difficulty": "normal",
		"humanFaction": "demon",
		"aiFaction": "frost",
		"humanSide": 0,
	})
	for i in 900:
		await process_frame
		if session.is_my_turn():
			break
	if with_hand_flyin:
		return
	for attempt in 8:
		if battle._has_my_unit() or session.is_over():
			break
		var unit_play: Dictionary = _first_unit_play()
		if unit_play.is_empty():
			session.end_phase()
			for i in 500:
				await process_frame
				if session.is_my_turn() or session.is_over():
					break
			continue
		var places: Array = unit_play.get("places", [])
		if places.is_empty() or places[0] == null:
			continue
		var place: Dictionary = places[0]
		await session.play_card(int(unit_play.iid), {"lane": place.lane, "row": place.row})
		for i in 900:
			await process_frame
			if session.is_my_turn() or session.is_over():
				break


func _first_unit_play() -> Dictionary:
	for iid in battle._legal:
		var entry: Dictionary = battle._legal[iid]
		var places: Array = entry.get("places", [])
		if places.size() > 0 and places[0] != null:
			return entry
	return {}


func _alchemy_battle_shot() -> void:
	session = KPSession.new()
	session.pace = 0.0
	battle = KPBattle.new()
	battle.session = session
	battle.anim = 0.0
	battle.back_to_home.connect(func(): pass)
	battle.restart_requested.connect(func(): pass)
	vp.add_child(battle)
	session.start({"seed": 7001, "difficulty": "normal", "humanFaction": "alchemy", "aiFaction": "frost", "humanSide": 0})
	for i in 900:
		await process_frame
		if session.is_my_turn():
			break
	var raw_ids: Array[String] = []
	for card_id in KPData.lib():
		if bool(KPData.card(card_id).get("rawMaterial", false)):
			raw_ids.append(str(card_id))
		if raw_ids.size() == 2:
			break
	var p: Dictionary = session.game.state.players[session.human_side]
	session.game.state.turn = 3
	p.manaCap = 3.0
	p.mana = 3.0
	for i in raw_ids.size():
		p.hand.append({"iid": 99000 + i, "cardId": raw_ids[i]})
	battle._refresh()
	battle._brew_mode = true
	battle._brew_selected.clear()
	battle._brew_selected.append(99000)
	battle._brew_selected.append(99001)
	battle._refresh()
	await _shot("refactor-godot-battle-alchemy")


func _first_legal() -> Dictionary:
	for iid in battle._legal.keys():
		return battle._legal[iid]
	return {}


func _hand_node_for(iid: int):
	var hand: Array = session.my_hand()
	for i in hand.size():
		if int(hand[i].iid) == iid and i < battle._hand_row.get_child_count():
			return battle._hand_row.get_child(i)
	return null


func _click(node: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = node.size * 0.5
	node.gui_input.emit(ev)
	await process_frame
	if is_instance_valid(node):
		ev.pressed = false
		node.gui_input.emit(ev)


func _select_first_card() -> void:
	var entry := _first_legal()
	if entry.is_empty():
		return
	var node = _hand_node_for(int(entry.iid))
	if node != null:
		await _click(node)


func _fake_choice() -> void:
	session.game.take_choice({
		"type": "chooseOption",
		"side": session.human_side,
		"prompt": "「铁匠」的进场效果：选择一项",
		"options": [
			{"index": 0, "label": "抽一张牌"},
			{"index": 1, "label": "全体友方 +1 攻击"},
			{"index": 2, "label": "对敌方国王造成 2 点伤害"},
		],
	})
	for i in 200:
		await process_frame
		if session.pending() != null:
			break


func _answer_fake() -> void:
	if session.pending() != null:
		session.answer_choice({"index": 0})
	for i in 10:
		await process_frame


func _open_detail() -> void:
	var entry := _first_legal()
	if entry.is_empty():
		return
	battle._open_detail_card(str(entry.cardId))
	await process_frame


func _close_detail() -> void:
	battle._close_detail()
	await process_frame


func _drive_to_end() -> void:
	session.pace = 0.0
	var plays := 0
	for step in 4000:
		await process_frame
		if session.is_over():
			break
		var pending = session.pending()
		if pending != null:
			var opts: Array = pending.get("options", [])
			session.answer_choice(opts[0] if opts.size() > 0 else {})
			continue
		if session.busy or not session.is_my_turn():
			continue
		var legal: Array = session.legal_plays()
		if legal.is_empty():
			session.end_phase()
			continue
		var pick: Dictionary = legal[plays % legal.size()]
		var opts2: Dictionary = {}
		var places: Array = pick.get("places", [])
		if places.size() > 0 and places[0] != null:
			opts2 = {"lane": places[0].lane, "row": places[0].row}
		session.play_card(int(pick.iid), opts2)
		plays += 1
	for i in 6:
		await process_frame


## 出牌飞到一半的那一帧（本轮回合动画的主角）
func _fly_shot() -> void:
	var entry := _first_legal()
	if entry.is_empty():
		return
	var places: Array = entry.get("places", [])
	if places.is_empty() or places[0] == null:
		return
	var node = _hand_node_for(int(entry.iid))
	if node == null:
		return
	battle.anim = 1.0
	await _click(node)
	await process_frame
	var lane := str(places[0].lane)
	var row := str(places[0].row)
	var half := "my_front" if row == "front" else "my_back"
	var cell = battle._cell_nodes.get("%s:%s" % [lane, half], null)
	if cell != null and is_instance_valid(cell):
		await _click(cell)
		battle._confirm_placement()
	for i in 10:
		await process_frame
	await _shot("refactor-godot-battle-flight")
	for i in 300:
		await process_frame
		if not battle._busy_anim:
			break
	for i in 40:
		await process_frame
	battle.anim = 0.0



## 中局：双方都有单位时拍一张，用来核对战场格、陷阱槽与血条是不是真的画出来
func _mid_shot() -> bool:
	session.pace = 0.0
	battle.anim = 0.0
	session.combat_line_pause = 0.0
	for step in 3000:
		await process_frame
		if session.is_over():
			break
		if session.pending() != null:
			var opts: Array = session.pending().get("options", [])
			session.answer_choice(opts[0] if opts.size() > 0 else {})
			continue
		if session.busy or not session.is_my_turn():
			continue
		var turn: int = session.game.state.turn
		var my_units := 0
		var foe_units := 0
		for unit in session.game.all_units():
			if int(unit.side) == session.human_side:
				my_units += 1
			else:
				foe_units += 1
		var hand: Array = session.my_hand()
		if turn >= 5 and hand.size() >= 6 and my_units > 0 and foe_units > 0:
			battle._hand_scroll.scroll_horizontal = 0
			await create_timer(1.1).timeout
			print("[shots] 中局回合=%d 手牌=%d 双方单位=%d / %d 滚动=0" % [turn, hand.size(), my_units, foe_units])
			var saved := await _shot("refactor-godot-battle-mid")
			session.pace = 0.02
			return saved
		# 手牌少时让回合自然补牌。场上已有单位时给对方机会部署。
		var pick := _pick_unit_play(session.legal_plays()) if my_units == 0 or hand.size() >= 7 else {}
		if pick.is_empty():
			session.end_phase()
			continue
		var place: Dictionary = pick.places[0]
		session.play_card(int(pick.iid), {"lane": place.lane, "row": place.row})
	session.pace = 0.02
	push_error("没有走到双方都有单位且手牌至少六张的中局")
	return false


func _hand_arc_shot() -> bool:
	var player: Dictionary = session.game.state.players[session.human_side]
	var sample := player.duplicate()
	sample.hand = player.hand.slice(0, 9)
	var deck: Array = session.game.state.deck
	for i in mini(9 - sample.hand.size(), deck.size()):
		sample.hand.append({"iid": 90000 + i, "cardId": deck[i]})
	if sample.hand.size() != 9:
		push_error("弧形截图需要 9 张牌")
		return false
	# 只替换截图用的手牌和计数，不改对局状态。
	battle._build_hand(sample)
	battle._update_side_block(battle._top_refs["me"], sample, true)
	await process_frame
	var bar: HScrollBar = battle._hand_scroll.get_h_scroll_bar()
	bar.value = (bar.max_value - bar.page) * 0.5
	await process_frame
	var centered := bar.value > 0.0 and is_equal_approx(bar.value * 2.0, bar.max_value - bar.page)
	var saved := false
	if centered:
		print("[shots] 弧形手牌=%d 滚动=%.0f / %.0f" % [sample.hand.size(), bar.value, bar.max_value - bar.page])
		saved = await _shot("refactor-godot-hand-arc")
	bar.value = 0.0
	battle._refresh()
	return saved


func _pick_unit_play(legal: Array) -> Dictionary:
	for pick in legal:
		var places: Array = pick.get("places", [])
		if places.size() > 0 and places[0] != null:
			return pick
	return {}

## 设置 / 回放 / 联机三页（跟首页同一套光球语言）
func _shot_pages() -> void:
	# 回放页要有一条记录才看得出长什么样，先塞一份假的，拍完删掉
	var fake := {
		"version": 1,
		"savedAt": 1762490000,
		"seed": 2077,
		"difficulty": "hard",
		"humanFaction": "sword",
		"aiFaction": "frost",
		"deckSize": 80,
		"humanSide": 0,
		"actions": [],
		"result": {"winner": 0, "winReason": "后手国王被击破", "turns": 8,
			"cardsPlayed": 14, "kingHp": [20, -2]},
	}
	var fake2: Dictionary = fake.duplicate(true)
	fake2["seed"] = 1005
	fake2["difficulty"] = "normal"
	fake2["humanFaction"] = "alchemy"
	fake2["aiFaction"] = "inferno"
	fake2["result"] = {"winner": 1, "winReason": "先手国王被击破", "turns": 12,
		"cardsPlayed": 21, "kingHp": [-4, 11]}
	var p1 := REPLAY.save(fake)
	var p2 := REPLAY.save(fake2)

	await _page_shot(PAGE_SET.new(), "refactor-godot-page-settings")
	# 强化工坊（作者 m01990 第 18 条）：截之前先给几张牌上强化，否则列表全是 +0 看不出样子
	var prof_backup := KPProfile.path
	KPProfile.path = "user://shot_forge_profile.json"
	var prof := KPProfile.default_profile()
	prof["gold"] = 268.0
	prof["dust"] = 74.0
	prof["perf"] = 640.0
	prof["games"] = 12
	prof["wins"] = 8
	prof["losses"] = 4
	var lib_forge := KPData.lib()
	var recs := {"U01": 9, "U04": 5, "U12": 3, "U23": 1}
	for cid in recs:
		prof["forge"]["cards"][cid] = {"lvl": int(recs[cid]), "masteries": []}
	for cid in ["U02", "U09"]:
		prof["forge"]["cards"][cid] = {"lvl": 2, "masteries": ["w_temper"]}
	KPProfile.save_profile(prof)
	var fp = PAGE_FORGE.new()
	await _page_shot(fp, "refactor-godot-forge")
	KPProfile.path = prof_backup
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://shot_forge_profile.json"))

	# 登录页（作者 m01990 第 17 条）：截图要的是未登录的表单
	var auth_backup := CLOUD.auth_path
	CLOUD.auth_path = "user://shot_cloud_auth.json"
	if FileAccess.file_exists(CLOUD.auth_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CLOUD.auth_path))
	var lp = PAGE_LOGIN.new()
	await _page_shot(lp, "refactor-godot-login")
	CLOUD.auth_path = auth_backup
	var tp := PAGE_TODO.new()
	tp.head_text = "登 录"
	tp.crumb_line = "账号 · 云存档 · 同步"
	tp.lines = [
		{"text": "旧版有手机号账号与云存档（金币、卡组跟着账号走）。", "h": 26},
		{"text": "新版要先做本地档案，再接 cloudflare 的账号接口。", "h": 24},
	]
	tp.when_text = "排期：强化工坊之后"
	tp.note_text = "作者 m01990 第 17 条"
	await _page_shot(tp, "refactor-godot-page-todo")
	var online = PAGE_ONLINE.new()
	await _page_shot(online, "refactor-godot-page-online")
	var replay = PAGE_REPLAY.new()
	await _page_shot(replay, "refactor-godot-page-replay")

	REPLAY.remove(p1)
	REPLAY.remove(p2)


func _page_shot(page, name: String) -> void:
	vp.add_child(page)
	for i in 90:
		await process_frame
	await _shot(name)
	vp.remove_child(page)
	page.queue_free()
