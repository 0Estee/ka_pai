## Tall-screen and resize regression tests. Pass --out to capture device-sized images.
extends "res://tests/ui_shots.gd"

var failures := 0
var suffix := ""
var screens := [Vector2i(1080, 2412), Vector2i(720, 1280), Vector2i(720, 1600),
	Vector2i(1170, 2532), Vector2i(768, 1024), Vector2i(720, 1700)]


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(suffix + " " + reason)


func _resize(device: Vector2i) -> void:
	suffix = str(device.x) + "x" + str(device.y)
	vp.size = device
	await process_frame
	await process_frame


func _capture(label: String, page: Control) -> void:
	var bounds := Rect2(Vector2.ZERO, Vector2(vp.size))
	_check(page.size.is_equal_approx(bounds.size), label + " stale viewport")
	var bg := page.get_child(0) as TextureRect
	_check(bg != null and bg.get_global_rect().grow(1).encloses(bounds), label + " background")
	if DisplayServer.get_name() != "headless" and vp.size in [screens[0], screens[1], screens[4]]:
		_check(await _shot(label + "-" + suffix, 2), "capture failed")


func _tap(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		vp.push_input(event, true)
		await process_frame


func _run() -> void:
	vp = SubViewport.new()
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	await _resize(screens[1])
	var home := KPHome.new()
	home.anim = 0
	vp.add_child(home)
	for device in screens:
		await _resize(device)
		var bounds := Rect2(Vector2.ZERO, Vector2(device))
		var backdrop := home.get_child(0) as TextureRect
		_check(backdrop.get_global_rect().grow(1).encloses(bounds), "full-screen backdrop")
		var cover := home._cover_image.get_global_rect()
		var lower := home._cover.get_child(1) as TextureRect
		var garden := lower.get_global_rect()
		_check(is_equal_approx(garden.size.aspect(), lower.texture.get_size().aspect()) and garden.end.distance_to(cover.end) < 1, "garden aspect and alignment")
		_check(is_equal_approx(cover.size.aspect(), home._cover_image.texture.get_size().aspect()), "cover aspect")
		_check(cover.position.y <= 1 and cover.end.y >= device.y - 1, "cover height")
		_check(cover.position.x >= -1 and cover.end.x <= device.x + 1, "title clipping")
		_check(home._wings[0].get_global_rect().position.x <= 1 and home._wings[1].get_global_rect().end.x >= device.x - 1, "cover width")
		_check(bounds.encloses(home._account_btn.get_global_rect()), "account")
		_check(bounds.encloses(home._library_btn.get_global_rect()), "library")
		if device == screens[4]:
			home.anim = 1
			home._open_book()
			home._opening.pause()
			await _capture("intro", home)
			home._finish_intro()
			home.anim = 0
			await create_timer(0.22).timeout
		await _capture("home", home)
		await _tap(home._notice_btn)
		_check(home._announcement.visible, "open notice")
		await _tap(_home_find(home, "level", "setup"))
		_check(home._announcement.visible and home._level == "root", "notice click-through")
		_check(home._announcement.get_global_rect().grow(1).encloses(bounds), "notice modal")
		var notice := home._announcement.get_child(0) as Control
		_check(notice.get_global_rect().get_center().distance_to(bounds.get_center()) < 1, "notice center")
		await _capture("notice", home)
		await _tap(notice.get_child(-1))
		_check(not home._announcement.visible, "notice close")
		if Time.get_ticks_msec() < home._input_block_until:
			await _tap(home._library_btn)
			_check(not home._library.visible, "return click-through")
			await create_timer(0.32).timeout
		await _tap(home._library_btn)
		_check(home._library.visible, "library tap")
		await _capture("detail", home)
		home._library.hide()
		for level in ["more", "setup"]:
			await _tap(_home_find(home, "level", level))
			_check(home._level == level and not home._items_root.get_children().any(func(n): return n.get_script() == preload("res://scripts/ui/kp_orb.gd")), level)
			for item in home._items:
				_check(bounds.encloses(item.get_global_rect()), item.title)
				_check(not item.get_global_rect().intersects(home._back_btn.get_global_rect()), "back overlaps " + item.title)
			await _capture(level, home)
			await _tap(home._back_btn)
			_check(home._level == "root", "return from " + level)
	home.queue_free()
	await process_frame

	for pair in [["settings", PAGE_SET.new()], ["login", PAGE_LOGIN.new()], ["online", PAGE_ONLINE.new()]]:
		var page = pair[1]
		page.anim = 0
		vp.add_child(page)
		await process_frame
		await process_frame
		for device in screens:
			await _resize(device)
			var bounds := Rect2(Vector2.ZERO, Vector2(device))
			_check(bounds.encloses(page._back.get_global_rect()), "return")
			_check(bounds.encloses(page._sheet.get_global_rect()), "sheet")
			await _capture(pair[0], page)
			if pair[0] == "online":
				page._srv_edit.get_parent().show()
				for field in [page._code_edit, page._srv_edit]:
					var covered: float = device.y * 0.46
					page._avoid_keyboard(field, covered)
					var pos: Vector2 = page._frame.position
					page._avoid_keyboard(field, covered)
					_check(field.get_global_rect().end.y < device.y - covered and pos.is_equal_approx(page._frame.position), "keyboard overlaps online field or drifts")
					page._avoid_keyboard(null, 0)
				page._srv_edit.get_parent().hide()
			if pair[0] == "login" and is_instance_valid(page._srv):
				_check(page._user.placeholder_text.contains("用户名") and not page._user.placeholder_text.contains("手机"), "username prompt")
				var covered: float = device.y * 0.46
				page._avoid_keyboard(page._srv, covered)
				_check(page._srv.get_global_rect().end.y < device.y - covered, "keyboard overlaps server")
				page._avoid_keyboard(null, 0)
				_check(page._pass.secret, "password masking")
		page.queue_free()
		await process_frame

	await _open_battle()
	for device in screens:
		await _resize(device)
		_check(absf(battle._frame.get_global_rect().end.y - device.y) < 1, "battle height")
		await _capture("battle", battle)
	battle.queue_free()
	await process_frame
	print("[mobile] screens=", screens.size(), " problems=", failures)
	quit(0 if failures == 0 else 1)
