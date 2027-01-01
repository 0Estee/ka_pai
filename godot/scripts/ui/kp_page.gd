## 二级页面共用全屏背景、标题和返回入口。交互内容限制在设备安全区。
class_name KPPage
extends Control

signal close_requested

const U := preload("res://scripts/ui/kp_ui.gd")
const R := preload("res://scripts/ui/kp_royal.gd")
const SET := preload("res://scripts/ui/kp_settings.gd")

const DESIGN := Vector2(720, 1280)
const BODY_TOP := 220.0
const BODY_BOTTOM := 1120.0

var paper_page := false
var _back: Control
var _sheet: NinePatchRect
var anim := 1.0
var title_text := "页"
var crumb_text := ""

var body: Control
var _frame: Control
var _crumbs: Label
var _reveal_i := 0


func _ready() -> void:
	size = get_viewport_rect().size
	resized.connect(_fit)
	get_viewport().size_changed.connect(_resize_screen)
	_build_shell()
	_fit()
	_fill()
	if anim > 0.001:
		_frame.modulate.a = 0
		_frame.create_tween().tween_property(_frame,"modulate:a",1.0,0.20 * anim)
	set_process(DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) and not body.find_children("*", "LineEdit", true, false).is_empty())


func _resize_screen() -> void:
	size = get_viewport_rect().size
	_fit()


func _fit() -> void:
	if not _frame or size.x < 1 or size.y < 1:
		return
	var safe := R.safe_rect(self)
	var s := minf(safe.size.x / DESIGN.x, safe.size.y / DESIGN.y)
	_frame.scale = Vector2.ONE * s
	_frame.position = safe.get_center() - DESIGN * s * 0.5


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_BACKSPACE]:
		get_viewport().set_input_as_handled()
		navigate_back()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		navigate_back()


func _process(_delta: float) -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	var height := DisplayServer.virtual_keyboard_get_height()
	var focus := get_viewport().gui_get_focus_owner()
	var covered := height * size.y / maxf(1.0, DisplayServer.window_get_size().y)
	_avoid_keyboard(focus, covered)


func _avoid_keyboard(focus: Control, covered: float) -> void:
	var safe := R.safe_rect(self)
	var center := safe.get_center().y - DESIGN.y * _frame.scale.y * 0.5
	var lift := 0.0
	if covered > 0 and focus is LineEdit and body.is_ancestor_of(focus):
		var bottom := center + focus.get_global_rect().end.y - _frame.position.y + 26 * _frame.scale.y
		lift = maxf(0, bottom - (size.y - covered))
	_frame.position.y = center - lift


func navigate_back() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and body.is_ancestor_of(focus):
		focus.release_focus()
		_avoid_keyboard(null, 0)
		return
	close_requested.emit()


func _build_shell() -> void:
	R.landscape(self, Color("170f1b82") if paper_page else Color("160e1aac"))
	_frame = Control.new()
	_frame.size = DESIGN
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	if paper_page:
		_sheet = R.folio(_frame, Rect2(30, 148, 660, 970), title_text)
	else:
		R.banner(_frame, title_text, 360, 103)
		_crumbs = R.caption(_frame, crumb_text, Rect2(20, 166, 680, 46), 19)
	_back = Control.new()
	_back.position = Vector2(244, 1139)
	_back.size = Vector2(232, 92)
	_frame.add_child(_back)
	U.on_click(_back, navigate_back)
	R.caption(_back, "‹ 返回", Rect2(Vector2.ZERO, _back.size), 30)

	body = Control.new()
	body.position = Vector2(0, BODY_TOP)
	body.size = Vector2(720, BODY_BOTTOM - BODY_TOP)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(body)

	_reveal_i = 0


## 子类在这里往 body 里塞控件
func _fill() -> void:
	pass


## 内容入场
func _reveal(ctrl: Control, delay_i: int = -1) -> void:
	var i := _reveal_i if delay_i < 0 else delay_i
	_reveal_i += 1
	if anim <= 0.001:
		return
	var base := ctrl.position
	ctrl.position = base + Vector2(0, 26)
	ctrl.modulate.a = 0.0
	var tw: Tween = ctrl.create_tween()
	tw.tween_interval(maxf(0.001, (0.06 + 0.05 * float(i)) * anim))
	tw.tween_property(ctrl, "position", base, 0.34 * anim) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(ctrl, "modulate:a", 1.0, 0.24 * anim)


# ── 复用控件 ─────────────────────────────────────────────────────────────────

## 一行设置：底板 + 标题 + 说明，返回底板（子类往上加药丸）
func _row(y: float, h: float, title: String, note: String, _tint: Color = U.MANA) -> Panel:
	var row := Panel.new()
	row.position = Vector2(56, y)
	row.size = Vector2(608, h)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_stylebox_override("panel", U.box(Color("fff1c998"), 8, Color("ad794d"), 2))
	body.add_child(row)
	R.caption(row, title, Rect2(12, 6, 146, 48), 24, Color("84271a"), 0)
	R.caption(row, note, Rect2(159, 6, 438, 48), 19, R.INK, 0)
	return row


## 一排药丸选项，返回药丸数组；点第 i 个调 cb.call(i)
func _pills(parent: Control, y: float, labels: Array, cb: Callable,
		w: float = 96.0, h: float = 34.0, gap: float = 8.0, x0: float = 18.0) -> Array:
	var out: Array = []
	for i in labels.size():
		var p := Control.new()
		p.position = Vector2(x0 + float(i) * (w + gap), y)
		p.size = Vector2(w, h)
		p.mouse_filter = Control.MOUSE_FILTER_STOP
		p.set_meta("idx", i)
		var label := str(labels[i])
		U.on_click(p, func(): cb.call(int(p.get_meta("idx"))))
		parent.add_child(p)
		R.caption(p, label, Rect2(Vector2.ZERO, p.size), 20, R.INK, 0)
		out.append(p)
	return out


func _paint_pills(pills: Array, sel: int, _tint: Color = U.GOLD) -> void:
	if sel < 0 or sel >= pills.size():
		return
	var chosen: Control = pills[sel]
	var plate: NinePatchRect
	if not chosen.has_meta("slider"):
		plate = NinePatchRect.new()
		plate.texture = preload("res://assets/ui/royal/plaque.webp")
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chosen.get_parent().add_child(plate)
		chosen.get_parent().move_child(plate, pills[0].get_index())
		for p in pills:
			p.set_meta("slider", plate)
	else:
		plate = chosen.get_meta("slider")
	R.slide(plate, chosen.get_rect(), 0 if plate.size.y < 1 else anim * 0.24)
	for i in pills.size():
		var lab: Label = pills[i].get_child(0)
		lab.add_theme_color_override("font_color", R.CREAM if i == sel else R.INK)
		lab.add_theme_constant_override("outline_size", 2 if i == sel else 0)


func _button(text: String, rect: Vector2, pos: Vector2, cb: Callable, _tint: Color = U.GOLD) -> Button:
	var b := R.button(body, text, Rect2(pos, rect), cb, true)
	b.add_theme_font_size_override("font_size", 26)
	return b


func _note(text: String, y: float, col: Color = U.DIM, fs: int = 14, h: float = 22.0) -> Label:
	var l := U.label(text, fs, col, HORIZONTAL_ALIGNMENT_CENTER)
	l.position = Vector2(30, y)
	l.size = Vector2(660, h)
	l.clip_text = false
	body.add_child(l)
	return l


func _set_crumb(text: String) -> void:
	crumb_text = text
	if _crumbs != null and is_instance_valid(_crumbs):
		_crumbs.text = text
