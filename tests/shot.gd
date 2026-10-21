extends SceneTree
## Screenshot automatici dell'interfaccia (serve un display: xvfb-run).
## xvfb-run godot --path . -s res://tests/shot.gd -- <modo>

var main
var n := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir() + "/shots")
	main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func shot(name: String) -> void:
	for i in 6:
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	n += 1
	img.save_png(OS.get_user_data_dir() + "/shots/%02d_%s.png" % [n, name])
	print("shot ", name)


func wait(f := 10) -> void:
	for i in range(f):
		await process_frame


func gv():
	return main.current


func auto_answer() -> void:
	var g = gv()
	var req: Dictionary = g.pending
	if req.is_empty():
		return
	var ai := TDAI.new(1, 5)
	var r = ai.decide(g.engine, int(req["seat"]), req)
	g._provide(r)


func _run() -> void:
	var mode: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "game"
	await wait(5)
	await shot("menu")
	if mode == "menu":
		quit()
		return
	if mode == "rules":
		main.show_rules()
		await wait(5)
		await shot("regole")
		quit()
		return
	main.start_game({"seats": [
		{"color": 0, "ai": false, "name": "Stefano", "level": 1},
		{"color": 1, "ai": true, "name": "Verde", "level": 1},
		{"color": 2, "ai": true, "name": "Blu", "level": 1}], "seed": 4242, "mode": "dominio", "diff": 1, "ai_delay": 0.0})
	await wait(30)
	await shot("start")
	var shots := {"turn": false, "move": false, "opt": false, "offer": false, "endera": false}
	var guard := 0
	while guard < 4000:
		guard += 1
		await wait(2)
		var g = gv()
		if g == null or g.engine == null:
			break
		if g.engine.game_over:
			await wait(20)
			await shot("fine")
			break
		var req: Dictionary = g.pending
		if req.is_empty():
			continue
		var t: String = req["type"]
		if shots.has(t) and not shots[t]:
			shots[t] = true
			await wait(10)
			await shot(t)
			if t == "move":
				# seleziona un gruppo e mostra le destinazioni
				for c in g.engine.cells:
					var a: Array = g.engine.cells[c]["nat"][int(req["seat"])]
					if a[0] > 0:
						g._on_cell_click(c)
						break
				await wait(10)
				await shot("move_sel")
		if g.engine.phase == "endera" and not shots["endera"]:
			shots["endera"] = true
			await shot("endera")
		auto_answer()
	quit()
