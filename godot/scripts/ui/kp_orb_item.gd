## 首页、开局选择和环形菜单的可点击选项。
class_name KPOrbItem
extends Control

signal picked()

const U := preload("res://scripts/ui/kp_ui.gd")

const R := preload("res://scripts/ui/kp_royal.gd")
var text_entry := false
var illustration := ""

class RuneIcon extends Control:
	var kind := ""
	var tint := Color.WHITE

	func _draw() -> void:
		var center := size * 0.5
		var r := size.x * 0.24
		match kind:
			"start":
				for tilt in [-1.0, 1.0]:
					var dir := Vector2(0.58 * tilt, -0.82).normalized()
					var a := center - dir * r
					var b := center + dir * r
					draw_line(a, b, tint, 4.0, true)
					draw_line(a - dir.rotated(PI * 0.5) * 7.0, a + dir.rotated(PI * 0.5) * 7.0, tint, 3.0, true)
			"faction":
				draw_line(center + Vector2(-14, -22), center + Vector2(-14, 22), tint, 3.0, true)
				draw_colored_polygon(PackedVector2Array([center + Vector2(-12, -20), center + Vector2(21, -12), center + Vector2(-12, -2)]), tint)
			"difficulty":
				draw_colored_polygon(PackedVector2Array([center + Vector2(0, -22), center + Vector2(7, -7), center + Vector2(22, 0), center + Vector2(7, 7), center + Vector2(0, 22), center + Vector2(-7, 7), center + Vector2(-22, 0), center + Vector2(-7, -7)]), tint)
			"more":
				for x in [-14.0, 0.0, 14.0]:
					draw_circle(center + Vector2(x, 0), 3.0, tint)
			"settings":
				draw_arc(center, r, 0, TAU, 48, tint, 3.5, true)
				draw_circle(center, size.x * 0.07, tint)
			"replay":
				draw_arc(center, r, -PI * 0.72, PI * 0.72, 48, tint, 3.5, true)
				draw_colored_polygon(PackedVector2Array([center + Vector2(14, -25), center + Vector2(23, -11), center + Vector2(7, -12)]), tint)
			"online":
				draw_arc(center + Vector2(-8, -6), 12, -PI * 0.8, PI * 0.8, 32, tint, 3.5, true)
				draw_arc(center + Vector2(8, 6), 12, PI * 0.2, PI * 1.8, 32, tint, 3.5, true)
			"forge":
				draw_line(center + Vector2(-17, 17), center + Vector2(17, -17), tint, 5.0, true)
				draw_line(center + Vector2(-17, -17), center + Vector2(17, 17), tint, 3.0, true)
			"login":
				draw_arc(center, r, 0, TAU, 48, tint, 3.5, true)
				draw_line(center + Vector2(0, -15), center + Vector2(0, 18), tint, 3.5, true)
			"range", "spectate", "pick_faction", "pick_difficulty", "pick_seed":
				draw_arc(center, r, 0, TAU, 48, tint, 3.5, true)
				draw_circle(center, 4.0, tint)

var action := ""        # level / pick_faction / pick_difficulty / pick_seed / start
var payload := ""       # 关卡名、阵营 key、难度 key、种子数字
var title := ""
var subtitle := ""
var tint: Color = U.GOLD
var emphasized := false # 主按钮（开始对局）：金边、更大、光更亮
var w := 150.0
var h := 66.0
var selected := false

var _plate: NinePatchRect
var _glow: TextureRect
var _disc: Panel
var _disc_art: TextureRect
var _rune: RuneIcon
var _icon_art: TextureRect
var _title_lab: Label
var _sub_lab: Label
var _hover := false
var _pressed := false
var _tw: Tween = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	size = Vector2(w, h)
	pivot_offset = size * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false

	if text_entry:
		var bounds := Rect2(Vector2.ZERO, size)
		if illustration != "":
			R.figure(self, illustration, Rect2(10, 0, w - 20, h - 61))
			R.picture(self, "plaque", Rect2(16, h - 73, w - 32, 67))
			R.caption(self, title, Rect2(16, h - 73, w - 32, 67), 29)
		elif emphasized:
			R.picture(self, "begin", bounds)
		elif action == "start":
			R.picture(self, "plaque", bounds)
			R.caption(self, title, bounds, 35)
		elif action in ["pick_faction", "pick_difficulty"]:
			_plate = R.selection_plate(self, 70 if action == "pick_faction" else 60)
			_title_lab = R.caption(self, title, bounds, 31 if action == "pick_faction" else 25)
			set_picked(selected)
		else:
			R.caption(self, title, bounds, 29)
		U.on_click(self, _on_click)
		return

	_glow = U.glow_rect(size * 1.7, tint, 0.26)
	_glow.position = (size - _glow.size) * 0.5
	add_child(_glow)

	_disc = Panel.new()
	_disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_disc.add_theme_stylebox_override("panel", U.box(Color(0, 0, 0, 0), 0))
	add_child(_disc)
	_disc_art = TextureRect.new()
	_disc_art.texture = load("res://assets/ui/home/main_disk.png" if emphasized else "res://assets/ui/home/ordinary_disk.png")
	_disc_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_disc_art.stretch_mode = TextureRect.STRETCH_SCALE
	_disc_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_disc.add_child(_disc_art)
	_rune = RuneIcon.new()
	_rune.kind = _icon_kind()
	_rune.tint = U.GOLD
	_rune.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rune)
	_icon_art = TextureRect.new()
	_icon_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon_path := _icon_path()
	if icon_path != "":
		_icon_art.texture = load(icon_path)
	add_child(_icon_art)
	_icon_art.visible = _icon_art.texture != null
	_rune.visible = not _icon_art.visible

	_title_lab = U.label(title, 16 if not emphasized else 18, U.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_title_lab.clip_text = false
	_title_lab.add_theme_color_override("font_shadow_color", Color(U.VIOLET, 0.40))
	_title_lab.add_theme_constant_override("shadow_offset_y", 2)
	add_child(_title_lab)

	if subtitle != "":
		_sub_lab = U.label(subtitle, 11, Color(U.TEXT, 0.70), HORIZONTAL_ALIGNMENT_CENTER)
		_sub_lab.clip_text = false
		_sub_lab.add_theme_color_override("font_shadow_color", Color(U.VIOLET, 0.40))
		_sub_lab.add_theme_constant_override("shadow_offset_y", 2)
		add_child(_sub_lab)

	U.on_click(self, _on_click)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	_layout()
	_refresh()


func set_picked(value: bool) -> void:
	selected = value
	R.paint_choice(_plate, _title_lab, selected)


func _layout() -> void:
	var diameter := 128.0 if not emphasized else 160.0
	_disc.position = Vector2((w - diameter) * 0.5, 0)
	_disc.size = Vector2.ONE * diameter
	_disc_art.position = Vector2.ZERO
	_disc_art.size = _disc.size
	_rune.position = _disc.position
	_rune.size = _disc.size
	_icon_art.position = _disc.position + Vector2(diameter * 0.22, diameter * 0.22)
	_icon_art.size = Vector2.ONE * diameter * 0.56
	_title_lab.position = Vector2(0, diameter + 4.0)
	_title_lab.size = Vector2(w, 24)
	if _sub_lab != null:
		_sub_lab.position = Vector2(0, diameter + 28.0)
		_sub_lab.size = Vector2(w, 20)
	for l in [_title_lab, _sub_lab]:
		if l == null:
			continue
		(l as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		(l as Label).vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _icon_kind() -> String:
	match action:
		"start": return "start"
		"level":
			match payload:
				"faction": return "faction"
				"difficulty": return "difficulty"
				"more": return "more"
		"page":
			match payload:
				"settings": return "settings"
				"replay": return "replay"
				"online": return "online"
				"forge": return "forge"
				"login": return "login"
				"range": return "range"
				"spectate": return "spectate"
	return action


func _icon_path() -> String:
	match _icon_kind():
		"start": return "res://assets/ui/icons/start.svg"
		"more": return "res://assets/ui/icons/more.svg"
		"difficulty", "pick_difficulty": return "res://assets/ui/icons/difficulty.svg"
		"faction", "pick_faction": return "res://assets/ui/icons/faction.svg"
		"settings": return "res://assets/ui/icons/settings.svg"
		"replay": return "res://assets/ui/icons/replay.svg"
		"online": return "res://assets/ui/icons/online.svg"
		"forge": return "res://assets/ui/icons/upgrade.svg"
		"login": return "res://assets/ui/icons/login.svg"
		"range": return "res://assets/ui/icons/target_range.svg"
		"spectate": return "res://assets/ui/icons/spectate.svg"
	return ""


func _refresh() -> void:
	if _disc == null:
		return
	var fill := Color(U.PARCHMENT, 0.70)
	var border := Color(U.GOLD, 0.90)
	if emphasized:
		fill = Color(U.PARCHMENT, 0.82)
		border = U.BRIGHT_GOLD
	if selected or _hover:
		border = U.BRIGHT_GOLD
	if not _icon_art.visible:
		_disc.add_theme_stylebox_override("panel", U.box(fill, int(_disc.size.x), border, 2))
	_rune.tint = U.BRIGHT_GOLD if (selected or _hover) else U.GOLD
	_rune.queue_redraw()
	_icon_art.modulate = Color("865523") if (selected or _hover) else U.INK
	_title_lab.add_theme_color_override("font_color", U.TEXT)
	if _sub_lab != null:
		_sub_lab.add_theme_color_override("font_color", Color(U.TEXT, 0.70))
	_glow.modulate.a = 0.30 if emphasized else (0.42 if selected or _hover else 0.22)


func _on_click() -> void:
	picked.emit()


func press_feedback(down: bool) -> void:
	_pressed = down
	if text_entry:
		create_tween().tween_property(self, "scale", Vector2.ONE * (0.94 if down else 1.0), 0.08)
		return
	if _disc == null or _glow == null:
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(_disc, "scale", Vector2.ONE * (0.93 if down else 1.0), 0.09)
	tw.tween_property(_glow, "modulate", Color(U.BRIGHT_GOLD if down else U.GOLD, 0.42 if down else 0.30), 0.09)


func _on_hover(on: bool) -> void:
	if _hover == on:
		return
	_hover = on
	_refresh()
	var target := Vector2.ONE * (0.94 if on else 1.0)
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.set_parallel(true)
	_tw.tween_property(_disc, "scale", target, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tw.tween_property(_glow, "scale", Vector2.ONE * (1.10 if on else 1.0), 0.16)
	_disc.pivot_offset = _disc.size * 0.5
