## 全屏适配自检（作者 m01990 第 8 条）：不同屏幕比例下区域不重叠、不越界
##
## 无头可跑（只量矩形）：
##   node tools/godot.mjs --headless --path godot --script res://tests/ui_fit.gd
## 想看图（窗口模式）：
##   ... --path godot --resolution 720x1280 --script res://tests/ui_fit.gd -- --out E:/ka_pai/shots
extends SceneTree

const KPBattle := preload("res://scripts/ui/kp_battle.gd")
const KPSession := preload("res://scripts/ui/kp_session.gd")

var problems := 0
var checks := 0
var out_dir := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			out_dir = args[i + 1]
	await _run()
	print("[fit] checks=%d problems=%d" % [checks, problems])
	quit(0 if problems == 0 else 1)


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		problems += 1
		print("[fit] FAIL ", msg)


func _run() -> void:
	# 竖屏手机、超长屏、老 iPhone、平板（矮宽）、方一点的折叠屏
	var sizes := [Vector2i(720, 1280), Vector2i(1080, 2400), Vector2i(750, 1334), Vector2i(1024, 768), Vector2i(884, 1104)]
	for sz in sizes:
		var vp := SubViewport.new()
		vp.size = sz
		vp.transparent_bg = false
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		await process_frame
		var sess = KPSession.new()
		sess.pace = 0.0
		sess.combat_line_pause = 0.0
		var battle = KPBattle.new()
		battle.anim = 0.0
		battle.session = sess
		vp.add_child(battle)
		battle.size = Vector2(sz)
		sess.start({"seed": 3001, "difficulty": "normal", "humanFaction": "demon", "aiFaction": "frost",
			"humanSide": 0, "pace": 0.0})
		for i in 8:
			await process_frame
		# 首轮 AI 未必有可部署的单位。空场时放一张石墙，确保始终检查棋子图层。
		if sess.game.all_units().is_empty():
			sess.game.summon_token(1, "W05", "plainL", "front")
			battle._refresh()
			await process_frame
		await _check_layout(battle, sz)
		var player: Dictionary = sess.game.state.players[sess.human_side]
		var five := {"hand": player.hand.slice(0, 5)}
		battle._build_hand(five)
		await process_frame
		_check_hand_layout(battle, sz, 5)
		battle._build_hand(player)
		await process_frame
		_check_hand_layout(battle, sz, 6)
		if out_dir != "":
			DirAccess.make_dir_recursive_absolute(out_dir)
			var img: Image = null
			for i in 3:
				await process_frame
				img = vp.get_texture().get_image()
			var path := out_dir.path_join("fit-%dx%d.png" % [sz.x, sz.y])
			if img != null:
				img.save_png(path)
				print("shot ", path)
		battle.queue_free()
		await process_frame
		vp.queue_free()
		await process_frame


func _check_layout(battle, sz: Vector2i) -> void:
	var tag := "%dx%d" % [sz.x, sz.y]
	var h: float = battle._vh
	var boff: Vector2 = battle._r_board.position
	var s: float = battle._frame.scale.x
	# 至少有一个方向正好铺满（另一方向才允许留边）；两边都留边就是没适配
	var fill_w := absf(DESIGN_W(battle) * s - float(sz.x)) < 2.0
	var fill_h := absf(h * s - float(sz.y)) < 2.0
	_check(fill_w or fill_h, "%s: 两个方向都没铺满（%.1fx%.1f / %dx%d）" % [tag, DESIGN_W(battle) * s, h * s, sz.x, sz.y])
	_check(h * s <= float(sz.y) + 2.0, "%s: 缩放后高度 %.1f 超出窗口 %d" % [tag, h * s, sz.y])
	var rects := {
		"top": battle._r_top, "banner": battle._r_banner, "board": battle._r_board,
		"hint": battle._r_hint, "hand": battle._r_hand, "preview": battle._r_preview, "action": battle._r_action,
	}
	for k in rects:
		var r: Rect2 = rects[k]
		_check(r.size.x > 0.0 and r.size.y > 0.0, "%s: %s 尺寸非正 %s" % [tag, k, str(r.size)])
		_check(r.position.y >= -0.5 and r.end.y <= h + 0.5, "%s: %s 纵向越界 %.1f..%.1f / %.1f" % [tag, k, r.position.y, r.end.y, h])
	# 相邻区域不重叠（按纵向顺序）
	var order := ["top", "banner", "board", "preview", "hand", "action"]
	for i in range(order.size() - 1):
		var a: Rect2 = rects[order[i]]
		var b: Rect2 = rects[order[i + 1]]
		_check(a.end.y <= b.position.y + 0.5, "%s: %s 与 %s 重叠（%.1f > %.1f）" % [tag, order[i], order[i + 1], a.end.y, b.position.y])
	# 每个战场格与陷阱槽都在战场矩形内
	for li in 4:
		for half in 4:
			var cr: Rect2 = battle._cell_rect(li, half)
			cr.position += boff
			_check(cr.position.y >= battle._r_board.position.y - 0.5 and cr.end.y <= battle._r_board.end.y + 0.5,
				"%s: 格 %d/%d 纵向出界 %.1f..%.1f / %.1f..%.1f" % [tag, li, half, cr.position.y, cr.end.y, battle._r_board.position.y, battle._r_board.end.y])
		for side in 2:
			var tr: Rect2 = battle._trap_rect(li, side)
			tr.position += boff
			_check(tr.position.y >= battle._r_board.position.y - 0.5 and tr.end.y <= battle._r_board.end.y + 0.5,
				"%s: 陷阱槽 %d/%d 出界" % [tag, li, side])
	# 陷阱带必须夹在 foe_front 与 my_front 之间
	var foe_front: Rect2 = battle._cell_rect(0, 1)
	foe_front.position += boff
	var my_front: Rect2 = battle._cell_rect(0, 2)
	my_front.position += boff
	var trap0: Rect2 = battle._trap_rect(0, 0)
	trap0.position += boff
	_check(trap0.position.y >= foe_front.end.y - 0.5 and trap0.end.y <= my_front.position.y + 0.5,
		"%s: 陷阱带没夹在两排前场之间" % tag)
	# 真节点必须跟矩形一致：_build 时若只算了矩形没挪节点，屏幕上就会错位
	_check(battle._hand_scroll.position.is_equal_approx(battle._r_hand.position) and battle._hand_scroll.size.is_equal_approx(battle._r_hand.size),
		"%s: 手牌容器没跟到 _r_hand（%s vs %s）" % [tag, str(battle._hand_scroll.position), str(battle._r_hand.position)])
	var strip: Rect2 = battle._life_strip.get_rect()
	_check(strip.position.y >= battle._r_board.end.y and strip.end.y <= battle._r_hand.position.y,
		"%s: 我方信息栏应位于战场和手牌之间" % tag)
	var info: Control = battle._life_refs["details"]
	var info_rect := Rect2(strip.position + info.position, info.size)
	_check(strip.encloses(info_rect) and strip.encloses(battle._r_hint) and strip.encloses(battle._r_preview),
		"%s: 费用、提示或我王超出信息栏" % tag)
	_check(not info_rect.intersects(battle._r_hint) and not battle._r_preview.intersects(battle._r_hint),
		"%s: 费用、提示或我王互相遮挡" % tag)
	_check(battle._r_top.size.y <= 130.0, "%s: 顶部高度超过 130px %.1f" % [tag, battle._r_top.size.y])
	_check(battle._board.position.distance_to(battle._r_board.position) < 0.5 and 		absf(battle._board.size.y - battle._r_board.size.y) < 0.5,
		"%s: 战场容器没跟到 _r_board（%s/%s）" % [tag, str(battle._board.size), str(battle._r_board.size)])
	_check(absf(battle._action.position.y - battle._r_action.position.y) < 0.5,
		"%s: 行动区没跟到 _r_action" % tag)
	_check(battle._board.get_child_count() >= 8, "%s: 战场里没有格子（%d 个子节点）" % [tag, battle._board.get_child_count()])
	# 底部不能留空：行动区必须贴到屏幕下端（留白 <= 10）
	_check(battle._r_action.end.y >= h - 10.0, "%s: 底部留白 %.1f" % [tag, h - battle._r_action.end.y])
	# 超宽手牌由横向滚动承载，不隐藏牌张。
	_check(battle._hand_row.size.x >= battle._hand_scroll.size.x - 1.0,
		"%s: 手牌滚动内容宽度小于视口" % tag)
	var cards: Array = battle._hand_row.get_children()
	var turn: Rect2 = battle._top_refs.phase.get_global_rect()
	var counts: Rect2 = battle._top_refs.counts.get_global_rect()
	_check(not turn.intersects(counts) and not turn.intersects(battle._top_refs.foe.name.get_global_rect()),
		"%s: 回合数不应遮挡牌堆或对手" % tag)
	for side in ["me", "foe"]:
		var meter = battle._life_refs[side]
		var avatar: Control = battle._top_refs[side]["avatar"]
		var region: Control = battle._life_strip if side == "me" else battle._top
		_check(region.get_global_rect().grow(0.1).encloses(avatar.get_global_rect()) and
			not avatar.get_global_rect().intersects(battle._board.get_global_rect()), "%s: %s 头像越界" % [tag, side])
		_check(meter.position.x >= avatar.get_rect().end.x - 1 and meter.size.x >= 150 and meter.size.y >= 14,
			"%s: %s 血条应在头像右侧" % [tag, side])
		_check((meter.fill_color.b > meter.fill_color.r) == (side == "me"), "%s: 血条阵营色错误" % tag)
		_check(meter.track_style.get_border_width(SIDE_LEFT) >= 1 and meter.track_style.corner_radius_top_left > 0,
			"%s: %s 血条缺少边框或圆角" % [tag, side])
	var hand_art_found := _has_flat_card_art(battle._hand_row)
	for card in cards:
		for child in card.get_children():
			if child is TextureRect and child.texture != null and child.texture.resource_path.contains("card_art_redrawn/"):
				hand_art_found = true
				_check(child.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED and not child.clip_contents,
					"%s: 手牌卡图应保持等比显示且不裁切" % tag)
				_check(Rect2(Vector2.ZERO, card.size).encloses(child.get_rect()) and child.size.y >= card.size.y * 0.55,
					"%s: 手牌插图越界或过小" % tag)
	var board_art_found := false
	for cell in battle._cell_nodes.values():
		for child in cell.get_children():
			if child is TextureRect and child.texture != null and child.texture.resource_path.contains("card_art_redrawn/"):
				board_art_found = true
				_check(child.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED and not child.clip_contents,
					"%s: 棋盘卡图应保持等比显示且不裁切" % tag)
				_check(Rect2(Vector2.ZERO, cell.size).encloses(child.get_rect()), "%s: 棋子越过排位" % tag)
	_check(hand_art_found and board_art_found, "%s: 手牌应使用卡牌插画，棋子应使用专属卡图" % tag)
	_check(battle._arena_bg.position.y <= 0.0 and battle._arena_bg.position.y + battle._arena_bg.size.y >= battle._r_preview.position.y,
		"%s: 对战背景应覆盖顶部安全区到信息栏" % tag)


func _has_flat_card_art(node: Node) -> bool:
	if node.get_script() == preload("res://scripts/ui/kp_card_art.gd"):
		return true
	for child in node.get_children():
		if _has_flat_card_art(child):
			return true
	return false


func _check_hand_layout(battle, sz: Vector2i, count: int) -> void:
	var tag := "%dx%d %d 张" % [sz.x, sz.y, count]
	var scroll: ScrollContainer = battle._hand_scroll
	var row: Control = battle._hand_row
	var cards := row.get_children()
	_check(cards.size() == count, "%s: 实际渲染 %d 张" % [tag, cards.size()])
	if cards.size() != count:
		return
	var view := Rect2(Vector2.ZERO, Vector2(scroll.size.x, row.size.y))
	var scroll_inverse := scroll.get_global_transform().affine_inverse()
	var bottom := 0.0
	var peek := 0.0
	for i in cards.size():
		var card: Control = cards[i]
		var to_view := scroll_inverse * card.get_global_transform()
		var bounds := Rect2(to_view * Vector2.ZERO, Vector2.ZERO)
		for point in [Vector2(card.size.x, 0), card.size, Vector2(0, card.size.y)]:
			bounds = bounds.expand(to_view * point)
		_check(card.size.y <= view.size.y and bounds.position.y >= 3.9 and bounds.end.y <= view.end.y - 3.9,
			"%s: 第 %d 张牌的旋转范围超出上下留边 %s" % [tag, i + 1, str(bounds)])
		if i < 5:
			_check(bounds.position.x >= -0.1 and bounds.end.x <= view.end.x + 0.1,
				"%s: 第 %d 张牌的旋转范围超出视口 %s" % [tag, i + 1, str(bounds)])
			bottom = maxf(bottom, bounds.end.y)
		else:
			peek = view.intersection(bounds).size.x
			_check(peek > 0.0 and peek <= 24.0 and peek * battle._frame.scale.x <= 24.0,
				"%s: 第六张露出 %.2fpx" % [tag, peek])
	var gap: float = battle._r_action.position.y - scroll.position.y - bottom
	_check(gap >= 0.0 and gap <= 24.01 and gap * battle._frame.scale.y <= 24.01,
		"%s: 卡底离行动区 %.2fpx" % [tag, gap])
	var middle: Control = cards[2]
	var left: Control = cards[0]
	var right: Control = cards[4]
	var outer_angle := minf(absf(left.rotation), absf(right.rotation))
	var sag := minf(left.position.y, right.position.y) - middle.position.y
	_check(absf(middle.rotation) < 0.01 and is_equal_approx(left.rotation, -battle.HAND_ARC_ANGLE) and is_equal_approx(right.rotation, battle.HAND_ARC_ANGLE) and outer_angle > 0.1,
		"%s: 外侧角度 %.3f rad，中间角度 %.3f rad" % [tag, outer_angle, middle.rotation])
	_check(sag >= battle.HAND_ARC_SAG and sag >= 10.0, "%s: 弧形纵向落差 %.2fpx" % [tag, sag])
	print("[fit] %s 卡高=%.2f 卡底间距=%.2f (屏幕 %.2fpx) 露边=%.2f 外侧=%.3f rad 落差=%.2f" %
		[tag, middle.size.y, gap, gap * battle._frame.scale.y, peek, outer_angle, sag])


func DESIGN_W(battle) -> float:
	return battle.DESIGN.x
