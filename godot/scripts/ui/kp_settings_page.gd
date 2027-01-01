## 设置页：所有开关即时生效并存进 user://settings.cfg。
class_name KPSettingsPage
extends "res://scripts/ui/kp_page.gd"

const DATA := preload("res://scripts/ui/kp_data.gd")

var _pills_anim: Array = []
var _pills_pace: Array = []
var _pills_diff: Array = []
var _pills_deck: Array = []
var _save_note: Label
var _notice_tween: Tween


func _init() -> void:
	title_text = "设 置"
	paper_page = true


func _fill() -> void:
	_pills_anim = _setting(0, "动画速度", ["慢", "标准", "快"], _on_anim, SET.anim_speed())
	_pills_pace = _setting(1, "对手思考时间", ["无", "短", "标准"], _on_pace, SET.get_int(SET.AI_PACE))
	var names: Array = []
	for d in DATA.difficulties():
		names.append(str(d.name))
	_pills_diff = _setting(2, "默认难度", names, _on_diff, _diff_index())
	_pills_deck = _setting(3, "单机牌库张数", SET.DECK_CHOICES, _on_deck, SET.DECK_CHOICES.find(SET.deck_size()))
	_save_note = R.caption(body, "房间对战固定 40 张", Rect2(70, 687, 580, 53), 22, Color("7b492a"), 0)
	R.button(body, "恢复默认", Rect2(205, 761, 310, 86), _on_reset, true)


func _setting(index: int, label: String, options: Array, choose: Callable, active: int) -> Array:
	var y := 16.0 + index * 171.0
	R.caption(body, label, Rect2(150, y, 420, 50), 29, R.INK, 0)
	R.rule(body, 104, y + 25, 131)
	R.rule(body, 485, y + 25, 131)
	var result: Array = []
	var span := 578.0 / options.size()
	var plate := NinePatchRect.new()
	plate.texture = preload("res://assets/ui/royal/plaque.webp")
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.patch_margin_left = 32
	plate.patch_margin_right = 32
	plate.size = Vector2.ZERO
	body.add_child(plate)
	for i in options.size():
		var option := Control.new()
		option.size = Vector2(minf(151, span - 7), 80)
		option.position = Vector2(71 + (i + 0.5) * span - option.size.x * 0.5, y + 54)
		body.add_child(option)
		option.set_meta("slider", plate)
		R.caption(option, str(options[i]), Rect2(Vector2.ZERO, option.size), 26, R.INK, 0)
		U.on_click(option, choose.bind(i))
		result.append(option)
	_select(result, active)
	return result


func _select(options: Array, value: int) -> void:
	if value < 0 or value >= options.size():
		return
	var chosen: Control = options[value]
	var plate: Control = chosen.get_meta("slider")
	R.slide(plate, Rect2(chosen.position + Vector2(0, 9), Vector2(chosen.size.x, 62)), 0.0 if plate.size.y < 1 else 0.24 * anim)
	for i in options.size():
		var label: Label = options[i].get_child(0)
		label.add_theme_color_override("font_color", R.CREAM if i == value else R.INK)
		label.add_theme_constant_override("outline_size", 3 if i == value else 0)


func _diff_index() -> int:
	var keys: Array = []
	for d in DATA.difficulties():
		keys.append(str(d.key))
	return maxi(0, keys.find(SET.difficulty()))


func _flash_saved() -> void:
	if _notice_tween and _notice_tween.is_valid():
		_notice_tween.kill()
	_save_note.text = "已保存"
	_notice_tween = create_tween()
	_notice_tween.tween_interval(1.1)
	_notice_tween.tween_callback(func(): _save_note.text = "房间对战固定 40 张")


func _on_anim(i: int) -> void:
	SET.set_v(SET.ANIM_SPEED, i)
	_select(_pills_anim, i)
	anim = SET.anim_scale()
	_flash_saved()


func _on_pace(i: int) -> void:
	SET.set_v(SET.AI_PACE, i)
	_select(_pills_pace, i)
	_flash_saved()


func _on_diff(i: int) -> void:
	var ds: Array = DATA.difficulties()
	if i < 0 or i >= ds.size():
		return
	SET.set_v(SET.DIFFICULTY, str(ds[i].key))
	_select(_pills_diff, i)
	_flash_saved()


func _on_deck(i: int) -> void:
	if i < 0 or i >= SET.DECK_CHOICES.size():
		return
	SET.set_v(SET.DECK_SIZE, int(SET.DECK_CHOICES[i]))
	_select(_pills_deck, i)
	_flash_saved()


func _on_reset() -> void:
	SET.reset()
	_select(_pills_anim, SET.anim_speed())
	_select(_pills_pace, SET.get_int(SET.AI_PACE))
	_select(_pills_diff, _diff_index())
	_select(_pills_deck, SET.DECK_CHOICES.find(SET.deck_size()))
	anim = SET.anim_scale()
	_flash_saved()
