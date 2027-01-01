extends "res://tests/ui_polish.gd"

func _run() -> void:
	vp = SubViewport.new()
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.size = Vector2i(720,1280)
	root.add_child(vp)
	await _open_battle(true)
	battle._animate_opening_hand()
	battle._refresh()
	for card in battle._hand_row.get_children():
		check(card.modulate.a < 0.01, "等待发牌时不可提前露出")
	await create_timer(0.85).timeout
	check(not battle._hand_flying, "发牌结束")
	for card in battle._hand_row.get_children():
		check(card.modulate.a > 0.99 and card.scale.is_equal_approx(Vector2.ONE), "每张手牌正常落位")
	var g = session.game
	var u = g.summon_token(0, "W05", "plainL", "front")
	check(battle._target_rect({"targetUid":u.uid}) == battle._cell_rect_abs(u.lane, "my_" + u.row), "落到指定卡牌")
	check(battle._target_rect({"targetKing":true}).get_center() == battle.KING_TARGET.get_center(), "落到国王")
	g.state.phase = "SPELL_FIRST" if g.state.firstPlayer == 0 else "SPELL_SECOND"
	g.state.players[0].mana = 30
	g.give_card_to_hand(0, "U143")
	var iid = g.state.players[0].hand.back().iid
	session._mark()
	check(await g.play_card(0, iid, {"targetUid":u.uid}), "打出大力丸")
	session._harvest()
	var hits := 0
	for e in g.state.log:
		if e.type == "cast" and e.cardId == "U143":
			hits = e.get("targets",[]).size()
	check(hits == 1,"锦囊保留单个实际目标")
	battle._refresh()
	await create_timer(0.28).timeout
	await capture("spell-mark")
	if battle.has_method("_toggle_report"):
		battle._toggle_report()
		await create_timer(0.3).timeout
		check(battle._overlay_key == "report", "战报打开")
		await capture("report")
		battle.navigate_back()
		check(battle._overlay_key == "", "返回只关闭战报")
		await create_timer(0.24).timeout
		battle._toggle_menu()
		await create_timer(0.28).timeout
		battle.navigate_back()
		await create_timer(0.24).timeout
		check(battle._overlay.get_child_count() == 0, "菜单关闭后无残留")
	else:
		check(false, "战报入口")
	await test_cancel(g)
	battle.queue_free()
	await process_frame
	print("[report] problems=",errors)
	quit(1 if errors else 0)


func test_cancel(g) -> void:
	var enemy = g.summon_token(1,"W05","plainR","front")
	enemy.atk = 4.0
	g.give_card_to_hand(0,"U467")
	battle._refresh()
	var iid = g.state.players[0].hand.back().iid
	var before := [g.state.players[0].mana, g.state.log.size(),g.state.rng.state,enemy.atk,enemy.hp,session.record.size(),session.my_hand().size()]
	battle._on_card_click(iid)
	check(battle._top_refs.cancel.visible, "战场选择目标右上角取消")
	await capture("board-target")
	await tap_cancel(battle._top_refs.cancel)
	check(battle._selected_iid == -1, "关闭棋盘选中")
	battle._on_card_click(iid)
	battle._on_cell_click(enemy.lane, "foe_" + enemy.row)
	await create_timer(0.32).timeout
	await capture("cancel-spell")
	var close = battle._overlay.find_child("CancelCast",true,false)
	check(close != null, "多目标弹窗右上角取消")
	if close == null:
		return
	await tap_cancel(close)
	check(before == [g.state.players[0].mana, g.state.log.size(),g.state.rng.state,enemy.atk,enemy.hp,session.record.size(),session.my_hand().size()], "取消完整回滚")
	check(not session.busy and session.pending() == null and battle._cast_prompt.is_empty(),"没有悬挂的问答")
	await create_timer(0.25).timeout
	battle.anim = 0.0
	battle._play_with_anim(iid,{"targetUid":enemy.uid})
	battle._pick_choice(0, battle._cast_prompt.options[0])
	check(session.record.size() == int(before[5])+1 and session.my_hand().size() == int(before[6])-1, "重新选择只结算一次")
	check(g.state.players[0].mana == before[0]-1 and enemy.atk == before[3]-1,"扣费并正确施放")
	check(session.pending() == null and not session.busy,"确认后无重复问答")
	var log_rows = battle.Report.rows(g.state.log,0,g.state.turn)
	check(str(log_rows).contains("陨落心炎") and str(log_rows).contains("攻击"), "战报记录锦囊和增益")

	g.give_card_to_hand(0,"U452")
	battle._refresh()
	iid = g.state.players[0].hand.back().iid
	var snapshot = [g.state.players[0].mana,g.state.log.size(),g.state.rng.state,enemy.hp,session.record.size(),session.my_hand().size()]
	battle._on_card_click(iid)
	check(battle._cast_prompt.get("type") == "chooseLane", "线路选择第一步")
	if battle._cast_prompt.is_empty():
		return
	battle._pick_choice(1,battle._cast_prompt.options[1])
	close = battle._overlay.find_child("CancelCast",true,false)
	check(close != null and battle._cast_opts.get("spellChoices",[]) == [1], "选择第二条相邻线路时仍能取消")
	if close != null:
		await tap_cancel(close)
	check(snapshot == [g.state.players[0].mana,g.state.log.size(),g.state.rng.state,enemy.hp,session.record.size(),session.my_hand().size()] and battle._cast_opts.is_empty(), "第二次选线取消无记录无消耗")

func tap_cancel(button: Button) -> void:
	var point = button.get_global_rect().get_center()
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.pressed = down
		event.button_index = MOUSE_BUTTON_LEFT
		vp.push_input(event,true)
		await process_frame
