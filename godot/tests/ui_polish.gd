extends "res://tests/ui_shots.gd"

const RangePage := preload("res://scripts/ui/kp_range_page.gd")
const Main := preload("res://scripts/main.gd")
var errors := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		errors += 1

func capture(label: String) -> void:
	await process_frame
	if DisplayServer.get_name() != "headless":
		check(await _shot(label, 2), label)

func _run() -> void:
	vp = SubViewport.new()
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.size = Vector2i(720, 1608)
	root.add_child(vp)
	await process_frame
	var app := Main.new()
	vp.add_child(app)
	await create_timer(0.50).timeout
	await capture("intro")
	if is_instance_valid(app._screen._book):
		app._screen.navigate_back()
	check(app._screen._book == null, "开场可跳过")
	for page in ["settings", "online", "spectate", "forge", "range", "range_forge", "replay"]:
		app.show_page(page)
		await create_timer(0.38).timeout
		var p = app._screen
		if page == "online":
			check(p._status_label.text.is_empty(), "未连接时隐藏网络内部状态")
			await capture("online")
			p._code = "ABCD23"
			p._view = "lobby"
			p._rebuild()
			await create_timer(0.76).timeout
			await capture("lobby")
		elif page == "range":
			await range_checks(p)
		elif page == "settings":
			var bar: Control = p._pills_diff[0].get_meta("slider")
			p._select(p._pills_diff, 0)
			p._select(p._pills_diff, 4)
			await create_timer(0.55).timeout
			check(absf(bar.position.x - p._pills_diff[4].position.x) < 1, "快速切换设置")
		else:
			await capture(page)
		if page == "replay":
			p._confirm("")
			p.navigate_back()
			check(p._dialog.is_queued_for_deletion() and app._screen == p, "返回只关闭删除确认")
		elif page == "forge":
			p._open_overlay()
			p.navigate_back()
			check(p._overlay == null and app._screen == p, "返回只关闭工坊浮层")
		elif page == "range":
			p._pick_rules(false)
			p.navigate_back()
			check(p._menu.is_queued_for_deletion() and app._screen == p, "返回只关闭靶场选项")
		await process_frame
		p.navigate_back()
		await process_frame
		app._screen._library_btn.pressed.emit()
		check(not app._screen._library.visible and app._screen._book == null, page + " 返回不可穿透或重复开场")
	await playback(app)
	app.queue_free()
	await process_frame
	await _open_battle()
	session.game.pending_request = {"prompt":"选择一名敌人","options":[{"label":"山地 · 前排 · 石墙"},{"label":"水路 · 后排 · 鲛人"}]}
	battle._refresh()
	await capture("target")
	session.game.pending_request = null
	session.game.state.winner = 1
	session.game.state.winReason = "我方国王被击破"
	session.game.state.players[0].kingHp = -1
	battle._refresh()
	await capture("result")
	battle.queue_free()
	await process_frame
	print("[polish] problems=", errors)
	quit(1 if errors else 0)

func range_checks(p) -> void:
	var g = p.game
	var a = g.summon_token(0, "W05", "plainL", "front")
	var b = g.summon_token(0, "W05", "plainR", "front")
	var e = g.summon_token(1, "W05", "plainL", "front")
	var w = g.summon_token(1, "K07", "water", "front")
	p._set_filter("锦囊牌")
	await capture("range")
	p._add_card("U143")
	p._play({})
	await process_frame
	check(p._casting and not g.has_pending(), "单句效果先在预选层询问")
	var selected = p.selected_iid
	var cancel = p._menu.find_child("CancelCast",true,false)
	check(cancel != null, "靶场预选可取消")
	if cancel != null:
		cancel.pressed.emit()
		check(not p._casting and not p._busy and p.selected_iid == -1 and a.maxHp == 4 and b.maxHp == 4, "靶场取消不触发效果")
		await process_frame
		p.selected_iid = selected
		p._play({})
		await process_frame
	select_range_target(p,a.uid)
	await process_frame
	check(not g.has_pending() and a.maxHp == 6 and b.maxHp == 4 and g.effective_atk(a) == 2, "大力丸同一人加攻加血")
	p._add_card("U334")
	await p._play({"targetUid":e.uid})
	check(g.find_unit(w.uid) != null and g.find_unit(e.uid) != null, "水草不能转移击杀")
	p._add_card("U32")
	var hp = g.state.players[1].kingHp
	await p._play({"targetKing": true, "targetKingSide": 1})
	check(not g.has_pending() and g.state.players[1].kingHp == hp - 3, "国王不触发第二次选人")
	var marks = g.card_target_uids(0, KPData.card("U467"))
	check(marks.uids.has(e.uid) and not marks.uids.has(a.uid), "拖放只预选第一组")
	for i in KPData.factions().size():
		if KPData.factions()[i].key == "flame":
			p._set_faction(i)
	p._set_filter("令牌")
	p._add_card("U467")
	p._play({"targetUid": e.uid})
	await process_frame
	check(p._casting and p._cast_options[0].uid in [a.uid, b.uid], "第二组另选友方")
	select_range_target(p,b.uid)
	await process_frame
	check(b.maxHp == 5, "心炎友方加成")
	p._add_card("U32")
	await p._play({"targetUid":e.uid})
	check(g.find_unit(e.uid) == null and g.find_unit(w.uid) != null and not g.has_pending(), "击杀后不重新指定目标")
	for i in KPData.factions().size():
		if KPData.factions()[i].key == "alchemy":
			p._set_faction(i)
	p._set_filter("令牌")
	p._add_card("U426")
	p._add_card("U427")
	check(p._materials.size() == 2, "靶场添加原料")
	await p._brew()
	check(p._materials.is_empty() and p._filter == "手牌", "靶场炼药")
	var counts := {}
	for id in KPData.catalog_ids():
		var c := KPData.card(id)
		var group := KPData.catalog_group(c)
		counts[group] = counts.get(group, 0) + 1
		check(not c.name.contains("白板") and KPData.redrawn_texture(id) != null, "卡库 " + id)
		if c.get("token", false):
			check(group == "令牌" and KPData.catalog_faction(c) == c.get("faction", ""), "令牌归属 " + id)
	print("catalog ", counts)

func playback(app) -> void:
	var rec := {"seed":3000,"targetVersion":2,"humanSide":0,"humanFaction":"sword","aiFaction":"god",
		"actions":[{"t":"end"},{"t":"end"},{"t":"surrender"}]}
	app.start_replay(rec, 0, true, 1.0)
	await process_frame
	var b = app._screen
	check(b.session.replay_paused and b.session._replay_i == 0, "第零步暂停")
	for paused in [false, true]:
		b.session.replay_paused = paused
		b._toggle_report()
		check(b._report_open and b.session.replay_paused,"回放打开战报暂停")
		b.navigate_back()
		check(not b._report_open and b.session.replay_paused == paused,"关闭战报恢复原状态")
		b.navigate_back()
		check(b._menu_open and b.session.replay_paused, "回放菜单自动暂停")
		b.navigate_back()
		check(not b._menu_open and b.session.replay_paused == paused, "回放关闭菜单恢复播放状态")
	b._cycle_speed()
	check(b.session.replay_speed == 2.0, "切换倍速")
	b._step_replay(1)
	await process_frame
	await process_frame
	b = app._screen
	check(b.session.replay_paused and b.session._replay_i == 1 and b.session.replay_speed == 2.0, "前进一步并保留倍速")
	await capture("controls")
	b._step_replay(-1)
	await process_frame
	await process_frame
	b = app._screen
	check(b.session._replay_i == 0, "后退一步")
	b._timeline.drag_started.emit()
	b._timeline.value = 2
	b._timeline.drag_ended.emit(true)
	await process_frame
	await process_frame
	b = app._screen
	check(b.session._replay_i == 2 and b.session.replay_paused, "拖动到第二步")
	b._toggle_replay()
	for frame in 1000:
		await process_frame
		if b.session.replay_done:
			break
	check(b.session.replay_done and b._toggle_play.text == "重播", "回放到终局")
	b._toggle_replay()
	await process_frame
	await process_frame
	b = app._screen
	check(not b.session.replay_done and b.session._replay_i <= 1, "重播")
	b._toggle_replay()
	var index: int = b.session._replay_i
	await create_timer(0.52).timeout
	check(b.session._replay_i == index, "暂停时进度不能改变")


func select_range_target(p,uid: int) -> void:
	for option in p._cast_options:
		if option.get("uid") == uid:
			for button in p._menu.find_children("*","Button",true,false):
				if button.text == option.label:
					button.pressed.emit()
					return
	check(false, "靶场找不到目标 %s" % uid)
