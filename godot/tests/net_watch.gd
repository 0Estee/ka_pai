extends SceneTree

const KPRoom := preload("res://scripts/ui/kp_room.gd")
const KPNet := preload("res://scripts/ui/kp_net.gd")
const KPOnlinePage := preload("res://scripts/ui/kp_online_page.gd")


func _initialize() -> void:
	await process_frame
	var room := KPRoom.new()
	root.add_child(room)
	room.setup("watch", "ABC123", "观战者", "https://example.invalid")
	assert(room.url("/api/poll").contains("who=watch"), "观战请求必须使用只读身份")
	assert(room.url("/api/poll").contains("wid="), "每个观战者必须有独立心跳 id")
	var net := KPNet.new()
	root.add_child(net)
	net.is_watcher = true
	net.running = true
	net._send({"t": "act", "a": {"k": "p"}})
	assert(net._out.is_empty(), "观战身份不能向房间发送操作")
	var page := KPOnlinePage.new()
	page.watch_mode = true
	page.title_text = "观 战"
	root.add_child(page)
	page.size = Vector2(720, 1280)
	page._fit()
	await process_frame
	assert(page._code_edit != null and page._status_label != null, "观战页面应提供房号输入和连接状态")
	room.queue_free()
	net.queue_free()
	page.queue_free()
	await process_frame
	print("net_watch: PASS")
	quit(0)
