## 联机大厅（作者 m01990 第 18 条）：开房 / 加入 / 等对手 / 开局。
##
## 传输与锁步在 scripts/ui/kp_net.gd 里；这一页只做三件事：
## 把房间号给出去、把对手状态显示出来、把开局参数凑齐交给 KPNet.begin()。
## 协议见 docs/联机协议.md（房间 /api/send、/api/poll，锁步只同步操作）。
class_name KPOnlinePage
extends "res://scripts/ui/kp_page.gd"

## 开局了：外壳收到后切到对局屏（session 已经由 KPNet 建好）
signal started

const KPData := preload("res://scripts/ui/kp_data.gd")
const KPForge := preload("res://scripts/ui/kp_forge.gd")
const KPProfile := preload("res://scripts/ui/kp_profile.gd")

## 房号字符集：去掉 0/O、1/I 这种念不清的
const CODE_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const WEB_FIELD := preload("res://scripts/ui/kp_web_field.gd")

## KPNet，由外壳（main.gd）创建并持有；页面只管用，不负责生命周期
var net = null
var watch_mode := false
var forge_mode := false

var _view := "form"          # form | lobby
var _nick := "玩家"
var _code := ""
var _srv := ""
var _peer := ""
var _peer_ready := false
var _faction := ""
var _status_text := ""

var _nick_edit: LineEdit
var _srv_edit: LineEdit
var _code_edit: LineEdit
var _status_label: Label
var _peer_label: Label
var _faction_buttons: Array = []


func _init() -> void:
	paper_page = true
	title_text = "联 机"
	crumb_text = "同一个房间，两台手机，各打各的"


func _ready() -> void:
	super()
	_hook_net()


func _hook_net() -> void:
	if net == null:
		return
	if not net.sig_status.is_connected(_on_status):
		net.sig_status.connect(_on_status)
	if not net.sig_peer.is_connected(_on_peer):
		net.sig_peer.connect(_on_peer)
	if not net.sig_started.is_connected(_on_started):
		net.sig_started.connect(_on_started)
	if not net.sig_left.is_connected(_on_left):
		net.sig_left.connect(_on_left)
	if not net.sig_conflict.is_connected(_on_conflict):
		net.sig_conflict.connect(_on_conflict)


func _fill() -> void:
	anim = SET.anim_scale()
	if _faction == "":
		_faction = _random_faction()
	if _srv == "":
		_srv = SET.cloud_base()
	if net != null:
		_status_text = "" if net.status == "idle" else str(net.status)
	if watch_mode:
		_fill_form()
	elif _view == "lobby":
		_fill_lobby()
	else:
		_fill_form()


func _rebuild() -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	_reveal_i = 0
	_fill()


# ── 视图一：填名字、开房或加入 ───────────────────────────────────────────────

func _fill_form() -> void:
	var heading := "观战时双方手牌隐藏" if watch_mode else ("强化对局 · 使用各自的工坊成长" if forge_mode else "普通对局 · 双方使用基础属性")
	R.caption(body, heading, Rect2(56, 15, 608, 65), 25, R.INK, 0)
	if not watch_mode:
		_nick_edit = _edit(_row(104, 152, "昵称", "对手会看到这个名字"), 62, _nick)
		_nick_edit.max_length = 16
		WEB_FIELD.attach(_nick_edit, "nickname", "昵称")
	var y := 146 if watch_mode else 279
	_code_edit = _edit(_row(y, 152, "房间号", "输入 4 至 12 位字母或数字"), 62, "")
	_code_edit.placeholder_text = "例如 7KQ2M9" if watch_mode else "创建房间时无需填写"
	_code_edit.max_length = 12
	WEB_FIELD.attach(_code_edit, "room", "房间号")
	if watch_mode:
		_button("进入观战", Vector2(360, 88), Vector2(180, y + 190), _do_watch)
	else:
		_button("创建房间", Vector2(276, 88), Vector2(70, y + 190), _do_create)
		_button("加入房间", Vector2(276, 88), Vector2(374, y + 190), _do_join)
	_status_label = R.caption(body, _status_text, Rect2(55, y + 282, 610, 64), 21, R.INK, 0)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	var server := _row(y + 412, 140, "服务器", "默认使用游戏服务器")
	_srv_edit = _edit(server, 58, _srv)
	server.hide()
	WEB_FIELD.attach(_srv_edit, "url", "服务器")
	var toggle := R.button(body, "连接设置", Rect2(210, y + 346, 300, 60), func(): server.visible = not server.visible)
	toggle.add_theme_color_override("font_color", R.INK)
	toggle.add_theme_constant_override("outline_size", 0)


func _room_code() -> String:
	var code := _code_edit.text.strip_edges().to_upper() if is_instance_valid(_code_edit) else ""
	if RegEx.create_from_string("^[A-Z0-9]{4,12}$").search(code) == null:
		_say("请输入 4 至 12 位字母或数字房号", U.BAD)
		return ""
	return code


func _do_watch() -> void:
	if net == null:
		_say("连接暂不可用，请返回重试", U.BAD)
		return
	var code := _room_code()
	if code.is_empty():
		return
	_srv = _srv_edit.text.strip_edges() if is_instance_valid(_srv_edit) else ""
	_code = code
	net.open("watch", _code, "观战者", _srv)
	_status_text = "正在连接并等待对局消息…"
	if is_instance_valid(_status_label):
		_status_label.text = _status_text


func _edit(parent: Control, y: float, value: String) -> LineEdit:
	var e := LineEdit.new()
	e.position = Vector2(18, y)
	e.size = Vector2(572, 65)
	e.text = value
	e.add_theme_font_size_override("font_size", 24)
	e.add_theme_color_override("font_color", R.INK)
	e.add_theme_color_override("font_placeholder_color", Color("967654"))
	for state in ["normal", "focus"]:
		var style := U.box(Color("fff6df"), 6, Color("8d2c1b" if state == "focus" else "b6814b"), 2)
		style.content_margin_left = 16
		style.content_margin_right = 16
		e.add_theme_stylebox_override(state, style)
	parent.add_child(e)
	return e


# ── 视图二：房间里 ──────────────────────────────────────────────────────────

func _fill_lobby() -> void:
	crumb_text = "房间 %s · %s" % [_code, "房主" if _is_host() else "客人"]

	var cc := _row(0, 150, "房号", "念给对手听，或复制给他", U.GOLD)
	_reveal(cc)
	var code_lab := U.label(_code, 36, R.INK)
	code_lab.position = Vector2(18, 56)
	code_lab.size = Vector2(430, 54)
	code_lab.clip_text = false
	cc.add_child(code_lab)
	var copy_b := _small_button(cc, "复 制", Vector2(140, 44), Vector2(444, 65), func(): _do_copy(), U.GOLD)

	var pc := _row(162, 118, "对手", "进来了才能开局", U.GOOD)
	_reveal(pc)
	_peer_label = U.label(_peer_text(), 23, R.INK)
	_peer_label.position = Vector2(18, 58)
	_peer_label.size = Vector2(563, 42)
	_peer_label.clip_text = false
	pc.add_child(_peer_label)

	var fc := _row(292, 224, "你的阵营", "双方使用工坊成长 · 房间牌库固定 40 张" if forge_mode else "双方使用基础卡牌属性 · 房间牌库固定 40 张", U.FACTION)
	_reveal(fc)
	var labels: Array = []
	var keys: Array = []
	for f in KPData.factions():
		labels.append(str(f.get("name", f.get("key", ""))))
		keys.append(str(f.get("key", "")))
	var sel := maxi(0, keys.find(_faction))
	var pills: Array = []
	for row_i in 2:
		var from := row_i * 7
		var take := mini(7, labels.size() - from)
		if take <= 0:
			continue
		var chunk: Array = labels.slice(from, from + take)
		var got := _pills(fc, 68.0 + float(row_i) * 70.0, chunk, func(i: int): _pick_faction(str(keys[from + i])),
			80.0, 60.0, 4.0, 12.0)
		for p in got:
			p.set_meta("faction_idx", pills.size())
			pills.append(p)
	_faction_buttons = pills
	_paint_pills(pills, sel)

	if _is_host():
		var can_start := _peer_ready
		var b := _button("开 始 对 局", Vector2(374, 86), Vector2(173, 542),
			func(): _do_start(), U.GOLD if can_start else U.LINE)
		b.disabled = not can_start
		_reveal(b)
		if not can_start:
			var w := _note("等待对手加入", 632, R.INK, 21, 36)
			_reveal(w)
	else:
		var w2 := _note("等待房主开始对局", 550, R.INK, 23, 50)
		_reveal(w2)

	var leave := _button("离 开 房 间", Vector2(310, 76), Vector2(205, 690), func(): _do_leave(), U.BAD)
	_reveal(leave)

	_status_label = U.label(_status_text, 20, R.INK, HORIZONTAL_ALIGNMENT_CENTER)
	_status_label.position = Vector2(30, 788)
	_status_label.size = Vector2(660, 40)
	_status_label.clip_text = false
	body.add_child(_status_label)
	_reveal(_status_label)


func _small_button(parent: Control, text: String, rect2: Vector2, pos: Vector2, cb: Callable, _tint: Color) -> Button:
	var b := R.button(parent, text, Rect2(pos, rect2), cb, true)
	b.add_theme_font_size_override("font_size", 21)
	return b


func _peer_text() -> String:
	if _peer != "":
		return _peer
	if _peer_ready:
		return "对手已进房"
	return "还没有人来"


func _is_host() -> bool:
	if net == null:
		return true
	return bool(net.is_host)


# ── 动作 ────────────────────────────────────────────────────────────────────

func _do_create() -> void:
	if net == null:
		_say("连接暂不可用，请返回重试", U.BAD)
		return
	_nick = _nick_text()
	_code = _make_code()
	_enter_lobby("host")


func _do_join() -> void:
	if net == null:
		_say("连接暂不可用，请返回重试", U.BAD)
		return
	var code := _room_code()
	if code.is_empty():
		return
	_nick = _nick_text()
	_code = code
	_enter_lobby("guest")


func _enter_lobby(who: String) -> void:
	if _srv_edit != null and is_instance_valid(_srv_edit):
		_srv = _srv_edit.text.strip_edges()
	net.local_faction = _faction
	net.local_enhance = KPForge.build_side_enhance(KPData.lib(), KPProfile.load_profile()) if forge_mode else {}
	net.open(who, _code, _nick, _srv)
	net.hello()
	_view = "lobby"
	_peer = ""
	_peer_ready = false
	_status_text = "连接中…"
	_rebuild()


func _do_start() -> void:
	if net == null or not _is_host():
		return
	var seed_v := int(Time.get_ticks_usec() % 1000000000)
	var lib: Dictionary = KPData.lib()
	var enhance: Array = [{}, {}]
	if forge_mode:
		enhance[int(net.my_side)] = net.local_enhance
		enhance[1 - int(net.my_side)] = net.peer_enhance if net.peer_enhance is Dictionary else {}
	var cfg := {
		"r": 1,
		"seed": seed_v,
		# 每局开局抽签一次。房主重发该 start 时沿用此值。
		"firstPlayer": randi_range(0, 1),
		"deck": KPData.build_deck(40, seed_v),
		"factions": [net.local_faction, net.peer_faction],
		"hostFaction": net.local_faction,
		"guestFaction": net.peer_faction,
		# 房间对战统一使用基础属性，避免本地工坊成长带来数值差异。
		"enhance": enhance if forge_mode else null,
		"mode": "forge" if forge_mode else "normal",
	}
	_say("正在开局……", U.GOLD)
	net.begin(cfg)


func _do_leave() -> void:
	close_requested.emit()


func _do_copy() -> void:
	if _code == "":
		return
	DisplayServer.clipboard_set(_code)
	_say("房号 %s 已复制" % _code, U.GOOD)


func _pick_faction(key: String) -> void:
	if key == _faction:
		return
	_faction = key
	if net != null:
		net.set_faction(key)
	for i in _faction_buttons.size():
		if KPData.factions()[i].key == key:
			_paint_pills(_faction_buttons, i)
			break


func _nick_text() -> String:
	if _nick_edit != null and is_instance_valid(_nick_edit):
		var s := _nick_edit.text.strip_edges()
		if s != "":
			return s
	return "玩家"


func _make_code() -> String:
	var out := ""
	for i in 6:
		out += CODE_CHARS[randi() % CODE_CHARS.length()]
	return out


func _random_faction() -> String:
	var keys: Array = []
	for f in KPData.factions():
		keys.append(str(f.get("key", "")))
	if keys.is_empty():
		return ""
	return str(keys[randi() % keys.size()])


func _say(text: String, col: Color = U.DIM) -> void:
	_status_text = text
	if _status_label != null and is_instance_valid(_status_label):
		_status_label.text = text
		_status_label.add_theme_color_override("font_color", Color("982716") if col == U.BAD else R.INK)


# ── 网络回调 ────────────────────────────────────────────────────────────────

func _on_status(text: String) -> void:
	_say(text, U.DIM)


func _on_peer(text: String) -> void:
	_peer = text
	_peer_ready = true
	if _view == "lobby":
		_rebuild()
	else:
		_say("对手进房了：%s" % text, U.GOOD)


func _on_started() -> void:
	started.emit()


func _on_left() -> void:
	_peer = ""
	_peer_ready = false
	if _view == "lobby":
		_rebuild()
	_say("对手离开了房间", U.BAD)


func _on_conflict(_text: String) -> void:
	_say("对局不同步，请重新开局", U.BAD)
