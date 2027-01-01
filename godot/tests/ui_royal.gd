## Regression cases for adjacent rows and the placement confirmation step.
## Use -- --out <directory> with a graphical renderer for review screenshots.
extends "res://tests/ui_shots.gd"

const R := preload("res://scripts/ui/kp_royal.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")

var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _capture(label: String) -> void:
	await process_frame
	if DisplayServer.get_name() != "headless":
		_check(await _shot(label), "截图失败 " + label)


func _run() -> void:
	var art_host := Control.new()
	art_host.size = Vector2(385, 545)
	R.card(art_host, "U202", DATA.card("U202"), float(DATA.card("U202").get("cost", 0)))
	var card_art_found := false
	card_art_found = _has_card_art(art_host)
	_check(card_art_found, "卡牌插图区应使用新的扁平几何插画")
	art_host.free()
	vp = SubViewport.new()
	vp.size = Vector2i(720, 1280)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var home := KPHome.new()
	home.anim = 0.0
	vp.add_child(home)
	await _capture("home")
	home._library_btn.pressed.emit()
	_check(home._library.visible, "卡牌详情入口未打开")
	await _capture("detail")
	home._library.hide()
	var launches: Array = []
	home.start_requested.connect(func(cfg): launches.append(cfg))
	await _click(_home_find(home, "level", "setup"))
	await _capture("setup")
	await _click(_home_find(home, "pick_difficulty", str(home.DATA.difficulties().back().key)))
	await create_timer(0.12).timeout
	await _capture("last-difficulty")
	await _click(_home_find(home, "pick_faction", "sword"))
	await _click(_home_find(home, "pick_difficulty", "hard"))
	await create_timer(0.12).timeout
	await _capture("selected-setup")
	_check(launches.is_empty(), "选项不应直接开局")
	var confirm = _home_find(home, "start", "")
	await _click(confirm)
	await _click(confirm)
	_check(launches.size() == 1 and launches[0].humanFaction == "sword" and launches[0].difficulty == "hard", "连续确认应只开一局并使用选中配置")
	home.queue_free()
	await process_frame

	session = KPSession.new()
	battle = KPBattle.new()
	battle.anim = 0.0
	battle.session = session
	vp.add_child(battle)
	session.start({"seed": 2001, "difficulty": "normal", "humanFaction": "demon",
		"aiFaction": "frost", "humanSide": 0, "pace": 0.0})
	for frame in 500:
		await process_frame
		if session.is_my_turn() and not session.busy:
			break
	var st: Dictionary = session.game.state
	st.phase = "DEPLOY_FIRST"
	st.firstPlayer = 0
	st.turn = 5
	var me: Dictionary = st.players[0]
	me.mana = 3
	me.manaCap = 5
	me.kingHp = 16
	st.players[1].kingHp = 13
	me.hand.clear()
	for id in ["U147", "U243", "U202", "U65", "U104"]:
		me.hand.append({"iid": 800 + me.hand.size(), "cardId": id})
	for lane in st.board:
		for side in [0, 1]:
			for row in ["front", "back"]:
				st.board[lane].units[side][row] = null
	for spec in [["U103", 0, "plainR", "front"], ["U150", 0, "water", "back"],
			["U200", 1, "mountain", "front"], ["U111", 1, "plainL", "back"],
			["U210", 1, "plainR", "front"], ["U07", 1, "water", "back"]]:
		var unit = session.game.instantiate_unit(st.cardLib[spec[0]], spec[1], spec[2], spec[3])
		st.board[spec[2]].units[spec[1]][spec[3]] = unit
	battle._refresh()
	await _capture("battle")
	battle._on_card_click(802)
	await _capture("selected")
	battle._on_cell_click("mountain", "my_front")
	_check(battle._preview_stats("U202", "mountain") == {"atk": 3.0, "hp": 3.0}, "登山员山地预览错误")
	await _capture("mountain")
	battle._cancel_pick()
	_check(me.mana == 3 and me.hand.size() == 5 and st.board.mountain.units[0].front == null, "取消预览不能改变牌局")
	battle._on_card_click(800)
	battle._on_cell_click("mountain", "my_back")
	_check(not battle._landing.is_empty(), "异形应能预选山地后排")
	await _capture("back")
	_check(not battle._cell_nodes["mountain:my_back"].get_global_rect().intersects(
		battle._top_refs.me.avatar.get_global_rect()), "山地后排与我王头像重叠")
	battle._on_card_click(803)
	_check(battle._landing.is_empty(), "切换手牌必须清除旧预览")
	battle._on_cell_click("water", "my_front")
	_check(me.mana == 3 and st.board.water.units[0].front == null, "放置前不能扣费或落子")
	await _capture("water-preview")
	battle._confirm_placement()
	battle._confirm_placement()
	await _capture("water")
	_check(me.mana == 2 and me.hand.size() == 4, "重复确认应只消耗一次费用与手牌")
	_check(st.board.water.units[0].front != null and st.board.water.units[0].back != null, "两排单位均应保留")
	for key in ["water:my_front", "water:my_back", "mountain:my_back"]:
		var cell: Control = battle._cell_nodes[key]
		for child in cell.get_children():
			_check(Rect2(Vector2.ZERO, cell.size).encloses(child.get_rect()), key + " 图像或数值越过棋格")
	session.game.combat_lane_hook = Callable()
	battle.queue_free()
	await process_frame
	print("[royal] problems=", failures)
	quit(0 if failures == 0 else 1)


func _has_card_art(node: Node) -> bool:
	if node.get_script() == preload("res://scripts/ui/kp_card_art.gd"):
		return true
	for child in node.get_children():
		if _has_card_art(child):
			return true
	return false
