## 首页与卡牌图鉴。冷启动播放一次开场。
class_name KPHome
extends Control

signal start_requested(cfg: Dictionary)
## 要去二级页面（设置 / 回放 / 联机）
signal open_page(page: String)

const R := preload("res://scripts/ui/kp_royal.gd")
const U := preload("res://scripts/ui/kp_ui.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")
const ITEM := preload("res://scripts/ui/kp_orb_item.gd")
const SET := preload("res://scripts/ui/kp_settings.gd")

const DESIGN := Vector2(720, 1280)

## 速度倍率：0 = 全静止（自检/截图用），1 = 正常，2 = 慢放
var anim := 1.0

var _frame: Control
var _items_root: Control
var _shade: ColorRect
var _library: ColorRect
var _selection_plates: Dictionary = {}
var _library_btn: Button
var _flash: ColorRect
var _crumb: Label
var _setup_sheet: TextureRect
var _account_btn: Button
var _notice_btn: Button
var _back_btn: Control
var _announcement: ColorRect
var _more_sheet: NinePatchRect
var _forge_sheet: NinePatchRect
var _cover: Control
var _cover_image: TextureRect
var _wings: Array[TextureRect] = []
var _menu_shift := 0.0
var _click_area: Control
var _items: Array = []
var _level := "root"
var _busy := false
var _ready_level := false
var _faction_key := "demon"   # 作者 2026-11-08：阵营没有中立了，默认恶魔
var _difficulty_key := "normal"
var _mode := "normal"
var _started := false
var _cfg_out: Dictionary = {}
var _input_block_until := 0
var intro := false
var _book: Control
var _opening: Tween
var _group := "单位牌"
var _scroll_pos := 0
var _reading := false
var _catalog_scroll: ScrollContainer


func _ready() -> void:
	size = get_viewport_rect().size
	var dk := SET.difficulty()
	if dk != "":
		for diff in DATA.difficulties():
			if diff.key == dk:
				_difficulty_key = dk
				break
	_build()
	resized.connect(_fit)
	get_viewport().size_changed.connect(_resize_screen)
	_fit()


func _resize_screen() -> void:
	size = get_viewport_rect().size
	_fit()


func _fit() -> void:
	if size.x < 1 or size.y < 1:
		return
	var safe := R.safe_rect(self)
	var s := minf(safe.size.x / DESIGN.x, safe.size.y / DESIGN.y)
	_frame.scale = Vector2.ONE * s
	_frame.position = safe.get_center() - DESIGN * s * 0.5
	var extra := maxf(0, safe.size.y / s - DESIGN.y)
	_menu_shift = extra * 0.26
	_account_btn.position = Vector2(6, 5 - extra * 0.5 + minf(40, extra * 0.1))
	_notice_btn.position = Vector2(609, _account_btn.position.y)
	_library_btn.position.y = 1110 + _menu_shift
	if _level == "root":
		for item in _items:
			var target: Vector2 = item.get_meta("base")
			item.position = target + Vector2(0, _menu_shift)

	# 画面和模态遮罩延伸到物理屏幕边缘，交互区保持居中。
	var full := Rect2(-_frame.position / s, size / s)
	for layer in [_shade, _flash, _library, _announcement, _click_area]:
		layer.position = full.position
		layer.size = full.size
		layer.set_meta("decor", true)
	_fit_cover(full)
	if is_instance_valid(_book):
		var book_size := Vector2(full.size.x, full.size.x * 2400.0 / 1080.0)
		if book_size.y < full.size.y:
			book_size = Vector2(full.size.y * 1080.0 / 2400.0, full.size.y)
		_book.position = full.get_center() - book_size * 0.5
		_book.size = book_size
	_center_panels()


func _center_panels() -> void:
	for layer in [_announcement, _library]:
		for panel in layer.get_children():
			panel.position = (DESIGN - panel.size) * 0.5 - layer.position


func _build_cover() -> void:
	_cover = Control.new()
	_cover.set_meta("decor", true)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_cover)
	_cover_image = TextureRect.new()
	_cover_image.texture = preload("res://assets/ui/royal/home.webp")
	_cover_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cover_image.stretch_mode = TextureRect.STRETCH_SCALE
	_cover_image.position = Vector2.ZERO
	_cover_image.size = Vector2(720, 1800)
	_cover_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(_cover_image)
	_cover_image.set_meta("decor", true)
	# The title is already part of the original home artwork. Keep its composition.
	var lower_scene := TextureRect.new()
	var lower_texture := AtlasTexture.new()
	lower_texture.atlas = preload("res://assets/backgrounds/castle_garden_long.jpg")
	lower_texture.region = Rect2(0, 471, 1080, 1929)
	lower_scene.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lower_scene.texture = lower_texture
	lower_scene.position = Vector2(0, 514)
	lower_scene.size = Vector2(720, 1286)
	lower_scene.set_meta("decor", true)
	lower_scene.stretch_mode = TextureRect.STRETCH_SCALE
	var blend := Shader.new()
	blend.code = "shader_type canvas_item; varying float local_y; void vertex(){ local_y = VERTEX.y; } void fragment() { vec4 c = texture(TEXTURE, UV) * COLOR; c.a *= smoothstep(0.0, 96.0, local_y); c.rgb *= 1.0 - 0.38 * smoothstep(440.0, 660.0, local_y); COLOR = c; }"
	var blend_material := ShaderMaterial.new()
	blend_material.shader = blend
	lower_scene.material = blend_material
	lower_scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(lower_scene)
	for i in 2:
		var texture := AtlasTexture.new()
		texture.atlas = preload("res://assets/ui/royal/wings.webp")
		texture.region = Rect2(i * 90, 0, 90, 675)
		texture.filter_clip = true
		var wing := TextureRect.new()
		wing.texture = texture
		wing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wing.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wing.set_meta("decor", true)
		_cover.add_child(wing)
		_wings.append(wing)


func _fit_cover(full: Rect2) -> void:
	# 原始封面比 9:16 更长，按屏幕比例露出延展区域。
	var reveal := minf(220, maxf(0, full.size.y - DESIGN.y) * 0.42)
	var zoom := maxf(1, full.size.y / _cover_image.size.y)
	_cover.scale = Vector2.ONE * zoom
	_cover.position = Vector2(DESIGN.x * (1 - zoom) * 0.5, full.position.y + maxf(reveal - 220, full.size.y - _cover_image.size.y * zoom))
	for i in 2:
		var gap := _cover.position.x - full.position.x if i == 0 else full.end.x - _cover.position.x - DESIGN.x * zoom
		var width := maxf(0, gap / zoom)
		_wings[i].visible = width > 0
		_wings[i].position.x = -width if i == 0 else DESIGN.x
		_wings[i].size = Vector2(width, _cover_image.size.y)


# ── 搭骨架 ───────────────────────────────────────────────────────────────────

func _build() -> void:
	R.landscape(self, Color("1c0e2235"))

	_frame = Control.new()
	_frame.size = DESIGN
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)

	_build_cover()
	_shade = ColorRect.new()
	_shade.size = DESIGN
	_shade.color = Color("150f20a0")
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_shade)

	# 点空白处返回上一层
	_click_area = Control.new()
	_click_area.size = DESIGN
	_click_area.mouse_filter = Control.MOUSE_FILTER_STOP
	U.on_click(_click_area, _back)
	_frame.add_child(_click_area)

	_account_btn = R.button(_frame, "账号", Rect2(6, 4, 105, 68), func(): open_page.emit("login"))
	_notice_btn = R.button(_frame, "公告", Rect2(609, 4, 105, 68), _toggle_announcement)
	_crumb = R.caption(_frame, "", Rect2(0, 226, 720, 68), 30)

	_setup_sheet = R.parchment(_frame, Vector2(27, 95))
	_setup_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	R.caption(_setup_sheet, "选择阵营", Rect2(40, 32, 586, 76), 39, R.INK, 0)
	R.caption(_setup_sheet, "选择难度", Rect2(40, 573, 586, 68), 37, R.INK, 0)

	_more_sheet = R.folio(_frame, Rect2(30, 152, 660, 964), "更多玩法")
	R.rule(_more_sheet, 62, 352, 536)
	R.rule(_more_sheet, 62, 642, 536)
	_forge_sheet = R.folio(_frame, Rect2(30, 152, 660, 964), "强化模式")
	R.rule(_forge_sheet, 62, 352, 536)
	R.rule(_forge_sheet, 62, 642, 536)

	# 选项层
	_items_root = Control.new()
	_items_root.size = DESIGN
	_items_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_items_root)

	_back_btn = R.button(_frame, "‹ 返回", Rect2(8, 224, 138, 72), _back)
	_library_btn = R.button(_frame, "卡牌图鉴", Rect2(255, 1110, 210, 90), _open_library)
	_library_btn.add_theme_font_size_override("font_size", 29)

	# 最后一层：过场遮罩
	_flash = ColorRect.new()
	_flash.color = Color("2b1714")
	_flash.position = Vector2.ZERO
	_flash.size = DESIGN
	_flash.modulate.a = 0.0
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_flash)

	_announcement = ColorRect.new()
	_announcement.color = Color("1f0e1bb8")
	_announcement.hide()
	_frame.add_child(_announcement)
	var notice := R.folio(_announcement, Rect2(0, 0, 580, 560), "公 告")
	R.figure(notice, "U470", Rect2(183, 86, 214, 163))
	R.rule(notice, 80, 274, 420)
	R.caption(notice, "暂无公告", Rect2(40, 300, 500, 72), 31, R.INK, 0)
	R.button(notice, "关 闭", Rect2(145, 412, 290, 88), _toggle_announcement, true)

	_library = ColorRect.new()
	_library.color = Color("170d16d9")
	_library.size = DESIGN
	_library.hide()
	_frame.add_child(_library)
	_fit()
	_spawn_level("root")
	if intro:
		_open_book()


func _open_library() -> void:
	if _busy or _level != "root" or Time.get_ticks_msec() < _input_block_until:
		return
	_announcement.hide()
	_show_library_categories()


func _clear_library() -> void:
	for child in _library.get_children():
		_library.remove_child(child)
		child.queue_free()
	_library.show()


func _show_library_categories() -> void:
	_show_library_group(_group, _scroll_pos)


func _show_library_group(kind_name: String, offset := 0) -> void:
	_clear_library()
	_group = kind_name
	_reading = false
	_scroll_pos = offset
	var panel := R.folio(_library, Rect2(24, 58, 672, 1164), "卡牌图鉴")
	R.reveal(panel, anim)
	var groups := ["单位牌", "锦囊牌", "超能力", "令牌"]
	for i in groups.size():
		var tab := R.button(panel, groups[i], Rect2(39 + i * 149, 82, 146, 68),
			_show_library_group.bind(groups[i]), groups[i] == _group)
		tab.add_theme_font_size_override("font_size", 25)
		if groups[i] != _group:
			for state in ["font_color", "font_hover_color", "font_pressed_color"]:
				tab.add_theme_color_override(state, R.INK)
			tab.add_theme_constant_override("outline_size", 0)
	var scroll := ScrollContainer.new()
	_catalog_scroll = scroll
	scroll.position = Vector2(46, 170)
	scroll.size = Vector2(580, 856)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 16)
	scroll.add_child(list)
	var sections := {"": []}
	for f in DATA.factions():
		sections[f.key] = []
	for id in DATA.catalog_ids():
		var def := DATA.card(id)
		if DATA.catalog_group(def) == kind_name:
			sections[DATA.catalog_faction(def)].append(id)
	var ids: Array = []
	for section in sections.values():
		ids.append_array(section)
	var index := 0
	for key in sections:
		var section: Array = sections[key]
		if section.is_empty():
			continue
		if kind_name in ["超能力", "令牌"]:
			var header := Control.new()
			header.custom_minimum_size = Vector2(556, 54)
			list.add_child(header)
			R.rule(header, 10, 27, 155)
			R.rule(header, 391, 27, 155)
			R.caption(header, "普通令牌" if key == "" else DATA.faction_name(key), Rect2(165, 0, 226, 54), 27, R.INK, 0)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 11)
		grid.add_theme_constant_override("v_separation", 12)
		list.add_child(grid)
		for id in section:
			R.tile(grid, id, Vector2(178, 251), _show_card.bind(ids, index))
			index += 1
	scroll.set_deferred("scroll_vertical", offset)
	R.button(panel, "关闭图鉴", Rect2(190, 1043, 292, 78), _close_library, true)
	_center_panels()


func _close_library() -> void:
	if not _reading and is_instance_valid(_catalog_scroll):
		_scroll_pos = _catalog_scroll.scroll_vertical
	R.dismiss(_library, anim, false)
	_input_block_until = Time.get_ticks_msec() + 300


func _show_card(ids: Array, index: int) -> void:
	if not _reading and is_instance_valid(_catalog_scroll):
		_scroll_pos = _catalog_scroll.scroll_vertical
	_reading = true
	_clear_library()
	var id := str(ids[index])
	var def := DATA.card(id)
	var key := DATA.catalog_faction(def)
	var kind := R.kind(def)
	if _group in ["超能力", "令牌"]:
		kind = ("普通" if key == "" else DATA.faction_name(key)) + _group + " · " + kind
	R.detail(_library, id, def, "%s　·　%d / %d" % [kind, index + 1, ids.size()], _show_library_categories,
		func(delta): _show_card(ids, posmod(index + delta, ids.size())))
	R.reveal(_library.get_child(0), anim)
	_center_panels()


func _toggle_announcement() -> void:
	if _announcement.visible:
		_announcement.mouse_filter = Control.MOUSE_FILTER_STOP
		var tw := _announcement.create_tween()
		tw.tween_property(_announcement,"modulate:a",0.0,_T(0.14))
		tw.tween_callback(_announcement.hide)
	else:
		_announcement.show()
		_announcement.modulate.a = 1
		R.reveal(_announcement.get_child(0),anim)


# ── 关卡规格 ─────────────────────────────────────────────────────────────────

func _spec(level: String) -> Array:
	if level == "setup":
		var out: Array = []
		var factions := DATA.factions()
		var diffs := DATA.difficulties()
		# 末行四个阵营，其余行均匀居中。
		var offset := 0
		var rows := ceili(factions.size() / 4.0)
		for row in rows:
			var count := floori(float(factions.size() - offset) / (rows - row))
			for col in count:
				var entry: Dictionary = factions[offset + col]
				var x := 360.0 + (col - (count - 1) * 0.5) * 148.0
				out.append({"action": "pick_faction", "payload": str(entry.key), "title": str(entry.name),
					"rect": Rect2(x - 70, 252 + 100 * row, 140, 88), "selected": entry.key == _faction_key})
			offset += count
		var step := 590.0 / diffs.size()
		for i in diffs.size():
			var d: Dictionary = diffs[i]
			out.append({"action": "pick_difficulty", "payload": str(d.key), "title": str(d.name),
				"rect": Rect2(68 + step * i, 749, step - 6, 86), "selected": d.key == _difficulty_key})
		out.append({"action": "start", "title": "确认开局", "rect": Rect2(174, 922, 372, 104)})
		return out
	if level == "more":
		var entries := [
			["replay", "回 放", "U208"], ["online", "联 机", "U480"],
			["login", "登 录", "K14"], ["range", "靶 场", "U393"],
			["spectate", "观 战", "E01"],
		]
		var cards: Array = []
		for i in entries.size():
			var e: Array = entries[i]
			var x := 94.0 + 292.0 * float(i % 2) if i < 4 else 240.0
			var y := 232.0 + 290.0 * floori(float(i) / 2.0) if i < 4 else 812.0
			cards.append({"action": "page", "payload": e[0], "title": e[1], "art": e[2],
				"rect": Rect2(x, y, 240, 254)})
		return cards
	if level == "forge":
		var entries := [
			["start_forge", "强化 AI 对决", "U429"],
			["online_forge", "强化联机", "U480"],
			["range_forge", "强化靶场", "U393"],
			["forge_workshop", "强化工坊", "U429"],
		]
		var cards: Array = []
		for i in entries.size():
			var e: Array = entries[i]
			var action := "start_forge" if e[0] == "start_forge" else "page"
			cards.append({"action": action, "payload": e[0], "title": e[1], "art": e[2],
				"rect": Rect2(94 + 292 * (i % 2), 232 + 290 * floori(i / 2.0), 240, 254)})
		return cards
	return [
		{"action": "level", "payload": "setup", "title": "普通对局", "emphasized": true,
			"rect": Rect2(124, 936, 472, 104)},
		{"action": "level", "payload": "forge", "title": "强化模式",
			"rect": Rect2(244, 1046, 232, 60)},
		{"action": "page", "payload": "settings", "title": "设 置", "rect": Rect2(64, 1110, 178, 90)},
		{"action": "level", "payload": "more", "title": "更 多", "rect": Rect2(478, 1110, 178, 90)},
	]


# ── 一级 → 二级 ──────────────────────────────────────────────────────────────

func _spawn_level(level: String) -> void:
	for plate in _selection_plates.values():
		if plate != null and is_instance_valid(plate):
			plate.queue_free()
	_selection_plates.clear()
	_level = level
	_shade.visible = level != "root"
	_cover.visible = level == "root"
	_more_sheet.visible = level == "more"
	_forge_sheet.visible = level == "forge"
	_setup_sheet.visible = level == "setup"
	_account_btn.visible = level == "root"
	_notice_btn.visible = level == "root"
	_back_btn.position = Vector2(291, 1150) if level in ["setup", "more", "forge"] else Vector2(8, 224)
	_library_btn.visible = level == "root"
	_ready_level = false
	var spec := _spec(level)
	var n := spec.size()
	_crumb.hide()
	for i in n:
		var d: Dictionary = spec[i]
		var item := ITEM.new()
		item.action = str(d.get("action", ""))
		item.payload = str(d.get("payload", ""))
		item.title = str(d.get("title", ""))
		item.subtitle = str(d.get("subtitle", ""))
		item.tint = d.get("tint", U.GOLD)
		item.emphasized = bool(d.get("emphasized", false))
		item.illustration = d.get("art", "")
		item.text_entry = d.has("rect")
		item.selected = d.get("selected", false)
		var rect: Rect2 = d.rect
		item.w = rect.size.x
		item.h = rect.size.y
		var target := rect.position
		_items_root.add_child(item)
		item.set_meta("base", target)
		item.picked.connect(_on_item_picked.bind(item))
		_items.append(item)

		if level == "root":
			target.y += _menu_shift
		item.position = target
	if level == "setup":
		_make_selection_plate()
	_back_btn.visible = level != "root"
	_busy = false
	_ready_level = true


func _make_selection_plate() -> void:
	for action in ["pick_faction", "pick_difficulty"]:
		var selected_item = null
		for item in _items:
			if item.action == action and item.selected:
				selected_item = item
				break
		if selected_item == null:
			continue
		var plate := NinePatchRect.new()
		plate.texture = preload("res://assets/ui/royal/plaque.webp")
		plate.patch_margin_left = 32
		plate.patch_margin_right = 32
		plate.position = selected_item.position + Vector2(5, 9)
		plate.size = selected_item.size - Vector2(10, 18)
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_items_root.add_child(plate)
		_items_root.move_child(plate, 0)
		_selection_plates[action] = plate
	for item in _items:
		if item.action in ["pick_faction", "pick_difficulty"] and item._plate != null:
			item._plate.hide()


func _collapse_items() -> void:
	for node in _items_root.get_children():
		node.hide()
		node.queue_free()
	_items.clear()
	_selection_plates.clear()


func _on_item_picked(item) -> void:
	if _busy or not _ready_level:
		return
	if item == null or not is_instance_valid(item):
		return
	_announcement.hide()
	match str(item.action):
		"level":
			if item.payload == "setup":
				_mode = "normal"
			_go_level(str(item.payload), item)
		"pick_faction", "pick_difficulty":
			if item.action == "pick_faction":
				_faction_key = item.payload
			else:
				_difficulty_key = item.payload
			for option in _items:
				if option.action == item.action:
					option.set_picked(option == item)
					if option._plate != null:
						option._plate.hide()
			_move_selection_plate(item)
		"page":
			var page := str(item.payload)
			if page == "forge_workshop":
				page = "forge"
			_go_page(page, item)
		"start_forge":
			_mode = "forge"
			_go_level("setup", item)
		"mode_forge":
			_mode = "forge"
			_enter_level("setup")
		"start":
			_launch()


func _go_level(level: String, _item) -> void:
	_enter_level(level)


func _go_page(page: String, _item) -> void:
	_busy = true
	open_page.emit(page)


func _move_selection_plate(item) -> void:
	if item == null:
		return
	var plate = _selection_plates.get(str(item.action), null)
	if plate == null or not is_instance_valid(plate):
		return
	var target_pos: Vector2 = item.position + Vector2(5, 9)
	var target_size: Vector2 = item.size - Vector2(10, 18)
	R.slide(plate, Rect2(target_pos, target_size), 0.24 * anim)


func _enter_level(level: String) -> void:
	if _level != "root" and level == "root" and _anim_on():
		var outgoing := Control.new()
		outgoing.size = DESIGN
		_frame.add_child(outgoing)
		for sheet in [_setup_sheet, _more_sheet, _forge_sheet]:
			if sheet.visible:
				var copy: Node = sheet.duplicate(0)
				outgoing.add_child(copy)
		for item in _items_root.get_children():
			item.reparent(outgoing)
		_selection_plates.clear()
		R.dismiss(outgoing, anim)
	_collapse_items()
	_spawn_level(level)
	if level != "root" and _anim_on():
		for win in [_setup_sheet,_more_sheet,_forge_sheet]:
			if win.visible:
				R.reveal(win, anim)
		_shade.modulate.a = 0.0
		create_tween().tween_property(_shade, "modulate:a", 1.0, _T(0.16))


func _launch() -> void:
	if _started or _busy:
		return
	_busy = true
	_ready_level = false
	SET.set_v(SET.DIFFICULTY, _difficulty_key)
	_build_cfg()
	_collapse_items()
	_setup_sheet.hide()
	_back_btn.hide()
	if not _anim_on():
		_emit_start()
		return
	var tw := create_tween()
	tw.tween_property(_flash, "modulate:a", 1.0, _T(0.17))
	tw.tween_callback(_emit_start)


func _emit_start() -> void:
	if _started:
		return
	_started = true
	start_requested.emit(_cfg_out)


func _build_cfg() -> void:
	var seed_v := randi() % 1000000000
	var fs: Array = DATA.factions()
	var ai_key := ""
	if fs.size() > 1:
		var pool: Array = []
		for f in fs:
			if str(f.key) != _faction_key:
				pool.append(str(f.key))
		if pool.size() > 0:
			ai_key = str(pool[randi() % pool.size()])
	_cfg_out = {
		"mode": _mode,
		"seed": seed_v,
		"difficulty": _difficulty_key,
		"humanFaction": _faction_key,
		"aiFaction": ai_key,
		"deckSize": SET.deck_size(),
		"humanSide": 0,
		"pace": SET.ai_pace(),
	}


func _back() -> void:
	if _busy or not _ready_level or _level == "root":
		return
	_enter_level("root")
	_input_block_until = Time.get_ticks_msec() + 300


func navigate_back() -> void:
	if is_instance_valid(_book):
		_finish_intro()
	elif _library.visible:
		if _reading:
			_show_library_categories()
		else:
			_close_library()
	elif _announcement.visible:
		_toggle_announcement()
	else:
		_back()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		navigate_back()


func _open_book() -> void:
	_busy = true
	_book = Control.new()
	_frame.add_child(_book)
	_fit()
	U.on_click(_book, _finish_intro, false)
	_opening = create_tween()
	_opening.tween_interval(_T(0.77))
	for i in 2:
		var leaf := TextureRect.new()
		var art := AtlasTexture.new()
		art.atlas = preload("res://assets/ui/royal/cover.webp")
		art.region = Rect2(i * 540, 0, 540, 2400)
		art.filter_clip = true
		leaf.texture = art
		leaf.mouse_filter = Control.MOUSE_FILTER_IGNORE
		leaf.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_book.add_child(leaf)
		leaf.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		leaf.anchor_left = 0.5 * i
		leaf.anchor_right = 0.5 * (i + 1)
		leaf.modulate = Color("956752")
		leaf.create_tween().tween_property(leaf, "modulate", Color.WHITE, _T(0.48))
		_opening.parallel().tween_property(leaf, "anchor_left", float(i * 2 - 1), _T(0.60)).set_delay(_T(0.77)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_opening.parallel().tween_property(leaf, "anchor_right", float(i * 2 - 1) + 0.5, _T(0.60)).set_delay(_T(0.77)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_opening.chain().tween_callback(_finish_intro)


func _finish_intro() -> void:
	if _opening and _opening.is_valid():
		_opening.kill()
	if is_instance_valid(_book):
		_book.hide()
		_book.queue_free()
		_book = null
	_busy = false
	_input_block_until = Time.get_ticks_msec() + 200


func _T(sec: float) -> float:
	return maxf(0.001, sec * maxf(anim, 0.02))


func _anim_on() -> bool:
	return anim > 0.001
