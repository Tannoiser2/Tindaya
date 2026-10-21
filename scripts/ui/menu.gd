extends Control
## Menu principale: il monte Tindaya sullo sfondo, Acoran e Moneiba ai lati, le quattro tribù
## (Umano / IA / Assente), la modalità (Alleanza o Dominio), la difficoltà e le opzioni.

const MODES := ["Umano", "IA", "Assente"]
const D = preload("res://scripts/data/td_data.gd")

var main
var seat_mode := [0, 1, 1, 2]      # 0 umano, 1 IA, 2 assente
var tiles := {}
var level := 1
var speed := 1
var mode := 1                      # 0 alleanza, 1 dominio
var diff := 1
var dote := false
var msg: Label


func _ready() -> void:
	size = Vector2(1920, 1080)
	if main.menu_state.has("seat_mode"):
		seat_mode = main.menu_state["seat_mode"].duplicate()
		level = main.menu_state["level"]
		speed = main.menu_state["speed"]
		mode = main.menu_state.get("mode", 1)
		diff = main.menu_state.get("diff", 1)
		dote = main.menu_state.get("dote", false)
	var bg := TextureRect.new()
	bg.texture = UI.tex("res://assets/img/menu_bg.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.size = Vector2(1920, 1080)
	bg.modulate = Color(0.75, 0.68, 0.62)
	add_child(bg)
	var shade := TextureRect.new()
	var grad := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.03, 0.06, 0.07, 0.15))
	g.set_color(1, Color(0.03, 0.05, 0.06, 0.96))
	grad.gradient = g
	grad.fill_from = Vector2(0, 0.05)
	grad.fill_to = Vector2(0, 0.62)
	shade.texture = grad
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.size = Vector2(1920, 1080)
	add_child(shade)
	# gli dèi ai lati del titolo
	for side in [["acoran", 70.0], ["moneiba", 1610.0]]:
		var god := TextureRect.new()
		god.texture = UI.tex("res://assets/img/%s.jpg" % side[0])
		god.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		god.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		god.position = Vector2(side[1], 22)
		god.size = Vector2(220, 262)
		god.modulate = Color(1, 1, 1, 0.92)
		add_child(god)
		var fr := Panel.new()
		fr.position = god.position - Vector2(4, 4)
		fr.size = god.size + Vector2(8, 8)
		fr.add_theme_stylebox_override("panel", UI.panel_style(Color(0, 0, 0, 0), UI.ACORAN if side[0] == "acoran" else UI.MONEIBA, 3, 10))
		fr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(fr)

	var logo := UI.title("Tindaya", 170, Color("#f6e7c4"))
	logo.add_theme_constant_override("outline_size", 16)
	logo.add_theme_color_override("font_outline_color", Color(0.12, 0.05, 0.02, 0.95))
	logo.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	logo.add_theme_constant_override("shadow_offset_x", 5)
	logo.add_theme_constant_override("shadow_offset_y", 6)
	logo.position = Vector2(0, 0)
	logo.size = Vector2(1920, 210)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(logo)
	var tag := UI.label("Isole Canarie, XV secolo · guida un clan di Imazighen, placa Acoran e Moneiba, resisti ai conquistadores", 27, Color("#f1e3c0"), UI.font_italic)
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	tag.add_theme_constant_override("outline_size", 6)
	tag.position = Vector2(0, 206)
	tag.size = Vector2(1920, 40)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(tag)

	var head := UI.title("Nuova partita", 50, UI.OCHRE)
	head.position = Vector2(62, 300)
	add_child(head)
	var sub := UI.label("Scegli chi guida ogni tribù (da 1 a 4). Tribù, mappa e carte sono sorteggiate.", 23, Color("#e2d6b8"))
	sub.position = Vector2(64, 364)
	add_child(sub)
	for i in 4:
		_make_tile(i, Vector2(62 + i * 300, 404))

	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.panel_style(Color("#0f1414dd"), Color("#6b5a46"), 1, 10))
	box.position = Vector2(62, 676)
	box.custom_minimum_size = Vector2(1180, 0)
	add_child(box)
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 8)
	box.add_child(ov)
	ov.add_child(_segmented("Modalità", ["Alleanza (cooperativa)", "Dominio (competitiva)"], mode, func(k): mode = k))
	ov.add_child(_segmented("Difficoltà", ["Bassa", "Media", "Alta"], diff, func(k): diff = k))
	ov.add_child(_segmented("Livello IA", ["Facile", "Normale", "Difficile"], level, func(k): level = k))
	ov.add_child(_segmented("Velocità IA", ["Lenta", "Normale", "Veloce", "Istantanea"], speed, func(k): speed = k))
	ov.add_child(_segmented("La dote", ["No", "Sì (adottare paesani)"], 1 if dote else 0, func(k): dote = k == 1))

	var help := PanelContainer.new()
	help.add_theme_stylebox_override("panel", UI.panel_style(Color("#0f1414dd"), Color("#6b5a46"), 1, 10))
	help.position = Vector2(1262, 404)
	help.custom_minimum_size = Vector2(596, 0)
	add_child(help)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 6)
	help.add_child(hv)
	hv.add_child(UI.heading("Le due modalità", 26))
	var t1 := UI.wrap(UI.label("Alleanza (1-4 giocatori): tutti vincono o tutti perdono. Bisogna sopravvivere alle tre ere, mantenere il controllo dell'arcipelago e completare la missione.", 20, UI.TEXT), 570)
	hv.add_child(t1)
	var t2 := UI.wrap(UI.label("Dominio (2-4): bisogna comunque collaborare contro i conquistadores, ma vince chi accumula più punti solidarietà. Obiettivi comuni e segreti.", 20, UI.TEXT), 570)
	hv.add_child(t2)
	var t3 := UI.wrap(UI.label("La difficoltà sceglie le carte evento, i lati delle basi (vulcani attivi), i requisiti della missione e la capienza dei depositi di materie prime.", 20, UI.MUTED), 570)
	hv.add_child(t3)

	msg = UI.label("", 25, UI.TERRA_L, UI.font_head)
	msg.position = Vector2(62, 1004)
	add_child(msg)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 18)
	btns.position = Vector2(1262, 760)
	add_child(btns)
	var b_start := _big_button("Inizia partita", 380, true)
	b_start.pressed.connect(_on_start)
	btns.add_child(b_start)
	var b_rules := _big_button("Regole", 200)
	b_rules.pressed.connect(func():
		_store()
		main.show_rules())
	btns.add_child(b_rules)
	var b_online := _big_button("Gioca online", 380)
	b_online.position = Vector2(1262, 862)
	b_online.pressed.connect(_online_panel)
	add_child(b_online)
	if not OS.has_feature("web"):
		var b_quit := _big_button("Esci", 200)
		b_quit.position = Vector2(1660, 862)
		b_quit.pressed.connect(func(): get_tree().quit())
		add_child(b_quit)

	if not main.lobby.is_empty():
		_online_panel.call_deferred()

	var credits := UI.label("Adattamento digitale non ufficiale per uso personale · Tindaya di Lolo González · illustrazioni di Javier G. «Inkgolem» · © Red Mojo Games / Cranio Creations · F11 schermo intero", 17, Color("#8f8a7c"))
	credits.position = Vector2(62, 1046)
	add_child(credits)
	_refresh_tiles()


func _store() -> void:
	main.menu_state = {"seat_mode": seat_mode.duplicate(), "level": level, "speed": speed, "mode": mode, "diff": diff, "dote": dote}


func _make_tile(i: int, pos: Vector2) -> void:
	var root := Control.new()
	root.position = pos
	root.size = Vector2(280, 250)
	add_child(root)
	var frame := Panel.new()
	frame.size = root.size
	root.add_child(frame)
	var mp := UI.icon_rect(UI.meeple_tex("nob", i), Vector2(110, 120))
	mp.position = Vector2(30, 14)
	mp.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(mp)
	var pp := UI.icon_rect(UI.meeple_tex("paes", i), Vector2(80, 96))
	pp.position = Vector2(150, 38)
	root.add_child(pp)
	var nm := UI.title(D.COLORS[i], 46, UI.pcol(i).lightened(0.15))
	nm.position = Vector2(0, 130)
	nm.size = Vector2(280, 56)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(nm)
	var bar := HBoxContainer.new()
	bar.position = Vector2(8, 190)
	bar.size = Vector2(264, 52)
	bar.add_theme_constant_override("separation", 4)
	root.add_child(bar)
	var buttons := []
	for k in range(3):
		var b := Button.new()
		b.text = MODES[k]
		b.custom_minimum_size = Vector2(85, 50)
		b.add_theme_font_size_override("font_size", 20)
		b.pressed.connect(func():
			seat_mode[i] = k
			msg.text = ""
			_refresh_tiles())
		bar.add_child(b)
		buttons.append(b)
	tiles[i] = {"frame": frame, "mp": mp, "pp": pp, "buttons": buttons, "color": UI.pcol(i)}
	mp.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			seat_mode[i] = (seat_mode[i] + 1) % 3
			_refresh_tiles())


func _refresh_tiles() -> void:
	for i in range(4):
		var t: Dictionary = tiles[i]
		var m: int = seat_mode[i]
		var active := m != 2
		t["mp"].modulate = Color.WHITE if active else Color(0.3, 0.3, 0.3)
		t["pp"].modulate = Color.WHITE if active else Color(0.3, 0.3, 0.3)
		t["frame"].add_theme_stylebox_override("panel", UI.panel_style(Color("#0f1414e6"), t["color"] if active else Color("#3a3530"), 3 if active else 1, 10))
		for k in range(3):
			UI.chip(t["buttons"][k], k == m)


func _segmented(label_text: String, items: Array, cur: int, cb: Callable) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	var l := UI.label(label_text, 24, Color.WHITE, UI.font_head)
	l.custom_minimum_size = Vector2(180, 0)
	hb.add_child(l)
	var btns := []
	for k in range(items.size()):
		var b := Button.new()
		b.text = items[k]
		b.custom_minimum_size = Vector2(320 if items.size() == 2 else (230 if items.size() <= 3 else 182), 46)
		b.add_theme_font_size_override("font_size", 20)
		hb.add_child(b)
		btns.append(b)
	var paint := func(sel: int):
		for k in range(btns.size()):
			UI.chip(btns[k], k == sel)
	for k in range(btns.size()):
		btns[k].pressed.connect(func():
			cb.call(k)
			paint.call(k))
	paint.call(cur)
	return hb


func _big_button(text: String, w: float, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 82)
	b.add_theme_font_override("font", UI.font_title)
	b.add_theme_font_size_override("font_size", 48)
	if primary:
		UI.primary(b)
	return b


## Configurazione scelta nel menu (anche quella che, online, viaggia agli altri).
func _config() -> Dictionary:
	var seats := []
	for i in 4:
		var m: int = seat_mode[i]
		if m == 2:
			continue
		seats.append({"color": i, "ai": m == 1, "name": D.COLORS[i], "level": level})
	var speeds := [1.1, 0.6, 0.2, 0.0]
	return {"seats": seats, "ai_level": level, "ai_delay": speeds[speed], "mode": "alleanza" if mode == 0 or seats.size() == 1 else "dominio", "diff": diff, "dote": dote}


func _on_start() -> void:
	var cfg := _config()
	if cfg["seats"].size() < 1:
		msg.text = "Serve almeno una tribù in gioco."
		return
	var any_h := false
	for s in cfg["seats"]:
		if not s["ai"]:
			any_h = true
	if not any_h:
		msg.text = "Metti almeno una tribù su Umano (oppure guarda l'IA: una tribù umana può sempre lasciar fare)."
		return
	_store()
	main.start_game(cfg)


# =================================================================== online

var on_panel: Control
var on_name: LineEdit
var on_code: LineEdit
var on_lbl: Label
var on_start: Button


func _online_panel() -> void:
	if is_instance_valid(on_panel):
		on_panel.queue_free()
	on_panel = Control.new()
	on_panel.size = Vector2(1920, 1080)
	on_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(on_panel)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.75)
	shade.size = on_panel.size
	on_panel.add_child(shade)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.panel_style(Color("#1a1612f4"), UI.OCHRE, 2, 8))
	box.position = Vector2(560, 130)
	box.custom_minimum_size = Vector2(800, 0)
	on_panel.add_child(box)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	box.add_child(vb)
	vb.add_child(UI.title("Gioca online", 64))
	var info := UI.label("Chi crea la stanza sceglie prima nel menu le tribù e le opzioni: i colori su UMANO diventano i posti per gli amici (il primo è il suo). Gli amici entrano con il codice. I posti rimasti liberi li gioca l'IA.", 22, Color("#cccccc"))
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(760, 0)
	vb.add_child(info)
	var ses: Dictionary = main.get_net().load_session()
	on_name = _line("Il tuo nome", 20)
	on_name.text = str(ses.get("name", ""))
	vb.add_child(on_name)
	var b_create := Button.new()
	b_create.text = "Crea una stanza"
	b_create.custom_minimum_size = Vector2(0, 60)
	b_create.add_theme_font_size_override("font_size", 28)
	b_create.pressed.connect(_online_create)
	vb.add_child(b_create)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	on_code = _line("Codice", 4)
	on_code.custom_minimum_size.x = 220
	on_code.text_changed.connect(func(t):
		on_code.text = t.to_upper()
		on_code.caret_column = t.length())
	row.add_child(on_code)
	var b_join := Button.new()
	b_join.text = "Entra"
	b_join.custom_minimum_size = Vector2(200, 60)
	b_join.add_theme_font_size_override("font_size", 28)
	b_join.pressed.connect(_online_join)
	row.add_child(b_join)
	vb.add_child(row)
	on_lbl = UI.label("", 24, Color.WHITE)
	on_lbl.custom_minimum_size = Vector2(760, 120)
	on_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(on_lbl)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	on_start = _big_button("Inizia online", 420, true)
	on_start.pressed.connect(_online_start)
	on_start.visible = main.lobby.get("role", "") == "host"
	row2.add_child(on_start)
	var b_close := _big_button("Indietro", 300)
	b_close.pressed.connect(func():
		on_panel.queue_free())
	row2.add_child(b_close)
	vb.add_child(row2)
	if not main.lobby.is_empty():
		on_code.text = main.lobby["code"]
		on_lbl.text = "Stanza %s…" % main.lobby["code"]
	elif str(ses.get("room", "")) != "":
		on_code.text = str(ses["room"])
		on_lbl.text = "Eri nella stanza %s: premi Entra per rientrare." % ses["room"]


func _line(ph: String, maxlen: int) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = ph
	le.max_length = maxlen
	le.custom_minimum_size = Vector2(0, 60)
	le.add_theme_font_size_override("font_size", 28)
	return le


func _say(t: String) -> void:
	if is_instance_valid(on_lbl):
		on_lbl.text = t


func _seat_list() -> Array:
	return _config()["seats"]


func _seats_text(room: Dictionary) -> String:
	var seats := Net._as_dict(room.get("seats", {}))
	var list := _seat_list()
	var parts := []
	for idx in room.get("open", []):
		var k := str(int(idx))
		var who := str(seats[k].get("name", "?")) if seats.has(k) and seats[k] is Dictionary else "libero"
		var cname: String = list[int(idx)]["name"] if int(idx) < list.size() else "posto %d" % (int(idx) + 1)
		parts.append("%s: %s" % [cname, who])
	return ", ".join(parts)


func _online_create() -> void:
	var nm := on_name.text.strip_edges()
	if nm == "":
		_say("Scrivi il tuo nome.")
		return
	var seats := []
	var list := _seat_list()
	for i in list.size():
		if not list[i]["ai"]:
			seats.append(i)
	if list.size() < 2 or seats.size() < 2:
		_say("Metti su Umano almeno due colori: il primo è il tuo, gli altri sono i posti per gli amici.")
		return
	_store()
	_say("Creo la stanza…")
	var net: Net = main.get_net()
	var code := await net.create_room(nm, seats)
	if code == "":
		_say("Non riesco a creare la stanza.\n%s" % net.last_error)
		return
	main.lobby = {"role": "host", "code": code, "seat": seats[0]}
	net.remember_room(code, seats[0])
	net._save({"name": nm})
	if is_instance_valid(on_code):
		on_code.text = code
	if is_instance_valid(on_start):
		on_start.visible = true
	_lobby_poll(code)


func _online_join() -> void:
	var code := on_code.text.strip_edges().to_upper()
	var nm := on_name.text.strip_edges()
	if nm == "" or code.length() != 4:
		_say("Scrivi il tuo nome e il codice di 4 lettere.")
		return
	_say("Entro nella stanza %s…" % code)
	var net: Net = main.get_net()
	var seat := await net.join_room(code, nm)
	if seat == -2:
		_say("Stanza %s non trovata, oppure la partita è già iniziata.%s" % [code, ("\n" + net.last_error) if net.last_error != "" else ""])
		return
	if seat == -1:
		_say("Nella stanza %s non ci sono posti liberi." % code)
		return
	var room: Dictionary = net.last_room
	main.lobby = {"role": "host" if room.get("host", "") == net.uid else "guest", "code": code, "seat": seat}
	net.remember_room(code, seat)
	net._save({"name": nm})
	if room.get("status", "") in ["playing", "over"] and room.has("game"):
		_say("Rientro nella partita della stanza %s…" % code)
		_begin(room["game"], true)
		return
	if is_instance_valid(on_start):
		on_start.visible = main.lobby["role"] == "host"
	_lobby_poll(code)


func _lobby_poll(code: String) -> void:
	var net: Net = main.get_net()
	while is_inside_tree() and main.lobby.get("code", "") == code:
		var room := await net.room(code)
		if not is_inside_tree() or main.lobby.get("code", "") != code:
			return
		if room.is_empty():
			_say("La stanza %s non esiste più." % code)
			main.lobby = {}
			return
		if main.lobby["role"] == "host":
			_say("Stanza [ %s ]: dai il codice ai tuoi amici.\nPosti: %s.\nQuando ci siete tutti premi Inizia online: i posti liberi li gioca l'IA." % [code, _seats_text(room)])
		else:
			if room.get("status", "") == "playing" and room.has("game"):
				_begin(room["game"], false)
				return
			_say("Sei nella stanza [ %s ] (posto %d).\nPosti: %s.\nAspetta che chi l'ha creata avvii la partita." % [code, int(main.lobby["seat"]) + 1, _seats_text(room)])
		await get_tree().create_timer(2.0).timeout


## Chi ha creato la stanza avvia: colori, opzioni e seme valgono per tutti.
func _online_start() -> void:
	var code: String = main.lobby["code"]
	var net: Net = main.get_net()
	var room := await net.room(code)
	if room.is_empty():
		_say("La stanza %s non esiste più." % code)
		main.lobby = {}
		return
	var seats_db := Net._as_dict(room.get("seats", {}))
	var cfg := _config()
	var my_seat := int(main.lobby["seat"])
	if my_seat >= cfg["seats"].size() or not seats_db.has(str(my_seat)) or cfg["seats"][my_seat]["ai"]:
		_say("Hai cambiato i colori dopo aver creato la stanza: creane una nuova.")
		return
	for i in cfg["seats"].size():
		var k := str(i)
		if seats_db.has(k) and seats_db[k] is Dictionary and not cfg["seats"][i]["ai"]:
			cfg["seats"][i]["name"] = "%s" % str(seats_db[k].get("name", cfg["seats"][i]["name"]))
		else:
			cfg["seats"][i]["ai"] = true
	cfg["seed"] = 1 + randi() % 2000000000
	var g := {"cfg": var_to_str(cfg)}
	if not await net.start_room(code, g):
		_say("Non riesco ad avviare la partita (%s)." % net.last_error)
		return
	_begin(g, false)


## Avvio (o rientro) della partita online.
func _begin(g: Dictionary, rejoin: bool) -> void:
	var net: Net = main.get_net()
	var lob: Dictionary = main.lobby
	var backlog: Array = []
	if rejoin:
		backlog = await net.get_acts(lob["code"])
		net.set_away(lob["code"], int(lob["seat"]), false)
	var cfg = str_to_var(str(g.get("cfg", "")))
	if not (cfg is Dictionary):
		_say("Configurazione della partita non valida.")
		return
	var ses := OnlineSession.new()
	ses.setup(net, lob["code"], int(lob["seat"]), lob["role"], backlog)
	cfg["online"] = ses
	main.lobby = {}
	main.start_game(cfg)
