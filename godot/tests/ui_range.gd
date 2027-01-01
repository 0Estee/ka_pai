extends SceneTree

const KPRangePage := preload("res://scripts/ui/kp_range_page.gd")
const KPData := preload("res://scripts/ui/kp_data.gd")
const KPC := preload("res://scripts/engine/kp_constants.gd")
const KPForge := preload("res://scripts/ui/kp_forge.gd")
const KPGame := preload("res://scripts/engine/kp_game.gd")

var failures: Array[String] = []


func _initialize() -> void:
	await process_frame
	var page := KPRangePage.new()
	page.anim = 0.0
	root.add_child(page)
	page.size = Vector2(720, 1280)
	page._fit()
	await process_frame
	_expect(page.game != null and page.game.state.get("sandbox", false), "靶场必须启动引擎沙盒")
	_expect(page.game.state.players[0].mana == 99 and page.game.state.players[1].mana == 99, "双方费用应无限")
	_expect(page.game.state.get("aiSides", []).is_empty(), "靶场不应启动 AI")
	_expect(page.game.state.enhance == [{}, {}], "普通靶场必须保持卡面原值")
	var unit_id := ""
	for id in KPData.lib().keys():
		var def: Dictionary = KPData.card(id)
		if def.get("type", "") == "unit" and def.get("faction", "") == page.factions[0]:
			unit_id = str(id)
			break
	_expect(unit_id != "", "测试需要一张有效单位牌")
	if unit_id != "":
		page._add_card(unit_id)
		_expect(page.selected_iid >= 0, "卡牌库点击后应加入并选中测试手牌")
		await page._play_to_cell(0, KPC.LANES[0], "front")
		_expect(page.game.state.board[KPC.LANES[0]].units[0].front != null, "靶场放置必须调用真实引擎结算")
		page._clear_board()
		_expect(page.game.state.board[KPC.LANES[0]].units[0].front == null, "清空场地应该清掉单位")
	page.forge_mode = true
	page.difficulty = "impossible"
	page._new_game()
	var pair: Array = page.game.state.enhance
	_expect(pair.size() == 2, "强化靶场应为玩家双方建立独立强化数据")
	if pair.size() == 2:
		_expect(pair[0] is Dictionary and pair[1] is Dictionary, "强化数据应分别为双方增量表")
		var expected_foe := KPForge.build_side_enhance(KPData.lib(),
			KPForge.ai_forge(KPData.lib(), page._range_seed, page.difficulty))
		_expect(pair == KPGame.normalize_enhance([{}, expected_foe]),
			"强化靶场对手成长应由当前难度与靶场种子确定")
	var saved_seed := page._range_seed
	page._set_difficulty(0)
	_expect(page.difficulty != "impossible" and page._range_seed != saved_seed,
		"调整强化靶场难度应更新生成参数并重置沙盒")
	page.forge_mode = false
	page._new_game()
	_expect(page.game.state.enhance == [{}, {}], "切回普通靶场后不得保留强化数据")
	page.queue_free()
	await process_frame
	if failures.is_empty():
		print("ui_range: PASS")
	else:
		for failure in failures:
			push_error(failure)
		quit(1)
		return
	quit(0)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
