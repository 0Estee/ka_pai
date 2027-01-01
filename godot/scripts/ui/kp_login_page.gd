## 账号与云存档页（作者 m01990 第 17 条）。
##
## 未登录：用户名 + 密码 + 服务器地址，两个按钮（登 录 / 注 册）。
## 已登录：显示账号与同步状态，给「上传本机存档 / 下载云端存档 / 退出登录」。
## 存档版本冲突（409）不自动覆盖，弹一块「用云端 / 用本地」让玩家自己选。
class_name KPLoginPage
extends "res://scripts/ui/kp_page.gd"

const CLOUD := preload("res://scripts/ui/kp_cloud.gd")
const PROF := preload("res://scripts/ui/kp_profile.gd")
const WEB_FIELD := preload("res://scripts/ui/kp_web_field.gd")

var cloud
var _user: LineEdit
var _pass: LineEdit
var _srv: LineEdit
var _status: Label
var _busy := false


func _init() -> void:
	title_text = "我的账号"
	paper_page = true


func _fill() -> void:
	anim = SET.anim_scale()
	cloud = CLOUD.new()
	add_child(cloud)
	await get_tree().process_frame
	if cloud.logged_in():
		_build_account()
	else:
		_build_form()


# ── 未登录 ──────────────────────────────────────────────────

func _build_form() -> void:
	R.figure(body, "K14", Rect2(245, 4, 230, 192))
	R.rule(body, 99, 112, 118)
	R.rule(body, 503, 112, 118)
	_user = _field("用户名", 201, "输入用户名（2–20 个字符）")
	_pass = _field("密码", 345, "至少 6 位")
	_pass.secret = true
	_pass.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
	_srv = _field("服务器", 489, "服务器地址")
	_srv.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_srv.text = cloud.base_url()
	WEB_FIELD.attach(_user, "username", "用户名")
	WEB_FIELD.attach(_pass, "password", "密码")
	WEB_FIELD.attach(_srv, "url", "服务器")
	_user.text_submitted.connect(func(_t): _pass.grab_focus())
	_pass.text_submitted.connect(func(_t): _pass.release_focus())
	_srv.text_submitted.connect(func(_t): _srv.release_focus())
	_status = _message(630)
	R.button(body, "登 录", Rect2(88, 741, 254, 89), _do_login, true)
	R.button(body, "注 册", Rect2(378, 741, 254, 89), _do_register, true)


func _field(label: String, y: float, hint: String) -> LineEdit:
	var cap := R.caption(body, label, Rect2(94, y, 527, 48), 26, R.INK, 0)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var edit := LineEdit.new()
	edit.position = Vector2(90, y + 50)
	edit.size = Vector2(540, 79)
	edit.add_theme_font_size_override("font_size", 26)
	edit.add_theme_color_override("font_color", R.INK)
	edit.add_theme_color_override("caret_color", R.INK)
	edit.add_theme_color_override("font_placeholder_color", Color("856444"))
	edit.add_theme_color_override("selection_color", Color("af663c77"))
	for state in ["normal", "focus"]:
		var style := U.box(Color("fff3d5"), 8, Color("97331f") if state == "focus" else Color("b78a50"), 3 if state == "focus" else 2)
		style.content_margin_left = 19
		style.content_margin_right = 19
		edit.add_theme_stylebox_override(state, style)
	edit.placeholder_text = hint
	body.add_child(edit)
	return edit


func _message(y: float) -> Label:
	var msg := R.caption(body, "", Rect2(95, y, 530, 94), 22, R.INK, 0)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.max_lines_visible = 3
	msg.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return msg


# Move the focused field above the software keyboard and restore the centered sheet on dismissal.

func _do_login() -> void:
	if _busy:
		return
	_busy = true
	_set_status("正在登录……", U.DIM)
	cloud.set_base_url(_srv.text)
	var r: Dictionary = await cloud.login(_user.text.strip_edges(), _pass.text)
	_busy = false
	if bool(r.get("ok", false)):
		await _after_login("登录成功")
	else:
		_set_status(_msg(r), U.BAD)


func _do_register() -> void:
	if _busy:
		return
	_busy = true
	_set_status("正在注册……", U.DIM)
	cloud.set_base_url(_srv.text)
	var r: Dictionary = await cloud.register(_user.text.strip_edges(), _pass.text)
	_busy = false
	if bool(r.get("ok", false)):
		await _after_login("注册成功")
	else:
		_set_status(_msg(r), U.BAD)


## 登录成功之后：把云端存档拉下来对齐（有云端就交给玩家选，没有就把本机推上去）
func _after_login(prefix: String) -> void:
	_set_status(prefix + "，正在对齐存档……", U.GOOD)
	var f: Dictionary = await cloud.fetch_save()
	if not bool(f.get("ok", false)):
		_set_status(prefix + "（" + _msg(f) + "）", U.GOLD)
		await _rebuild()
		return
	var save = f.get("save", null)
	var local := PROF.load_profile()
	if save == null:
		var p: Dictionary = await cloud.push_save(local, 0)
		_set_status(prefix + "，本机存档已上传" if bool(p.get("ok", false)) else prefix + "（" + _msg(p) + "）",
			U.GOOD if bool(p.get("ok", false)) else U.BAD)
	elif bool(save.get("data", {}) == local):
		cloud.version = int(save.get("version", 0))
		_set_status(prefix + "，云端与本机一致", U.GOOD)
	else:
		_set_status(prefix + "，云端已有存档，请选择用哪一份", U.GOLD)
	await _rebuild()


# ── 已登录 ──────────────────────────────────────────────────

func _build_account() -> void:
	R.figure(body, "K14", Rect2(266, 0, 188, 158))
	var who := R.caption(body, cloud.username(), Rect2(86, 161, 548, 64), 36, R.INK, 0)
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var role := "管理员" if cloud.role() == "admin" else "普通玩家"
	var server := R.caption(body, role + " · " + cloud.base_url(), Rect2(82, 225, 556, 49), 22, R.INK, 0)
	server.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	R.rule(body, 107, 297, 506)
	R.caption(body, _sync_text(), Rect2(60, 312, 600, 64), 24, R.INK, 0)
	_status = _message(386)
	if not cloud.conflict.is_empty():
		_build_conflict()
	else:
		R.caption(body, "同步金币、星尘、战绩和强化记录", Rect2(80, 478, 560, 55), 23, R.INK, 0)
		R.button(body, "上传存档", Rect2(80, 569, 268, 88), _do_push, true)
		R.button(body, "下载存档", Rect2(372, 569, 268, 88), _do_pull, true)
	R.button(body, "退出登录", Rect2(223, 742, 274, 82), _do_logout, true)


func _sync_text() -> String:
	if cloud.last_sync_at <= 0:
		return "本机版本 %d · 尚未同步" % cloud.version
	var dt := Time.get_unix_time_from_system() * 1000.0 - float(cloud.last_sync_at)
	return "本机版本 %d · 上次同步 %d 分钟前" % [cloud.version, int(dt / 60000.0)]


func _do_push() -> void:
	if _busy:
		return
	_busy = true
	_set_status("正在上传……", U.DIM)
	var r: Dictionary = await cloud.push_save(PROF.load_profile(), cloud.version)
	_busy = false
	if bool(r.get("ok", false)):
		_set_status("已上传（版本 %d）" % cloud.version, U.GOOD)
		await _rebuild()
	elif bool(r.get("conflict", false)):
		_set_status("云端有更新的存档，请选择用哪一份", U.GOLD)
		await _rebuild()
	else:
		_set_status(_msg(r), U.BAD)


func _do_pull() -> void:
	if _busy:
		return
	_busy = true
	_set_status("正在下载……", U.DIM)
	var f: Dictionary = await cloud.fetch_save()
	_busy = false
	if not bool(f.get("ok", false)):
		_set_status(_msg(f), U.BAD)
		return
	var save = f.get("save", null)
	if save == null:
		_set_status("云端还没有存档", U.GOLD)
		return
	var data = save.get("data", {})
	if data is Dictionary:
		PROF.save_profile(_merge_profile(data))
		cloud.version = int(save.get("version", 0))
		cloud.last_sync_at = int(Time.get_unix_time_from_system() * 1000.0)
		_set_status("已下载云端存档", U.GOOD)
	else:
		_set_status("云端存档格式不对", U.BAD)
	await _rebuild()


func _do_logout() -> void:
	if _busy:
		return
	_busy = true
	await cloud.logout()
	_busy = false
	await _rebuild()


func _msg(r: Dictionary) -> String:
	return str(r.get("message", "失败"))


func _set_status(text: String, col: Color) -> void:
	if _status != null and is_instance_valid(_status):
		_status.text = text
		_status.add_theme_color_override("font_color", Color("92291b") if col == U.BAD else R.INK)


func _rebuild() -> void:
	var previous := _status.text if is_instance_valid(_status) else ""
	var color := _status.get_theme_color("font_color") if is_instance_valid(_status) else R.INK
	# 页面的内容全在 body 里：清掉重来最省事，也不用追踪每块控件的引用
	for c in body.get_children():
		c.queue_free()
	await get_tree().process_frame
	if cloud.logged_in():
		_build_account()
		_status.text = previous
		_status.add_theme_color_override("font_color", color)
	else:
		_build_form()


# ── 冲突裁决 ────────────────────────────────────────────────

func _build_conflict() -> void:
	var remote = cloud.conflict.get("save", {})
	var note := "云端版本 %d · %s" % [int(remote.get("version", 0)) if remote is Dictionary else 0,
		_time_text(remote.get("updatedAt", 0)) if remote is Dictionary else "—"]
	R.caption(body, "选中的存档将覆盖另一份", Rect2(70, 477, 580, 52), 25, U.BAD, 0)
	R.caption(body, note, Rect2(70, 530, 580, 48), 22, R.INK, 0)
	R.button(body, "用云端", Rect2(80, 603, 268, 82), _use_cloud, true)
	R.button(body, "用本机", Rect2(372, 603, 268, 82), _use_local, true)


func _time_text(ms: int) -> String:
	if ms <= 0:
		return "—"
	var sec := int(ms / 1000)
	return Time.get_datetime_string_from_unix_time(sec, true)


func _use_cloud() -> void:
	var data: Dictionary = cloud.take_remote()
	if data.is_empty():
		_set_status("云端存档是空的", U.BAD)
		return
	PROF.save_profile(_merge_profile(data))
	cloud.last_sync_at = int(Time.get_unix_time_from_system() * 1000.0)
	_set_status("已用云端存档覆盖本机", U.GOOD)
	await _rebuild()


func _use_local() -> void:
	_busy = true
	_set_status("正在上传……", U.DIM)
	var r: Dictionary = await cloud.force_push(PROF.load_profile())
	_busy = false
	if bool(r.get("ok", false)):
		_set_status("已用本机存档覆盖云端", U.GOOD)
		await _rebuild()
	else:
		_set_status(_msg(r), U.BAD)


## 云端来的 profile 只取认识的字段，缺的用默认值补齐（服务端不校验形状）
func _merge_profile(data: Dictionary) -> Dictionary:
	var out := PROF.default_profile()
	for k in ["gold", "dust", "perf", "games", "wins", "losses", "draws"]:
		if data.has(k):
			out[k] = float(data[k])
	var forge = data.get("forge", null)
	if forge is Dictionary and forge.get("cards", null) is Dictionary:
		out["forge"] = {"v": 1, "cards": forge.cards}
	return out
