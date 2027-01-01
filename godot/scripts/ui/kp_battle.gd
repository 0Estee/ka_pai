## 对局屏：HUD + 战场 + 手牌 + 提问面板 + 演出 + 终局面板
##
## 以 720×1280 为基准，长屏扩展战场，矮屏按最小高度缩放。
##
## 它只做两件事：把 KPSession 的状态画出来；把点击翻译成 KPSession 的动作。
## 规则一条都不在这里 —— 那是 scripts/engine/ 的事。
class_name KPBattle
extends Control

signal back_to_home
signal restart_requested
signal seek_requested(index: int, paused: bool, rate: float)
var _timeline: HSlider
var _toggle_play: Button
var _rate_button: Button
var _time_label: Label
var _scrubbing := false
var _restore_paused := false

const Report := preload("res://scripts/ui/kp_report.gd")
const KPC := preload("res://scripts/engine/kp_constants.gd")
const U := preload("res://scripts/ui/kp_ui.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")

const R := preload("res://scripts/ui/kp_royal.gd")
const KING_TARGET := Rect2(0, 0, 311, 120)
const DESIGN := Vector2(720, 1280)

const MIN_H := 1180.0              # 设计稿至少要多高（再矮就把界面整体缩小）
const CELL_W := 174.0
const CELL_GAP := 6.0
const BOARD_HEADER := 2.0
const HAND_PADDING := 4.0
const HAND_STEP := 142.0
const HAND_ARC_ANGLE := 0.14
const HAND_ARC_SAG := 12.0
const HAND_EDGE_WIDTH := 24.0
const HAND_SCROLLBAR_H := 6.0

class HpMeter extends Control:
	var track_style := StyleBoxFlat.new()
	var fill_style := StyleBoxFlat.new()
	var fill_ratio := 1.0
	var preview_ratio := 0.0
	var fill_color := Color(0.24, 0.72, 0.39)
	var value_text := ""

	func _init() -> void:
		track_style.bg_color = Color(0.055, 0.065, 0.075, 0.96)
		track_style.set_corner_radius_all(6)
		track_style.border_color = U.GOLD.darkened(0.30)
		track_style.set_border_width_all(1)
		fill_style.set_corner_radius_all(6)

	func fill_width() -> float:
		return size.x * clampf(fill_ratio, 0.0, 1.0)

	func fill_rect() -> Rect2:
		return Rect2(Vector2.ZERO, Vector2(size.x * clampf(fill_ratio, 0.0, 1.0), size.y))

	func preview_rect() -> Rect2:
		var width := minf(fill_width(), size.x * preview_ratio)
		return Rect2(Vector2(fill_width() - width, 0), Vector2(width, size.y))

	func _draw() -> void:
		track_style.draw(get_canvas_item(), Rect2(Vector2.ZERO, size))
		var fill := fill_rect()
		var width := fill.size.x
		if width > 0.0:
			fill_style.bg_color = fill_color
			fill_style.corner_radius_top_left = 6
			fill_style.corner_radius_bottom_left = 6
			fill_style.corner_radius_top_right = 6
			fill_style.corner_radius_bottom_right = 6
			fill_style.draw(get_canvas_item(), Rect2(Vector2(1, 1), Vector2(maxf(0.0, width - 2), maxf(0.0, size.y - 2))))
		var preview_area := preview_rect()
		if preview_area.size.x > 0.0:
			var preview_style := StyleBoxFlat.new()
			preview_style.bg_color = Color(0.91, 0.91, 0.82, 0.78)
			preview_style.corner_radius_top_right = 6
			preview_style.corner_radius_bottom_right = 6
			preview_style.draw(get_canvas_item(), Rect2(preview_area.position + Vector2(1, 1), Vector2(maxf(0.0, preview_area.size.x - 2), maxf(0.0, size.y - 2))))

# 各区域的实际矩形：按窗口比例在 _layout() 里算，屏幕越高战场与手牌越大。
# （作者 m01990 第 8 条：大小要适配所有屏幕 —— 不再固定 720×1280 留黑边）
var _r_top := Rect2(0, 0, 720, 118)
var _r_banner := Rect2(0, 122, 720, 44)
var _r_board := Rect2(8, 174, 704, 478)
var _r_hint := Rect2(8, 658, 704, 30)
var _r_hand := Rect2(0, 694, 720, 300)
var _r_preview := Rect2(8, 1000, 704, 150)
var _r_action := Rect2(0, 1158, 720, 96)
var _vh := 1280.0                  # 当前设计稿高（宽度恒为 720）
var _safe_top_extension := 0.0
var _cell_h := 106.0               # 战场每排高度
var _rows_y0 := 28.0               # 第一排的 y（四排整体在战场里垂直居中）
var _trap_band := 36.0             # 中间陷阱带的高度
const HALVES := ["foe_back", "foe_front", "my_front", "my_back"]

var session = null

var _frame: Control
var _arena_bg: TextureRect
var _table: TextureRect
var _rail: TextureRect
var _landing: Dictionary = {}
var _menu_open := false
var _report_open := false
var _report_turn := 1
var _report_scroll: ScrollContainer
var _report_paused := false
var _overlay_fresh := false
var _spell_pick := {}
var _cast_prompt := {}
var _cast_iid := -1
var _cast_opts := {}
var _king_mark: Panel
var _paused_before_menu := false
var _top: Control
var _top_refs: Dictionary = {}   # HUD 里会被反复改写的节点
var _banner: Control
var _board: Control
var _arena_base: Panel
var _hint: Label
var _hand_scroll: ScrollContainer
var _hand_row: Control
var _hand_edge_left: TextureRect
var _hand_edge_right: TextureRect
var _life_strip: Control
var _life_refs: Dictionary = {}
var _action: Control
var _fx_layer: Control
var _overlay: Control
var _stone_hit: AudioStreamPlayer

var _selected_iid := -1
var _sacrifice_mode := false
var _brew_mode := false
var _brew_selected: Array[int] = []
var _legal: Dictionary = {}        # iid -> legal play entry
var _cell_nodes: Dictionary = {}   # "lane:half" -> Control
var _detail_iid := -1
var _detail_card := ""             # 详情浮层的卡牌 id
var _detail_uid := -1              # 详情浮层的场上单位 uid
var _result_shown := false
## 结算信息（金币 / 星尘 / 表现分）：外壳算好塞进来，结果面板显示
var reward_info: Dictionary = {}
## 联机对局：没有 AI、不结算金币、提问可能轮到对手答（第 18 条）
var online := false

# ── 动画状态 ────────────────────────────────────────────────────────────────
# anim 是全局速度倍率：1.0 正常，0.0 代表整套动画关掉（自检脚本用，点一下就生效）
var anim := 1.0
var _busy_anim := false            # 卡牌还在飞：这段窗口里不接受新的输入
var _fx_queue_running := false
var _pending_fx: Array = []        # _on_fx 先攒着，等 _refresh 把节点建好再放
var _prev_units: Dictionary = {}   # 上一帧场上单位快照 uid -> {lane,row,side,name,atk,hp}
var _prev_hand: Array = []         # 上一帧手牌 iid 顺序
var _first_paint := true
var _cell_sig: Dictionary = {}     # "lane:half" -> 内容签名；签名没变就复用节点，动画不被打断
var _overlay_key := ""             # 浮层内容指纹；没变就不重播弹出动画
var _last_selected := -1
var _hand_added: Array = []        # 本次 _build_hand 新加入的手牌 iid（用来做进场动画）
var _opening_hand_done := false
var _hand_flying := false
var _deal_time := 0.0
var _deal_tween: Tween

# ── 拖拽出牌（作者 2026-11-08 第 5 条）──────────────────────────────────────
# 长按手牌 0.26s 或按住拖出 18px 进入拖拽；松手落在哪里就打到哪里。
# 指向性锦囊拖到敌方单位 / 敌方国王上 —— 目标就是拖到的那个。
var _scrolling_hand := false
var _scroll_start := 0
var _press_iid := -1
var _press_node: Control = null
var _press_at := 0                # Time.get_ticks_msec()
var _press_pos := Vector2.ZERO    # 设计稿坐标
var _pointer := Vector2.ZERO      # 设计稿坐标下的当前指针
var _drag_iid := -1
var _drag_ghost: Control = null
var _drag_src: Control = null
var _drag_grab := Vector2.ZERO
var _drag_uids: Array = []        # 这张牌能指向的单位 uid
var _drag_king := false
var _drag_marks: Array = []


# ══════════════════════════════════════════════════════════
# 构建
# ══════════════════════════════════════════════════════════

func _exit_tree() -> void:
	if session != null and session.ai != null and session.net == null:
		session.ai.cancelled = true
	if _replay():
		session.replay_cancelled = true


func _ready() -> void:
	size = get_viewport_rect().size
	resized.connect(_fit)
	get_viewport().size_changed.connect(_resize_screen)
	_build()
	if session != null:
		session.changed.connect(_refresh)
		session.fx.connect(_on_fx)
		session.finished.connect(_on_finished)
		session.notice.connect(_toast)
	_refresh()


func _build() -> void:
	R.landscape(self, Color("1f0e1cc0"))

	_frame = Control.new()
	_frame.size = Vector2(DESIGN.x, _vh)
	_frame.clip_contents = false
	add_child(_frame)
	_arena_bg = R.picture(_frame, "arena", Rect2(0, 0, DESIGN.x, 820))
	_table = R.picture(_frame, "table", Rect2(0, 820, DESIGN.x, 460))
	_stone_hit = AudioStreamPlayer.new()
	_stone_hit.stream = preload("res://assets/stone_impact.wav")
	add_child(_stone_hit)

	_top = Panel.new()
	_top.position = _r_top.position
	_top.size = _r_top.size
	_frame.add_child(_top)

	_banner = Panel.new()
	_banner.position = _r_banner.position
	_banner.size = _r_banner.size
	_frame.add_child(_banner)

	_board = Control.new()
	_board.position = _r_board.position
	_board.size = _r_board.size
	_frame.add_child(_board)
	_arena_base = Panel.new()
	_arena_base.size = _r_board.size
	_arena_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arena_base.add_theme_stylebox_override("panel", U.box(Color(0, 0, 0, 0), 0))
	_board.add_child(_arena_base)

	_top.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_banner.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_rail = R.picture(_board, "rail", Rect2(0, 0, DESIGN.x, 40))
	for i in 4:
		R.caption(_banner, ["山 地", "左平地", "右平地", "水 路"][i], Rect2(i * 180, 0, 180, 40), 24)

	_hint = R.caption(_frame, "", _r_hint, 20)
	_hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_hint.max_lines_visible = 3
	_hand_scroll = ScrollContainer.new()
	_hand_scroll.position = _r_hand.position
	_hand_scroll.size = _r_hand.size
	_hand_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_hand_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_frame.add_child(_hand_scroll)
	var bar := _hand_scroll.get_h_scroll_bar()
	var track := U.box(Color(U.BG, 0.75), 3)
	track.content_margin_top = HAND_SCROLLBAR_H * 0.5
	track.content_margin_bottom = HAND_SCROLLBAR_H * 0.5
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("scroll_focus", track)
	bar.add_theme_stylebox_override("grabber", U.box(Color(U.GOLD, 0.55), 3))
	bar.add_theme_stylebox_override("grabber_highlight", U.box(U.GOLD, 3))
	bar.add_theme_stylebox_override("grabber_pressed", U.box(U.GOLD, 3))
	_life_strip = Control.new()
	_life_strip.position = Vector2.ZERO
	_life_strip.size = Vector2(DESIGN.x, _r_top.size.y)
	_life_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_life_strip)
	_hand_row = Control.new()
	_hand_row.size = _hand_scroll.size
	_hand_scroll.add_child(_hand_row)
	_hand_edge_left = _make_hand_edge(true)
	_hand_edge_right = _make_hand_edge(false)
	_frame.add_child(_hand_edge_left)
	_frame.add_child(_hand_edge_right)
	bar.value_changed.connect(_layout_hand)

	_action = Control.new()
	_action.position = _r_action.position
	_action.size = _r_action.size
	_frame.add_child(_action)

	_fx_layer = Control.new()
	_fx_layer.z_index = 10
	_fx_layer.size = Vector2(DESIGN.x, _vh)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_fx_layer)

	_overlay = Control.new()
	_overlay.z_index = 50
	_overlay.size = Vector2(DESIGN.x, _vh)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_overlay)

	_fit()


func _resize_screen() -> void:
	size = get_viewport_rect().size
	_fit()


func _fit() -> void:
	if _frame == null:
		return
	var safe := R.safe_rect(self)
	var avail := safe.size
	if avail.x <= 0.0 or avail.y <= 0.0:
		avail = get_viewport_rect().size
	if avail.x <= 0.0 or avail.y <= 0.0:
		avail = DESIGN
	# 宽度撑满：手机屏越窄，界面等比越小；屏够高时纵向多出来的分给战场和手牌
	var s := avail.x / DESIGN.x
	if s <= 0.0 or not is_finite(s):
		s = 1.0
	var h := avail.y / s
	if h < MIN_H:
		# 平板这种「矮宽」屏：按最小高度缩，横向居中
		s = avail.y / MIN_H
		h = MIN_H
	_frame.scale = Vector2(s, s)
	_frame.position = safe.position + Vector2((avail.x - DESIGN.x * s) * 0.5, 0.0)
	_safe_top_extension = maxf(0.0, safe.position.y / s)
	_arena_bg.position = -_frame.position / s
	_layout(h)


## 纵向弹性布局：上下固定件从两端往中间排，剩下的高度给战场和手牌
func _layout(h: float) -> void:
	_vh = maxf(h, MIN_H)
	_r_top = Rect2(0, 0, DESIGN.x, 120)
	_r_banner = Rect2(0, 120, DESIGN.x, 40)
	var bar_height := 126.0 if _replay() else 100.0
	_r_action = Rect2(0, _vh - bar_height, DESIGN.x, bar_height - 4)
	_r_hand = Rect2(0, _r_action.position.y - 248, DESIGN.x, 248)
	_r_preview = Rect2(0, _r_hand.position.y - 118, 306, 118)
	_r_hint = Rect2(308, _r_preview.position.y + 12, 226, 94)
	_r_board = Rect2(0, _r_banner.end.y, DESIGN.x, _r_preview.position.y - _r_banner.end.y - 4)
	_cell_h = (_r_board.size.y - BOARD_HEADER - 3.0 * CELL_GAP - _trap_band) / 4.0
	_rows_y0 = BOARD_HEADER
	_frame.size = Vector2(DESIGN.x, _vh)
	_arena_bg.size = Vector2(size.x / _frame.scale.x, _r_preview.position.y + _safe_top_extension)
	_table.position = Vector2(_arena_bg.position.x, _r_preview.position.y)
	_table.size = Vector2(_arena_bg.size.x, (size.y - _frame.position.y) / _frame.scale.y - _table.position.y)
	_rail.position.y = _rows_y0 + 2.0 * (_cell_h + CELL_GAP) - 2.0
	if _fx_layer != null:
		_fx_layer.size = Vector2(DESIGN.x, _vh)
	if _overlay != null:
		_overlay.size = Vector2(DESIGN.x, _vh)
	_apply_layout()


## 把算好的矩形套到已经建出来的节点上：屏幕旋转 / 改变窗口大小时也要跟着变
func _apply_layout() -> void:
	if _top != null:
		_top.position = _r_top.position
		_top.size = _r_top.size
	if _banner != null:
		_banner.position = _r_banner.position
		_banner.size = _r_banner.size
	if _board != null:
		_board.position = _r_board.position
		_board.size = _r_board.size
	if _arena_base != null:
		_arena_base.size = _r_board.size
	if _hint != null:
		_hint.position = _r_hint.position
		_hint.size = _r_hint.size
	if _hand_scroll != null:
		_hand_scroll.position = _r_hand.position
		_hand_scroll.size = _r_hand.size
	if _life_strip != null:
		_life_strip.position = Vector2(0, _r_preview.position.y)
		_life_strip.size = Vector2(DESIGN.x, 118)
	if _action != null:
		_action.position = _r_action.position
		_action.size = _r_action.size
	# 格子是按 _cell_h 摆的：高度变了就重排一遍（内容没变会复用节点）
	if _board != null and not _cell_nodes.is_empty() and session != null and session.game != null:
		_refresh()


# ══════════════════════════════════════════════════════════
# 刷新
# ══════════════════════════════════════════════════════════

func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _refresh() -> void:
	if session == null or session.game == null or (_replay() and (session.replay_seek >= 0 or session.replay_cancelled)):
		return
	var g = session.game
	var st: Dictionary = g.state
	var me: Dictionary = st.players[session.human_side]
	var foe: Dictionary = st.players[session.ai_side]

	_legal = {}
	for entry in session.legal_plays():
		_legal[int(entry.iid)] = entry
	if _selected_iid >= 0 and (not _legal.has(_selected_iid) or not session.is_my_turn() or session.pending() != null):
		_selected_iid = -1
	_spell_pick = {}
	if _selected_iid >= 0 and _legal[_selected_iid].places.has(null):
		_spell_pick = session.drag_targets(_card_id_of(_selected_iid))
	if _selected_iid < 0 or not _legal[_selected_iid].get("places", []).has(_landing):
		_landing = {}

	_build_top(st, me, foe)
	_build_board(st)
	_build_life_strip(st, me, foe)
	_build_hand(me)
	_build_action(st)
	_build_overlay(st)
	_hint.text = _hint_text(st)

	_after_refresh(st)


func _lab(parent: Node, text: String, rect: Rect2, fs: int, col: Color,
		align: int = HORIZONTAL_ALIGNMENT_LEFT, clip := true) -> Label:
	var l := U.label(text, fs, col, align)
	l.clip_text = clip
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	# 先入树再定尺寸：Label 还没算过最小尺寸时设 size 会被「文字原宽」钳住，
	# 于是 88 宽的框变成 109 宽跑出卡面（这就是作者看到的文字出界）
	l.update_minimum_size()
	l.position = rect.position
	l.size = rect.size
	return l


## 用主题字体量一遍文字在给定宽度下的高度，好让面板按内容排版
func _text_h(parent: Control, text: String, width: float, fs: int) -> float:
	var f: Font = parent.get_theme_font("font")
	if f == null:
		return float(fs) * 1.6
	var sz: Vector2 = f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, fs)
	return sz.y


## 把一段文字塞进「宽度 width × 高度 max_h」的框：先试大字号，放不下就降字号，
## 最小字号还放不下就二分找最长能放下的前缀、补省略号。返回 [文字, 字号]。
## wrap=false 按单行量宽（名字那种），wrap=true 按自动换行量高（效果文字）。
func _fit_text(parent: Control, text: String, width: float, sizes: Array, max_h: float,
		wrap: bool) -> Array:
	if text == "":
		return ["", int(sizes[0])]
	var f: Font = parent.get_theme_font("font")
	if f == null or width <= 4.0:
		return [text, int(sizes[0])]
	for sv in sizes:
		var fs := int(sv)
		if wrap:
			if f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, fs).y <= max_h:
				return [text, fs]
		else:
			var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if w <= width:
				return [text, fs]
	var last := int(sizes[sizes.size() - 1])
	var lo := 0
	var hi := text.length()
	while lo < hi:
		var mid := int((lo + hi + 1) / 2)
		var probe: String = text.substr(0, mid) + "…"
		var ok := false
		if wrap:
			ok = f.get_multiline_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, width, last).y <= max_h
		else:
			ok = f.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, last).x <= width
		if ok:
			lo = mid
		else:
			hi = mid - 1
	return [text.substr(0, lo) + "…", last]


func _wrap(parent: Node, text: String, rect: Rect2, fs: int, col: Color,
		align: int = HORIZONTAL_ALIGNMENT_LEFT, clip: bool = true) -> Label:
	var l := U.label(text, fs, col, align)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.clip_text = clip
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	l.update_minimum_size()
	l.position = rect.position
	l.size = rect.size
	return l


# ── 顶部 HUD ────────────────────────────────────────────────────────────────

## HUD 只在开局建一次，之后原地改文字/血条 —— 每次 _refresh 重建 14 个节点要 6ms，
## 手机上就是「点一下卡半拍」。现在常态刷新降到 0.1ms 级。
func _build_top(st: Dictionary, me: Dictionary, foe: Dictionary) -> void:
	if _top_refs.is_empty():
		_top_refs["me"] = _side_block(_life_strip, "me")
		_top_refs["foe"] = _side_block(_top, "foe")
		_top_refs["phase"] = R.caption(_top, "", Rect2(306, 12, 194, 48), 28)
		_top_refs["turn"] = R.caption(_top, "", Rect2(306, 59, 194, 42), 22)
		var deck := Panel.new()
		deck.position = Vector2(514, 12)
		deck.size = Vector2(85, 96)
		deck.rotation = 0.063
		deck.add_theme_stylebox_override("panel", U.box(Color("42232a"), 8, U.GOLD, 3))
		_top.add_child(deck)
		_top_refs["counts"] = R.caption(deck, "", Rect2(0, 5, 85, 48), 30)
		R.caption(deck, "共享", Rect2(0, 51, 85, 37), 19)
		U.on_click(deck, func(): _toast("共享牌库还剩 %d 张" % session.game.state.deck.size()))
		_top_refs.report = R.button(_top, "战报", Rect2(606, 0, 112, 58), _toggle_report)
		_top_refs.menu = R.button(_top, "菜单", Rect2(606, 59, 112, 58), _toggle_menu)
		_top_refs.cancel = R.cancel_cast(_top,_cancel_pick)
		_top_refs.cancel.position = Vector2(620,18)
		R.picture(_life_strip, "coin_crown", Rect2(538, 34, 54, 54), true)
		_life_refs["details"] = R.caption(_life_strip, "", Rect2(587, 30, 128, 60), 30)
	_top_refs.cancel.visible = not _spell_pick.is_empty()
	_top_refs.menu.visible = _spell_pick.is_empty()
	_top_refs.report.visible = _spell_pick.is_empty()
	_update_side_block(_top_refs.me, me, true)
	_update_side_block(_top_refs.foe, foe, false)
	_top_refs.phase.text = "第 %d 回合" % int(st.turn)
	if session.net != null and session.net.is_watcher:
		_top_refs.turn.text = "观战 · %d 人" % int(session.net.watchers)
	else:
		_top_refs.turn.text = _phase_name(str(st.phase)) if not _replay() else "回放 · " + _phase_name(str(st.phase))
	_top_refs.counts.text = str(st.deck.size())


func _side_block(parent: Control, side: String) -> Dictionary:
	var refs := {}
	var root := Control.new()
	root.size = Vector2(304, 118)
	parent.add_child(root)
	R.picture(root, "ribbon", Rect2(62, 16, 242, 87))
	refs.avatar = R.picture(root, side, Rect2(3, 1, 116, 116))
	refs.name = R.caption(root, "", Rect2(116, 20, 162, 34), 21)
	refs.bits = R.caption(root, "", Rect2(119, 77, 156, 23), 15)
	refs.meter = _make_hp_meter(root, side, Vector2(118, 54), 156)
	_life_refs[side] = refs.meter
	refs.hp = R.caption(root, "", Rect2(64, 69, 58, 42), 24)
	U.on_click(root, func():
		if side == "foe" and _spell_pick.get("king",false):
			_commit_spell({"targetKing":true,"targetKingSide":session.ai_side})
			return
		var p: Dictionary = session.game.state.players[session.human_side if side == "me" else session.ai_side]
		_toast("%s · 手牌 %d · 超能力 %d" % [DATA.faction_name(p.faction), p.hand.size(), p.get("superpowers", []).size()]))
	return refs


func _update_side_block(refs: Dictionary, p: Dictionary, is_me: bool) -> void:
	var first := int(session.game.state.firstPlayer) == int(session.human_side)
	var watching: bool = session.net != null and session.net.is_watcher
	var label := ("玩家 1" if is_me else "玩家 2") if watching else ("我王" if is_me else "敌王")
	refs.name.text = label + (" · 先手" if is_me == first else " · 后手")
	refs.bits.text = "%s · 手牌 %d" % [DATA.faction_name(p.get("faction", "")), p.hand.size()]
	refs.hp.text = U.num(maxf(0, p.kingHp))


func _build_life_strip(_st: Dictionary, me: Dictionary, foe: Dictionary) -> void:
	_update_hp_meter("me", me)
	_update_hp_meter("foe", foe)
	_life_refs.details.text = "%s / %s" % [U.num(me.mana), U.num(me.manaCap)]


func _make_hp_meter(parent: Control, side: String, pos: Vector2, width: float) -> HpMeter:
	var meter := HpMeter.new()
	meter.position = pos
	meter.size = Vector2(width, 20)
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(meter)
	var label := _lab(meter, "", Rect2(0, 0, width, 20), 13, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color(0.025, 0.03, 0.035, 0.95))
	label.add_theme_constant_override("outline_size", 2)
	_life_refs[side + "_label"] = label
	return meter


func _make_hand_edge(left: bool) -> TextureRect:
	var gradient := Gradient.new()
	var shade := Color(0.035, 0.045, 0.06, 0.92)
	gradient.set_color(0 if left else 1, shade)
	gradient.set_color(1 if left else 0, Color(shade, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = int(HAND_EDGE_WIDTH)
	texture.height = 2
	texture.fill_from = Vector2(0, 0.5)
	texture.fill_to = Vector2(1, 0.5)
	var edge := TextureRect.new()
	edge.texture = texture
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge.hide()
	return edge


func _make_mana_meter(parent: Control) -> HpMeter:
	var meter := HpMeter.new()
	meter.position = Vector2(302, 9)
	meter.size = Vector2(160, 20)
	meter.fill_color = Color(0.27, 0.58, 0.88)
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(meter)
	var label := _lab(meter, "", Rect2(0, 0, 160, 20), 12, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color(0.025, 0.03, 0.035, 0.95))
	label.add_theme_constant_override("outline_size", 2)
	_life_refs["mana_label"] = label
	return meter


func _update_hp_meter(side: String, player: Dictionary) -> void:
	var current := maxf(0, float(player.get("kingHp", 0)))
	var maximum := maxf(1.0, float(player.get("kingMaxHp", 1)))
	var meter: HpMeter = _life_refs[side]
	var pending_hit := _has_queued_king_damage(session.human_side if side == "me" else session.ai_side)
	if not pending_hit and not bool(meter.get_meta("animating_damage", false)):
		meter.fill_ratio = clampf(current / maximum, 0.0, 1.0)
	meter.fill_color = Color("288cb0") if side == "me" else Color("c73e2e")
	_life_refs[side + "_label"].text = "%s / %s" % [U.num(current), U.num(maximum)]
	meter.queue_redraw()


func _has_queued_king_damage(side: int) -> bool:
	for ev in _pending_fx:
		if str(ev.get("kind", "")) == "king-damage" and int(ev.get("side", -1)) == side:
			return true
	return false


func _show_hp_preview(side: int, amount: float) -> void:
	var name := "me" if side == session.human_side else "foe"
	var meter: HpMeter = _life_refs[name]
	var player: Dictionary = session.game.state.players[side]
	meter.preview_ratio = clampf(amount / maxf(1.0, float(player.get("kingMaxHp", 1))), 0.0, meter.fill_ratio)
	meter.queue_redraw()


func _animate_king_damage(side: int, amount: float) -> void:
	var name := "me" if side == session.human_side else "foe"
	var meter: HpMeter = _life_refs[name]
	var player: Dictionary = session.game.state.players[side]
	var maximum := maxf(1.0, float(player.get("kingMaxHp", 1)))
	var before := meter.fill_ratio
	var after := clampf(float(player.get("kingHp", 0)) / maximum, 0.0, before)
	meter.set_meta("animating_damage", true)
	_show_hp_preview(side, amount)
	if _anim_on():
		await get_tree().create_timer(_t(0.12)).timeout
	meter.preview_ratio = 0.0
	meter.queue_redraw()
	if _anim_on():
		var tween := create_tween()
		tween.tween_method(func(value: float):
			meter.fill_ratio = lerpf(before, after, value)
			meter.queue_redraw(), 0.0, 1.0, _t(0.28)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		await tween.finished
	else:
		meter.fill_ratio = after
		meter.queue_redraw()
	meter.set_meta("animating_damage", false)


func _phase_name(phase: String) -> String:
	match phase:
		"TURN_START": return "回合开始"
		"DEPLOY_FIRST": return "先手放置"
		"DEPLOY_SECOND": return "后手放置"
		"SPELL_FIRST": return "先手锦囊"
		"SPELL_SECOND": return "后手锦囊"
		"COMBAT": return "开战结算"
		"TURN_END": return "回合结束"
		_: return "准备中"


func _who_won_text(st: Dictionary) -> String:
	if st.get("winner", null) == null:
		return "尚未结束"
	if int(st.winner) == session.human_side:
		return "你赢了"
	return "你输了"


# ── 战场 ────────────────────────────────────────────────────────────────────

func _cell_rect(lane_i: int, half_i: int) -> Rect2:
	var inner_w := 4.0 * CELL_W + 3.0 * CELL_GAP
	var x0 := (_r_board.size.x - inner_w) * 0.5
	# 前半场两排在上，后半场两排在下，中间留一条陷阱带（作者第 7 条）
	var y := _rows_y0 + half_i * (_cell_h + CELL_GAP)
	if half_i >= 2:
		y += _trap_band
	return Rect2(x0 + lane_i * (CELL_W + CELL_GAP), y, CELL_W, _cell_h)


## 陷阱带里某个槽位的矩形：左半是对手的，右半是自己的
func _trap_rect(lane_i: int, side: int) -> Rect2:
	var inner_w := 4.0 * CELL_W + 3.0 * CELL_GAP
	var x0 := (_r_board.size.x - inner_w) * 0.5
	var slot_w := (CELL_W - 6.0) * 0.5
	var left := side != int(session.human_side)
	var y := _rows_y0 + 2.0 * (_cell_h + CELL_GAP)
	return Rect2(x0 + lane_i * (CELL_W + CELL_GAP) + (0.0 if left else slot_w + 6.0), y, slot_w, _trap_band)


func _build_board(st: Dictionary) -> void:
	var me_side: int = session.human_side
	var my_places: Dictionary = {}
	if is_instance_valid(_king_mark):
		_king_mark.queue_free()
		_king_mark = null
	if _spell_pick.get("king",false):
		_king_mark = Panel.new()
		_king_mark.size = KING_TARGET.size
		_king_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_king_mark.add_theme_stylebox_override("panel",U.box(Color("ffd65d30"),12,U.GOLD,3))
		_top.add_child(_king_mark)
	var picking := _selected_iid >= 0 and _legal.has(_selected_iid)
	if picking:
		for pl in _legal[_selected_iid].get("places", []):
			if pl != null:
				# 键里必须带「哪一方」：front/back 两方同名，只按 lane:row 存会把
				# 对手半场同名的格子也点亮 —— 作者 2026-11-08「只高亮自己方的」。
				my_places["%s:%d:%s" % [pl.lane, me_side, pl.row]] = true

	# 只重建「内容变了」的格子：同一个单位留在同一个格子里时，节点原样保留，
	# 它身上正在跑的补间（进场、受击、抖动）就不会被清空重来。
	var seen: Dictionary = {}
	for i in KPC.LANES.size():
		var lane: String = KPC.LANES[i]
		for h in 4:
			var half: String = HALVES[h]
			var side: int = me_side if half.begins_with("my") else session.ai_side
			var row := "front" if half.ends_with("front") else "back"
			var u = st.board[lane].units[side][row]
			var is_legal := my_places.has("%s:%d:%s" % [lane, side, row])
			if u != null and _spell_pick.get("uids",[]).has(int(u.uid)):
				is_legal = true
			var key := "%s:%s" % [lane, half]
			seen[key] = true
			var preview: bool = is_legal and _landing.get("lane") == lane and _landing.get("row") == row
			var sig := _cell_signature(u, is_legal) + "|%.2f|%d" % [_cell_h, _selected_iid if preview else -1]
			var rect := _cell_rect(i, h)
			var node = _cell_nodes.get(key, null)
			if node == null or not is_instance_valid(node) or str(_cell_sig.get(key, "")) != sig:
				if node != null and is_instance_valid(node):
					_board.remove_child(node)
					node.queue_free()
				node = _make_cell(lane, half, row, side, u, is_legal, preview)
				_board.add_child(node)
				_cell_nodes[key] = node
				_cell_sig[key] = sig
			node.position = rect.position
			node.size = rect.size
			node.pivot_offset = rect.size * 0.5
			# 选中手牌时，对方半场整片压暗 —— 不给人「这里也能放」的错觉
			node.modulate = Color(0.87, 0.87, 0.87) if picking and not is_legal and (not _spell_pick.is_empty() or side != me_side) else Color(1, 1, 1, 1)

	# 陷阱带：4 线 × 2 方 = 8 个槽（作者 m01990 第 7 条「中间有陷阱格子」）
	for i in KPC.LANES.size():
		var lane_t: String = KPC.LANES[i]
		for side in 2:
			var tkey := "trap:%s:%d" % [lane_t, side]
			var trap = st.board[lane_t].traps[side]
			var tsig := "none" if trap == null else "%s|%s" % [str(trap.get("cardId", "")), "1" if trap.get("revealed", false) else "0"]
			seen[tkey] = true
			var tnode = _cell_nodes.get(tkey, null)
			if tnode == null or not is_instance_valid(tnode) or str(_cell_sig.get(tkey, "")) != tsig:
				if tnode != null and is_instance_valid(tnode):
					_board.remove_child(tnode)
					tnode.queue_free()
				tnode = _make_trap_slot(side, trap)
				_board.add_child(tnode)
				_cell_nodes[tkey] = tnode
				_cell_sig[tkey] = tsig
			var trect := _trap_rect(i, side)
			tnode.position = trect.position
			tnode.size = trect.size

	for key in _cell_nodes.keys():
		if not seen.has(key):
			var dead = _cell_nodes[key]
			if is_instance_valid(dead):
				_board.remove_child(dead)
				dead.queue_free()
			_cell_nodes.erase(key)
			_cell_sig.erase(key)


## 格子内容指纹：单位、攻血、词条、是否高亮成绿色可放格 —— 任一项变了才重建
func _cell_signature(u, is_legal: bool) -> String:
	if u == null:
		return "empty|%s" % ("1" if is_legal else "0")
	var desc: Dictionary = session.game.describe_unit(u)
	return "%d|%.2f|%.2f|%.2f|%s|%s|%s" % [int(u.uid), float(desc.atk), float(desc.hp),
		float(desc.maxHp), str(desc.keywords), str(desc.marks), "1" if is_legal else "0"]


func _make_cell(lane: String, half: String, row: String, side: int, u, legal: bool, preview: bool) -> Control:
	var cell := Control.new()
	cell.size = Vector2(CELL_W, _cell_h)
	var cy := _cell_h * 0.5
	if u != null:
		if legal:
			R.picture(cell, "landing", Rect2(0, cy + minf(cy, 88.0) - 54, CELL_W, 61))
		var desc: Dictionary = session.game.describe_unit(u)
		R.piece(cell, str(u.cardId), desc, side == session.human_side)
	elif preview:
		var id := _card_id_of(_selected_iid)
		R.picture(cell, "landing", Rect2(0, cy + minf(cy, 88.0) - 54, CELL_W, 61))
		R.piece(cell, id, _preview_stats(id, lane), true)
	elif legal:
		R.picture(cell, "landing", Rect2(0, cy - 15, CELL_W, 64))
		R.caption(cell, KPC.ROW_NAME[row], Rect2(0, cy - 6, CELL_W, 44), 24)
	else:
		var dot := Panel.new()
		dot.position = Vector2(CELL_W * 0.5 - 9, cy + 18)
		dot.size = Vector2(18, 8)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.add_theme_stylebox_override("panel", U.box(Color("826748bc"), 5, Color("ffe6a5bd"), 1))
		cell.add_child(dot)
	U.on_click(cell, func(): _on_cell_click(lane, half))
	return cell


# Only show unconditional, terrain-specific self bonuses. Never run triggers or sample RNG.
func _preview_stats(id: String, lane: String) -> Dictionary:
	var def: Dictionary = session.game.state.cardLib[id]
	var stats := {"atk": float(def.atk), "hp": float(def.hp)}
	for effect in def.get("effects", []):
		if effect.get("trigger") != "onPlay" or effect.get("when", {}) != {"lane": lane}:
			continue
		for action in effect.get("actions", []):
			if action.get("op") == "modifyStats" and action.get("target") == {"kind": "self"}:
				stats.atk += float(action.get("atk", 0))
				stats.hp += float(action.get("maxHp", 0))
	return stats


func _make_trap_slot(side: int, trap) -> Control:
	var p := Control.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if trap != null:
		var mine := side == int(session.human_side)
		R.caption(p, "陷阱" if mine else "？", Rect2(0, 0, 84, 36), 19, U.GOLD if mine else U.BAD)
	return p


func _build_hand(me: Dictionary) -> void:
	if session.net != null and session.net.is_watcher:
		for old in _hand_row.get_children():
			old.queue_free()
		_hand_edge_left.hide()
		_hand_edge_right.hide()
		R.caption(_hand_row, "观战 · 手牌内容已隐藏", Rect2(0, 12, _r_hand.size.x, 44), 21, U.GOLD)
		return
	var hand: Array = me.hand
	var bar := _hand_scroll.get_h_scroll_bar()
	var scrolling := hand.size() > 5
	var hand_view_h := _hand_scroll.size.y - (bar.get_combined_minimum_size().y if scrolling else 0.0)
	var ch := hand_view_h - 2.0 * HAND_PADDING - 10.0
	var cw := clampf(ch / 1.4, 96.0, _hand_scroll.size.x / 5.0 - 2.0 * HAND_PADDING)
	if hand.size() > 1:
		# 中间牌顶边留 4px，外侧牌再下沉。用旋转后的半高反算共同卡高。
		ch = minf(ch, (ch - HAND_ARC_SAG - cw * sin(HAND_ARC_ANGLE) * 0.5)
			/ ((1.0 + cos(HAND_ARC_ANGLE)) * 0.5))
	cw = clampf(ch / 1.4, 96.0, _hand_scroll.size.x / 5.0 - 2.0 * HAND_PADDING)

	# 按 iid 复用旧节点：只是「可不可出 / 有没有选中」变了就重画那一张，
	# 其余牌原样留着 —— 抽牌、出牌时其它牌不会整体闪一下。
	var have: Dictionary = {}
	for c in _hand_row.get_children():
		if not c.has_meta("iid"):
			continue
		have[int(c.get_meta("iid", -1))] = c
	var ordered: Array = []
	_hand_added = []
	for hc in hand:
		var iid := int(hc.iid)
		var card_id := str(hc.cardId)
		var entry = _legal.get(iid, null)
		var cost := float(entry.cost) if entry != null else float(session.game.cost_of(hc))
		var sig := "%s|%s|%s|%s|%s|%.2f|%.2f" % [card_id, "1" if entry != null else "0", U.num(cost),
			"1" if iid == _selected_iid else "0", "1" if _brew_selected.has(iid) else "0", cw, ch]
		var node = have.get(iid, null)
		if node != null and is_instance_valid(node) and str(node.get_meta("sig", "")) == sig:
			have.erase(iid)
			ordered.append(node)
			continue
		if node != null and is_instance_valid(node):
			if node.get_parent() == _hand_row:
				_hand_row.remove_child(node)
			node.queue_free()
			have.erase(iid)
		node = _make_hand_card(iid, card_id, entry, Vector2(cw, ch))
		node.set_meta("iid", iid)
		node.set_meta("sig", sig)
		if not _prev_hand.has(iid):
			_hand_added.append(iid)
		_hand_row.add_child(node)
		ordered.append(node)

	for iid in have.keys():
		var stale = have[iid]
		if is_instance_valid(stale):
			if stale.get_parent() == _hand_row:
				_hand_row.remove_child(stale)
			stale.queue_free()

	for i in ordered.size():
		_hand_row.move_child(ordered[i], i)
	var row_w := _hand_scroll.size.x + HAND_STEP * maxi(0, ordered.size() - 5)
	_hand_row.custom_minimum_size = Vector2(row_w, 0.0)
	_hand_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_row.size = Vector2(row_w, hand_view_h)
	_hand_edge_left.position = _hand_scroll.position
	_hand_edge_right.position = _hand_scroll.position + Vector2(_hand_scroll.size.x - HAND_EDGE_WIDTH, 0)
	_hand_edge_left.size = Vector2(HAND_EDGE_WIDTH, hand_view_h)
	_hand_edge_right.size = _hand_edge_left.size
	_layout_hand(bar.value)


func _layout_hand(scroll: float) -> void:
	var count := _hand_row.get_child_count()
	var max_scroll := HAND_STEP * maxi(0, count - 5)
	scroll = clampf(scroll, 0.0, max_scroll)
	_hand_edge_left.visible = scroll > 0.5
	_hand_edge_right.visible = scroll < max_scroll - 0.5
	var arc_radius := minf(2.0, (count - 1) * 0.5)
	var view_center := _hand_scroll.size.x * 0.5
	var center_index := arc_radius + scroll / HAND_STEP
	for i in count:
		var card: Control = _hand_row.get_child(i)
		var offset := float(i) - center_index
		var fraction := clampf(offset / maxf(0.5, arc_radius), -1.0, 1.0)
		fraction *= clampf(3.0 - absf(offset), 0.0, 1.0)
		var angle := HAND_ARC_ANGLE * fraction
		var rotated_h := card.size.y * cos(angle) + card.size.x * sin(absf(angle))
		var sag := maxf(HAND_ARC_SAG * fraction * fraction, (rotated_h - card.size.y) * 0.5)
		var center_x := view_center + (float(i) - arc_radius) * HAND_STEP
		# 完整呈现视口内的外侧牌。相邻的第六张留在常规牌距上，只露一条边。
		var outer_half_w := (card.size.x * cos(HAND_ARC_ANGLE) + card.size.y * sin(HAND_ARC_ANGLE)) * 0.5
		var inset := maxf(0.0, outer_half_w + 8.0 - (view_center - 2.0 * HAND_STEP))
		var edge_weight := maxf(0.0, 1.0 - absf(absf(offset) - 2.0))
		center_x -= signf(offset) * inset * edge_weight
		if absf(offset) > 2.0:
			# 视口外的牌逐渐回正，并用旋转前后的宽度差保持露边。
			var half_w := (card.size.x * cos(angle) + card.size.y * sin(absf(angle))) * 0.5
			center_x += signf(offset) * (half_w - outer_half_w)
		card.pivot_offset = card.size * 0.5
		card.position = Vector2(center_x - card.size.x * 0.5, HAND_PADDING + 10.0 + sag)
		card.rotation = angle
		if int(card.get_meta("iid")) == _selected_iid:
			card.rotation = 0.0
			card.position.y = HAND_PADDING
		if _hand_flying:
			var t := clampf((_deal_time - mini(i, 5) * 0.064) / 0.30, 0, 1)
			var remaining := pow(1.0 - t, 3)
			card.position.y += remaining * card.size.y
			card.rotation -= 0.12 * remaining
			card.scale = Vector2.ONE * (1.0 - 0.18 * remaining)
			card.modulate.a = minf(1, t * 2.4)


func _make_hand_card(iid: int, card_id: String, legal_entry, card_size: Vector2) -> Control:
	var card := Control.new()
	card.size = card_size
	var def: Dictionary = session.game.state.cardLib.get(card_id, DATA.card(card_id))
	var cost := float(legal_entry.cost) if legal_entry != null else float(session.cost_of_hand_card(iid)) if iid >= 0 else float(def.get("cost", 0))
	R.card(card, card_id, def, cost)
	if legal_entry == null and not _brew_selected.has(iid):
		card.modulate = Color(0.77, 0.77, 0.78)
	if iid == _selected_iid:
		card.z_index = 1
		card.modulate = Color(1.16, 1.12, 1.03)
	_wire_hand_input(card, iid)
	_add_brew_outline(card, card_size.x, card_size.y, _brew_selected.has(iid))
	return card


func _add_brew_outline(card: Control, width: float, height: float, selected: bool) -> void:
	if not selected:
		return
	var outline := Panel.new()
	outline.position = Vector2(1, 1)
	outline.size = Vector2(width - 2, height - 2)
	outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outline.add_theme_stylebox_override("panel", U.box(Color(0.72, 0.48, 0.08, 0.18), 8, Color("ffd45c"), 5))
	card.add_child(outline)


func _cancel_pick() -> void:
	if _busy_anim:
		return
	_selected_iid = -1
	_landing = {}
	_brew_mode = false
	_sacrifice_mode = false
	_brew_selected.clear()
	_refresh()


func _confirm_placement() -> void:
	if _busy_anim or session.busy or not session.is_my_turn() or _landing.is_empty():
		return
	var iid := _selected_iid
	for entry in session.legal_plays():
		if int(entry.iid) == iid and entry.places.has(_landing):
			var opts := _landing
			_landing = {}
			_selected_iid = -1
			_refresh()
			_play_with_anim(iid, opts, _hand_node_of(iid))
			return
	_cancel_pick()
	_toast("落点已变化，请重新选牌")


func _replay_controls() -> void:
	if _r_action.size.y < 120:
		_fit()
		return
	var total: int = session._replay_actions.size()
	if not is_instance_valid(_timeline):
		_clear(_action)
		_timeline = HSlider.new()
		_timeline.size = Vector2(528, 48)
		_timeline.position = Vector2(24, 0)
		_timeline.max_value = maxi(total, 1)
		_timeline.step = 1
		_timeline.scrollable = false
		_timeline.add_theme_stylebox_override("slider", U.box(Color("77543c"), 5, R.INK, 1))
		_timeline.add_theme_stylebox_override("grabber_area", U.box(Color("e4a44c"), 5))
		_action.add_child(_timeline)
		_time_label = R.caption(_action, "", Rect2(555, 0, 156, 48), 23)
		_timeline.drag_started.connect(func():
			_scrubbing = true
			_restore_paused = session.replay_paused
			session.replay_paused = true)
		_timeline.value_changed.connect(func(v): _time_label.text = "%d / %d" % [int(v), total])
		_timeline.drag_ended.connect(func(_updated):
			_scrubbing = false
			seek_requested.emit(int(_timeline.value), _restore_paused, session.replay_speed))
		R.button(_action, "上一步", Rect2(2, 47, 136, 70), _step_replay.bind(-1))
		_toggle_play = R.button(_action, "", Rect2(139, 47, 157, 70), _toggle_replay, true)
		_toggle_play.add_theme_font_size_override("font_size", 25)
		R.button(_action, "下一步", Rect2(297, 47, 138, 70), _step_replay.bind(1))
		_rate_button = R.button(_action, "", Rect2(438, 47, 111, 70), _cycle_speed)
		R.button(_action, "退出回放", Rect2(552, 47, 165, 70), func(): back_to_home.emit())
	if not _scrubbing:
		_timeline.set_value_no_signal(session._replay_i)
		_time_label.text = "%d / %d" % [session._replay_i, total]
	_toggle_play.text = "重播" if session.replay_done else ("播放" if session.replay_paused else "暂停")
	_rate_button.text = "%s×" % U.num(session.replay_speed)


func _toggle_replay() -> void:
	if session.replay_done:
		seek_requested.emit(0, false, session.replay_speed)
		return
	session.replay_paused = not session.replay_paused
	_refresh()


func _step_replay(direction: int) -> void:
	var index := clampi(session._replay_i + direction, 0, session._replay_actions.size())
	seek_requested.emit(index, true, session.replay_speed)


func _cycle_speed() -> void:
	var speeds := [0.5, 1.0, 2.0, 4.0]
	session.replay_speed = speeds[(speeds.find(session.replay_speed) + 1) % speeds.size()]
	_replay_controls()


func _build_action(st: Dictionary) -> void:
	if _replay():
		_replay_controls()
		return
	_clear(_action)
	var main := Rect2(352, 4, 334, 90)
	var left := Rect2(6, 4, 158, 90)
	var middle := Rect2(166, 4, 176, 90)
	if session.net != null and session.net.is_watcher:
		R.button(_action, "退出观战", Rect2(190, 4, 340, 90), func(): back_to_home.emit(), true)
		return
	var ready: bool = session.is_my_turn() and not session.busy and not _busy_anim and session.pending() == null
	var me: Dictionary = st.players[session.human_side]
	var sacrifice: bool = ready and me.get("faction") == "demon" and _has_my_unit()
	var brew: bool = ready and me.get("faction") == "alchemy" and _raw_hand_count(me.hand) >= 2
	if not sacrifice:
		_sacrifice_mode = false
	if not brew:
		_brew_mode = false
		_brew_selected.clear()
	if _selected_iid >= 0:
		R.button(_action, "取消", left, _cancel_pick)
		R.button(_action, "看牌", middle, func(): _open_detail_card(_card_id_of(_selected_iid), _selected_iid))
		if not _spell_pick.is_empty():
			R.caption(_action,"点选目标",main,29)
		elif _landing.is_empty():
			R.button(_action, "预选落点", main, func():
				_landing = _legal[_selected_iid].places[0]
				_refresh(), true, ready)
		else:
			R.button(_action, "确认放置", main, _confirm_placement, true, ready)
		return
	if _sacrifice_mode or _brew_mode:
		R.button(_action, "取消", left, _cancel_pick)
	else:
		R.button(_action, "卡牌", left, func(): _open_detail_card(str(me.hand[0].cardId), int(me.hand[0].iid)), false, not me.hand.is_empty())
	if sacrifice or brew:
		var title := "献祭" if sacrifice else ("结算炼药" if _brew_mode and _brew_selected.size() >= 2 else "炼药")
		R.button(_action, title, middle, _special_action_pressed)
	var phase := "结束放置" if str(st.phase).begins_with("DEPLOY") else "结束锦囊"
	var wait := "正在结算" if session.busy or _busy_anim else "等待对手"
	R.button(_action, phase if ready else wait, main, _end_phase, true, ready)


func navigate_back() -> void:
	if not _cast_prompt.is_empty():
		_abort_cast()
	elif _drag_iid >= 0 or _press_iid >= 0:
		_cancel_touch()
	elif _report_open:
		_toggle_report()
	elif _detail_card != "" or _detail_uid >= 0:
		_close_detail()
	elif _menu_open:
		_toggle_menu()
	elif _selected_iid >= 0 or _brew_mode or _sacrifice_mode:
		_cancel_pick()
	elif _replay() or (session.pending() == null and not session.is_over()):
		_toggle_menu()


func _toggle_report() -> void:
	_report_open = not _report_open
	if _report_open:
		_report_turn = maxi(1, int(session.game.state.turn))
		if _replay():
			_report_paused = session.replay_paused
			session.replay_paused = true
	elif _replay():
		session.replay_paused = _report_paused
	_refresh()


func _report_step(delta: int) -> void:
	_report_turn = clampi(_report_turn + delta, 1, int(session.game.state.turn))
	_report_scroll = null
	_refresh()


func _build_report(st: Dictionary) -> void:
	_dim_full()
	var h := minf(_vh - 96, 1320)
	var panel := R.folio(_overlay, Rect2(30, (_vh - h) * 0.5, 660, h), "对局战报")
	R.button(panel, "‹ 上回合", Rect2(38, 80, 162, 76), _report_step.bind(-1), false, _report_turn > 1)
	R.caption(panel, "第 %d / %d 回合" % [_report_turn,st.turn], Rect2(202,82,256,72), 26, R.INK,0)
	R.button(panel, "下回合 ›", Rect2(460,80,162,76), _report_step.bind(1), false, _report_turn < int(st.turn))
	R.rule(panel,50,164,560)
	var view := ScrollContainer.new()
	_report_scroll = view
	view.position = Vector2(52,183)
	view.size = Vector2(556,h - 327)
	view.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(view)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 530
	list.add_theme_constant_override("separation", 12)
	view.add_child(list)
	var me := -1 if session.net != null and session.net.is_watcher else int(session.human_side)
	var rows := Report.rows(st.log, me, _report_turn)
	if rows.is_empty():
		rows.append({"text":"本回合尚无行动","strong":false,"side":-1})
	for row in rows:
		var color := R.INK
		if row.strong:
			color = Color("215657") if row.side == (0 if me < 0 else me) else Color("912c17")
		var l := U.label(row.text, 25 if row.strong else 23, color)
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		l.custom_minimum_size.x = 530
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		list.add_child(l)
	R.rule(panel,50,h - 134,560)
	R.button(panel,"关闭战报",Rect2(177,h-119,306,82),_toggle_report,true)


func _toggle_menu() -> void:
	_menu_open = not _menu_open
	if _replay():
		if _menu_open:
			_paused_before_menu = session.replay_paused
		session.replay_paused = true if _menu_open else _paused_before_menu
	_refresh()


func _build_menu(st: Dictionary) -> void:
	_dim_full()
	var panel := R.folio(_overlay, Rect2(60, (_vh - 526) / 2, 600, 526), "对局菜单")
	R.caption(panel, "第 %d 回合　·　已出牌 %d 张" % [st.turn, st.stats.get("cardsPlayed", 0)], Rect2(32, 80, 536, 60), 24, R.INK, 0)
	R.button(panel, "关闭菜单" if _replay() else "继续对局", Rect2(126, 160, 348, 86), _toggle_menu, true)
	R.button(panel, "返回首页", Rect2(126, 268, 348, 86), func(): back_to_home.emit(), true)
	if not _replay() and not (session.net != null and session.net.is_watcher):
		R.button(panel, "认输", Rect2(126, 376, 348, 86), func():
			_menu_open = false
			session.surrender(), false, not session.busy)


func _raw_hand_count(hand: Array) -> int:
	var count := 0
	for hc in hand:
		var def: Dictionary = DATA.card(str(hc.cardId))
		if bool(def.get("rawMaterial", false)):
			count += 1
	return count


func _has_my_unit() -> bool:
	for lane in KPC.LANES:
		for row in KPC.ROWS:
			var unit = session.game.state.board[lane].units[int(session.human_side)][row]
			if unit != null:
				return true
	return false


func _special_action_pressed() -> void:
	if _sacrifice_mode:
		_sacrifice_mode = false
		_hint.text = _hint_text(session.game.state)
	elif _brew_mode:
		if _brew_selected.size() < 2:
			if _brew_selected.is_empty():
				_brew_mode = false
				_hint.text = _hint_text(session.game.state)
			else:
				_hint.text = "炼药至少要选两张原料"
		else:
			_brew_selected.sort()
			_brew_mode = false
			await _brew_selected_cards()
	else:
		var faction := str(session.game.state.players[session.human_side].get("faction", ""))
		if faction == "demon":
			_sacrifice_mode = true
			_hint.text = "点我方单位献祭"
		else:
			_brew_mode = true
			_brew_selected.clear()
			_hint.text = "炼药：点手里的原料，选两张以上"
	_refresh()


func _brew_selected_cards() -> void:
	var ids := _brew_selected.duplicate()
	var cost := 0.0
	for hc in session.my_hand():
		if ids.has(int(hc.iid)):
			cost += session.game.cost_of(hc)
	var result: Dictionary = await session.brew(ids)
	_brew_selected.clear()
	if result.has("error"):
		_hint.text = str(result.error)
	else:
		_hint.text = "已选 %d 张，花费 %s" % [ids.size(), U.num(cost)]


func _big_button(text: String, rect: Rect2, enabled: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.disabled = not enabled
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_color_override("font_color", U.INK)
	b.add_theme_color_override("font_disabled_color", Color(U.INK, 0.50))
	var normal := U.texture_box("res://assets/ui/components/generic_button.png", 22.0, Rect2(22, 64, 210, 94))
	var pressed := U.texture_box("res://assets/ui/components/button_normal.png", 22.0, Rect2(31, 32, 202, 111))
	var disabled := normal.duplicate() as StyleBoxTexture
	disabled.modulate_color = Color(0.73, 0.68, 0.60)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", pressed)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.pressed.connect(cb)
	return b


func _hint_text(st: Dictionary) -> String:
	if _replay():
		if session.replay_done:
			if session.is_over():
				return "回放结束 · " + ("胜利" if str(st.winner) == str(session.human_side) else ("平局" if str(st.winner) == "draw" else "败北"))
			return "录像已结束"
		return "已暂停" if session.replay_paused else "回放中"
	if _selected_iid >= 0:
		var id := _card_id_of(_selected_iid)
		var def: Dictionary = session.game.state.cardLib[id]
		if not _spell_pick.is_empty():
			return str(def.name) + " · 点选高亮目标"
		if _landing.is_empty():
			return str(def.name) + " · " + U.num(_legal[_selected_iid].cost) + " 费\n点亮圈预览"
		var pos := str(KPC.LANE_NAME[_landing.lane]) + " · " + str(KPC.ROW_NAME[_landing.row])
		var stats := _preview_stats(id, _landing.lane)
		if stats.atk != float(def.atk) or stats.hp != float(def.hp):
			return pos + "\n%s/%s → %s/%s" % [U.num(def.atk), U.num(def.hp), U.num(stats.atk), U.num(stats.hp)]
		return pos + "\n确认后扣 %s 费" % U.num(_legal[_selected_iid].cost)
	if _sacrifice_mode:
		return "点我方单位献祭"
	if _brew_mode:
		return _brew_hint()
	if session.is_over():
		return str(st.get("winReason", ""))
	if session.pending() != null:
		return "在下面的面板里选一项"
	if not session.is_my_turn():
		return "对手正在行动…"
	var allowed: String = session.phase_allow_type()
	if allowed == "unit":
		return "点选手牌"
	if allowed == "spell":
		return "点牌打出锦囊"
	return "点「结束阶段」继续"


func _brew_hint() -> String:
	if _brew_selected.is_empty():
		return "炼药：点手里的原料，选两张以上"
	var cost := 0.0
	for hc in session.my_hand():
		if _brew_selected.has(int(hc.iid)):
			cost += session.game.cost_of(hc)
	return "已选 %d 张，花费 %s" % [_brew_selected.size(), U.num(cost)]


# ══════════════════════════════════════════════════════════
# 输入
# ══════════════════════════════════════════════════════════

# ── 拖拽出牌 ────────────────────────────────────────────────────────────────

## 手牌自己接管按下/拖动/松开：短按 = 原来的点击，长按或拖出 = 出牌拖拽
func _wire_hand_input(card: Control, iid: int) -> void:
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_hand_gui_input.bind(iid, card))


func _on_hand_gui_input(ev: InputEvent, iid: int, node: Control) -> void:
	if _replay() or _hand_flying or _scrolling_hand:
		return
	var pointer_button: bool = (ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT) or ev is InputEventScreenTouch
	if pointer_button:
		var local_position: Vector2 = ev.position
		var frame_position := _to_frame(node, local_position)
		if ev.pressed:
			node.accept_event()
			if _busy_anim or session.is_over():
				return
			_scroll_start = _hand_scroll.scroll_horizontal
			_press_iid = iid
			_press_node = node
			_press_at = Time.get_ticks_msec()
			_press_pos = frame_position
			_pointer = _press_pos
			U.press_fx(node, true)
		else:
			node.accept_event()
			var was_press := _press_iid == iid
			if _drag_iid >= 0 and _drag_iid == iid:
				_end_drag(frame_position)
			elif was_press:
				var held := Time.get_ticks_msec() - _press_at
				_press_iid = -1
				_press_node = null
				U.press_fx(node, false)
				if held < 260:
					_on_card_click(iid, node)
		return
	if ev is InputEventMouseMotion and _press_iid == iid:
		_pointer = _to_frame(node, ev.position)
		if _drag_iid < 0 and (Time.get_ticks_msec() - _press_at >= 260 or _pointer.distance_to(_press_pos) > 18.0):
			_begin_drag()


func _input(ev: InputEvent) -> void:
	if (ev is InputEventScreenTouch or ev is InputEventMouseButton) and ev.canceled:
		_cancel_touch()
		return
	if (_sacrifice_mode or _brew_mode) and ((ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed) or (ev is InputEventScreenTouch and not ev.pressed)):
		var point := _pointer_in_frame(ev.position)
		var in_action := _r_action.has_point(point)
		var in_board := _r_board.has_point(point)
		var in_card := false
		for card in _hand_row.get_children():
			var card_rect := Rect2(_to_frame(card, Vector2.ZERO), card.size)
			if card_rect.has_point(point):
				in_card = true
				break
		if not in_action and not in_board and not in_card:
			_sacrifice_mode = false
			_brew_mode = false
			_brew_selected.clear()
			_refresh()
	if _press_iid < 0 and _drag_iid < 0 and not _scrolling_hand:
		return
	if ev is InputEventMouseMotion or ev is InputEventScreenDrag:
		_pointer = _pointer_in_frame(ev.position)
		var offset := _pointer - _press_pos
		if _press_iid >= 0 and offset.length() > 18.0:
			# A horizontal swipe belongs to the hand, even if it starts on a playable card.
			if _hand_row.get_child_count() > 5 and absf(offset.x) > absf(offset.y) and Time.get_ticks_msec() - _press_at < 260:
				_scrolling_hand = true
				_release_press()
			else:
				_begin_drag()
		if _scrolling_hand:
			_hand_scroll.scroll_horizontal = maxi(0, _scroll_start - roundi(offset.x))
			get_viewport().set_input_as_handled()
	elif (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed) or \
			(ev is InputEventScreenTouch and not ev.pressed):
		if _scrolling_hand:
			_scrolling_hand = false
			get_viewport().set_input_as_handled()
		elif _drag_iid >= 0:
			_end_drag(_pointer_in_frame(ev.position))
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_touch()


func _cancel_touch() -> void:
	_scrolling_hand = false
	_release_press()
	_clear_drag()


func _release_press() -> void:
	if is_instance_valid(_press_node):
		U.press_fx(_press_node, false)
	_press_iid = -1
	_press_node = null


func _process(_dt: float) -> void:
	# 长按计时（按住不动也算）：到点就把牌提起来
	if _press_iid >= 0 and _drag_iid < 0 and Time.get_ticks_msec() - _press_at >= 260:
		_begin_drag()
	if _drag_iid >= 0 and _drag_ghost != null and is_instance_valid(_drag_ghost):
		_drag_ghost.position = _pointer - _drag_grab


func _to_frame(node: Control, local: Vector2) -> Vector2:
	var inv := _frame.get_global_transform().affine_inverse()
	return inv * (node.get_global_transform() * local)


func _pointer_in_frame(viewport_pos: Vector2) -> Vector2:
	return _frame.get_global_transform_with_canvas().affine_inverse() * viewport_pos


func _begin_drag() -> void:
	var iid := _press_iid
	if iid < 0:
		return
	if _brew_mode or _sacrifice_mode or not is_instance_valid(_press_node) or _busy_anim or session.is_over() or not session.is_my_turn():
		_release_press()
		return
	var entry = _legal.get(iid, null)
	if entry == null:
		_release_press()
		return
	_drag_iid = iid
	_drag_src = _press_node
	_press_iid = -1
	var card_id := _card_id_of(iid)
	var t: Dictionary = session.drag_targets(card_id)
	_drag_uids = t.get("uids", [])
	_drag_king = bool(t.get("king", false))

	var src := _node_rect_in_fx(_press_node)
	var ghost := _make_hand_card(iid, card_id, entry, src.size)
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.z_index = 30
	ghost.size = src.size
	ghost.pivot_offset = src.size * 0.5
	ghost.scale = Vector2(1.08, 1.08)
	ghost.position = src.position
	ghost.modulate = Color(1, 1, 1, 1)
	_fx_layer.add_child(ghost)
	_drag_ghost = ghost
	_drag_grab = _press_pos - src.position
	ghost.position = _pointer - _drag_grab
	_press_node.modulate.a = 0.25
	_highlight_targets()


## 拖动时把「能落到的地方」点亮：单位牌 = 合法空格，指向性锦囊 = 可选目标（含敌方国王）
func _highlight_targets() -> void:
	var entry = _legal.get(_drag_iid, null)
	if entry == null:
		return
	for pl in entry.get("places", []):
		if pl == null:
			continue
		var li: int = KPC.LANES.find(str(pl.lane))
		var hi := 2 if str(pl.row) == "front" else 3
		var node = _cell_nodes.get("%s:%s" % [pl.lane, HALVES[hi]], null)
		if node != null and is_instance_valid(node):
			_add_mark(node, Rect2(Vector2.ZERO, node.size))
	for i in KPC.LANES.size():
		for h in 4:
			var key := "%s:%s" % [KPC.LANES[i], HALVES[h]]
			var node = _cell_nodes.get(key, null)
			if node == null or not is_instance_valid(node):
				continue
			var side := int(session.human_side) if HALVES[h].begins_with("my") else int(session.ai_side)
			var u = session.game.state.board[KPC.LANES[i]].units[side]["front" if HALVES[h].ends_with("front") else "back"]
			if u != null and _drag_uids.has(int(u.uid)):
				_add_mark(node, Rect2(Vector2.ZERO, node.size))
	if _drag_king:
		_add_mark(_top, KING_TARGET)


func _add_mark(parent: Control, rect: Rect2) -> void:
	var ring := Rect2(rect.position.x, rect.get_center().y - 10, rect.size.x, minf(60, rect.size.y * 0.5))
	var hi := R.picture(parent, "landing", ring)
	hi.modulate.a = 0.0
	hi.create_tween().tween_property(hi, "modulate:a", 0.95, _t(0.1))
	_drag_marks.append(hi)


func _clear_drag() -> void:
	for m in _drag_marks:
		if is_instance_valid(m):
			m.queue_free()
	_drag_marks.clear()
	if _drag_ghost != null and is_instance_valid(_drag_ghost):
		_drag_ghost.queue_free()
	_drag_ghost = null
	if _drag_src != null and is_instance_valid(_drag_src):
		_drag_src.modulate.a = 1.0
		U.press_fx(_drag_src, false)
	_press_node = null
	_drag_src = null
	_drag_iid = -1
	_drag_uids = []
	_drag_king = false


## 松手：看落点决定这一手怎么打。返回之前一定要 _clear_drag()
func _end_drag(p: Vector2) -> void:
	var iid := _drag_iid
	if iid < 0:
		return
	var entry = _legal.get(iid, null)
	var hit := _drop_hit(p)
	var opts := {}
	var ok := false
	if entry != null:
		var hit_uid := int(hit.get("uid", -1))
		if hit.get("kind") == "cell" and hit_uid >= 0 and _drag_uids.has(hit_uid):
			opts = {"targetUid": hit_uid}
			ok = true
		elif hit.get("kind") == "king" and _drag_king:
			opts = {"targetKing": true, "targetKingSide": int(session.ai_side)}
			ok = true
		elif hit.get("kind") == "cell" and int(hit.get("side", -1)) == int(session.human_side):
			for pl in entry.get("places", []):
				if pl != null and str(pl.lane) == str(hit.get("lane", "")) and str(pl.row) == str(hit.get("row", "")):
					opts = {"lane": str(pl.lane), "row": str(pl.row)}
					ok = true
		if not ok and _drag_uids.is_empty() and not _drag_king and _r_board.has_point(p):
			var places: Array = entry.get("places", [])
			if places.size() == 1 and places[0] == null:
				opts = {}
				ok = true
	_clear_drag()
	if not ok:
		_toast("这里放不了这张牌")
		return
	if opts.has("lane"):
		_selected_iid = iid
		_landing = opts
		_refresh()
		return
	_selected_iid = -1
	_play_with_anim(iid, opts, null)


## 落点：设计稿坐标 → 格子 / 敌方国王 / 空地
func _drop_hit(p: Vector2) -> Dictionary:
	var bp := p - _board.position
	for i in KPC.LANES.size():
		for h in 4:
			if _cell_rect(i, h).has_point(bp):
				var half: String = HALVES[h]
				var side: int = int(session.human_side) if half.begins_with("my") else int(session.ai_side)
				var row := "front" if half.ends_with("front") else "back"
				var u = session.game.state.board[KPC.LANES[i]].units[side][row]
				return {"kind": "cell", "lane": KPC.LANES[i], "row": row, "side": side,
					"uid": int(u.uid) if u != null else -1}
	if KING_TARGET.has_point(p):
		return {"kind": "king"}
	return {"kind": "none"}


func _on_card_click(iid: int, from: Control = null) -> void:
	if _hand_flying or _busy_anim or _replay():
		return
	if session.is_over():
		return
	if _brew_mode:
		var card_id := _card_id_of(iid)
		var def: Dictionary = DATA.card(card_id)
		if bool(def.get("rawMaterial", false)):
			if _brew_selected.has(iid):
				_brew_selected.erase(iid)
			else:
				_brew_selected.append(iid)
			_hint.text = _brew_hint()
			_refresh()
		return
	if _sacrifice_mode:
		return
	if not session.is_my_turn():
		_open_detail_card(_card_id_of(iid), iid)
		return
	var entry = _legal.get(iid, null)
	if entry == null:
		_toast("这张锦囊没有可选目标" if _no_target(iid) else "现在打不出这张牌")
		_open_detail_card(_card_id_of(iid), iid)
		return
	if _selected_iid == iid:
		_open_detail_card(_card_id_of(iid), iid)
		return
	var places: Array = entry.get("places", [])
	if places.size() == 1 and places[0] == null:
		var targets: Dictionary = session.drag_targets(_card_id_of(iid))
		if not targets.uids.is_empty() or targets.king:
			_selected_iid = iid
			_refresh()
			return
		_selected_iid = -1
		_play_with_anim(iid, {}, from)
		return
	_landing = {}
	_selected_iid = iid
	_refresh()


## 指向性锦囊但场上没有合法目标（作者 2026-11-08：这种牌根本不能打）
func _no_target(iid: int) -> bool:
	var g = session.game
	if g == null:
		return false
	var def = g.state.cardLib.get(_card_id_of(iid), null)
	if def == null:
		return false
	return not g.spell_target_ok(int(session.human_side), def)


func _commit_spell(opts: Dictionary) -> void:
	var iid := _selected_iid
	if iid < 0 or not _legal.has(iid) or _busy_anim:
		return
	_selected_iid = -1
	_spell_pick = {}
	_refresh()
	_play_with_anim(iid,opts)


func _on_cell_click(lane: String, half: String) -> void:
	if _busy_anim:
		return
	if _brew_mode:
		_brew_mode = false
		_brew_selected.clear()
		_hint.text = _hint_text(session.game.state)
		_refresh()
		return
	if not _spell_pick.is_empty():
		var hit_side: int = session.human_side if half.begins_with("my") else session.ai_side
		var target = session.game.state.board[lane].units[hit_side]["front" if half.ends_with("front") else "back"]
		if target != null and _spell_pick.uids.has(int(target.uid)):
			_commit_spell({"targetUid":int(target.uid)})
		else:
			_toast("请选择高亮的目标")
		return
	# 手里选着要放的牌时，对方半场不接受落点（作者 2026-11-08：只能选自己方的）
	if _selected_iid >= 0 and _legal.has(_selected_iid) and half.begins_with("foe"):
		return
	if _replay():
		var uu = session.game.state.board[lane].units[int(session.human_side) if half.begins_with("my") else int(session.ai_side)]["front" if half.ends_with("front") else "back"]
		if uu != null:
			_open_detail_unit(int(uu.uid))
		return
	var row := "front" if half.ends_with("front") else "back"
	var side: int = session.human_side if half.begins_with("my") else session.ai_side
	var u = session.game.state.board[lane].units[side][row]
	if _sacrifice_mode:
		if side == int(session.human_side) and u != null:
			_sacrifice_mode = false
			_hint.text = _hint_text(session.game.state)
			session.sacrifice(int(u.uid))
		else:
			_sacrifice_mode = false
			_hint.text = _hint_text(session.game.state)
		_refresh()
		return

	if _selected_iid >= 0 and _legal.has(_selected_iid):
		for pl in _legal[_selected_iid].get("places", []):
			if pl != null and str(pl.lane) == lane and str(pl.row) == row:
				_landing = {"lane": lane, "row": row}
				_refresh()
				return
	if u != null:
		_open_detail_unit(int(u.uid))
	elif _selected_iid >= 0:
		_toast("这张牌放不进这一格")


func _card_id_of(iid: int) -> String:
	for hc in session.my_hand():
		if int(hc.iid) == iid:
			return str(hc.cardId)
	return ""


# ══════════════════════════════════════════════════════════
# 浮层：提问 / 详情 / 终局
# ══════════════════════════════════════════════════════════

func _build_overlay(st: Dictionary) -> void:
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pending = session.pending() if not _replay() else null
	if not _cast_prompt.is_empty():
		pending = _cast_prompt
	var key := ""
	if pending != null:
		key = "choice|%s|%s" % [str(pending.get("type", "")), str(pending.get("prompt", ""))]
	elif _report_open:
		key = "report"
	elif _detail_card != "":
		key = "detail-card|" + _detail_card + "|" + str(_detail_iid)
	elif _detail_uid >= 0:
		key = "detail-unit|%d" % _detail_uid
	elif session.is_over() and not _replay():
		key = "result"
	elif _menu_open:
		key = "menu"
	_overlay_fresh = key != _overlay_key
	if _overlay_fresh and key.is_empty() and _anim_on():
		R.dismiss(_overlay, anim, false)
		_overlay.show()
	var scroll := _report_scroll.scroll_vertical if _report_open and is_instance_valid(_report_scroll) and _report_scroll.is_inside_tree() else 0
	_clear(_overlay)
	_overlay_key = key
	if pending != null and not _replay():
		_build_choice(pending)
	elif _report_open:
		_build_report(st)
		if scroll > 0:
			_report_scroll.set_deferred("scroll_vertical",scroll)
	elif _detail_card != "" or _detail_uid >= 0:
		_build_detail()
	elif session.is_over() and not _replay():
		_build_result(st)
	elif _menu_open:
		_build_menu(st)
	# 只有内容换了才播弹出：状态刷新导致的重复重建不该让面板抖一下
	if _overlay_fresh and key != "":
		for c in _overlay.get_children():
			if c is Panel or c is NinePatchRect:
				_pop_in(c)


func _dim_full() -> ColorRect:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.position = _arena_bg.position
	dim.size = size / _frame.scale
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	if _anim_on() and _overlay_fresh:
		dim.modulate.a = 0.0
	_overlay.add_child(dim)
	if _anim_on() and _overlay_fresh:
		var tw := dim.create_tween()
		tw.tween_property(dim, "modulate:a", 1.0, _t(0.16))
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	return dim


func _prompt_text(req: Dictionary) -> String:
	var p := str(req.get("prompt", ""))
	if p == "":
		p = _default_prompt(str(req.get("type", "")))
	return p


func _build_choice(req: Dictionary) -> void:
	_dim_full()
	var opts: Array = req.get("options", [])
	# 联机：提问带着 side，只有那一侧能答，另一侧只看着（协议 §4.2）
	var wait_peer := online and session != null and session.net != null \
		and int(req.get("side", session.human_side)) != int(session.human_side)
	if wait_peer:
		var waiting := R.folio(_overlay, Rect2(40, _vh - 278, 640, 238), "等待对手")
		R.caption(waiting, "对手正在选择目标", Rect2(30, 90, 580, 75), 26, R.INK, 0)
		return
	var h := 214.0 + 87 * clampi(opts.size(), 1, 7)
	var panel := R.folio(_overlay, Rect2(32, _vh - h - 24, 656, h), "请选择")
	if not _cast_prompt.is_empty():
		R.cancel_cast(panel,_abort_cast)
	var title := R.caption(panel, _prompt_text(req), Rect2(45, 62, 566, 90), 24, R.INK, 0)
	title.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	R.rule(panel, 66, 155, 524)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(42, 174)
	scroll.size = Vector2(572, h - 206)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(552, 0)
	scroll.add_child(box)

	if opts.is_empty():
		box.add_child(_option_button("确定", _pick_choice.bind(0,{})))
	for i in opts.size():
		var opt: Dictionary = opts[i]
		var text := str(opt.get("label", _option_fallback_label(opt, i)))
		var answer := opt.duplicate()
		answer.erase("label")
		answer.erase("choose")
		box.add_child(_option_button(text, _pick_choice.bind(i,answer)))


func _abort_cast() -> void:
	_cast_iid = -1
	_cast_prompt = {}
	_cast_opts = {}
	_cancel_pick()


func _pick_choice(index: int, answer: Dictionary) -> void:
	if _cast_prompt.is_empty():
		session.answer_choice(answer)
		return
	var iid := _cast_iid
	var opts := _cast_opts
	if not opts.has("spellChoices"):
		opts["spellChoices"] = []
	opts.spellChoices.append(index)
	if not opts.has("aim") and not opts.has("targetUid") and not opts.has("targetKing") and (answer.has("uid") or answer.has("king")):
		opts["aim"] = {"targetUid":answer.uid} if answer.has("uid") else {"targetKing":true,"targetKingSide":answer.side}
	_cast_prompt = {}
	_cast_iid = -1
	_cast_opts = {}
	_refresh()
	_play_with_anim(iid, opts)


func _option_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(552, 79)
	b.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	b.add_theme_font_size_override("font_size", 22)
	for state in ["normal", "hover", "pressed"]:
		b.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color", R.INK)
		b.add_theme_stylebox_override(state, U.box(Color("fff0cc") if state == "normal" else Color("f4c985"), 9, Color("a8753d"), 2))
	b.pressed.connect(cb)
	return b


func _option_fallback_label(opt: Dictionary, i: int) -> String:
	if opt.has("lane") and opt.has("row"):
		return "%s · %s" % [str(KPC.LANE_NAME.get(str(opt.lane), str(opt.lane))),
			str(KPC.ROW_NAME.get(str(opt.row), str(opt.row)))]
	if opt.has("lane"):
		return str(KPC.LANE_NAME.get(str(opt.lane), str(opt.lane)))
	if opt.has("king"):
		return "敌方国王"
	if opt.has("cardId"):
		return str(DATA.card(opt.cardId).get("name", opt.cardId))
	if opt.has("uid"):
		return "单位 %d" % int(opt.uid)
	return "选项%d" % (i + 1)


func _default_prompt(t: String) -> String:
	match t:
		"chooseUnit": return "选择一个单位"
		"chooseEnemyTarget": return "选择目标"
		"chooseLane": return "选择一条线路"
		"chooseHandCard": return "选择一张手牌"
		"chooseOption": return "选择一项"
		"chooseKeyword": return "选择一个词条"
		"chooseRawMaterial": return "选择一张原料"
		"summonCell": return "选择召唤位置"
		"combatTarget": return "选择攻击目标"
		_: return "请选择"


func _open_detail_card(card_id: String, iid := -1) -> void:
	if card_id == "":
		return
	_detail_iid = iid
	_detail_card = card_id
	_detail_uid = -1
	_refresh()


func _open_detail_unit(uid: int) -> void:
	_detail_card = ""
	_detail_uid = uid
	_refresh()


func _close_detail() -> void:
	_detail_card = ""
	_detail_uid = -1
	_refresh()


func _step_detail(delta: int) -> void:
	var hand: Array = session.my_hand()
	for i in hand.size():
		if int(hand[i].iid) == _detail_iid:
			var next: Dictionary = hand[posmod(i + delta, hand.size())]
			_open_detail_card(str(next.cardId), int(next.iid))
			return


func _build_detail() -> void:
	_dim_full()
	var id := _detail_card
	var subtitle := ""
	var current := ""
	var step := Callable()
	var price := -1.0
	if _detail_uid >= 0:
		var unit = session.game.find_unit(_detail_uid)
		if unit == null:
			_close_detail()
			return
		var d: Dictionary = session.game.describe_unit(unit)
		id = str(d.cardId)
		subtitle = "%s · %s · %s" % [KPC.LANE_NAME[d.lane], KPC.ROW_NAME[d.row], "我方" if int(d.side) == session.human_side else "对手"]
		current = "当前攻击 %s　生命 %s/%s" % [U.num(d.atk), U.num(d.hp), U.num(d.maxHp)]
		var chips := U.chips_text(d.keywords, d.marks)
		if chips != "":
			current += "\n" + chips
	var def: Dictionary = session.game.state.cardLib.get(id, DATA.card(id))
	if _detail_uid < 0:
		price = float(def.get("cost", 0))
		for hc in session.my_hand():
			if str(hc.cardId) == id and (_detail_iid == -1 or int(hc.iid) == _detail_iid):
				_detail_iid = int(hc.iid)
				price = session.cost_of_hand_card(int(hc.iid))
				if session.my_hand().size() > 1:
					step = _step_detail
				break
		subtitle = "%s 费　/　%s" % [U.num(price), R.kind(def)]
	R.detail(_overlay, id, def, subtitle, _close_detail, step, current, price)


## 外壳在对局结束后调这个：把「本局结算」塞进结果面板
func show_reward(info: Dictionary) -> void:
	reward_info = info
	if _result_shown:
		_refresh()


func _build_result(st: Dictionary) -> void:
	_dim_full()
	var winner := str(st.get("winner", "draw"))
	var verdict := "平局" if winner == "draw" else ("胜利" if winner == str(session.human_side) else "败北")
	var has_reward := not reward_info.is_empty() and not online
	var lines: Array = reward_info.get("lines", [])
	var ph := 530.0 + (222 + 36 * lines.size() if has_reward else 0)
	var panel := R.folio(_overlay, Rect2(38, (_vh - ph) / 2, 644, ph), verdict)
	var me: Dictionary = st.players[session.human_side]
	R.caption(panel, str(st.get("winReason", "")), Rect2(36, 74, 572, 62), 26, R.INK, 0)
	R.rule(panel, 68, 150, 508)
	var stats := [["回合", str(st.turn)], ["国王生命", "%s/%s" % [U.num(maxf(0, me.kingHp)), U.num(me.kingMaxHp)]],
		["击破单位", str(st.stats.get("killsBySide", [0, 0])[session.human_side])]]
	for i in stats.size():
		R.caption(panel, stats[i][1], Rect2(47 + i * 184, 176, 182, 68), 35, Color("88281c"), 0)
		R.caption(panel, stats[i][0], Rect2(47 + i * 184, 243, 182, 54), 23, R.INK, 0)
	R.caption(panel, "双方共出牌 %d 张" % st.stats.get("cardsPlayed", 0), Rect2(54, 306, 305, 52), 22, R.INK, 0)
	R.button(panel, "查看战报", Rect2(362, 296, 222, 75), _toggle_report,true)
	if has_reward:
		R.rule(panel, 68, 372, 508)
		R.caption(panel, "本 局 结 算", Rect2(40, 385, 564, 44), 24, R.INK, 0)
		var ry := 434.0
		for line in lines:
			R.caption(panel, str(line), Rect2(40, ry, 564, 36), 20, R.INK, 0)
			ry += 36
		R.caption(panel, "金币 %+d　星尘 %+d　表现分 %+d" % [reward_info.gold, reward_info.dust, reward_info.perf], Rect2(40, ry, 564, 65), 25, Color("912c17"), 0)
		R.caption(panel, "现有 %d 金币　%d 星尘　等级 %d%s" % [reward_info.goldAfter, reward_info.dustAfter, reward_info.levelAfter, " ↑" if reward_info.leveledUp else ""], Rect2(40, ry + 65, 564, 50), 21, R.INK, 0)
	var watching: bool = session.net != null and session.net.is_watcher
	if not watching:
		var again := "请房主重开" if online and session.net != null and not session.net.is_host else "再来一局"
		R.button(panel, again, Rect2(48, ph - 128, 265, 84), func(): restart_requested.emit(), true)
	R.button(panel, "返回首页", Rect2(190 if watching else 330, ph - 128, 265, 84), func(): back_to_home.emit(), true)


func _on_finished() -> void:
	_result_shown = true
	_refresh()


# ══════════════════════════════════════════════════════════
# 演出
# ══════════════════════════════════════════════════════════

## 演出事件先攒着：KPSession 是「fx 先发、changed 后发」，而 changed 会重建节点，
## 所以真正落到界面上的动作要等 _refresh 末尾再做（见 _drain_pending_fx）。
func _on_fx(events: Array) -> void:
	if _replay() and (session.replay_seek >= 0 or session.replay_cancelled):
		return
	for ev in events:
		_pending_fx.append(ev)


func _half_key(side: int, row: String) -> String:
	var prefix := "my" if side == session.human_side else "foe"
	return "%s_%s" % [prefix, row]


func _cell_center(lane: String, half: String) -> Vector2:
	var node = _cell_nodes.get("%s:%s" % [lane, half], null)
	if node == null:
		return Vector2(DESIGN.x, _vh) * 0.5
	var global_center: Vector2 = node.get_global_rect().get_center()
	return _frame.get_global_transform().affine_inverse() * global_center


func _float_fx(text: String, pos: Vector2, color: Color, fs: int) -> void:
	if text == "":
		return
	var l := U.label(text, fs, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_outline_color",Color("29181d"))
	l.size = Vector2(200, float(fs + 10))
	l.position = pos - Vector2(100, 20)
	if text.contains("\n"):
		l.size.y = 2 * (fs + 10)
		l.position.y += 5
		l.add_theme_color_override("font_color", Color("fff0aa"))
		l.add_theme_stylebox_override("normal", U.box(Color("29181de0"),7))
		l.size.x = 150
		l.position.x = pos.x - 75
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.modulate = Color(1, 1, 1, 1)
	_fx_layer.add_child(l)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - (18.0 if text.contains("\n") else 46.0), 0.75)
	tw.tween_property(l, "modulate:a", 0.0, 0.75).set_delay(0.25)
	tw.chain().tween_callback(func(): l.queue_free())


func _banner_fx(text: String) -> void:
	if text == "":
		return
	var l := U.label(text, 40, U.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	l.size = Vector2(DESIGN.x, 58)
	l.position = Vector2(0, _vh * 0.42)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.pivot_offset = l.size * 0.5
	_fx_layer.add_child(l)
	if not _anim_on():
		l.queue_free()
		return
	# 起手：从 1.18 倍压回原大并淡入；收尾：停 0.4 秒，再上飘淡出
	l.scale = Vector2(1.18, 1.18)
	l.modulate.a = 0.0
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "scale", Vector2.ONE, _t(0.24)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 1.0, _t(0.18))
	tw.tween_property(l, "position:y", l.position.y - 26.0, _t(1.0)).set_delay(_t(0.35))
	tw.tween_property(l, "modulate:a", 0.0, _t(0.45)).set_delay(_t(0.85))
	tw.chain().tween_callback(func(): l.queue_free())


## 联机异常提示（对手离开 / 两端跑飞）：外壳从 KPNet 的信号里转进来
func net_notice(text: String, severe: bool = false) -> void:
	_toast(text)
	if severe and _overlay != null:
		var l := U.label("联机已中止", 22, U.BAD, HORIZONTAL_ALIGNMENT_CENTER)
		l.position = Vector2(0, 40)
		l.size = Vector2(DESIGN.x, 30)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.add_child(l)


func _toast(text: String) -> void:
	if text.strip_edges() == "":
		return
	var l := U.label(text, 16, U.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	l.size = Vector2(DESIGN.x - 80, 40)
	l.position = Vector2(40, _vh - 220)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := U.texture_box("res://assets/ui/components/toast_banner.png", 48.0)
	var holder := Panel.new()
	holder.size = l.size
	holder.position = l.position
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_theme_stylebox_override("panel", bg)
	holder.add_child(l)
	l.position = Vector2.ZERO
	_fx_layer.add_child(holder)
	var tw := holder.create_tween()
	tw.tween_property(holder, "modulate:a", 0.0, 1.0).set_delay(1.2)
	tw.tween_callback(func(): holder.queue_free())


# ══════════════════════════════════════════════════════════
# 动画：起手、飞行、落地、受击、阵亡
# ══════════════════════════════════════════════════════════
#
# 设计原则：
# 1. 每个动作都要有「起手 → 过程 → 落地」三段，不能凭空出现、凭空消失；
# 2. 规则永远先跑，动画只跟着状态走（唯一的例外是出牌飞行，因为要让牌先飞到
#    格子再落地，玩家看到的是「牌变成单位」，而不是「手牌没了 + 单位冒出来」）；
# 3. 格子与手牌节点按内容签名复用，动画跑一半不会被刷新清掉。

func _replay() -> bool:
	return session != null and session.replay_mode


func _anim_on() -> bool:
	return anim > 0.001


## 动画时长缩放：anim 是速度倍率（0 关掉，1 正常，2 加快速）
func _t(sec: float) -> float:
	return maxf(0.001, sec * anim / (session.replay_speed if _replay() else 1.0))


# ── 刷新后：进场 / 阵亡 / 抽牌 / 积压的演出事件 ──────────────────────────────

func _after_refresh(st: Dictionary) -> void:
	var now := _unit_snapshot(st)
	if not _opening_hand_done and not _hand_iids().is_empty():
		_opening_hand_done = true
		if _anim_on() and not _replay():
			_animate_opening_hand()
	if _first_paint:
		_prev_units = now
		_prev_hand = _hand_iids()
		_first_paint = false
		_pending_fx.clear()
		_last_selected = _selected_iid
		return

	_animate_diff(now)
	_prev_units = now
	_prev_hand = _hand_iids()
	_drain_pending_fx()

	if _selected_iid != _last_selected and _selected_iid >= 0:
		var picked = _hand_node_of(_selected_iid)
		if picked != null:
			_punch(picked, 1.06, 0.16)
	_last_selected = _selected_iid


func _animate_opening_hand() -> void:
	var count := _hand_row.get_child_count()
	if count == 0 or not _hand_row.get_child(0).has_meta("iid"):
		return
	if _deal_tween and _deal_tween.is_valid():
		_deal_tween.kill()
	_hand_flying = true
	_update_deal(0.0)
	var length := 0.31 + mini(count - 1, 5) * 0.064
	_deal_tween = create_tween()
	_deal_tween.tween_method(_update_deal, 0.0, length, _t(length))
	_deal_tween.tween_callback(func():
		_update_deal(length)
		_hand_flying = false)


func _update_deal(elapsed: float) -> void:
	_deal_time = elapsed
	_layout_hand(_hand_scroll.get_h_scroll_bar().value)


func _hand_iids() -> Array:
	var out: Array = []
	for hc in session.my_hand():
		out.append(int(hc.iid))
	return out


func _unit_snapshot(st: Dictionary) -> Dictionary:
	var out := {}
	for lane in KPC.LANES:
		for side in 2:
			for row in KPC.ROWS:
				var u = st.board[lane].units[side][row]
				if u == null:
					continue
				var desc: Dictionary = session.game.describe_unit(u)
				out[int(u.uid)] = {
					"lane": lane, "row": row, "side": side,
					"name": str(desc.name), "atk": float(desc.atk), "hp": float(desc.hp),
				}
	return out


func _animate_diff(now: Dictionary) -> void:
	if not _anim_on():
		return
	# 对手即将「飞」过来的那些格子先别急着淡入，交给飞行落地时再亮
	var flying: Dictionary = {}
	for ev in _pending_fx:
		if str(ev.get("kind", "")) == "deploy" and int(ev.get("side", -1)) != session.human_side:
			flying["%s:%s" % [str(ev.get("lane", "")), _half_key(int(ev.get("side", 0)), str(ev.get("row", "front")))]] = true
	# 新上场的、或换了格子的单位：缩放淡入
	for uid in now.keys():
		var info: Dictionary = now[uid]
		var prev = _prev_units.get(uid, null)
		var moved := prev == null
		if prev != null:
			moved = str(prev.lane) != str(info.lane) or str(prev.row) != str(info.row) or int(prev.side) != int(info.side)
		if moved:
			var key := "%s:%s" % [info.lane, _half_key(int(info.side), str(info.row))]
			if not flying.has(key):
				_enter_cell(key)
	# 这一帧消失的单位：留一具残影在原地碎掉
	for uid in _prev_units.keys():
		if not now.has(uid):
			_death_ghost(_prev_units[uid])
	# 新抽到的牌：从 0.72 倍弹出来
	if _hand_flying:
		_hand_added.clear()
	for iid in _hand_added:
		var nd = _hand_node_of(int(iid))
		if nd != null:
			nd.scale = Vector2(0.72, 0.72)
			var tw: Tween = nd.create_tween()
			tw.tween_property(nd, "scale", Vector2.ONE, _t(0.26)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_hand_added = []


func _enter_cell(key: String) -> void:
	var node = _cell_nodes.get(key, null)
	if node == null or not is_instance_valid(node):
		return
	node.pivot_offset = node.size * 0.5
	node.scale = Vector2(0.62, 0.62)
	node.modulate.a = 0.0
	var tw: Tween = node.create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "scale", Vector2.ONE, _t(0.3)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "modulate:a", 1.0, _t(0.16))


func _death_ghost(prev: Dictionary) -> void:
	if not _anim_on():
		return
	var half := _half_key(int(prev.get("side", 0)), str(prev.get("row", "front")))
	var rect := _cell_rect_abs(str(prev.get("lane", "")), half)
	var ghost := Panel.new()
	ghost.position = rect.position
	ghost.size = rect.size
	ghost.pivot_offset = rect.size * 0.5
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.add_theme_stylebox_override("panel", U.box(Color(0.26, 0.11, 0.13, 0.92), 10, U.BAD, 2))
	_lab(ghost, str(prev.get("name", "")), Rect2(8, 6, rect.size.x - 16, 22), 14, Color(1, 0.78, 0.78))
	_lab(ghost, "⚔ %s  ♥ %s" % [U.num(prev.get("atk", 0)), U.num(prev.get("hp", 0))],
		Rect2(8, 30, rect.size.x - 16, 26), 18, Color(1, 0.82, 0.82))
	_fx_layer.add_child(ghost)
	var tw := ghost.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ghost, "scale", Vector2(1.16, 1.16), _t(0.4)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ghost, "rotation", 0.1, _t(0.4))
	tw.tween_property(ghost, "modulate:a", 0.0, _t(0.34)).set_delay(_t(0.08))
	tw.chain().tween_callback(func(): ghost.queue_free())


# ── 积压事件的落地（此时新节点已经建好） ────────────────────────────────────

func _drain_pending_fx() -> void:
	if _pending_fx.is_empty() or _fx_queue_running:
		return
	_fx_queue_running = true
	_run_fx_queue()


## 一条线一条线地演：每个事件之间留一点间隔，攻击者先冲一下，再出数字。
## 作者 2026-11-08 第 3 条：开战要逐线进行，不能一下子打完。
func _run_fx_queue() -> void:
	while not _pending_fx.is_empty():
		var ev: Dictionary = _pending_fx.pop_front()
		await _play_fx(ev)
		var gap := _t(_fx_gap(str(ev.get("kind", ""))))
		if _pending_fx.size() > 5:
			gap *= 5.0 / _pending_fx.size()
		if gap > 0.0 and _anim_on():
			await Engine.get_main_loop().create_timer(gap).timeout
	_fx_queue_running = false


func _fx_gap(kind: String) -> float:
	match kind:
		"lane": return 0.0
		"deploy": return 0.12
		"cast": return 0.12
		"damage": return 0.16
		"heal": return 0.12
		"destroy": return 0.2
		"king-damage": return 0.0
		"king-heal": return 0.26
		"banner": return 0.3
	return 0.1


func _play_fx(ev: Dictionary) -> void:
	var kind := str(ev.get("kind", ""))
	match kind:
		"banner":
			_banner_fx(str(ev.get("text", "")))
		"lane":
			_lane_fx(str(ev.get("lane", "")), str(ev.get("text", "")))
		"king-damage", "king-heal":
			var side: int = int(ev.get("side", session.human_side))
			var origin := Vector2(90, _life_strip.position.y + 64 if side == session.human_side else 100)
			var is_dmg: bool = kind == "king-damage"
			_screen_flash(U.BAD if is_dmg else U.GOOD, 0.14)
			_punch(_life_strip if side == session.human_side else _top, 0.96 if is_dmg else 1.02, 0.22)
			var src = ev.get("from", null)
			if src != null:
				_lunge_fx(str(src.lane), _half_key(int(src.side), str(src.row)), "king")
			if is_dmg:
				await _animate_king_damage(side, float(ev.get("amount", 0)))
			_float_fx(str(ev.get("text", "")), origin, U.BAD if is_dmg else U.GOOD, 30)
		"cast":
			if int(ev.get("side", -1)) != session.human_side and _anim_on():
				_foe_cast_fx(ev)
				await get_tree().create_timer(_t(0.26)).timeout
			_spell_impacts(ev)
		_:
			var lane := str(ev.get("lane", ""))
			if lane == "":
				return
			var half := _half_key(int(ev.get("side", 0)), str(ev.get("row", "front")))
			var pos := _cell_center(lane, half)
			match kind:
				"deploy":
					if int(ev.get("side", -1)) == session.human_side:
						pass   # 人类打出的牌是自己飞过去的，落地波纹在 _flight_land 里放过了
					else:
						_foe_deploy_fx(ev)
				"status":
					_hit_fx(lane, half, U.GOLD)
					_float_fx(ev.text, pos, U.GOLD, 22)
				"destroy":
					_float_fx("消灭", pos, U.BAD, 24)
				"damage":
					var src = ev.get("from", null)
					if src != null:
						_lunge_fx(str(src.lane), _half_key(int(src.side), str(src.row)), "%s:%s" % [lane, half])
					_hit_fx(lane, half, U.BAD)
					_float_fx(str(ev.get("text", "-0")), pos, U.BAD, 28)
				"heal":
					_hit_fx(lane, half, U.GOOD)
					_float_fx(str(ev.get("text", "+0")), pos, U.GOOD, 26)


## 这一线开打：整条线亮一下，左侧标出线路名
func _lane_fx(lane: String, lane_name: String) -> void:
	var r := _lane_rect(lane)
	if r.size == Vector2.ZERO:
		return
	var band := Panel.new()
	band.position = r.position
	band.size = r.size
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", U.box(Color(U.GOLD, 0.10), 10, U.GOLD, 2))
	band.modulate.a = 0.0
	_fx_layer.add_child(band)
	var tag := U.label(lane_name, 18, U.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	tag.size = Vector2(120, 26)
	tag.position = Vector2(r.position.x + 8, r.position.y + 4)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.modulate.a = 0.0
	_fx_layer.add_child(tag)
	if not _anim_on():
		band.queue_free()
		tag.queue_free()
		return
	var tw := band.create_tween()
	tw.set_parallel(true)
	tw.tween_property(band, "modulate:a", 1.0, _t(0.12))
	tw.tween_property(tag, "modulate:a", 1.0, _t(0.12))
	tw.chain().tween_property(band, "modulate:a", 0.0, _t(0.5)).set_delay(_t(0.42))
	tw.parallel().tween_property(tag, "modulate:a", 0.0, _t(0.4)).set_delay(_t(0.5))
	tw.chain().tween_callback(func():
		band.queue_free()
		tag.queue_free())


## 攻击者朝目标冲一下再弹回
func _lunge_fx(lane: String, from_half: String, to_key: String) -> void:
	if not _anim_on():
		return
	var node = _cell_nodes.get("%s:%s" % [lane, from_half], null)
	if node == null or not is_instance_valid(node):
		return
	var to_pos: Vector2 = _cell_center(lane, from_half)
	if to_key == "king":
		to_pos = KING_TARGET.get_center() if from_half.begins_with("my") else _r_preview.get_center()
	else:
		var seg := to_key.split(":")
		if seg.size() == 2:
			to_pos = _cell_center(str(seg[0]), str(seg[1]))
	var dir := (to_pos - _cell_center(lane, from_half)).normalized()
	if dir == Vector2.ZERO:
		return
	var home: Vector2 = node.position
	node.z_index = 6
	var tw: Tween = node.create_tween()
	tw.tween_property(node, "position", home + dir * 16.0, _t(0.09)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "position", home, _t(0.14)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		if is_instance_valid(node):
			node.position = home
			node.z_index = 0)


## 这一条线在棋盘上的整体矩形（4 排格子合起来）
func _lane_rect(lane: String) -> Rect2:
	var li := KPC.LANES.find(lane)
	if li < 0:
		return Rect2()
	var top := _cell_rect(li, 0)
	var bottom := _cell_rect(li, 3)
	return Rect2(_board.position + top.position,
		Vector2(top.size.x, bottom.position.y + bottom.size.y - top.position.y))


# ── 出牌：手牌 → 战场的飞行 ────────────────────────────────────────────────

func _hand_node_of(iid: int):
	for c in _hand_row.get_children():
		if int(c.get_meta("iid", -1)) == iid:
			return c
	return null


func _impact_rect(target: Dictionary) -> Rect2:
	var side := int(target.get("side", session.ai_side))
	if target.get("king", false):
		return KING_TARGET if side != session.human_side else Rect2(_life_strip.position, KING_TARGET.size)
	return _cell_rect_abs(str(target.lane), _half_key(side, str(target.row)))


func _target_rect(opts: Dictionary) -> Rect2:
	if opts.has("targetUid"):
		var u = session.game.find_unit(int(opts.targetUid))
		if u != null:
			return _impact_rect(u)
	if opts.get("targetKing",false):
		return _impact_rect({"king":true,"side":opts.get("targetKingSide",session.ai_side)})
	if KPC.LANES.has(str(opts.get("lane", ""))):
		return _cell_rect_abs(opts.lane, _half_key(session.human_side, str(opts.get("row","front"))))
	return Rect2(_r_board.get_center() - Vector2(CELL_W,_cell_h) * 0.5, Vector2(CELL_W,_cell_h))


## 出牌入口：先让一张牌从手牌飞到落点，落地那一刻才真的把牌打进引擎。
## 这样玩家看到的是「牌飞过去 → 牌变成单位」，而不是「手牌消失 → 单位凭空出现」。
func _play_with_anim(iid: int, opts: Dictionary, from: Control = null) -> void:
	var node := from
	if node == null:
		node = _hand_node_of(iid)
	var card_id := _card_id_of(iid)
	if _busy_anim:
		return
	if card_id != "" and session.game.state.cardLib[card_id].get("type") == "spell" and session.is_my_turn():
		var request: Dictionary = await session.game.preview_spell(session.human_side,iid,opts)
		if not request.is_empty() and int(request.side) == session.human_side and not request.options.is_empty():
			_cast_prompt = request
			_cast_iid = iid
			_cast_opts = opts
			_refresh()
			return
	var aim: Dictionary = opts.get("aim",opts)
	opts.erase("aim")
	if not _anim_on() or node == null or card_id == "":
		session.play_card(iid, opts)
		return
	_busy_anim = true
	_set_end_button_enabled(false)
	# 手牌原地淡出，接力给飞行中的那张
	var out := node.create_tween()
	out.tween_property(node, "modulate:a", 0.0, _t(0.1))
	_fly_card(iid, card_id, node, _target_rect(aim), func():
		_busy_anim = false
		# 落地时再核一次：飞行这半秒里局面可能已经变了
		if not _legal.has(iid):
			_toast("这张牌现在打不出了")
			_refresh()
			return
		session.play_card(iid, opts))


func _set_end_button_enabled(enabled: bool) -> void:
	if _action == null:
		return
	for child in _action.get_children():
		if child is Button:
			(child as Button).disabled = not enabled


func _fly_card(iid: int, card_id: String, from: Control, target: Rect2, on_land: Callable) -> void:
	var src := _node_rect_in_fx(from)
	var card: Control = _make_hand_card(iid, card_id, _legal.get(iid, null), src.size)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.custom_minimum_size = Vector2.ZERO
	card.size = src.size
	card.position = src.position
	card.pivot_offset = src.size * 0.5
	card.set_meta("iid", iid)
	card.z_index = 10
	_fx_layer.add_child(card)

	var lift := src.position - Vector2(0, 18)
	var land := target.position + (target.size - src.size) * 0.5
	var tw := card.create_tween()
	# 起手：抬起来、放大一点
	tw.tween_property(card, "position", lift, _t(0.07)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "scale", Vector2(1.08, 1.08), _t(0.07))
	# 飞行：抛物线，一路带一点旋转，越飞越正
	tw.tween_method(_flight_step.bind(card, lift, land), 0.0, 1.0, _t(0.22)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 落地：压扁 + 消散 + 地面波纹，然后才把牌交给引擎
	tw.tween_callback(_flight_land.bind(card, target, on_land))


func _flight_step(t: float, card: Control, a: Vector2, b: Vector2) -> void:
	if not is_instance_valid(card):
		return
	var p := a.lerp(b, t)
	p.y -= sin(t * PI) * 74.0
	card.position = p
	card.scale = Vector2.ONE * lerpf(1.08, 1.0, t)
	card.rotation = -sin(t * PI) * 0.1


func _flight_land(card: Control, target: Rect2, on_land: Callable) -> void:
	if is_instance_valid(card):
		var tw := card.create_tween()
		tw.set_parallel(true)
		tw.tween_property(card, "scale", Vector2(1.14, 0.84), _t(0.09))
		tw.tween_property(card, "modulate:a", 0.0, _t(0.16)).set_delay(_t(0.04))
		tw.chain().tween_callback(func(): card.queue_free())
	_land_burst(target)
	on_land.call()


# ── 小零件 ────────────────────────────────────────────────────────────────

## 节点在 _fx_layer 坐标系里的矩形（fx 层和设计稿同尺寸，所以拿它当舞台坐标）
func _node_rect_in_fx(node: Control) -> Rect2:
	var inv := _fx_layer.get_global_transform().affine_inverse()
	var r := node.get_global_rect()
	var p0: Vector2 = inv * r.position
	var p1: Vector2 = inv * r.end
	return Rect2(p0, p1 - p0)


func _cell_rect_abs(lane: String, half: String) -> Rect2:
	var li := KPC.LANES.find(lane)
	var hi := HALVES.find(half)
	if li < 0 or hi < 0:
		return Rect2(_board.position, Vector2(CELL_W, _cell_h))
	var r := _cell_rect(li, hi)
	r.position += _board.position
	return r


## 落地波纹：一圈绿光由小变大散去
func _land_burst(rect: Rect2) -> void:
	if not _anim_on():
		return
	var ring := Panel.new()
	ring.position = rect.position
	ring.size = rect.size
	ring.pivot_offset = rect.size * 0.5
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.add_theme_stylebox_override("panel", U.box(Color(0, 0, 0, 0), 14, U.GOOD, 3))
	_fx_layer.add_child(ring)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector2(1.22, 1.22), _t(0.34)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "modulate:a", 0.0, _t(0.34))
	tw.chain().tween_callback(func(): ring.queue_free())


## 受击：格子上闪一圈色 + 抖一下
func _hit_fx(lane: String, half: String, col: Color) -> void:
	if not _anim_on():
		return
	var rect := _cell_rect_abs(lane, half)
	var flash := Panel.new()
	flash.position = rect.position
	flash.size = rect.size
	flash.pivot_offset = rect.size * 0.5
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.add_theme_stylebox_override("panel", U.box(Color(col.r, col.g, col.b, 0.16), 10, col, 3))
	_fx_layer.add_child(flash)
	var tw := flash.create_tween()
	tw.set_parallel(true)
	tw.tween_property(flash, "scale", Vector2(1.06, 1.06), _t(0.28)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(flash, "modulate:a", 0.0, _t(0.28))
	tw.chain().tween_callback(func(): flash.queue_free())
	var node = _cell_nodes.get("%s:%s" % [lane, half], null)
	if node != null and is_instance_valid(node):
		_punch(node, 1.09, 0.18)


func _screen_flash(col: Color, alpha: float) -> void:
	if not _anim_on():
		return
	var cr := ColorRect.new()
	cr.color = Color(col.r, col.g, col.b, alpha)
	cr.position = Vector2.ZERO
	cr.size = Vector2(DESIGN.x, _vh)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(cr)
	var tw := cr.create_tween()
	tw.tween_property(cr, "modulate:a", 0.0, _t(0.42))
	tw.tween_callback(func(): cr.queue_free())


## 弹一下：先在 dur*0.4 里放大到 sz，再回弹到 1.0
func _punch(node, sz: float, dur: float) -> void:
	if not _anim_on() or node == null or not is_instance_valid(node) or not (node is Control):
		return
	var c: Control = node
	c.pivot_offset = c.size * 0.5
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2(sz, sz), _t(dur * 0.4))
	tw.tween_property(c, "scale", Vector2.ONE, _t(dur * 0.6)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 浮层面板弹出：0.94 倍 + 透明 → 正常大小
func _pop_in(panel: Control) -> void:
	R.reveal(panel,anim)


func _end_phase() -> void:
	if _hand_flying or _busy_anim or _replay() or session.busy or not session.is_my_turn() or session.pending() != null:
		return
	_stone_hit.play()
	session.end_phase()


# ── 对手出牌：从对面 HUD 飞一张牌过来 ──────────────────────────────────────

func _foe_deploy_fx(ev: Dictionary) -> void:
	if not _anim_on():
		return
	var lane := str(ev.get("lane", ""))
	var half := _half_key(int(ev.get("side", 0)), str(ev.get("row", "front")))
	var key := "%s:%s" % [lane, half]
	var rect := _cell_rect_abs(lane, half)
	# 单位其实已经在场上了：先藏起来，等牌飞到了再亮出来
	var node = _cell_nodes.get(key, null)
	if node != null and is_instance_valid(node):
		(node as Control).modulate.a = 0.0
	_foe_fly(str(ev.get("text", "单位")), U.BAD, Rect2(Vector2(600, 22), Vector2(104, 118)), rect, func():
		var n = _cell_nodes.get(key, null)
		if n != null and is_instance_valid(n):
			_enter_cell(key)
		_land_burst(rect))


func _spell_impacts(ev: Dictionary) -> void:
	var targets: Array = ev.get("targets",[])
	if targets.is_empty():
		_float_fx("「%s」" % ev.text, _r_board.get_center(), U.GOLD, 24)
		return
	for hit in targets:
		var rect := _impact_rect(hit)
		var tint := Color("8ce6ca") if int(hit.side) == session.human_side else Color("ffb180")
		if _anim_on():
			_land_burst(rect)
		var badge := Panel.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.size = Vector2(166,43)
		badge.position = rect.get_center() - Vector2(83,minf(76,rect.size.y*0.46))
		badge.add_theme_stylebox_override("panel",U.box(Color("32151bea"),10,tint,2))
		_fx_layer.add_child(badge)
		R.caption(badge,ev.text,Rect2(Vector2.ZERO,badge.size),mini(22,148 / maxi(1,str(ev.text).length())),tint,2)
		var tw := badge.create_tween()
		tw.tween_interval(_t(0.58) if _anim_on() else 0.55)
		tw.tween_property(badge,"modulate:a",0.0,_t(0.2))
		tw.tween_callback(badge.queue_free)


func _foe_cast_fx(ev: Dictionary) -> void:
	var hits: Array = ev.get("targets",[])
	var rect := _impact_rect(hits[0]) if hits.size() else _target_rect({})
	_foe_fly(ev.text,U.FACTION,Rect2(Vector2(600,22),Vector2(132,124)),rect,func(): pass)


## 对手方的「牌」：只画一张带名字的牌背，飞得比玩家自己出牌快一点
func _foe_fly(label: String, tone: Color, src: Rect2, target: Rect2, on_land: Callable) -> void:
	var card := Panel.new()
	card.position = src.position
	card.size = src.size
	card.pivot_offset = src.size * 0.5
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", U.box(Color("2a1520"), 10, tone, 2))
	R.picture(card, "cover", Rect2(2, 2, src.size.x - 4, src.size.y - 4))
	R.caption(card, label, Rect2(0, src.size.y - 42, src.size.x, 36), 17)
	card.z_index = 9
	card.set_meta("foe", true)
	_fx_layer.add_child(card)

	var start := src.position
	var land := target.position + (target.size - src.size) * 0.5
	var tw := card.create_tween()
	tw.tween_property(card, "scale", Vector2(0.92, 0.92), _t(0.06))
	tw.parallel().tween_property(card, "position", start + Vector2(0, 14), _t(0.06))
	tw.tween_method(_flight_step.bind(card, start + Vector2(0, 14), land), 0.0, 1.0, _t(0.2)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_foe_fly_land.bind(card, on_land))


func _foe_fly_land(card: Control, on_land: Callable) -> void:
	if is_instance_valid(card):
		var tw := card.create_tween()
		tw.set_parallel(true)
		tw.tween_property(card, "scale", Vector2(1.1, 0.86), _t(0.08))
		tw.tween_property(card, "modulate:a", 0.0, _t(0.14)).set_delay(_t(0.03))
		tw.chain().tween_callback(func(): card.queue_free())
	on_land.call()
