## 应用外壳：首页 ↔ 二级页面（设置/回放/联机）↔ 对局屏
##
## 只做切换与生命周期管理。界面细节在 scripts/ui/ 里，
## 规则与 AI 在 scripts/engine/ 与 scripts/ai/ 里 —— 这里不认识它们。
##
## 切屏时盖一层「帘子」(_fade)：首页会把整屏刷白再交给对局，对局回首页则从深色里浮出来。
extends Control

const KPSession := preload("res://scripts/ui/kp_session.gd")
const KPHome := preload("res://scripts/ui/kp_home.gd")
const KPBattle := preload("res://scripts/ui/kp_battle.gd")
const KPSettings := preload("res://scripts/ui/kp_settings.gd")
const KPReplayData := preload("res://scripts/ui/kp_replay.gd")
const KPPageSettings := preload("res://scripts/ui/kp_settings_page.gd")
const KPPageReplay := preload("res://scripts/ui/kp_replay_page.gd")
const KPPageOnline := preload("res://scripts/ui/kp_online_page.gd")
const KPRangePage := preload("res://scripts/ui/kp_range_page.gd")
const KPForgePage := preload("res://scripts/ui/kp_forge_page.gd")
const KPForge := preload("res://scripts/ui/kp_forge.gd")
const KPProfile := preload("res://scripts/ui/kp_profile.gd")
const KPData := preload("res://scripts/ui/kp_data.gd")
const KPLoginPage := preload("res://scripts/ui/kp_login_page.gd")
const KPCloud := preload("res://scripts/ui/kp_cloud.gd")
const KPNetScript := preload("res://scripts/ui/kp_net.gd")

var _veil_tween: Tween
var _cold_start := true
var _screen: Control = null
var _fade: ColorRect = null
var _last_cfg: Dictionary = {}
var _cloud: KPCloud = null
## 联机（第 18 条）：一局一个 KPNet，锁步驱动在 scripts/ui/kp_net.gd 里
var _net = null


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST or not is_instance_valid(_screen):
		return
	if _screen.has_method("navigate_back"):
		_screen.navigate_back()
	elif _screen.has_signal("close_requested"):
		_screen.close_requested.emit()


func _ready() -> void:
	get_tree().quit_on_go_back = false
	print("[王座交锋] main ready")
	_fade = ColorRect.new()
	_fade.name = "Fade"
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.color = Color(0.045, 0.055, 0.08, 1.0)
	add_child(_fade)
	_cloud = KPCloud.new()
	add_child(_cloud)
	show_home()


func _clear_screen() -> void:
	if _screen == null:
		return
	remove_child(_screen)
	_screen.queue_free()
	_screen = null


## 帘子盖到最上层，然后从 col 化开到透明
func _veil(col: Color, sec: float) -> void:
	if _fade == null:
		return
	move_child(_fade, get_child_count() - 1)
	if _veil_tween and _veil_tween.is_valid():
		_veil_tween.kill()
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	_fade.color = col
	var tw := create_tween()
	_veil_tween = tw
	tw.tween_property(_fade, "color", Color(col.r, col.g, col.b, 0.0), maxf(0.05, sec)) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


	tw.tween_callback(func(): _fade.mouse_filter = Control.MOUSE_FILTER_IGNORE)


func show_home() -> void:
	_clear_screen()
	var home := KPHome.new()
	home.anim = KPSettings.anim_scale()
	home._input_block_until = Time.get_ticks_msec() + 420
	home.intro = _cold_start
	_cold_start = false
	home.start_requested.connect(_on_start)
	home.open_page.connect(show_page)
	add_child(home)
	_screen = home
	_veil(Color("260f12"), 0.20 if home.intro else 0.32)


## 二级页面：设置 / 回放 / 联机
func show_page(page_name: String) -> void:
	_clear_screen()
	var page: Control = null
	match page_name:
		"settings":
			page = KPPageSettings.new()
		"replay":
			var rp := KPPageReplay.new()
			rp.play_requested.connect(start_replay)
			page = rp
		"online":
			var online_page := KPPageOnline.new()
			online_page.net = _make_net()
			online_page.started.connect(_on_net_started)
			page = online_page
		"online_forge":
			var forge_online := KPPageOnline.new()
			forge_online.forge_mode = true
			forge_online.title_text = "强化联机"
			forge_online.crumb_text = "双方各自使用自己的强化卡组"
			forge_online.net = _make_net()
			forge_online.started.connect(_on_net_started)
			page = forge_online
		"forge":
			page = KPForgePage.new()
		"login":
			page = KPLoginPage.new()
		"range":
			page = KPRangePage.new()
		"range_forge":
			var forge_range := KPRangePage.new()
			forge_range.forge_mode = true
			page = forge_range
		"spectate":
			var watch_page := KPPageOnline.new()
			watch_page.watch_mode = true
			watch_page.title_text = "观 战"
			watch_page.crumb_text = "只读跟随 · 不显示双方手牌"
			_net = KPNetScript.new()
			add_child(_net)
			watch_page.net = _net
			watch_page.started.connect(_on_spectate_started)
			page = watch_page
		_:
			show_home()
			return
	page.anim = KPSettings.anim_scale()
	if page_name == "spectate":
		page.close_requested.connect(_leave_spectate)
	elif page_name in ["online", "online_forge"]:
		page.close_requested.connect(_leave_online)
	else:
		page.close_requested.connect(show_home)
	add_child(page)
	_screen = page
	_veil(Color("2b1714ed"), 0.24)


func _on_start(cfg: Dictionary) -> void:
	var c := cfg.duplicate()
	if str(c.get("mode", "normal")) == "forge":
		# 强化模式才读取成长数据，AI 强化由种子与难度决定。
		var lib: Dictionary = KPData.lib()
		var foe_profile: Dictionary = KPForge.ai_forge(lib, int(c.get("seed", 0)), str(c.get("difficulty", "normal")))
		var foe: Dictionary = KPForge.build_side_enhance(lib, foe_profile)
		c["enhance"] = KPForge.build_enhance_pair(lib, KPProfile.load_profile(), foe)
	else:
		# 普通模式双方只用卡面属性。
		c["enhance"] = null
	_last_cfg = c.duplicate()
	start_battle(c)
	_veil(Color("2b1714"), 0.26)


## 开一局。会话与界面同时建，会话的 changed 信号驱动界面重绘。
## 打完（或投降）自动把「种子 + 动作序列」存成回放。
func start_battle(cfg: Dictionary, shared_session = null) -> void:
	_clear_screen()
	var sess = shared_session if shared_session != null else KPSession.new()
	var battle := KPBattle.new()
	battle.session = sess       # 先挂好会话，_ready 里要连它的信号
	battle.anim = KPSettings.anim_scale()
	if sess.net != null and sess.net.is_watcher:
		battle.back_to_home.connect(_leave_spectate)
	else:
		battle.back_to_home.connect(show_home)
	battle.restart_requested.connect(_on_restart)
	add_child(battle)
	_screen = battle
	if _fade != null:
		move_child(_fade, get_child_count() - 1)
	if sess.net == null or not sess.net.is_watcher:
		sess.finished.connect(func():
			_save_record(sess)
			_settle_profile(sess))
	if shared_session == null:
		sess.start(cfg)             # 不 await：协程自己跑，状态通过 changed 回来


func _on_spectate_started() -> void:
	if _net == null or _net.session == null:
		return
	start_battle({}, _net.session)


func _leave_spectate() -> void:
	if _net != null:
		if _net.running:
			_net.close("leave")
		_net.queue_free()
		_net = null
	show_home()


## 放一份回放：同种子同动作重演一遍
func start_replay(rec: Dictionary, step := -1, paused := false, speed := 1.0) -> void:
	_clear_screen()
	var sess := KPSession.new()
	sess.replay_mode = true
	var battle := KPBattle.new()
	battle.session = sess
	battle.anim = KPSettings.anim_scale()
	battle.back_to_home.connect(show_home)
	battle.restart_requested.connect(func(): start_replay(rec))
	battle.seek_requested.connect(func(index, hold, rate): start_replay.call_deferred(rec, index, hold, rate))
	add_child(battle)
	_screen = battle
	if _fade != null:
		move_child(_fade, get_child_count() - 1)
	var movie := rec.duplicate()
	movie.pace = 0.78
	sess.start_replay(movie, step, paused, speed)
	if step < 0:
		_veil(Color("241411"), 0.22)


func _save_record(sess) -> void:
	if sess == null or sess.replay_mode or sess.record.is_empty():
		return
	KPReplayData.save(sess.make_record())


## 一局打完：算奖励、写档案、把结算塞进结果面板（重放不算战绩）
func _settle_profile(sess) -> void:
	if sess == null or sess.replay_mode or sess.rewarded:
		return
	if sess.game == null or not sess.game.is_over():
		return
	sess.rewarded = true
	var st: Dictionary = sess.game.state
	var human := int(sess.human_side)
	var kills := int((st.stats.get("killsBySide", [0, 0]) as Array)[human])
	var res := KPProfile.apply_result(KPProfile.load_profile(), st.get("winner", null), human,
		int(st.turn), float(st.players[human].kingHp), kills, "ai")
	KPProfile.save_profile(res.profile)
	var reward: Dictionary = res.reward
	var info := {
		"lines": reward.get("lines", []), "gold": int(reward.get("total", 0)),
		"dust": int(reward.get("dust", 0)), "perf": int(reward.get("perf", 0)),
		"goldAfter": int(res.profile.gold), "dustAfter": int(res.profile.dust),
		"levelAfter": int(res.levelAfter), "leveledUp": bool(res.leveledUp),
	}
	if _screen != null and _screen.has_method("show_reward"):
		_screen.show_reward(info)
	if _cloud != null and _cloud.logged_in():
		_cloud.auto_push(res.profile)   # 不 await：同步失败不影响对局结果


# ── 联机 ────────────────────────────────────────────────────────────────────

func _make_net():
	_drop_net()
	var n = KPNetScript.new()
	n.name = "Net"
	add_child(n)
	_net = n
	n.sig_restart.connect(func():
		if is_instance_valid(n):
			n.restart())
	return n


## 收掉旧连接：先喊一声 bye 再让它自己退场（立刻 free 会把告别请求掐断）
func _drop_net() -> void:
	if _net == null:
		return
	var old = _net
	_net = null
	if old.running:
		old.close("home")
	var tm := get_tree().create_timer(2.0)
	tm.timeout.connect(func():
		if is_instance_valid(old):
			old.queue_free())


## 对手（或自己）点了开局：把 KPNet 建好的 session 交给对局屏
func _on_net_started() -> void:
	if _net == null or _net.session == null:
		return
	_clear_screen()
	var battle := KPBattle.new()
	battle.session = _net.session
	battle.online = true
	battle.anim = KPSettings.anim_scale()
	battle.back_to_home.connect(_leave_online)
	battle.restart_requested.connect(_on_online_restart)
	add_child(battle)
	_screen = battle
	if _fade != null:
		move_child(_fade, get_child_count() - 1)
	_net.sig_left.connect(func(): battle.net_notice("对手离开了房间"))
	_net.sig_conflict.connect(func(text: String): battle.net_notice("与对手进度不一致：%s" % text, true))
	_veil(Color(0.045, 0.055, 0.08, 0.9), 0.4)


func _leave_online() -> void:
	_drop_net()
	show_home()


func _on_online_restart() -> void:
	if _net == null:
		return
	if _net.is_host:
		_net.restart()        # 房主直接重开，对端收到 start 就跟着重建
	else:
		_net.ask_restart()    # 客人只能请求，等房主决定


func _on_restart() -> void:
	start_battle(_last_cfg)
	_veil(Color("2b1714"), 0.26)
