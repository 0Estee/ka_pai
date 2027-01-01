extends SceneTree

const Session := preload("res://scripts/ui/kp_session.gd")
const Net := preload("res://scripts/ui/kp_net.gd")
var errors := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, msg: String) -> void:
	if not ok:
		push_error(msg)
		errors += 1

func _run() -> void:
	var deck := []
	for i in 60:
		deck.append("U452")
	var s := Session.new()
	s.replay_mode = true
	await s.start({"seed":802,"pace":0.0,"deck":deck})
	s.replay_mode = false
	for step in 4:
		if s.game.state.phase.begins_with("SPELL"):
			break
		await s.end_phase()
	var iid = s.my_hand()[0].iid
	var options := {"spellChoices":[1,1]}
	var request = await s.game.preview_spell(0,iid,options)
	check(request.is_empty(),"双线路选择后不应重复询问")
	check(await s.play_card(iid,options),"双线路锦囊提交")
	var rec = JSON.parse_string(JSON.stringify(s.make_record()))
	var replay := Session.new()
	await replay.start_replay(rec)
	check(replay.replay_done and replay.pending()==null and replay._replay_i == rec.actions.size(),"回放消费完整记录")
	check(Net.state_signature(s.game.state) == Net.state_signature(replay.game.state) and s.game.state.rng.state == replay.game.state.rng.state and s.game.state.players[0].mana == replay.game.state.players[0].mana,"选线回放完全复现")
	check(s.Report.rows(s.game.state.log,0,1) == replay.Report.rows(replay.game.state.log,0,1),"战报内容一致")
	var live := Session.new()
	live.combat_line_pause = 0.001
	await live.start({"seed":8101,"difficulty":"impossible","pace":0.001,"aiFaction":"frost","humanFaction":"demon"})
	for step in 8:
		if live.is_over():
			break
		await live.end_phase()
	check(live.ai.yield_frames and not live.busy,"分帧推演完成")
	var repeat := Session.new()
	rec = JSON.parse_string(JSON.stringify(live.make_record()))
	rec.pace = 0.0
	await repeat.start_replay(rec)
	check(Net.state_signature(live.game.state) == Net.state_signature(repeat.game.state) and live.game.state.rng.state == repeat.game.state.rng.state,"分帧推演和快速回放一致")
	print("[spell_replay] problems=",errors," turn=",live.game.state.turn)
	quit(1 if errors else 0)
