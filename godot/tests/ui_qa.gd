## 界面自检：矩形越界、文字被截断、手牌溢出——不靠眼睛，靠量
extends SceneTree

const KPHome := preload("res://scripts/ui/kp_home.gd")
const KPBattle := preload("res://scripts/ui/kp_battle.gd")
const KPSession := preload("res://scripts/ui/kp_session.gd")
const KPData := preload("res://scripts/ui/kp_data.gd")
const PAGE_SET := preload("res://scripts/ui/kp_settings_page.gd")
const PAGE_REPLAY := preload("res://scripts/ui/kp_replay_page.gd")
const PAGE_ONLINE := preload("res://scripts/ui/kp_online_page.gd")
const PAGE_LOGIN := preload("res://scripts/ui/kp_login_page.gd")
const REPLAY := preload("res://scripts/ui/kp_replay.gd")
const SETTINGS := preload("res://scripts/ui/kp_settings.gd")

var problems: Array = []
var checks := 0


func _initialize() -> void:
	await process_frame
	await _check_home()
	await _check_battle()
	await _check_pages()
	print("QA checks=%d problems=%d" % [checks, problems.size()])
	for p in problems:
		print("  ✗ " + str(p))
	quit(0 if problems.is_empty() else 1)


func _text_width(l: Label) -> float:
	var f := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	return f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func _walk(node: Node, design: Vector2, region: String) -> void:
	for c in node.get_children():
		checks += 1
		if c is Control:
			var ctl: Control = c
			var r := Rect2(ctl.position, ctl.size)
			# 光晕/星云/暗角/碎光这类装饰节点故意画到画面外，不算越界
			var decor := ctl.has_meta("decor")
			var shield_label := ctl is Label and ctl.get_parent() is TextureRect and \
				str((ctl.get_parent() as TextureRect).texture.resource_path).ends_with("/king_hp_shield.png")
			# 越界（允许 1px 误差）；ScrollContainer 里的东西由滚动负责，跳过
			if not decor and not shield_label and not (ctl.get_parent() is ScrollContainer) and not (ctl.get_parent().get_parent() is ScrollContainer):
				if r.position.x < -1 or r.position.y < -1 or r.end.x > design.x + 1 or r.end.y > design.y + 1:
					problems.append("%s: %s 越界 rect=%s (设计稿 %s)" % [region, ctl.name, r, design])
			if ctl is Label:
				var l: Label = ctl
				if l.has_meta("card_effect_text"):
					var original := str(l.get_meta("card_effect_text"))
					var rendered := l.text
					var card_id := str(l.get_meta("card_effect_id"))
					var valid_text := rendered == original
					if not valid_text and rendered.ends_with("…"):
						var prefix := rendered.substr(0, rendered.length() - 1)
						valid_text = prefix != "" and original.begins_with(prefix)
					if not valid_text:
						problems.append("%s: 卡 %s 效果文字硬裁，原文=%s，渲染=%s" % [region, card_id, original, rendered])
					var line_height := l.get_theme_font("font").get_height(l.get_theme_font_size("font_size"))
					if float(l.get_line_count()) * line_height > l.size.y + 1.0:
						problems.append("%s: 卡 %s 效果文字超出 Label 高度，行数=%d 行高=%.1f 高度=%.1f 原文=%s 渲染=%s" % [
							region, card_id, l.get_line_count(), line_height, l.size.y, original, rendered])
				if not l.autowrap_mode and l.clip_text and l.text != "":
					var tw := _text_width(l)
					if tw > l.size.x + 2.0:
						problems.append("%s: 文字被截断「%s」需要 %.0fpx 只有 %.0fpx" % [region, l.text, tw, l.size.x])
			if ctl is Button:
				var b: Button = ctl
				if b.text != "" and not b.clip_text:
					var f := b.get_theme_font("font")
					var fs := b.get_theme_font_size("font_size")
					var tw2 := f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
					if tw2 > b.size.x + 2.0:
						problems.append("%s: 按钮文字溢出「%s」需要 %.0fpx 只有 %.0fpx" % [region, b.text, tw2, b.size.x])
		_walk(c, design, region)


func _check_home() -> void:
	var home := KPHome.new()
	home.anim = 0.0          # 自检要看静态画面：选项直接落在环上
	root.add_child(home)
	home.size = home.DESIGN
	home._fit()
	_walk(home._frame, home.DESIGN, "首页:一级")
	print("HOME frame children=%d level=%s items=%d" % [
		home._frame.get_child_count(), home._level, home._items.size()])
	for lv in ["setup", "more", "forge"]:
		home._enter_level(lv)
		for i in 4:
			await process_frame
		_walk(home._frame, home.DESIGN, "首页:" + lv)
		var max_r := 0.0
		for it in home._items:
			if is_instance_valid(it):
				max_r = maxf(max_r, (it.position + it.size * 0.5 - home.DESIGN * 0.5).length())
		print("HOME level=%s items=%d 最远半径=%.1f" % [lv, home._items.size(), max_r])
	home._enter_level("root")
	for i in 4:
		await process_frame
	root.remove_child(home)
	home.queue_free()


func _check_battle() -> void:
	var sess = KPSession.new()
	sess.pace = 0.0
	var battle = KPBattle.new()
	battle.session = sess
	battle.anim = 0.0   # 截图/自检要静态画面：动画全关
	root.add_child(battle)
	battle.size = battle.DESIGN
	battle._fit()
	sess.start({"seed": 2001, "difficulty": "normal", "humanFaction": "demon", "aiFaction": "frost", "humanSide": 0})
	for i in 600:
		await process_frame
		if sess.is_my_turn():
			break
	await process_frame
	_walk(battle._frame, battle.DESIGN, "对局屏")
	# 手牌内部：每个 Label 必须完全落在卡面里，且两两不重叠（查「文字跑出卡面」与两框相压）
	for card in battle._hand_row.get_children():
		if not (card is Control):
			continue
		checks += 1
		var box := Rect2(Vector2.ZERO, card.size)
		var boxes: Array = []
		for sub in card.get_children():
			if sub is Label and (sub as Label).text.strip_edges() != "":
				var lr := Rect2(sub.position, sub.size)
				boxes.append([sub.name, lr])
				if lr.position.y < -1.0 or lr.position.x < -2.0 or lr.end.y > box.size.y + 1.0 or lr.end.x > box.size.x + 2.0:
					problems.append("对局屏: 手牌「%s」里的 %s 跑出卡面 %s (卡面 %s)" % [card.name, sub.name, lr, box])
		for a in boxes.size():
			for b in range(a + 1, boxes.size()):
				if (boxes[a][1] as Rect2).intersects(boxes[b][1]):
					problems.append("对局屏: 手牌「%s」里 %s 与 %s 重叠 %s / %s" % [card.name, boxes[a][0], boxes[b][0], boxes[a][1], boxes[b][1]])
	print("BATTLE hand_cards=%d hand_row_size=%s hand_rect=%s" % [
		battle._hand_row.get_child_count(), battle._hand_row.size, battle._r_hand.size])
	# 逐张构造卡牌库中的手牌卡面，避免随机开局漏掉长效果文字。
	var illustrated := 0
	var detail_effect_labels := 0
	for card_id in KPData.catalog_ids():
		var test_card: Control = battle._make_hand_card(-1, str(card_id), null, Vector2(136, 204))
		root.add_child(test_card)
		await process_frame
		var found_title := false
		for child in test_card.find_children("*", "Control", true, false):
			if child.get_script() == preload("res://scripts/ui/kp_card_art.gd") and child.card_id == card_id and KPData.redrawn_texture(card_id) != null:
				illustrated += 1
			if child is Label and child.text == KPData.card(card_id).name:
				found_title = true
				if _text_width(child) > child.size.x + 1.0:
					problems.append("手牌名称被裁切 %s" % card_id)
		checks += 1
		if not found_title:
			problems.append("手牌缺少名称 %s" % card_id)
		root.remove_child(test_card)
		test_card.queue_free()
		battle._open_detail_card(str(card_id))
		await process_frame
		var count := _audit_card_effects(battle._overlay, str(card_id))
		if str(KPData.card(card_id).get("text", "")) != "" and count == 0:
			problems.append("卡牌详情缺少效果文字 %s" % card_id)
		detail_effect_labels += count
		battle._close_detail()
		await process_frame
	if illustrated != 252 or illustrated != KPData.catalog_ids().size():
		problems.append("手牌彩绘数量与卡库不一致")
	print("BATTLE 全卡面彩绘检查=%d 卡" % illustrated)
	if detail_effect_labels == 0:
		problems.append("对局：卡牌详情没有检查到效果文字 Label")
	print("BATTLE 卡牌详情效果文字检查=%d 卡" % detail_effect_labels)
	if battle._hand_row.get_child_count() > 5 and battle._hand_row.size.x <= battle._hand_scroll.size.x + 1.0:
		problems.append("对局屏: 第六张手牌后没有可滚动内容 %.0f / %.0f" % [battle._hand_row.size.x, battle._hand_scroll.size.x])
	# 提问面板
	sess.game.take_choice({"type": "chooseOption", "side": sess.human_side,
		"prompt": "「铁匠」的进场效果：选择一项",
		"options": [{"index": 0, "label": "抽一张牌"}, {"index": 1, "label": "全体友方 +1 攻击"},
			{"index": 2, "label": "对敌方国王造成 2 点伤害"}]})
	for i in 60:
		await process_frame
		if sess.pending() != null:
			break
	await process_frame
	print("BATTLE choice_overlay_children=%d" % battle._overlay.get_child_count())
	_walk(battle._overlay, battle.DESIGN, "提问面板")
	sess.answer_choice({"index": 0})
	for i in 5:
		await process_frame


func _audit_card_effects(node: Node, card_id: String) -> int:
	var count := 0
	for child in node.get_children():
		if child is Label and child.has_meta("card_effect_text"):
			checks += 1
			count += 1
			var label: Label = child
			var original := str(label.get_meta("card_effect_text"))
			var rendered := label.text
			var valid_text := rendered == original
			if not valid_text and rendered.ends_with("…"):
				var prefix := rendered.substr(0, rendered.length() - 1)
				valid_text = prefix != "" and original.begins_with(prefix)
			if not valid_text:
				problems.append("对局：卡 %s 效果文字硬裁，原文=%s，渲染=%s" % [card_id, original, rendered])
			var line_height := label.get_theme_font("font").get_height(label.get_theme_font_size("font_size"))
			if float(label.get_line_count()) * line_height > label.size.y + 1.0:
				problems.append("对局：卡 %s 效果文字超出 Label 高度，行数=%d 行高=%.1f 高度=%.1f 原文=%s 渲染=%s" % [
					card_id, label.get_line_count(), line_height, label.size.y, original, rendered])
		count += _audit_card_effects(child, card_id)
	return count


## 设置 / 回放 / 联机三页：越界、截断、区块高度
func _check_pages() -> void:
	var rec := {"version": 1, "savedAt": 1762490000, "seed": 2077, "difficulty": "hard",
		"humanFaction": "sword", "aiFaction": "frost", "deckSize": 80, "humanSide": 0,
		"actions": [],
		"result": {"winner": 0, "winReason": "后手国王被击破", "turns": 8,
			"cardsPlayed": 14, "kingHp": [20, -2]}}
	var saved := REPLAY.save(rec)

	var pages := [["设置", PAGE_SET.new()], ["联机", PAGE_ONLINE.new()], ["回放", PAGE_REPLAY.new()],
		["登录", PAGE_LOGIN.new()]]
	for pair in pages:
		var page = pair[1]
		root.add_child(page)
		page.size = page.DESIGN
		page._fit()
		for i in 90:
			await process_frame
		_walk(page._frame, page.DESIGN, "页面:" + str(pair[0]))
		# 内容不许越过 BODY_BOTTOM，也不许压到左上返回钮
		for c in page.body.get_children():
			checks += 1
			if c is Control:
				var r := Rect2(c.position + page.body.position, c.size)
				if r.end.y > page.BODY_BOTTOM + 1.0:
					problems.append("页面:%s: %s 超出内容区下沿 %.0f > %.0f" % [pair[0], c.name, r.end.y, page.BODY_BOTTOM])
		print("PAGE %s body_children=%d" % [str(pair[0]), page.body.get_child_count()])
		root.remove_child(page)
		page.queue_free()
		await process_frame

	# 设置页药丸总数与选中态
	var sp = PAGE_SET.new()
	root.add_child(sp)
	sp.size = sp.DESIGN
	sp._fit()
	for i in 40:
		await process_frame
	var total: int = sp._pills_anim.size() + sp._pills_pace.size() + sp._pills_diff.size() + sp._pills_deck.size()
	print("PAGE 设置 pills=%d anim=%d pace=%d diff=%d deck=%d" % [total,
		sp._pills_anim.size(), sp._pills_pace.size(), sp._pills_diff.size(), sp._pills_deck.size()])
	if total != 14:
		problems.append("设置页药丸应 14 颗，实得 %d" % total)
	root.remove_child(sp)
	sp.queue_free()
	await process_frame

	REPLAY.remove(saved)
