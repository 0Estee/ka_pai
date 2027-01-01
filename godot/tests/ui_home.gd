## 首页自检：同屏选择阵营和难度、返回、确认开局及其余入口。
extends SceneTree

const KPHome := preload("res://scripts/ui/kp_home.gd")
const U := preload("res://scripts/ui/kp_ui.gd")

var home
var started: Array = []
var problems: Array = []


func _initialize() -> void:
	await process_frame
	home = KPHome.new()
	home.start_requested.connect(_on_start)
	root.add_child(home)
	home.size = home.DESIGN
	home._fit()

	print("== 首页：主菜单")
	var f0 := Engine.get_process_frames()
	await _wait_ready(300)
	print("  开场 %d 帧后稳定；选项 %d 个" %
		[Engine.get_process_frames() - f0, home._items.size()])
	_expect(home._items.size() == 4 and home._library_btn.visible, "一级应单独展示普通对局、强化、设置和更多")
	_expect(str(home._cover_image.texture.resource_path).ends_with("royal/home.webp"), "首页应保留原标题与城市背景")
	_expect(_find("level", "forge") != null, "强化入口应独立于普通对局")
	_expect(_find("level", "setup") != null and _find("start", "") == null, "首页应先进入开局选择")
	home._open_library()
	_expect(home._library.visible and home._library.get_child_count() > 0, "图鉴入口应先显示卡牌分类")
	var unit_group: Button = _find_button(home._library, "单位牌")
	_expect(unit_group != null, "图鉴缺少单位牌分类")
	if unit_group != null:
		unit_group.pressed.emit()
		await process_frame
		var list_panel: Control = home._library.get_child(0)
		_expect(list_panel.get_child_count() >= 5, "类别页应显示滚动卡牌列表")
		var list_button := _find_button(list_panel, "费用")
		_expect(list_button != null, "类别页没有可点卡牌")
		if list_button != null:
			list_button.pressed.emit()
			await process_frame
			var close := _find_button(home._library, "关闭")
			_expect(close != null and home._library.get_child_count() == 1, "点击卡牌应打开详情")
			if close != null:
				close.pressed.emit()
			await process_frame
		home._library.hide()
	for item in home._items:
		_expect(item.subtitle == "" and item.payload not in ["faction", "difficulty"], "首页应移除副标题和独立选项")
	_expect(_find("level", "seed") == null, "一级里不该再有「种子」（作者 2026-11-08：前面不要有种子）")
	_check_layout("一级")

	# 「更多」二级：回放/联机/登录/靶场/观战
	var more = _find("level", "more")
	_expect(more != null, "一级应有「更多」入口")
	if more != null:
		await _click(more)
		await _wait_ready(400)
		_expect(home._level == "more", "点「更多」后应在 more 层，实得 %s" % home._level)
		_expect(home._items.size() == 5, "更多层应有 5 项，实得 %d" % home._items.size())
		for w in ["replay", "online", "login", "range", "spectate"]:
			_expect(_find("page", w) != null, "更多层里找不到「%s」" % w)
		_check_layout("更多层")
		home._back()
		_expect(home._level == "root", "从更多层点空白应回一级，实得 %s" % home._level)
		home._open_library()
		_expect(not home._library.visible, "返回手势结束后的同一触控不能穿透打开卡牌图鉴")
		await _wait_ready(400)
	await _click(_find("level", "forge"))
	await _wait_ready(300)
	_expect(home._level == "forge", "强化入口应进入独立模式菜单")
	_expect(_find("start_forge", "start_forge") != null, "强化菜单应提供强化 AI 对决")
	_expect(_find("page", "online_forge") != null and _find("page", "range_forge") != null and
		_find("page", "forge_workshop") != null, "强化菜单应提供强化联机、强化靶场和强化工坊")
	await _click(_find("start_forge", "start_forge"))
	await _wait_ready(300)
	_expect(home._level == "setup" and home._mode == "forge", "强化 AI 入口应进入独立强化开局选择")
	home._back()
	await _wait_ready(300)
	_expect(home._level == "root", "强化开局选择应可返回首页")

	await _click(_find("level", "setup"))
	await _wait_ready(300)
	_expect(home._level == "setup" and home._setup_sheet.visible and home._back_btn.visible, "进入开局选择失败")
	_expect(not home._library_btn.visible and not home._items_root.get_children().any(func(n): return n.get_script() == preload("res://scripts/ui/kp_orb.gd")), "开局页不应遮挡选项")
	_check_layout("开局选择")
	_check_choices("pick_faction", 13, home._faction_key)
	_check_choices("pick_difficulty", 5, home._difficulty_key)
	var old_difficulty := KPHome.SET.difficulty()
	await _click(_find("pick_faction", "sword"))
	await _click(_find("pick_difficulty", "hard"))
	for frame in 40:
		await process_frame
	_expect(started.is_empty() and home._level == "setup", "更换选项不应开局或跳转")
	_expect(not home._cfg_out.has("seed"), "默认种子应为随机")
	_check_choices("pick_faction", 13, "sword")
	_check_choices("pick_difficulty", 5, "hard")
	_expect(home._selection_plates.has("pick_faction") and home._selection_plates.has("pick_difficulty"), "阵营和难度应分别有可移动选中底板")
	var faction_plate: Control = home._selection_plates.get("pick_faction")
	var selected_faction = _find("pick_faction", "sword")
	_expect(faction_plate.position.distance_to(selected_faction.position + Vector2(5, 9)) < 1.0, "阵营选中底板应跟随所选项")
	home._back_btn.pressed.emit()
	await _wait_ready(400)
	_expect(home._level == "root" and not home._back_btn.visible, "应回到首页")
	_expect(KPHome.SET.difficulty() == old_difficulty, "返回不应写入难度")
	await _click(_find("level", "setup"))
	await _wait_ready(300)
	_check_choices("pick_faction", 13, "sword")
	_check_choices("pick_difficulty", 5, "hard")
	var s = _find("start", "")
	_expect(s != null, "开局设置里找不到确认开局")
	var t2 := Engine.get_process_frames()
	var ms2 := Time.get_ticks_msec()
	await _click(s)
	for i in 400:
		await process_frame
		if started.size() > 0:
			break
	print("  开始对局用了 %d 帧 / %d ms；收到 %d 次 start_requested" % [Engine.get_process_frames() - t2, Time.get_ticks_msec() - ms2, started.size()])
	_expect(started.size() == 1, "应只发 1 次 start_requested，实得 %d" % started.size())
	if started.size() > 0:
		var rec: Dictionary = started[0]
		var cfg: Dictionary = rec.cfg
		print("  cfg=%s" % str(cfg))
		print("  交接时幕布 alpha=%.2f" % float(rec.flash))
		_expect(float(rec.flash) > 0.95, "交接时整屏应已刷白，实际 alpha=%.2f" % float(rec.flash))
		_expect(int(cfg.get("seed", 0)) > 0, "随机种子应已落地（>0），实得 %s" % str(cfg.get("seed")))
		_expect(str(cfg.get("difficulty", "")) == "hard", "难度应传 hard")
		_expect(str(cfg.get("humanFaction", "")) == "sword", "人方阵营应传 sword")
		_expect(str(cfg.get("aiFaction", "")) != "sword", "对手阵营不该和玩家一样")
		_expect(int(cfg.get("deckSize", 0)) == 80, "牌库应 80 张")
		_expect(int(cfg.get("humanSide", -1)) == 0, "人类应坐 0 号位")

	var forge_home := KPHome.new()
	forge_home.anim = 0.0
	var forge_starts: Array = []
	forge_home.start_requested.connect(func(cfg: Dictionary): forge_starts.append(cfg))
	root.add_child(forge_home)
	forge_home.size = forge_home.DESIGN
	forge_home._fit()
	await _wait_ready_of(forge_home, 300)
	await _click(_find_in(forge_home, "level", "forge"))
	await _wait_ready_of(forge_home, 300)
	await _click(_find_in(forge_home, "start_forge", "start_forge"))
	await _wait_ready_of(forge_home, 300)
	await _click(_find_in(forge_home, "start", ""))
	_expect(forge_starts.size() == 1 and str(forge_starts[0].get("mode", "")) == "forge",
		"强化 AI 对决应输出 mode=forge")
	forge_home.queue_free()
	await process_frame

	# 按压动效（作者 2026-11-08）：按下瞬间缩、松开弹回
	var hp = KPHome.new()
	hp.anim = 0.0
	root.add_child(hp)
	hp.size = hp.DESIGN
	hp._fit()
	await process_frame
	await process_frame
	var pit = null
	for x in hp._items:
		if str(x.action) == "level" and str(x.payload) == "more":
			pit = x
	_expect(pit != null, "按压自检找不到「更多」")
	if pit != null:
		hp._busy = true      # 只测按压，不让它真的进二级（进了会把节点 free 掉）
		var down := InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = pit.get_global_rect().get_center()
		pit.gui_input.emit(down)
		for i in 6:
			await process_frame
		var sx := 1.0
		if not is_instance_valid(pit):
			problems.append("按压自检：控件在按下后就被销毁了")
		else:
			sx = pit.scale.x
		var up2 := InputEventMouseButton.new()
		up2.button_index = MOUSE_BUTTON_LEFT
		up2.pressed = false
		up2.position = down.position
		if is_instance_valid(pit):
			pit.gui_input.emit(up2)
		for i in 24:
			await process_frame
		var sx2: float = pit.scale.x if is_instance_valid(pit) else 1.0
		print("  按压动效：按下 scale=%.3f / 松开后 scale=%.3f" % [sx, sx2])
		_expect(sx < 0.99, "按下应缩到 1.0 以下，实得 %.3f" % sx)
		if is_instance_valid(pit):
			_expect(pit.scale.x > 0.99, "松开应弹回 1.0，实得 %.3f" % pit.scale.x)
	hp.queue_free()
	await process_frame

	# 菜单应原地切换
	var hb = KPHome.new()
	hb.anim = 1.0
	root.add_child(hb)
	hb.size = hb.DESIGN
	hb._fit()
	await _wait_ready_of(hb, 300)
	var nodes: Array = []
	var d0: Array = []
	for x in hb._items:
		nodes.append(x)
		d0.append(x.position)
	var pick = null
	for x in hb._items:
		if str(x.action) == "level" and str(x.payload) == "more":
			pick = x
	_expect(pick != null, "菜单自检找不到「更多」")
	if pick != null:
		hb._on_item_picked(pick)
		var peak := 0
		var left := nodes.size()
		for step in 40:
			for i in 6:
				await process_frame
			var moving := 0
			var alive := 0
			for i in nodes.size():
				var nd = nodes[i]
				if nd != null and is_instance_valid(nd):
					alive += 1
					var d1: float = nd.position.distance_to(d0[i])
					if d1 > 0.5:
						moving += 1
			peak = maxi(peak, moving)
			left = alive
			if alive == 0:
				break
		print("  原地切换：同屏最多 %d/%d 个选项出现位移，收尾剩余 %d" % [peak, nodes.size(), left])
		_expect(peak == 0, "菜单切换不应飞入，有 %d 个在动" % peak)
		_expect(left == 0, "上一级菜单应清除，还剩 %d 个" % left)
	hb.queue_free()
	await process_frame

	# 二级页面入口：强化、靶场与观战都从独立入口进入
	for pair in [["settings", "设 置", "root"], ["online", "联 机", "more"], ["replay", "回 放", "more"],
			["login", "登 录", "more"], ["range", "靶 场", "more"],
			["spectate", "观 战", "more"]]:
		var h = KPHome.new()
		h.anim = 0.0
		var got: Array = []
		h.open_page.connect(func(page_name: String): got.append(page_name))
		root.add_child(h)
		h.size = h.DESIGN
		h._fit()
		await process_frame
		if str(pair[2]) == "more":
			await _wait_ready_of(h, 300)
			var ml = null
			for x in h._items:
				if str(x.action) == "level" and str(x.payload) == "more":
					ml = x
			if ml != null:
				h._busy = false
				await _click(ml)
				await _wait_ready_of(h, 400)
		var ent = null
		for x in h._items:
			if str(x.action) == "page" and str(x.payload) == pair[0]:
				ent = x
		_expect(ent != null, "%s 里应有「%s」入口" % [pair[2], pair[1]])
		if ent != null:
			_expect(str(ent.title) == pair[1], "「%s」标题应为 %s，实得 %s" % [pair[1], pair[1], str(ent.title)])
			await _click(ent)
			_expect(got.size() == 1 and str(got[0]) == pair[0],
				"点「%s」应发 1 次 open_page(%s)，实得 %s" % [pair[1], pair[0], str(got)])
		h.queue_free()
		await process_frame
	print("  二级页面入口 OK（一级 1 个 + 更多 6 个）")

	if problems.is_empty():
		print("首页动画自检：problems=0")
		quit(0)
	else:
		for p in problems:
			print("  PROBLEM %s" % p)
		print("首页动画自检：problems=%d" % problems.size())
		quit(1)


func _on_start(cfg: Dictionary) -> void:
	started.append({"cfg": cfg, "flash": home._flash.modulate.a})


func _expect(ok: bool, msg: String) -> void:
	if not ok:
		problems.append(msg)


func _wait_ready_of(h, max_frames: int) -> void:
	for i in max_frames:
		await process_frame
		if is_instance_valid(h) and h._ready_level and not h._busy:
			return
	problems.append("等不到 _ready_level（level=%s busy=%s）" % [h._level, str(h._busy)])


func _wait_ready(max_frames: int) -> void:
	for i in max_frames:
		await process_frame
		if is_instance_valid(home) and home._ready_level and not home._busy:
			return
	problems.append("等不到 _ready_level（level=%s busy=%s）" % [home._level, str(home._busy)])


func _find(action: String, payload: String):
	for it in home._items:
		if it == null or not is_instance_valid(it):
			continue
		if str(it.action) == action and str(it.payload) == payload:
			return it
	return null


func _find_button(node: Node, text_contains: String) -> Button:
	for child in node.get_children():
		if child is Button and (str(child.text).contains(text_contains) or child.accessibility_name.contains(text_contains)):
			return child
		var nested := _find_button(child, text_contains)
		if nested != null:
			return nested
	return null


func _find_in(h, action: String, payload: String):
	for it in h._items:
		if it == null or not is_instance_valid(it):
			continue
		if str(it.action) == action and str(it.payload) == payload:
			return it
	return null


func _check_choices(action: String, count: int, selected: String) -> void:
	var total := 0
	var picks: Array = []
	for option in home._items:
		if option.action == action:
			total += 1
			_expect(option.payload != "" and not option._plate.visible, "選项应由共享滑动底板高亮")
			if option.selected:
				picks.append(option.payload)
	_expect(total == count and picks == [selected], "%s 数量或选中项不符 %d %s" % [action, total, picks])


func _check_layout(name: String) -> void:
	var used: Array[Rect2] = []
	if home._library_btn.visible:
		used.append(home._library_btn.get_rect())
	for it in home._items:
		var rect: Rect2 = it.get_rect()
		_expect(Rect2(Vector2.ZERO, home.DESIGN).encloses(rect), "%s 有选项越界 %s" % [name, rect])
		for other in used:
			_expect(not rect.intersects(other), "%s 有选项重叠 %s %s" % [name, rect, other])
		used.append(rect)


## 真点：走控件自己的 gui_input（和真机触摸同一条路）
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
