## 共享的界面动效和手势。位移使用设计坐标，跟随屏幕缩放。
extends RefCounted

const SET := preload("res://scripts/ui/kp_settings.gd")
const PATHS := {
	"notice": "M3 10h5L20 4v16L8 14H3ZM8 10v4m-3 0 2 6h3l-2-6M22 10v4",
	"settings": "M10 2h4l.8 3 2 .9 2.9-1.1 2 3.4-2.2 2.3v3l2.2 2.3-2 3.4-2.9-1.1-2 .9-.8 3h-4l-.8-3-2-.9-2.9 1.1-2-3.4 2.2-2.3v-3L2.3 8.2l2-3.4 2.9 1.1 2-.9z M15.5 12a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0",
	"book": "M4 7H2v14h12v-2M6 5h12v16H6z M10 3l9-1 3 16-2 .4 M12 9l2.5 4-2.5 4-2.5-4z",
	"more": "M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM17.5 13l4.5 4.5-4.5 4.5-4.5-4.5z",
	"lock": "M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3M12 14v3",
	"demon": "M3 3q3 5 9 5t9-5l-1 8-2 6-6 5-6-5-2-6zM7 12l3 2m7-2-3 2m-4 3h4",
	"god": "M12 2l2.5 7L22 12l-7.5 2.5L12 22l-2.5-7.5L2 12l7.5-3zM5 5l1 1m12 0 1-1m0 14-1-1M5 19l1-1",
	"sword": "M9 14 17 4l5-2-2 5-10 9M5 12l7 7m-4-3-5 5M2 19l3 3",
	"music": "M9 17V6l11-3v12M9 10l11-3M9 17a3.5 2.7 0 1 1-7 1 3.5 2.7 0 1 1 7-1M20 15a3.5 2.7 0 1 1-7 1 3.5 2.7 0 1 1 7-1",
	"science": "M12 11v2M4 4c4-4 20 12 16 16S0 8 4 4ZM4 20c-4-4 12-20 16-16S8 24 4 20Z",
	"divine": "M12 2q4 3 9 3-1 13-9 17Q4 18 3 5q5 0 9-3zM12 7v9m-4-6h8",
	"alchemy": "M8 3h8M10 3v6L3 19q-1 2 2 2h14q3 0 2-2L14 9V3M7 14q2-2 5 0t5 0M9 17h1m4 1h1",
	"inferno": "M11 2q2 5-4 10l-2-4q-8 12 7 14 13-1 8-13l-3 4q1-5-6-11zM12 22q-5-1 0-8 5 6 0 8Z",
	"frost": "M12 2v20M3 7l18 10M3 17 21 7M9 4l3 3 3-3M9 20l3-3 3 3M3 11l4-1-1-5m12 0-1 5 4 1M3 13l4 1-1 5m12 0-1-5 4-1",
	"sin": "M8 21v-4c-8-4-5-15 4-15s12 11 4 15v4ZM8 10l2 2H8zm8 0-2 2h2zM12 17v4",
	"party": "M3 21l4-13 9 9zM6 13l5 5M11 7q5 0 3-5m2 9q6-4 6 0M5 3l1 1m13 1 2-2",
	"flame": "M12 3l6 10-6 8-6-8z M2 9l1 8 6 4M22 9l-1 8-6 4M12 11v4",
	"heart": "M12 21 3.7 12C-2 4 8 0 12 7c4-7 14-3 8.3 5ZM6 12h4l2-3 2 6 1-3h3",
}
const TINTS := {
	"demon": Color("832434"),
	"god": Color("986218"),
	"sword": Color("305673"),
	"music": Color("6c3f87"),
	"science": Color("246570"),
	"divine": Color("38704a"),
	"alchemy": Color("38704a"),
	"inferno": Color("a03c20"),
	"frost": Color("256a94"),
	"sin": Color("5d3545"),
	"party": Color("8c4b27"),
	"flame": Color("b1361e"),
	"heart": Color("984762"),
}
static var _icons := {}


static func icon(parent: Control, key: String, rect: Rect2, tint := Color("ffdc99")) -> TextureRect:
	if not _icons.has(key):
		var img := Image.new()
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 24 24"><path fill="none" stroke="white" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" d="%s"/></svg>'
		if img.load_svg_from_string(svg % PATHS[key]) != OK:
			return null
		_icons[key] = ImageTexture.create_from_image(img)
	var ico := TextureRect.new()
	ico.texture = _icons[key]
	ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ico.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ico.position = rect.position
	ico.size = rect.size
	ico.modulate = tint
	parent.add_child(ico)
	return ico


static func reveal(node: Control, speed: float, offset := Vector2(0, 32), delay := 0.0) -> void:
	if speed <= 0.001:
		return
	var reduced := SET.reduced()
	var tw := node.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	node.modulate.a = 0
	tw.tween_property(node, "modulate:a", 1.0, (0.09 if reduced else 0.19) * speed).set_delay(0 if reduced else delay * speed)
	if not reduced and offset != Vector2.ZERO:
		var dest := node.position
		node.position += offset
		tw.tween_property(node, "position", dest, 0.28 * speed).set_delay(delay * speed)


static func pulse(node: Control, speed: float) -> void:
	if speed <= 0.001 or SET.reduced():
		return
	node.pivot_offset = node.size * 0.5
	var tw := node.create_tween()
	tw.tween_property(node, "scale", Vector2.ONE * 1.045, 0.09 * speed)
	tw.tween_property(node, "scale", Vector2.ONE, 0.14 * speed).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


# Touch is emulated as mouse by the project. Use fixed parent coordinates so
# dragging a moving card never feeds its own translation back into the delta.
static func swipe(handle: Control, targets: Array, done: Callable, vertical := false) -> void:
	handle.mouse_filter = Control.MOUSE_FILTER_STOP
	var state := {"down": false, "origin": Vector2.ZERO, "positions": [], "at": 0}
	handle.gui_input.connect(func(event: InputEvent):
		if not (event is InputEventMouseMotion or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
			return
		var current: Vector2 = handle.get_global_transform() * event.position
		var parent: Control = targets[0].get_parent()
		var local := parent.get_global_transform().affine_inverse() * current
		if event is InputEventMouseButton and event.pressed:
			state.down = true
			state.origin = local
			state.at = Time.get_ticks_msec()
			state.positions.clear()
			for node in targets:
				var back: Tween = node.get_meta("swipe_return", null)
				if back and back.is_valid():
					back.custom_step(1.0)
				state.positions.append(node.position)
			return
		if not state.down:
			return
		var delta: Vector2 = local - state.origin
		var drag := Vector2(0, maxf(0, delta.y) * 0.78) if vertical else Vector2(delta.x, 0)
		if event is InputEventMouseMotion:
			if not SET.reduced():
				for i in targets.size():
					targets[i].position = state.positions[i] + drag
				if not vertical:
					handle.rotation = clampf(delta.x * 0.0007, -0.22, 0.22)
			return
		state.down = false
		var fast := Time.get_ticks_msec() - int(state.at) < 240
		var accept := delta.y > 132 and delta.y > absf(delta.x) if vertical else absf(delta.x) > maxf(absf(delta.y), 53.0 if fast else handle.size.x * 0.25)
		for i in targets.size():
			var target: Control = targets[i]
			if accept or SET.reduced():
				target.position = state.positions[i]
				if not vertical:
					target.rotation = 0
			else:
				var tw := target.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				target.set_meta("swipe_return", tw)
				tw.tween_property(target, "position", state.positions[i], 0.19 * SET.anim_scale())
				if not vertical:
					tw.tween_property(target, "rotation", 0.0, 0.19 * SET.anim_scale())
		if accept and not event.canceled:
			if vertical:
				done.call()
			else:
				done.call(-signi(roundi(delta.x)))
	)
