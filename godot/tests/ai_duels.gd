extends SceneTree


const KPGame := preload("res://scripts/engine/kp_game.gd")
const KPAi := preload("res://scripts/ai/kp_ai.gd")
const DATA := preload("res://scripts/ui/kp_data.gd")

const DECK_SIZE := 80
const MAX_STEPS := 900

var _lib := {}
var params := {}
var fixed_factions := false
var slow := 0


func _initialize() -> void:
	_lib = DATA.lib()
	call_deferred("_duels")


# ── 跑一局 AI 对 AI ────────────────────────────────────────────────────────
func _run_game(key0: String, key1: String, seed: int) -> Dictionary:
	var g = KPGame.create({
		"seed": seed,
		"firstPlayer": seed % 2,
		"deck": DATA.build_deck(DECK_SIZE, seed),
		"cardLib": _lib, "shuffleDeck": true,
		"factions": ["demon","frost"] if fixed_factions else [DATA.FACTIONS[seed % 13].key, DATA.FACTIONS[(seed + 5) % 13].key],
	})
	g.state["humanSide"] = -1
	g.state["autoResolveChoices"] = true
	g.state["aiSides"] = [0, 1]

	var keys: Array = [key0, key1]
	var ais: Array = []
	for s in 2:
		ais.append(KPAi.new(g, keys[s], params if keys[s] == "impossible" else {}))

	for s in 2:
		ais[s].apply_bonus_object(s, ais[s].P.bonus)
		ais[s].install_target_picker()

	await g.start_game()
	var steps := 0
	var plays := 0
	while not g.is_over() and steps < MAX_STEPS:
		steps += 1
		if g.has_pending():
			return {
				"ok": false,
				"why": "挂起未答 type=%s" % str(g.pending_request.get("type", "?")),
				"steps": steps,
			}
		var actor = g.get_actor()
		if actor == null:
			await g.advance()
			continue
		ais[int(actor)].install_target_picker()
		var then := Time.get_ticks_msec()
		var res: Dictionary = await ais[int(actor)].take_turn(int(actor))
		slow = maxi(slow, Time.get_ticks_msec() - then)
		plays += int(res.get("count", 0))
		await g.advance()

	if not g.is_over():
		return {"ok": false, "why": "打了 %d 步还没终局" % steps, "steps": steps}

	var winner = g.state.get("winner", null)
	if winner == null:
		return {"ok": false, "why": "is_over 但 winner 为空", "steps": steps}

	return {
		"ok": true,
		"steps": steps,
		"plays": plays,
		"winner": -1 if winner is String else int(winner),
		"turn": int(g.state["turn"]),
		"reason": str(g.state.get("winReason", "")),
		"hp": "%s vs %s" % [
			_trim(float(g.state["players"][0]["kingHp"])),
			_trim(float(g.state["players"][1]["kingHp"])),
		],
	}


func _trim(v: float) -> String:
	if absf(v - roundf(v)) < 0.005:
		return "%d" % int(roundf(v))
	return "%.1f" % v


# -- <first seed> <pairs> <opponent> [preset]
func _duels() -> void:
	var args := OS.get_cmdline_user_args()
	var start := int(args[0]) if args.size() else 7001
	var pairs := int(args[1]) if args.size() > 1 else 2
	var foe := args[2] if args.size() > 2 else "nightmare"
	if args.size() > 3:
		params = JSON.parse_string(args[3])
	fixed_factions = args.size() > 4 and args[4] == "fixed"
	var wins := 0
	var draws := 0
	var t := Time.get_ticks_msec()
	for seed in range(start, start + pairs):
		for seat in 2:
			slow = 0
			var keys := [foe, foe]
			keys[seat] = "impossible"
			var r := await _run_game(keys[0], keys[1], seed)
			if not r.ok:
				push_error(str(r))
				quit(1)
				return
			wins += int(r.winner == seat)
			draws += int(r.winner == -1)
			print("seed=%s seat=%s winner=%s turns=%s health=%s peak=%sms" % [seed,seat,r.winner,r.turn,r.hp,slow])
	print("DUEL vs %s: %d/%d draws=%d elapsed=%dms" % [foe,wins,2*pairs,draws,Time.get_ticks_msec()-t])
	quit()
