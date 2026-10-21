extends SceneTree
## Partite IA contro IA senza grafica:
## godot --headless --path . -s res://tests/sim.gd -- <partite> <giocatori> <modo> <difficoltà>

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 5
	var np := int(args[1]) if args.size() > 1 else 3
	var mode: String = args[2] if args.size() > 2 else "dominio"
	var diff := int(args[3]) if args.size() > 3 else 1
	var wins := 0
	var losses := 0
	for g in games:
		var e := TDEngine.new()
		e.headless = true
		root.add_child(e)
		var seats := []
		for i in np:
			seats.append({"color": i, "ai": true, "name": "IA%d" % (i + 1), "level": 1})
		e.setup({"seats": seats, "seed": 1000 + g, "mode": mode, "diff": diff})
		for i in np:
			e.ais[i] = TDAI.new(1, 77 + g * 10 + i)
		var t0 := Time.get_ticks_msec()
		await e.run()
		var r: Dictionary = e.result
		var line := "partita %d: era %d, " % [g, e.era]
		if r.get("lose", false) or r.is_empty():
			losses += 1
			line += "SCONFITTA " + str(r.get("why", "(finita senza esito)"))
		else:
			wins += 1
			if r.has("scores"):
				line += "punti %s vince %s" % [str(r["scores"]["total"]), str(r["scores"]["winner"])]
			else:
				line += "vittoria cooperativa"
		line += " | ira A%d M%d conq %d/%d nativi %s inv %s (%d ms)" % [e.ira["A"], e.ira["M"], e.conq_on_map(), e.archipelago_max(), str(range(np).map(func(x): return e.natives_alive(x))), str(range(np).map(func(x): return e.inv_count(x))), Time.get_ticks_msec() - t0]
		print(line)
		if OS.get_environment("TD_LOG") != "" and (OS.get_environment("TD_ONLY") == "" or int(OS.get_environment("TD_ONLY")) == g):
			for l in e.log_lines:
				print("   ", l)
		e.queue_free()
		await process_frame
	print("vittorie %d, sconfitte %d" % [wins, losses])
	quit()
