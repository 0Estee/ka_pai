## Shared painted cards, pieces and touch controls. All text is live game data.
extends RefCounted

const U := preload("res://scripts/ui/kp_ui.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")
const CARD_ART := preload("res://scripts/ui/kp_card_art.gd")
const ROOT := "res://assets/ui/royal/"
const CREAM := Color("ffedc5")
const INK := Color("432416")


static var _bold: FontVariation


static func _emphasize(node: Control) -> void:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = preload("res://assets/theme.tres").default_font
		_bold.variation_embolden = 0.65
	node.add_theme_font_override("font", _bold)


static func picture(parent: Control, key: String, rect: Rect2, aspect := false) -> TextureRect:
	var node := TextureRect.new()
	node.texture = load(ROOT + key + ".webp")
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if aspect else TextureRect.STRETCH_SCALE
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.position = rect.position
	node.size = rect.size
	parent.add_child(node)
	return node


static func caption(parent: Control, value: String, rect: Rect2, fs: int, color := CREAM, edge := 4) -> Label:
	var l := U.label(value, fs, color, HORIZONTAL_ALIGNMENT_CENTER)
	if fs >= 18:
		_emphasize(l)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_text = true
	l.add_theme_color_override("font_outline_color", Color("30180d"))
	l.add_theme_constant_override("outline_size", edge)
	parent.add_child(l)
	l.position = rect.position
	l.size = rect.size
	return l


static func button(parent: Control, title: String, rect: Rect2, cb: Callable, main := false, enabled := true) -> Button:
	var b := Button.new()
	_emphasize(b)
	b.text = title
	b.position = rect.position
	b.size = rect.size
	b.disabled = not enabled
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style: StyleBox = StyleBoxEmpty.new()
		if main:
			var plaque := StyleBoxTexture.new()
			plaque.texture = preload("res://assets/ui/royal/plaque.webp")
			plaque.modulate_color = Color("ac9b86") if state == "disabled" else Color("ddc5a6") if state == "pressed" else Color.WHITE
			style = plaque
		b.add_theme_stylebox_override(state, style)
		b.add_theme_color_override("font_" + state + "_color", CREAM if enabled else Color("d2bda6"))
	b.add_theme_font_size_override("font_size", 32 if main else 24)
	b.add_theme_color_override("font_color", CREAM)
	b.add_theme_color_override("font_outline_color", INK)
	b.add_theme_constant_override("outline_size", 4)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b



# The backdrop fills the viewport. Only interactive content uses the safe rectangle.
static func safe_rect(screen: Control) -> Rect2:
	var bounds := Rect2(Vector2.ZERO, screen.size)
	if OS.get_name() not in ["Android", "iOS"] or screen.get_viewport() != screen.get_tree().root:
		return bounds
	var window := Vector2(DisplayServer.window_get_size())
	var area := Rect2(DisplayServer.get_display_safe_area())
	if not area.has_area() or window.x < 1 or window.y < 1:
		return bounds
	var ratio := screen.size / window
	var safe := bounds.intersection(Rect2(area.position * ratio, area.size * ratio))
	return safe if safe.has_area() else bounds


static func landscape(parent: Control, shade := Color("170e1d70")) -> TextureRect:
	var bg := TextureRect.new()
	bg.texture = preload("res://assets/backgrounds/castle_garden_long.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var tint := ColorRect.new()
	tint.color = shade
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(tint)
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return bg


static func folio(parent: Control, rect: Rect2, title: String) -> NinePatchRect:
	var card := NinePatchRect.new()
	card.texture = preload("res://assets/ui/royal/folio.webp")
	for side in [SIDE_TOP, SIDE_BOTTOM, SIDE_LEFT, SIDE_RIGHT]:
		card.set_patch_margin(side, 56)
	card.position = rect.position
	card.size = rect.size
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(card)
	banner(card, title, rect.size.x * 0.5, 2)
	return card


static func banner(parent: Control, title: String, x: float, y: float) -> void:
	var ribbon := picture(parent, "banner", Rect2(x - 244, y - 50, 488, 140))
	ribbon.set_meta("decor", true)
	var words := caption(parent, title, Rect2(x - 167, y - 44, 334, 82), 40)
	words.set_meta("decor", true)


static func rule(parent: Control, x: float, y: float, length: float) -> void:
	var color := Color("a26631b5")
	var bar := ColorRect.new()
	bar.color = color
	bar.size = Vector2(length, 2)
	bar.position = Vector2(x, y)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
	for end in [0.0, length]:
		var gem := ColorRect.new()
		gem.color = Color("9f6032")
		gem.size = Vector2(9, 9)
		gem.pivot_offset = Vector2(4.5, 4.5)
		gem.rotation = PI / 4
		gem.position = Vector2(x + end - 4.5, y - 3.5)
		gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(gem)


static func selection_plate(parent: Control, height: float) -> NinePatchRect:
	var plate := NinePatchRect.new()
	plate.texture = preload("res://assets/ui/royal/plaque.webp")
	plate.patch_margin_left = 56
	plate.patch_margin_right = 56
	plate.scale = Vector2.ONE * (height / plate.texture.get_height())
	plate.size = Vector2(parent.size.x, height) / plate.scale
	plate.position.y = (parent.size.y - height) * 0.5
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(plate)
	return plate


static func paint_choice(plate: Control, label: Label, selected: bool) -> void:
	plate.visible = selected
	label.add_theme_color_override("font_color", CREAM if selected else INK)
	label.add_theme_constant_override("outline_size", 3 if selected else 0)


static func figure(parent: Control, id: String, rect: Rect2) -> void:
	var art := DATA.redrawn_texture(id)
	if art != null:
		var side := minf(rect.size.x, rect.size.y)
		rect = Rect2(rect.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side)
	# Give transparent cut-outs a stable parchment backing on every screen.
	var backing := Panel.new()
	backing.position = rect.position
	backing.size = rect.size
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backing.add_theme_stylebox_override("panel", U.box(Color("e8ddc4"), 5, Color("8b6945"), 1))
	parent.add_child(backing)
	if art != null:
		var icon := TextureRect.new()
		icon.texture = art
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.position = rect.position + Vector2(3, 3)
		icon.size = rect.size - Vector2(6, 6)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(icon)
	elif ResourceLoader.exists(ROOT + "figures/" + id + ".webp"):
		picture(parent, "figures/" + id, rect.grow(-3), true)
	else:
		caption(parent, str(DATA.card(id).get("name", id)), rect.grow(-3), 18)


static func stat(parent: Control, icon: String, value: String, rect: Rect2) -> void:
	var w := rect.size.x
	var h := rect.size.y
	var side := minf(w * 0.45, h)
	picture(parent, icon, Rect2(rect.position.x, rect.get_center().y - side * 0.5, side, side), true)
	var fs := mini(roundi(h * 0.78), roundi(w * 0.85 / maxi(1, value.length())))
	caption(parent, value, Rect2(rect.position + Vector2(w * 0.39, 0), Vector2(w * 0.61, h)), fs)


static func kind(def: Dictionary) -> String:
	if def.get("rawMaterial", false):
		return "炼药原料"
	return "单位牌" if def.get("type") == "unit" else "锦囊牌"


static func card(parent: Control, id: String, def: Dictionary, cost: float) -> void:
	var w := parent.size.x
	var h := parent.size.y
	picture(parent, "card", Rect2(0, 0, w, h))
	var art := Control.new()
	art.position = Vector2(w * 0.10, h * 0.064)
	art.size = Vector2(w * 0.80, h * 0.55)
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	var illustration = CARD_ART.new()
	illustration.card_id = id
	illustration.faction = str(def.get("faction", ""))
	illustration.kind = "raw" if def.get("rawMaterial", false) else ("unit" if def.get("type") == "unit" else "spell")
	illustration.name_text = str(def.get("name", id))
	illustration.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.add_child(illustration)
	var art_edge := Panel.new()
	art_edge.position = Vector2(w * 0.09, h * 0.061)
	art_edge.size = Vector2(w * 0.82, h * 0.57)
	art_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_edge.add_theme_stylebox_override("panel", U.box(Color(0, 0, 0, 0), 2, Color("614323"), 1.5))
	parent.add_child(art_edge)
	# Keep the coin clear of the centered illustration. The stamped face sits above the rim.
	var coin := w * 0.245
	picture(parent, "coin", Rect2(0, 0, coin, coin))
	var price := U.num(cost)
	var price_size := roundi(coin * minf(0.62, 0.96 / price.length()))
	caption(parent, price, Rect2(0, 0, coin, coin * 0.94), price_size, INK, 0)
	var title := str(def.get("name", id))
	var name_plate := Panel.new()
	name_plate.position = Vector2(w * 0.075, h * 0.608)
	name_plate.size = Vector2(w * 0.85, h * 0.18)
	name_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_plate.add_theme_stylebox_override("panel", U.box(Color("f1d99f"), 3, Color("62421f"), 1.2))
	parent.add_child(name_plate)
	var fs := roundi(minf(w * 0.15, w * 0.76 / maxi(1, title.length())))
	caption(parent, title, Rect2(w * 0.105, h * 0.617, w * 0.79, h * 0.16), fs, INK, 0)
	if def.get("type") == "unit":
		stat(parent, "sword", U.num(def.atk), Rect2(w * 0.11, h * 0.80, w * 0.35, h * 0.15))
		stat(parent, "heart", U.num(def.hp), Rect2(w * 0.535, h * 0.80, w * 0.35, h * 0.15))
	else:
		caption(parent, "原 料" if def.get("rawMaterial", false) else "锦 囊", Rect2(0, h * 0.80, w, h * 0.15), roundi(w * 0.13))


static func piece(cell: Control, id: String, stats: Dictionary, mine: bool) -> void:
	# Leave the top and bottom insets empty even on a short tablet viewport.
	var h := minf(cell.size.y - 8.0, 168.0)
	var w := minf(cell.size.x, h * 1.15)
	var x := (cell.size.x - w) * 0.5
	var y := (cell.size.y - h) * 0.5
	picture(cell, "ally" if mine else "enemy", Rect2(x, y + h * 0.66, w, h * 0.32))
	figure(cell, id, Rect2(x + w * 0.10, y, w * 0.80, h * 0.794))
	stat(cell, "sword", U.num(stats.atk), Rect2(x + w * 0.151, y + h * 0.74, w * 0.34, h * 0.245))
	stat(cell, "heart", U.num(stats.hp), Rect2(x + w * 0.51, y + h * 0.74, w * 0.34, h * 0.245))


static func parchment(parent: Control, pos: Vector2) -> TextureRect:
	var paper := AtlasTexture.new()
	paper.atlas = preload("res://assets/ui/royal/paper.webp")
	paper.region = Rect2(41, 175, 998, 1570)
	var sheet := TextureRect.new()
	sheet.texture = paper
	sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sheet.size = Vector2(666, 1047)
	sheet.position = pos
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sheet)
	return sheet


# A single face for the library and the battle. Only the text section scrolls.
static func detail(parent: Control, id: String, def: Dictionary, subtitle: String, close: Callable,
		step: Callable, current := "", price := -1.0) -> void:
	var panel := Panel.new()
	panel.size = Vector2(700, 1160)
	panel.position = (parent.size - panel.size) * 0.5
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	parent.add_child(panel)
	parchment(panel, Vector2(17, 0))
	caption(panel, str(def.get("name", id)), Rect2(60, 30, 580, 76), 39, INK, 0)
	var face := Control.new()
	face.size = Vector2(385, 545)
	face.position = Vector2(157, 134)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(face)
	card(face, id, def, price if price >= 0 else float(def.get("cost", 0)))
	caption(panel, subtitle, Rect2(65, 683, 570, 56), 24, INK, 0)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(70, 779)
	scroll.size = Vector2(560, 146 if step.is_valid() else 210)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var lines := VBoxContainer.new()
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(lines)
	var effects: Array = []
	if current != "":
		effects.append(current)
	var text := str(def.get("text", ""))
	if text != "":
		effects.append(text)
	for k in def.get("keywords", []):
		effects.append(DATA.keyword_name(k) + "　" + DATA.keyword_note(k))
	if effects.is_empty():
		effects.append("无额外效果")
	for s in effects:
		var l := U.label(s, 22, INK, HORIZONTAL_ALIGNMENT_CENTER)
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		if s == text:
			l.set_meta("card_effect_text", text)
			l.set_meta("card_effect_id", id)
		lines.add_child(l)
	if step.is_valid():
		for n in [-1, 1]:
			var b := button(panel, "‹ 上一张" if n < 0 else "下一张 ›", Rect2(93 if n < 0 else 405, 930, 202, 71), step.bind(n))
			for state in ["font_color", "font_hover_color", "font_pressed_color"]:
				b.add_theme_color_override(state, INK)
			b.add_theme_constant_override("outline_size", 0)
	button(panel, "关闭", Rect2(200, 1052, 300, 91), close)


static func slide(plate: Control, target: Rect2, duration: float) -> void:
	var previous: Tween = plate.get_meta("motion") if plate.has_meta("motion") else null
	if previous and previous.is_valid():
		previous.kill()
	if duration <= 0:
		plate.position = target.position
		plate.size = target.size
		return
	var tween := plate.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	plate.set_meta("motion", tween)
	tween.tween_property(plate, "position", target.position, duration)
	tween.tween_property(plate, "size", target.size, duration)


static func tile(parent: Control, id: String, bounds: Vector2, cb: Callable, selected := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = bounds
	b.size = bounds
	b.set_meta("card_id", id)
	var def := DATA.card(id)
	b.accessibility_name = "%s 费用 %s" % [def.name, U.num(def.cost)]
	for state in ["normal", "pressed", "hover", "focus"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	parent.add_child(b)
	card(b, id, def, float(def.cost))
	b.pressed.connect(cb)
	if selected:
		var edge := Panel.new()
		edge.size = bounds
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.add_theme_stylebox_override("panel", U.box(Color("ffd67a20"), 8, Color("ffba33"), 5))
		b.add_child(edge)
	return b


# 整个窗口一起响应。保留控件原本的布局坐标，避免影响点击、滚动和键盘避让。
static func reveal(win: Control, speed: float) -> void:
	if win.has_meta("window_tween"):
		var prev: Tween = win.get_meta("window_tween")
		if prev.is_valid():
			prev.kill()
	win.modulate.a = 1.0
	win.scale = Vector2.ONE
	if speed <= 0.001:
		return
	win.pivot_offset = win.size * Vector2(0.5, 0.72)
	win.scale = Vector2.ONE * 0.949
	win.modulate.a = 0.0
	var tw := win.create_tween().set_parallel()
	win.set_meta("window_tween",tw)
	tw.tween_property(win, "modulate:a", 1.0, 0.14 * speed)
	tw.tween_property(win, "scale", Vector2.ONE, 0.22 * speed).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


# 逻辑立即退出，旧内容放进只拦截触摸的临时层，退出期间不会重复提交。
static func dismiss(layer: Control, speed: float, remove := true) -> void:
	if not is_instance_valid(layer) or layer.is_queued_for_deletion():
		return
	if speed > 0.001 and layer.is_visible_in_tree() and layer.get_child_count():
		var exit := Control.new()
		exit.z_index = layer.z_index
		exit.position = layer.position
		exit.size = layer.size
		exit.pivot_offset = layer.pivot_offset if layer.scale != Vector2.ONE else layer.size * Vector2(0.5,0.7)
		exit.scale = layer.scale
		exit.mouse_filter = Control.MOUSE_FILTER_STOP
		exit.modulate.a = layer.modulate.a
		layer.get_parent().add_child(exit)
		if layer is ColorRect:
			var dim := ColorRect.new()
			dim.color = layer.color
			dim.size = layer.size
			dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
			exit.add_child(dim)
		for c in layer.get_children():
			if c is Control:
				c.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
				c.reparent(exit, false)
		var tw := exit.create_tween().set_parallel()
		tw.tween_property(exit, "modulate:a", 0.0, 0.14 * speed).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(exit, "scale", exit.scale * 0.965, 0.15 * speed).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(exit.queue_free)
	layer.hide()
	if remove:
		layer.queue_free()


static func cancel_cast(parent: Control, cb: Callable) -> Button:
	var b := button(parent,"×",Rect2(parent.size.x - 88,1,82,78),cb)
	b.name = "CancelCast"
	b.tooltip_text = "取消施放"
	b.add_theme_font_size_override("font_size",43)
	for key in ["normal","hover","pressed"]:
		b.add_theme_stylebox_override(key, U.box(Color("812c21") if key != "pressed" else Color("561c18"),36,Color("e4ba72"),3))
	return b
