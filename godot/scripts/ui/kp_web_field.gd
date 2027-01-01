## Web 上让浏览器直接接收点击和输入法事件，LineEdit 仍保存表单值。
extends Node

var _edit: LineEdit
var _field: JavaScriptObject
var _changed: JavaScriptObject
var _bounds := Rect2()


static func attach(edit: LineEdit, kind: String, label: String) -> void:
	if not OS.has_feature("web"):
		return
	var bridge := JavaScriptBridge.get_interface("KPFields")
	if bridge == null:
		return
	var binding := new()
	binding._edit = edit
	binding._changed = JavaScriptBridge.create_callback(binding._on_changed)
	binding._field = bridge.createField(kind, label, edit.text, edit.placeholder_text, edit.max_length, binding._changed)
	edit.focus_mode = Control.FOCUS_NONE
	edit.add_child(binding)


func _on_changed(args: Array) -> void:
	_edit.text = str(args[0])


func _process(_delta: float) -> void:
	var bounds := Rect2()
	if _edit.is_visible_in_tree():
		var view := _edit.get_viewport_rect().size
		var rect := _edit.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, _edit.size)
		bounds = Rect2(rect.position / view, rect.size / view)
	if bounds != _bounds:
		_bounds = bounds
		_field.place(bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y)


func _exit_tree() -> void:
	_field.dispose()
	_field = null
	_changed = null
