## 回放页：列出本机存过的对局，点一条就重放。
## 回放日志在 user://replays/，每份只有「种子 + 人类那侧的动作」，几 KB。
class_name KPReplayPage
extends "res://scripts/ui/kp_page.gd"

const REPLAY := preload("res://scripts/ui/kp_replay.gd")

signal play_requested(rec: Dictionary)

var _list_root: VBoxContainer
var _empty_note: Label
var _rows: int = 0


var _clear_button: Button
var _dialog: Control


func _init() -> void:
	title_text = "对局回放"
	paper_page = true


func _fill() -> void:
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(58, 75)
	scroll.size = Vector2(604, 658)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_list_root = VBoxContainer.new()
	_list_root.add_theme_constant_override("separation", 12)
	scroll.add_child(_list_root)
	_empty_note = R.caption(body, "", Rect2(48, 0, 624, 60), 23, R.INK, 0)
	_clear_button = R.button(body, "清空回放", Rect2(212, 766, 296, 79), _confirm.bind(""), true)
	_rebuild()


func _rebuild() -> void:
	for child in _list_root.get_children():
		_list_root.remove_child(child)
		child.queue_free()
	var all := REPLAY.list()
	_rows = all.size()
	_clear_button.visible = _rows > 0
	if _rows == 0:
		_empty_note.text = "暂无回放"
		var empty := Control.new()
		empty.custom_minimum_size = Vector2(590, 580)
		_list_root.add_child(empty)
		R.figure(empty, "U410", Rect2(147, 98, 300, 300))
		R.caption(empty, "完成一场单机对局后，回放会保存在这里", Rect2(0, 464, 594, 70), 23, R.INK, 0)
		return
	_empty_note.text = "已保存 %d / %d 场" % [_rows, REPLAY.MAX_KEEP]
	for entry in all:
		_list_root.add_child(_make_row(entry))


func _make_row(entry: Dictionary) -> Control:
	var rec: Dictionary = entry.rec
	var row := Panel.new()
	row.custom_minimum_size = Vector2(578, 154)
	row.add_theme_stylebox_override("panel", U.box(Color("fff1ccac"), 9, Color("b17c40"), 2))
	var res: Dictionary = rec.get("result", {})
	var winner := str(res.get("winner"))
	var verdict := "平" if winner == "draw" else ("胜" if winner == str(rec.get("humanSide", 0)) else "负")
	if res.get("winner") == null:
		verdict = "未完"
	var mode := "强化" if rec.get("mode") == "forge" else "普通"
	R.caption(row, verdict, Rect2(8, 16, 89, 70), 34, Color("982819") if verdict == "胜" else R.INK, 0)
	R.caption(row, mode, Rect2(8, 84, 89, 48), 21, R.INK, 0)
	R.rule(row, 110, 78, 290)
	var sides := "%s　对　%s" % [REPLAY._faction_name(str(rec.get("humanFaction", ""))), REPLAY._faction_name(str(rec.get("aiFaction", "")))]
	R.caption(row, sides, Rect2(96, 10, 316, 63), 26, R.INK, 0)
	var date := str(rec.get("savedAt", "")).replace("T", " ").substr(5, 11)
	R.caption(row, "%s · %d 回合" % [date, int(res.get("turns", 0))], Rect2(96, 83, 316, 54), 20, R.INK, 0)
	var play := R.button(row, "播放", Rect2(424, 12, 140, 66), play_requested.emit.bind(rec), true)
	play.add_theme_font_size_override("font_size", 24)
	var remove := R.button(row, "删除", Rect2(424, 81, 140, 60), _confirm.bind(str(entry.path)))
	remove.add_theme_color_override("font_color", R.INK)
	remove.add_theme_constant_override("outline_size", 0)
	remove.add_theme_font_size_override("font_size", 20)
	return row


func _confirm(path: String) -> void:
	_dialog = ColorRect.new()
	_dialog.color = Color("271318aa")
	_dialog.size = DESIGN
	_frame.add_child(_dialog)
	R.reveal(_dialog, anim)
	var win := R.folio(_dialog, Rect2(76, 416, 568, 380), "删除回放")
	R.caption(win, "清空所有回放？" if path.is_empty() else "删除这条回放？", Rect2(25, 96, 518, 88), 28, R.INK, 0)
	R.button(win, "取消", Rect2(45, 228, 222, 79), R.dismiss.bind(_dialog, anim))
	R.button(win, "删除", Rect2(301, 228, 222, 79), func():
		if path.is_empty():
			for entry in REPLAY.list():
				REPLAY.remove(entry.path)
		else:
			REPLAY.remove(path)
		R.dismiss(_dialog, anim)
		_rebuild(), true)


func row_count() -> int:
	return _rows


func navigate_back() -> void:
	if is_instance_valid(_dialog):
		R.dismiss(_dialog, anim)
		return
	super.navigate_back()
