## 光球：首页的中心。多层径向渐变（加色混合）叠出柔光，外加断续光环与浮游光点。
##
## 它只负责「好看」和三个动作：
##   pulse(power)      —— 吸一口光（有东西钻进来了）
##   ripple(power)     —— 向外散一圈涟漪
##   expand(sec, cb)   —— 整团光胀开吞掉屏幕（进对局用）
## 本体还叠了一层 shader（assets/orb.gdshader）：能量流 + 边缘环光。
## fx_level: 0 = 关（纯渐变，最省电）、1 = 省电（单层噪声）、2 = 全质量。
## 位置、大小由调用方摆：orb.position = center - orb.size * 0.5
class_name KPOrb
extends Control

const U := preload("res://scripts/ui/kp_ui.gd")
const RIPPLE_FRAMES := [
	preload("res://assets/ui/particles/water_ripple_frames/frame_01.png"),
	preload("res://assets/ui/particles/water_ripple_frames/frame_02.png"),
	preload("res://assets/ui/particles/water_ripple_frames/frame_03.png"),
	preload("res://assets/ui/particles/water_ripple_frames/frame_04.png"),
	preload("res://assets/ui/particles/water_ripple_frames/frame_05.png"),
	preload("res://assets/ui/particles/water_ripple_frames/frame_06.png"),
]

## 断续光环 + 浮游光点（单独一层，画在光晕上面）
class RingLayer extends Control:
	var tint := Color.WHITE
	var rad := 96.0
	var spin := 0.0
	var clock := 0.0
	var power := 1.0

	func _draw() -> void:
		var c := size * 0.5
		var k := clampf(rad / 96.0, 0.4, 3.0)
		var pw := clampf(power, 0.0, 3.0)
		for i in 12:
			var fi := float(i)
			var ang := spin * (0.5 + 0.08 * fi) + TAU * fi / 12.0
			var rr := rad * (1.12 + 0.36 * fmod(fi * 0.37 + 0.11, 1.0))
			var p := c + Vector2(cos(ang), sin(ang)) * rr
			var tw := 0.5 + 0.5 * sin(clock * 2.1 + fi * 1.7)
			draw_circle(p, 3.2 * k, Color(tint.lightened(0.35), 0.09 * tw * pw))
			draw_circle(p, 1.3 * k, Color(1, 1, 1, 0.55 * tw * pw))


var tint: Color = U.GOLD
var rad := 96.0
var anim := 1.0        # 0 = 静止（自检/截图）
var power := 0.55      # 亮度倍率
var fx_level := 0      # 0 纯色实心（作者 2026-11-08 定的默认）/ 1 省电 / 2 全质量（shader 能量流）

var _body: Control
var _halo2: TextureRect
var _halo: TextureRect
var _core: TextureRect
var _flash: TextureRect
var _highlight: TextureRect
var _rune_ring: TextureRect
var _ring: RingLayer
var _fx: ColorRect
var _fx_mat: ShaderMaterial
var _t := 0.0
var _spin := 0.0
var _energy := 1.0
var _glow := 1.0
var _pulse_tw: Tween = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(rad, rad) * 2.0
	pivot_offset = size * 0.5
	_build()
	set_process(true)


func _build() -> void:
	_body = Control.new()
	_body.size = size
	_body.pivot_offset = size * 0.5
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.set_meta("decor", true)
	add_child(_body)

	_halo2 = _tex(load("res://assets/ui/home/glow.png"), 4.0, true)
	_halo = _tex(load("res://assets/ui/home/glow.png"), 2.25, true)
	_core = _tex(U.radial(_core_stops()), 1.0, false)
	_flash = _tex(U.radial([[0.0, Color(1, 1, 1, 0.95)], [0.45, Color(1, 1, 1, 0.30)],
		[1.0, Color(1, 1, 1, 0.0)]]), 2.6, true)
	_flash.modulate.a = 0.0
	_highlight = _tex(load("res://assets/ui/home/highlight.png"), 0.42, true)
	_highlight.size = Vector2(rad * 0.72, rad * 0.34)
	_highlight.position = Vector2(rad * 0.10, rad * 0.12)
	_highlight.visible = false

	_build_fx()

	_ring = RingLayer.new()
	_ring.tint = tint
	_ring.rad = rad
	_ring.size = size
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.set_meta("decor", true)
	add_child(_ring)
	_rune_ring = TextureRect.new()
	_rune_ring.texture = load("res://assets/ui/home/rune_ring.png")
	_rune_ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rune_ring.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_rune_ring.size = size * 1.42
	_rune_ring.position = (size - _rune_ring.size) * 0.5
	_rune_ring.pivot_offset = _rune_ring.size * 0.5
	_rune_ring.modulate = Color(tint, 0.36)
	_rune_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rune_ring.set_meta("decor", true)
	_body.add_child(_rune_ring)


## 核心渐变的色标。开 shader 时压薄（原来中心 α0.98 直接推到近白，
## 会把上面那层加色流丝整个冲掉），关 shader 时恢复厚度，否则球会发灰。
func _core_stops() -> Array:
	return [[0.0, Color(tint.lightened(0.28), 0.30)], [0.24, Color(tint.lightened(0.12), 0.22)],
		[0.52, Color(tint, 0.13)], [0.82, Color(tint.darkened(0.10), 0.045)],
		[1.0, Color(tint, 0.0)]]


## 能量流 shader 层：铺在核心之上、光环之下，跟着 _body 一起脉动/胀开
func _build_fx() -> void:
	_fx = null
	if fx_level <= 0:
		return
	var sh: Shader = load("res://assets/orb.gdshader")
	if sh == null:
		return
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = sh
	_fx = ColorRect.new()
	_fx.color = Color(1, 1, 1, 1)
	_fx.size = size * 2.0
	_fx.position = (size - _fx.size) * 0.5
	_fx.pivot_offset = _fx.size * 0.5
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.material = _fx_mat
	_fx.set_meta("decor", true)
	_body.add_child(_fx)
	_sync_fx()


## 运行中切换特效档位（设置页用）
func set_fx(level: int) -> void:
	if level == fx_level:
		return
	fx_level = level
	if _fx != null and is_instance_valid(_fx):
		_fx.queue_free()
		_fx = null
		_fx_mat = null
	if _core != null and is_instance_valid(_core):
		_core.texture = U.radial(_core_stops())
	if level > 0:
		_build_fx()


func set_mode(secondary: bool) -> void:
	tint = U.MANA if secondary else U.GOLD
	scale = Vector2.ONE * (40.0 / 112.0 if secondary else 1.0)
	pivot_offset = size * 0.5
	_halo2.modulate = tint
	_halo.modulate = tint
	_core.modulate = Color(tint.r, tint.g, tint.b, 0.92)
	_ring.tint = tint
	_rune_ring.modulate = Color(tint, 0.36)
	_sync_fx()


func _sync_fx() -> void:
	if _fx_mat == null:
		return
	_fx_mat.set_shader_parameter("core_color", Color(1, 0.96, 0.86))
	_fx_mat.set_shader_parameter("rim_color", tint)
	_fx_mat.set_shader_parameter("time", _t)
	_fx_mat.set_shader_parameter("energy", clampf(_energy, 0.0, 3.0) * power)
	_fx_mat.set_shader_parameter("glow", _glow)
	_fx_mat.set_shader_parameter("quality", 1.0 if fx_level >= 2 else 0.0)


func _tex(tex: Texture2D, k: float, add: bool) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.size = size * k
	t.position = (size - t.size) * 0.5
	t.pivot_offset = t.size * 0.5
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.set_meta("decor", true)
	if add:
		U.additive(t)
	_body.add_child(t)
	return t


func _process(delta: float) -> void:
	_t += delta
	if anim > 0.001:
		_spin += delta * TAU / 24.0
		var b := sin(_t * TAU / 3.0)
		var b2 := sin(_t * 0.83 + 1.1)
		_halo.modulate = Color(tint.r, tint.g, tint.b, (0.20 + 0.03 * b) * power)
		_halo.scale = Vector2.ONE * (1.0 + 0.035 * b)
		_halo2.modulate = Color(tint.r, tint.g, tint.b, (0.10 + 0.02 * b2) * power)
		_halo2.scale = Vector2.ONE * (1.0 + 0.06 * b2)
		_halo2.rotation += delta * 0.05
		_core.modulate = Color(tint.r, tint.g, tint.b, (0.58 + 0.06 * b) * power)
	_energy = lerpf(_energy, 1.0, minf(1.0, delta * 3.2))
	_glow = lerpf(_glow, 1.0, minf(1.0, delta * 2.4))
	_sync_fx()
	_ring.spin = _spin
	_ring.clock = _t
	_ring.power = power
	_ring.queue_redraw()
	_rune_ring.rotation = 0.0


## 吸一口气：整团光胀一下再弹回，同时闪一下
func pulse(strength: float = 1.0) -> void:
	if not is_inside_tree():
		return
	if _pulse_tw != null and _pulse_tw.is_valid():
		_pulse_tw.kill()
	_pulse_tw = create_tween()
	_pulse_tw.tween_property(_body, "scale", Vector2.ONE * (1.0 + 0.17 * strength), _T(0.11)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_pulse_tw.tween_property(_body, "scale", Vector2.ONE, _T(0.44)) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_energy = 1.0 + 1.25 * strength
	var f := create_tween()
	f.tween_property(_flash, "modulate:a", clampf(0.8 * strength, 0.0, 1.0), _T(0.06))
	f.tween_property(_flash, "modulate:a", 0.0, _T(0.42)).set_trans(Tween.TRANS_CUBIC)


## 向外散一圈涟漪
func ripple(strength: float = 1.0) -> void:
	if not is_inside_tree():
		return
	var rp := TextureRect.new()
	rp.texture = RIPPLE_FRAMES[0]
	rp.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rp.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rp.size = Vector2.ONE * rad * (4.6 + strength)
	rp.position = (size - rp.size) * 0.5
	rp.modulate.a = clampf(0.4 + 0.24 * strength, 0.0, 0.9)
	rp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rp.set_meta("decor", true)
	add_child(rp)
	var tw := rp.create_tween()
	tw.set_parallel(true)
	tw.tween_method(func(frame: float):
		rp.texture = RIPPLE_FRAMES[int(frame)],
		0.0, float(RIPPLE_FRAMES.size() - 1), _T(0.5))
	tw.tween_property(rp, "modulate:a", 0.0, _T(0.42)).set_delay(_T(0.2))
	tw.chain().tween_callback(rp.queue_free)


## 整团光胀开吞掉屏幕，胀满时回调
func expand(sec: float, cb: Callable) -> void:
	if not is_inside_tree():
		cb.call()
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_body, "scale", Vector2.ONE * 11.0, sec).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(_halo, "modulate:a", 1.0, sec * 0.9)
	tw.tween_property(_halo2, "modulate:a", 0.95, sec * 0.9)
	tw.tween_property(_core, "modulate:a", 1.0, sec * 0.7)
	tw.tween_property(_flash, "modulate:a", 0.9, sec * 0.85)
	tw.tween_property(self, "_glow", 1.9, sec).set_trans(Tween.TRANS_CUBIC)
	tw.chain().tween_callback(cb)


func _T(sec: float) -> float:
	return maxf(0.001, sec * maxf(anim, 0.02))
