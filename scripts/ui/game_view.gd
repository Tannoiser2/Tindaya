extends Control
## Vista di gioco: a sinistra la tribù (plancia mestieri e plancia tribù), al centro la mappa 3D
## dell'arcipelago, a destra il monte Tindaya (carta evento, offerte, catastrofi, missione) e la cronaca.
## In basso la barra delle scelte.

const D = preload("res://scripts/data/td_data.gd")
const Board3D = preload("res://scripts/ui/board3d.gd")
const NONE := Vector2i(-999, -999)
const LW := 0.0
const PW := 440.0
const RX := 1500.0
const RW := 420.0
const TOP_H := 92.0
const BAR_Y := 870.0

var main
var config: Dictionary
var engine: TDEngine
var online = null
var humans: Array = []
var viewer := 0
var pending: Dictionary = {}

# nodi
var board: Board3D
var left_box: VBoxContainer
var left_tabs: HBoxContainer
var left_panel: Panel
var right_box: VBoxContainer
var top_lbl: Label
var top_sub: Label
var ira_box: HBoxContainer
var bar_title: Label
var bar_btns: HFlowContainer
var bar_panel: PanelContainer
var log_text: RichTextLabel
var info_lbl: RichTextLabel
var info_panel: PanelContainer
var modal: Control
var popup: Control
var toast: Control
var online_lbl: Label
var _refresh_queued := false

# esplorazione
var ex_from := NONE
var ex_nob := 0
var ex_pae := 0
var ex_dests := []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	size = Vector2(1920, 1080)
	online = config.get("online", null)
	var bg := ColorRect.new()
	bg.color = Color("#0c1d20")
	bg.size = size
	add_child(bg)

	engine = TDEngine.new()
	add_child(engine)
	engine.setup(config)
	engine.ai_delay = config.get("ai_delay", 0.6)
	for s in engine.n:
		engine.ais[s] = TDAI.new(int(engine.players[s]["level"]), int(config.get("seed", 0)) * 7 + s + 1)
	if online != null:
		humans = [online.seat]
		online.view = self
		add_child(online)
		engine.online = online
		if online.role != "host":
			online.heartbeat_loop()
	else:
		for s in engine.n:
			if not engine.players[s]["ai"]:
				humans.append(s)
	viewer = humans[0] if humans.size() > 0 else 0

	board = Board3D.new()
	board.position = Vector2(LW, TOP_H)
	board.size = Vector2(RX - LW, BAR_Y - TOP_H)
	add_child(board)
	board.setup(engine)
	board.cell_clicked.connect(_on_cell_click)
	board.cell_hovered.connect(_on_cell_hover)

	board.viewer = viewer
	board.online_seat = online.seat if online != null else -1
	board.local_humans = humans
	_build_top()
	_build_left()
	left_panel.visible = false
	_build_right()
	_build_bar()
	_build_info()
	modal = Control.new()
	modal.size = size
	modal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(modal)
	popup = Control.new()
	popup.size = size
	popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(popup)
	toast = Control.new()
	toast.size = size
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast)
	_build_online_label()

	engine.changed.connect(refresh)
	engine.log_added.connect(_on_log)
	engine.decision_requested.connect(_on_decision)
	engine.game_ended.connect(_on_game_end)
	engine.fx.connect(_on_fx)
	refresh()
	if online != null and online.catchup:
		online_status("Riprendo la partita dal punto in cui era…")
	(func(): board.view("tavolo")).call_deferred()
	engine.run.call_deferred()


func _exit_tree() -> void:
	if engine != null:
		engine.abort = true


# =================================================================== costruzione

func _panel(pos: Vector2, sz: Vector2, bg := Color("#141413f2"), border := Color("#5a4c3c")) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = sz
	p.add_theme_stylebox_override("panel", UI.panel_style(bg, border, 1, 0))
	add_child(p)
	return p


func _build_top() -> void:
	var p := _panel(Vector2(LW, 0), Vector2(RX - LW, TOP_H), Color("#101615f4"))
	var t := UI.title("Tindaya", 54, UI.SAND)
	t.position = Vector2(16, 4)
	p.add_child(t)
	top_lbl = UI.label("", 26, Color.WHITE, UI.font_head)
	top_lbl.position = Vector2(200, 10)
	p.add_child(top_lbl)
	top_sub = UI.label("", 19, UI.MUTED)
	top_sub.position = Vector2(200, 50)
	p.add_child(top_sub)
	ira_box = HBoxContainer.new()
	ira_box.add_theme_constant_override("separation", 18)
	var bx := HBoxContainer.new()
	bx.position = Vector2(690, 24)
	bx.add_theme_constant_override("separation", 4)
	p.add_child(bx)
	for v in [["Tavolo", "tavolo"], ["Mappa", "mappa"], ["Tindaya", "tindaya"], ["Terre selvagge", "selvagge"], ["La plancia", "plancia"]]:
		var key: String = v[1]
		var bv := UI.button(v[0], 0, 44, 17)
		bv.tooltip_text = "Inquadra: %s (trascina per ruotare, tasto destro per spostare, rotella per lo zoom)" % v[0].to_lower()
		bv.pressed.connect(func(): board.view(key))
		bx.add_child(bv)
	var b_2d := UI.button("Schede", 0, 44, 17)
	b_2d.tooltip_text = "Mostra o nasconde la scheda riassuntiva della tribù (2D)"
	b_2d.pressed.connect(func(): left_panel.visible = not left_panel.visible)
	bx.add_child(b_2d)
	var bx2 := HBoxContainer.new()
	bx2.position = Vector2(RX - 220, 22)
	bx2.add_theme_constant_override("separation", 6)
	p.add_child(bx2)
	bx = bx2
	var b_rules := UI.button("Regole", 96, 46, 19)
	b_rules.pressed.connect(_show_rules_popup)
	bx.add_child(b_rules)
	var b_menu := UI.button("Menu", 80, 46, 19)
	b_menu.pressed.connect(_ask_quit)
	bx.add_child(b_menu)


func _build_left() -> void:
	var p := _panel(Vector2(0, TOP_H), Vector2(PW, BAR_Y - TOP_H), Color("#16130ff0"), Color("#5a4c3c"))
	left_panel = p
	left_tabs = HBoxContainer.new()
	left_tabs.position = Vector2(8, 8)
	left_tabs.add_theme_constant_override("separation", 4)
	p.add_child(left_tabs)
	var sc := ScrollContainer.new()
	sc.position = Vector2(8, 66)
	sc.size = Vector2(PW - 16, BAR_Y - TOP_H - 74)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	left_box = VBoxContainer.new()
	left_box.custom_minimum_size = Vector2(PW - 30, 0)
	left_box.add_theme_constant_override("separation", 8)
	sc.add_child(left_box)


func _build_right() -> void:
	var p := _panel(Vector2(RX, 0), Vector2(RW, 1080), Color("#14100d"), Color("#5a4c3c"))
	var sc := ScrollContainer.new()
	sc.position = Vector2(8, 8)
	sc.size = Vector2(RW - 16, 640)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	right_box = VBoxContainer.new()
	right_box.custom_minimum_size = Vector2(RW - 32, 0)
	right_box.add_theme_constant_override("separation", 8)
	sc.add_child(right_box)
	var lh := UI.heading("Cronaca", 22)
	lh.position = Vector2(14, 654)
	p.add_child(lh)
	log_text = RichTextLabel.new()
	log_text.position = Vector2(10, 686)
	log_text.size = Vector2(RW - 20, 1080 - 694)
	log_text.bbcode_enabled = true
	log_text.scroll_following = true
	log_text.add_theme_font_size_override("normal_font_size", 16)
	log_text.add_theme_font_size_override("bold_font_size", 16)
	log_text.add_theme_stylebox_override("normal", UI.panel_style(Color("#0b0a09"), Color("#3a3128"), 1, 6))
	p.add_child(log_text)


func _build_bar() -> void:
	bar_panel = PanelContainer.new()
	bar_panel.position = Vector2(LW, BAR_Y)
	bar_panel.custom_minimum_size = Vector2(RX - LW, 1080 - BAR_Y)
	bar_panel.size = Vector2(RX - LW, 1080 - BAR_Y)
	bar_panel.add_theme_stylebox_override("panel", UI.panel_style(Color("#14110ef6"), Color("#7a6248"), 2, 0))
	add_child(bar_panel)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(RX - LW - 24, 1080 - BAR_Y - 22)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bar_panel.add_child(sc)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(RX - LW - 40, 0)
	vb.add_theme_constant_override("separation", 8)
	sc.add_child(vb)
	bar_title = UI.label("", 23, Color.WHITE, UI.font_head)
	bar_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bar_title.custom_minimum_size = Vector2(RX - LW - 50, 0)
	vb.add_child(bar_title)
	bar_btns = HFlowContainer.new()
	bar_btns.add_theme_constant_override("h_separation", 6)
	bar_btns.add_theme_constant_override("v_separation", 6)
	bar_btns.custom_minimum_size = Vector2(RX - LW - 50, 0)
	vb.add_child(bar_btns)


func _build_info() -> void:
	info_panel = PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", UI.panel_style(Color("#0d0c0bdd"), Color("#5a4c3c"), 1, 8))
	info_panel.position = Vector2(RX - 360, TOP_H + 10)
	info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(info_panel)
	info_lbl = RichTextLabel.new()
	info_lbl.bbcode_enabled = true
	info_lbl.fit_content = true
	info_lbl.custom_minimum_size = Vector2(330, 0)
	info_lbl.scroll_active = false
	info_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_lbl.add_theme_font_size_override("normal_font_size", 17)
	info_lbl.add_theme_font_size_override("bold_font_size", 17)
	info_panel.add_child(info_lbl)
	info_panel.visible = false


# =================================================================== aggiornamento

func refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_do_refresh.call_deferred()


func _do_refresh() -> void:
	_refresh_queued = false
	if not is_inside_tree():
		return
	board.mark_dirty()
	_refresh_top()
	_refresh_left()
	_refresh_right()
	if pending.is_empty():
		_idle_bar()


func _phase_name() -> String:
	return {"setup": "Preparazione", "strategy": "Fase strategica", "actions": "Fase azioni", "endera": "Fine dell'era", "over": "Fine della partita"}.get(engine.phase, "")


func _refresh_top() -> void:
	var e := engine
	var who := ""
	if e.current >= 0 and e.phase != "over":
		who = " · tocca a " + e.pname(e.current)
	top_lbl.text = ("Era %d · " % e.era if e.era > 0 else "") + _phase_name() + who
	var sub := "Conquistadores %d / %d" % [e.conq_on_map(), e.archipelago_max()]
	sub += " · Selvatici: %d capre, %d suini" % [e.wild["capra"], e.wild["suino"]]
	var wt := 0
	for v in e.waste:
		wt += v
	sub += " · Rifiuti %d / %d" % [wt, e.n]
	top_sub.text = sub
	top_sub.add_theme_color_override("font_color", UI.TERRA_L if e.conq_on_map() > e.archipelago_max() else UI.MUTED)
	for ch in ira_box.get_children():
		ch.queue_free()
	for g in ["A", "M"]:
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 0)
		vb.add_child(UI.label("Ira di %s" % ("Acoran" if g == "A" else "Moneiba"), 17, UI.ACORAN if g == "A" else UI.MONEIBA, UI.font_head))
		var meter := Control.new()
		meter.custom_minimum_size = Vector2(170, 40)
		var lvl: int = e.ira[g]
		meter.draw.connect(func():
			var cols := [Color("#f2d44a"), Color("#e3a43a"), Color("#e07a2a"), Color("#c23a22"), Color("#5a1a10")]
			for i in 5:
				var c := Vector2(17 + i * 34, 20)
				var pts := PackedVector2Array()
				for k in 8:
					var a := PI / 8 + k * PI / 4
					pts.append(c + Vector2(cos(a), sin(a)) * 15)
				meter.draw_colored_polygon(pts, cols[i] if i <= 3 else Color("#7a2a18"))
				pts.append(pts[0])
				meter.draw_polyline(pts, Color.WHITE if i == lvl else Color(0, 0, 0, 0.6), 4.0 if i == lvl else 1.5)
				if i == lvl:
					meter.draw_circle(c, 6, Color.WHITE)
			)
		meter.tooltip_text = "Livello %d: area d'impatto di %d anelli%s" % [lvl, D.IRA_RINGS[lvl], " — se arriva all'ultima casella, tutti perdono" if lvl >= 3 else ""]
		vb.add_child(meter)
		ira_box.add_child(vb)


func _tab_color(s: int) -> Color:
	return UI.pcol(engine.players[s]["color"])


func _refresh_left() -> void:
	for ch in left_tabs.get_children():
		ch.queue_free()
	for s in engine.n:
		var b := Button.new()
		b.text = engine.players[s]["name"]
		b.custom_minimum_size = Vector2((PW - 30) / maxf(1, engine.n), 50)
		b.add_theme_font_size_override("font_size", 19)
		var col := _tab_color(s)
		var on := s == viewer
		b.add_theme_stylebox_override("normal", UI.panel_style(col.darkened(0.25) if on else Color("#24201b"), col, 3 if on else 1, 6))
		b.add_theme_stylebox_override("hover", UI.panel_style(col.darkened(0.1), col, 2, 6))
		b.add_theme_color_override("font_color", Color.WHITE if on else col.lightened(0.3))
		b.pressed.connect(func():
			viewer = s
			board.viewer = s
			refresh())
		left_tabs.add_child(b)
	for ch in left_box.get_children():
		ch.queue_free()
	_tribe_panel(viewer)


func _can_see_secret(s: int) -> bool:
	if online != null:
		return s == online.seat
	if engine.game_over:
		return true
	return humans.has(s) and (humans.size() == 1 or pending.get("seat", -1) == s)


func _tribe_panel(s: int) -> void:
	var e := engine
	var p: Dictionary = e.players[s]
	var col := _tab_color(s)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(UI.icon_rect(UI.meeple_tex("nob", p["color"]), Vector2(56, 64)))
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", -4)
	var tribe: Dictionary = D.TRIBES[p["tribe"]]
	hv.add_child(UI.title(tribe["name"], 42, col.lightened(0.2)))
	hv.add_child(UI.label("%s%s" % [p["name"], " (IA)" if p["ai"] else ""], 18, UI.MUTED))
	head.add_child(hv)
	var tc := UI.icon_rect(UI.card("tribe_%d" % p["tribe"]), Vector2(56, 80))
	tc.mouse_filter = Control.MOUSE_FILTER_STOP
	tc.tooltip_text = tribe["text"]
	tc.mouse_entered.connect(func(): _card_popup("tribe_%d" % p["tribe"], true))
	tc.mouse_exited.connect(func(): _card_popup("", false))
	head.add_child(tc)
	left_box.add_child(head)
	left_box.add_child(UI.wrap(UI.label(tribe["text"], 16, UI.MUTED, UI.font_italic), PW - 40))
	# nativi e segnalini
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_stat(UI.meeple_tex("nob", p["color"]), "%d" % e.nob_on_map(s), "Nobili vivi"))
	row.add_child(_stat(UI.meeple_tex("paes", p["color"]), "%d+%d" % [e.pae_on_map(s), p["pae_res"]], "Paesani sulla mappa + nella riserva"))
	row.add_child(_stat(UI.meeple_tex("conq", 0), "%d" % p["prison"], "Conquistadores nella tua prigione"))
	var cave := UI.label("Caverna: sì" if p["cave"] else "Caverna: no", 18, UI.GREEN if p["cave"] else UI.TERRA_L, UI.font_head)
	cave.tooltip_text = "La seconda caverna dà riparo al 5°, 6° e 7° paesano (costa legno, argilla e pietra)."
	cave.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(cave)
	left_box.add_child(row)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	row2.add_child(_token_box(p["cubes"], false, "Cubi disponibili (azione singola; tornano a fine era)"))
	row2.add_child(_token_box(p["cyl"], true, "Cilindri disponibili (azione doppia; usati si scartano)"))
	if e.dominio():
		var sl := UI.label("Solidarietà %+d" % p["sol"], 20, UI.OCHRE, UI.font_head)
		row2.add_child(sl)
	var fv := e.food_value(s)
	var fl := UI.label("Viveri %d / %d" % [fv, e.pae_on_map(s)], 19, UI.GREEN if fv >= e.pae_on_map(s) else UI.TERRA_L, UI.font_head)
	fl.tooltip_text = "Viveri nei depositi / paesani da sfamare a fine era (prima della riproduzione)."
	fl.mouse_filter = Control.MOUSE_FILTER_STOP
	row2.add_child(fl)
	left_box.add_child(row2)
	# mestieri
	left_box.add_child(UI.heading("Mestieri e invenzioni", 21))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 3)
	for c in 4:
		var known: bool = p["known"][c]
		var nm := UI.label(D.CRAFT_SHORT[c], 18, Color.WHITE if known else Color("#7a7064"), UI.font_head)
		nm.custom_minimum_size = Vector2(100, 0)
		nm.tooltip_text = D.CRAFTS[c] + (" (conosciuto)" if known else " (non conosciuto: si impara con un nobile su un loro insediamento)")
		nm.mouse_filter = Control.MOUSE_FILTER_STOP
		grid.add_child(nm)
		for l in 2:
			var inv: Dictionary = D.INV[c][l]
			var have: bool = p["inv"][c][l]
			var il := UI.label(("• " if have else "  ") + inv["name"], 15, UI.GREEN if have else (UI.MUTED if known else Color("#5a5248")))
			il.custom_minimum_size = Vector2(110, 0)
			var cost_txt := []
			for g in inv["cost"]:
				cost_txt.append(D.GOODS[g]["name"].to_lower())
			il.tooltip_text = "%s (%d° livello) — costo: %s" % [inv["name"], l + 1, ", ".join(cost_txt)]
			il.mouse_filter = Control.MOUSE_FILTER_STOP
			grid.add_child(il)
		var dv := UI.label("Sv" if p["strip"]["dev"][c] else "", 14, UI.OCHRE)
		dv.custom_minimum_size = Vector2(22, 0)
		grid.add_child(dv)
		var pr := UI.label("Pr" if p["strip"]["prod"][c] else "", 14, UI.OCHRE)
		pr.custom_minimum_size = Vector2(22, 0)
		grid.add_child(pr)
	left_box.add_child(grid)
	# beni
	left_box.add_child(UI.heading("Depositi", 21))
	var gg := GridContainer.new()
	gg.columns = 6
	gg.add_theme_constant_override("h_separation", 4)
	gg.add_theme_constant_override("v_separation", 2)
	for g in D.GOOD_ORDER:
		var q: int = p["res"][g]
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", -6)
		var ic := UI.icon_rect(UI.icon(g), Vector2(58, 46))
		ic.modulate = Color.WHITE if q > 0 else Color(1, 1, 1, 0.28)
		cell.add_child(ic)
		var gd: Dictionary = D.GOODS[g]
		var tags := []
		if gd.get("food", 0) > 0:
			tags.append("viveri %d" % gd["food"])
		if gd.get("per", false):
			tags.append("deperibile")
		if gd.get("jar", false):
			tags.append("non deperibile (recipiente da 3)")
		if gd.get("fire", false):
			tags.append("fuoco")
		if gd.get("weapon", false):
			tags.append("arma")
		cell.tooltip_text = gd["name"] + ((" — " + ", ".join(tags)) if not tags.is_empty() else "")
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		var ql := UI.label(str(q), 18, Color.WHITE if q > 0 else Color("#5a5248"), UI.font_head)
		ql.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ql.custom_minimum_size = Vector2(58, 0)
		cell.add_child(ql)
		gg.add_child(cell)
	left_box.add_child(gg)
	var lim: int = D.RAW_LIMIT[e.diff]
	var raw := UI.label("Segnalini materia prima: legno %d · argilla %d · minerali %d (max %d)" % [p["raw"]["legno"], p["raw"]["argilla"], p["raw"]["min"], lim], 16, UI.MUTED)
	raw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	raw.custom_minimum_size = Vector2(PW - 40, 0)
	left_box.add_child(raw)
	if p["recipiente"]:
		left_box.add_child(UI.label("Grande recipiente: recipienti senza limite", 16, UI.GREEN))
	# idoli e mercato
	var see := _can_see_secret(s)
	var idl := HBoxContainer.new()
	idl.add_theme_constant_override("separation", 4)
	idl.add_child(UI.label("Idoli:", 18, Color.WHITE, UI.font_head))
	for i in p["idols"]:
		var key: String = D.IDOLS[i]["img"] if see else "back_idol"
		var t := UI.icon_rect(UI.card(key), Vector2(46, 66))
		t.mouse_filter = Control.MOUSE_FILTER_STOP
		if see:
			t.tooltip_text = "%s — %s" % [D.IDOLS[i]["name"], D.IDOL_TEXT[D.IDOLS[i]["key"]]]
		t.mouse_entered.connect(func(): _card_popup(key, true))
		t.mouse_exited.connect(func(): _card_popup("", false))
		idl.add_child(t)
	for x in p["idols_out"]:
		var key: String = D.IDOLS[x["i"]]["img"]
		var t := UI.icon_rect(UI.card(key), Vector2(46, 66))
		t.modulate = Color(0.6, 0.6, 0.6)
		t.mouse_filter = Control.MOUSE_FILTER_STOP
		t.tooltip_text = "%s (%s)" % [D.IDOLS[x["i"]]["name"], "venduto" if x["sold"] else "esposto"]
		t.mouse_entered.connect(func(): _card_popup(key, true))
		t.mouse_exited.connect(func(): _card_popup("", false))
		idl.add_child(t)
	if p["idols"].is_empty() and p["idols_out"].is_empty():
		idl.add_child(UI.label("nessuno", 16, UI.MUTED))
	left_box.add_child(idl)
	if not p["market"].is_empty():
		var mk := HBoxContainer.new()
		mk.add_theme_constant_override("separation", 4)
		mk.add_child(UI.label("Mercato:", 18, Color.WHITE, UI.font_head))
		for m in p["market"]:
			var t := UI.icon_rect(UI.card("mkt_%d" % m), Vector2(46, 66))
			t.mouse_filter = Control.MOUSE_FILTER_STOP
			t.tooltip_text = D.MARKET[m]["name"]
			mk.add_child(t)
		left_box.add_child(mk)
	if e.dominio() and not p["secrets"].is_empty():
		left_box.add_child(UI.heading("Obiettivi segreti", 20))
		for sec in p["secrets"]:
			var txt := "%s  %+d" % [D.SECRET[sec["card"]]["name"], sec["tok"]] if see else "obiettivo coperto  %+d" % sec["tok"]
			left_box.add_child(UI.label(txt, 17, UI.SAND))


func _stat(t: Texture2D, txt: String, tip: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 2)
	hb.add_child(UI.icon_rect(t, Vector2(30, 36)))
	hb.add_child(UI.label(txt, 20, Color.WHITE, UI.font_head))
	hb.tooltip_text = tip
	hb.mouse_filter = Control.MOUSE_FILTER_STOP
	return hb


func _token_box(q: int, cyl: bool, tip: String) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(30 + 22 * maxi(q, 1), 34)
	c.tooltip_text = tip
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	var col := _tab_color(viewer)
	c.draw.connect(func():
		c.draw_string(UI.font_head, Vector2(0, 26), "%d" % q, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
		for i in q:
			var x := 22 + i * 22
			if cyl:
				c.draw_rect(Rect2(x, 8, 16, 22), col)
				c.draw_circle(Vector2(x + 8, 8), 8, col.lightened(0.3))
			else:
				c.draw_rect(Rect2(x, 10, 18, 18), col)
				c.draw_rect(Rect2(x, 10, 18, 18), Color(0, 0, 0, 0.6), false, 1.5)
		)
	return c


func _refresh_right() -> void:
	var e := engine
	for ch in right_box.get_children():
		if ch != ira_box:
			ch.queue_free()
	right_box.add_child(UI.title("Monte Tindaya", 40, UI.SAND))
	if ira_box.get_parent() != null:
		ira_box.get_parent().remove_child(ira_box)
	right_box.add_child(ira_box)
	if e.era >= 1:
		var ev := HBoxContainer.new()
		ev.add_theme_constant_override("separation", 8)
		var key := "ev%d_%d" % [e.era, e.events[e.era - 1]]
		var t := UI.icon_rect(UI.card(key), Vector2(150, 106))
		t.mouse_filter = Control.MOUSE_FILTER_STOP
		t.mouse_entered.connect(func(): _card_popup(key, true))
		t.mouse_exited.connect(func(): _card_popup("", false))
		ev.add_child(t)
		var seq := VBoxContainer.new()
		seq.add_theme_constant_override("separation", -2)
		seq.add_child(UI.label("Eventi dell'era %d:" % e.era, 17, UI.OCHRE, UI.font_head))
		var i := 1
		for k in e.event_seq():
			var where := ""
			if e.figs.has(k) and e.cells.has(e.figs[k]):
				where = " → %d" % e.cells[e.figs[k]]["n"]
			elif k in ["A", "M", "T", "E"] and e.phase in ["actions", "strategy"]:
				where = " → ?"
			var nm: String = D.EV_NAME[k]
			if k in ["A", "M"] and e.cat_known[k]:
				nm += " («%s»)" % e.cur_cat(k)["name"]
			seq.add_child(UI.wrap(UI.label("%d. %s%s" % [i, nm, where], 15, Color.WHITE), RW - 230))
			i += 1
		ev.add_child(seq)
		right_box.add_child(ev)
		# offerte
		right_box.add_child(UI.heading("Offerte richieste (×%d ciascuna)" % e.n, 20))
		for g in ["A", "M"]:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			var ck := "off_%d" % e.off_cards[g][e.era - 1]
			var oc := UI.icon_rect(UI.card(ck), Vector2(100, 70))
			oc.mouse_filter = Control.MOUSE_FILTER_STOP
			oc.mouse_entered.connect(func(): _card_popup(ck, true))
			oc.mouse_exited.connect(func(): _card_popup("", false))
			row.add_child(oc)
			var vb := VBoxContainer.new()
			vb.add_theme_constant_override("separation", -2)
			vb.add_child(UI.label("Acoran" if g == "A" else "Moneiba", 18, UI.ACORAN if g == "A" else UI.MONEIBA, UI.font_head))
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 6)
			for slot in D.OFFER_SLOTS[e.era]:
				var good: String = D.OFFERINGS[e.off_cards[g][e.era - 1]][slot]
				var have: int = e._offer_total(g, good)
				var cell := VBoxContainer.new()
				cell.add_theme_constant_override("separation", -6)
				var ic_key := good
				var ic := UI.icon_rect(UI.icon(ic_key) if UI.icon(ic_key) != null else UI.meeple_tex("goat" if good == "capra" else "pig", 0), Vector2(44, 36))
				cell.add_child(ic)
				var ql := UI.label("%d/%d" % [have, e.n], 16, UI.GREEN if have >= e.n else Color.WHITE, UI.font_head)
				ql.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				cell.add_child(ql)
				cell.tooltip_text = e._good_name(good)
				cell.mouse_filter = Control.MOUSE_FILTER_STOP
				hb.add_child(cell)
			vb.add_child(hb)
			row.add_child(vb)
			right_box.add_child(row)
		# catastrofi
		var cr := HBoxContainer.new()
		cr.add_theme_constant_override("separation", 8)
		for g in ["A", "M"]:
			var known: bool = e.cat_known[g]
			var ck: String
			if known:
				ck = "cat_%s%d" % ["a" if g == "A" else "m", e.cat_cards[g][e.era - 1]]
			else:
				ck = "back_cat_%s" % ("a" if g == "A" else "m")
			var t2 := UI.icon_rect(UI.card(ck), Vector2(78, 110))
			t2.mouse_filter = Control.MOUSE_FILTER_STOP
			if known:
				t2.tooltip_text = e.cur_cat(g)["name"] + ": " + e.cur_cat(g)["text"]
			else:
				t2.tooltip_text = "Catastrofe ancora ignota (serve il fuoco a Tamonante)"
			t2.mouse_entered.connect(func(): _card_popup(ck, true))
			t2.mouse_exited.connect(func(): _card_popup("", false))
			cr.add_child(t2)
		var seers := VBoxContainer.new()
		seers.add_child(UI.label("Tibiabin: %s" % ("profezia nota" if e.proph_known else "ignota"), 16, Color.WHITE))
		seers.add_child(UI.label("Tamonante: %s" % ("catastrofi note" if e.cat_known["A"] else "ignote"), 16, Color.WHITE))
		if e.prophecy >= 0 and e.proph_known:
			var pk := "pro_%d" % e.prophecy
			var pt := UI.icon_rect(UI.card(pk), Vector2(52, 74))
			pt.mouse_filter = Control.MOUSE_FILTER_STOP
			pt.mouse_entered.connect(func(): _card_popup(pk, true))
			pt.mouse_exited.connect(func(): _card_popup("", false))
			seers.add_child(pt)
		cr.add_child(seers)
		right_box.add_child(cr)
	# missione o obiettivi comuni
	if e.dominio():
		right_box.add_child(UI.heading("Obiettivi comuni (+2)", 20))
		var oc2 := HBoxContainer.new()
		oc2.add_theme_constant_override("separation", 6)
		for ci in e.common:
			var ck := "com_%d" % ci
			var t3 := UI.icon_rect(UI.card(ck), Vector2(70, 100))
			t3.mouse_filter = Control.MOUSE_FILTER_STOP
			t3.tooltip_text = D.COMMON[ci]["name"] + ": " + D.COMMON[ci]["text"]
			t3.mouse_entered.connect(func(): _card_popup(ck, true))
			t3.mouse_exited.connect(func(): _card_popup("", false))
			oc2.add_child(t3)
			var vv := VBoxContainer.new()
			vv.add_child(UI.wrap(UI.label(D.COMMON[ci]["name"], 16, UI.SAND, UI.font_head), 100))
			for s in e.n:
				vv.add_child(UI.label("%s %d" % [e.players[s]["name"].substr(0, 6), e.common_value(ci, s)], 14, _tab_color(s)))
			oc2.add_child(vv)
		right_box.add_child(oc2)
	elif e.mission >= 0:
		var m: Dictionary = D.MISSIONS[e.mission]
		right_box.add_child(UI.heading("Missione: %s" % m["name"], 20))
		var mr := HBoxContainer.new()
		mr.add_theme_constant_override("separation", 8)
		var mk := "mis_%d" % e.mission
		var t4 := UI.icon_rect(UI.card(mk), Vector2(70, 100))
		t4.mouse_filter = Control.MOUSE_FILTER_STOP
		t4.mouse_entered.connect(func(): _card_popup(mk, true))
		t4.mouse_exited.connect(func(): _card_popup("", false))
		mr.add_child(t4)
		var mv := VBoxContainer.new()
		mv.add_child(UI.wrap(UI.label(m["text"] % e.mission_value(), 16, Color.WHITE), 260))
		for s in e.n:
			var ok := e.mission_ok(s)
			mv.add_child(UI.label("%s: %d %s" % [e.players[s]["name"], e.mission_progress(s), "(ok)" if ok else ""], 15, UI.GREEN if ok else _tab_color(s)))
		mr.add_child(mv)
		right_box.add_child(mr)
	# mercato
	if not e.market.is_empty():
		right_box.add_child(UI.heading("Mercato dell'artigianato", 20))
		var mk2 := HFlowContainer.new()
		mk2.add_theme_constant_override("h_separation", 4)
		for m in e.market:
			var ck := "mkt_%d" % m
			var t5 := UI.icon_rect(UI.card(ck), Vector2(52, 74))
			t5.mouse_filter = Control.MOUSE_FILTER_STOP
			var cost := []
			for g in D.MARKET[m]["cost"]:
				cost.append(D.GOODS[g]["name"].to_lower())
			t5.tooltip_text = "%s — %s Costo: %s." % [D.MARKET[m]["name"], D.MARKET[m]["text"], ", ".join(cost)]
			t5.mouse_entered.connect(func(): _card_popup(ck, true))
			t5.mouse_exited.connect(func(): _card_popup("", false))
			mk2.add_child(t5)
		right_box.add_child(mk2)
	# ordine di turno e solidarietà
	var ot := []
	for s in e.turn_order:
		ot.append(e.players[s]["name"] + ("" if not e.dominio() else " (%+d)" % e.players[s]["sol"]) + (" ·passa" if e.players[s]["passed"] and e.phase == "actions" else ""))
	right_box.add_child(UI.wrap(UI.label("Ordine di turno: " + ", ".join(ot), 16, UI.MUTED), RW - 40))


func _card_popup(key: String, on: bool) -> void:
	for ch in popup.get_children():
		ch.queue_free()
	if not on or key == "":
		return
	var t := UI.card(key)
	if t == null:
		return
	var sz := Vector2(t.get_width(), t.get_height())
	var sc := minf(520.0 / sz.y, 640.0 / sz.x)
	var r := UI.icon_rect(t, sz * sc)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.panel_style(Color("#000000ee"), UI.OCHRE, 2, 10))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(r)
	var mp := get_local_mouse_position()
	p.position = Vector2(clampf(mp.x - sz.x * sc - 40 if mp.x > 960 else mp.x + 30, 10, 1900 - sz.x * sc), clampf(mp.y - sz.y * sc * 0.5, 10, 1060 - sz.y * sc))
	popup.add_child(p)


func _on_log(t: String) -> void:
	var s := t.replace("[", "(").replace("]", ")")
	if t.begins_with("══"):
		s = "[color=#e2a94a][b]%s[/b][/color]" % s
	elif t.begins_with("CATASTROFE") or t.begins_with("ERUZIONE") or t.begins_with("TSUNAMI") or t.begins_with("NAVE"):
		s = "[color=#e37a4c][b]%s[/b][/color]" % s
	elif t.begins_with("   "):
		s = "[color=#bfb39a]%s[/color]" % s
	log_text.append_text(s + "\n")


func _on_cell_hover(c: Vector2i) -> void:
	if c == NONE or not engine.cells.has(c):
		info_panel.visible = false
		return
	var e := engine
	var cl: Dictionary = e.cells[c]
	var lines := ["[b]%s[/b]" % e.cell_name(c)]
	if cl["conq"] > 0:
		lines.append("Fortino con %d conquistadores" % cl["conq"])
	if cl["set"] != "":
		var ctrl := e.controller(c)
		lines.append("Controllo: %s" % ("nessuno" if ctrl == -1 else ("paesano neutrale" if ctrl == -2 else e.pname(ctrl))))
	if cl["anim"] > 0:
		lines.append("%d %s" % [cl["anim"], "suini" if cl["set"] == "suini" else "capre"])
	for p in e.n:
		var a: Array = cl["nat"][p]
		if a[0] + a[1] > 0:
			lines.append("[color=#%s]%s: %d nobil%s, %d paesan%s[/color]" % [_tab_color(p).to_html(false), e.players[p]["name"], a[0], "e" if a[0] == 1 else "i", a[1], "o" if a[1] == 1 else "i"])
	if cl["neutral"] > 0:
		lines.append("Paesano neutrale")
	if not cl["raw"].is_empty():
		lines.append("Segnalino: %s" % {"argilla": "argilla", "legno": "legno", "minini": "minerali iniziali", "minvul": "minerali vulcanici"}[cl["raw"]["k"]])
	if cl["wall"]:
		lines.append("Muro")
	if cl["canoe"] > 0:
		lines.append("%d canoa/e" % cl["canoe"])
	for k in e.figs:
		if e.figs[k] == c:
			lines.append("[color=#e37a4c]%s[/color]" % D.EV_NAME[k])
	info_lbl.text = "\n".join(lines)
	info_panel.visible = true
	info_panel.reset_size()


# =================================================================== barra delle scelte

func _clear_bar() -> void:
	for ch in bar_btns.get_children():
		ch.queue_free()


func _btn(text: String, cb: Callable, prim := false, enabled := true, tip := "") -> Button:
	var b := UI.button(text, 0, 46, 19)
	b.disabled = not enabled
	if prim:
		UI.primary(b)
	b.tooltip_text = tip
	b.pressed.connect(cb)
	bar_btns.add_child(b)
	return b


func _idle_bar() -> void:
	_clear_bar()
	if engine.game_over:
		bar_title.text = "Partita finita."
		_btn("Risultati", func(): _on_game_end(engine.result), true)
		_btn("Menu", func(): main.show_menu())
		return
	if engine.current >= 0 and engine.players[engine.current]["ai"]:
		bar_title.text = "%s sta pensando…" % engine.pname(engine.current)
	elif online != null and engine.current >= 0 and engine.current != online.seat:
		bar_title.text = "In attesa di %s…" % engine.pname(engine.current)
	else:
		bar_title.text = ""


func _provide(r) -> void:
	pending = {}
	ex_from = NONE
	board.set_highlights({})
	board.set_marks({})
	_clear_modal()
	_clear_bar()
	engine.provide_decision(r)
	refresh()


func _on_decision(req: Dictionary) -> void:
	pending = req
	var s: int = req["seat"]
	if humans.size() > 1 and online == null:
		viewer = s
		board.viewer = s
		if req.get("secret", false) and not req.get("_shown", false):
			_curtain(s, func():
				req["_shown"] = true
				_on_decision(req))
			return
	refresh()
	_clear_bar()
	_clear_modal()
	board.set_highlights({})
	match req["type"]:
		"turn":
			_turn_bar(req)
		"move":
			_move_bar(req)
		"opt":
			_opt_bar(req)
		"cell":
			_cell_bar(req)
		"pick":
			_pick_modal(req)
		"num":
			_num_modal(req)
		"offer":
			_offer_modal(req)
		"barter":
			_barter_modal(req)
		_:
			_provide(null)


func _who(s: int) -> String:
	return "%s — " % engine.pname(s) if humans.size() > 1 or online != null else ""


func _turn_bar(req: Dictionary) -> void:
	var s: int = req["seat"]
	var legal: Array = req["legal"]
	bar_title.text = _who(s) + req["title"] + ". Scegli un'azione (le azioni con il cilindro si eseguono due volte)."
	var p: Dictionary = engine.players[s]
	var groups := {}
	for a in legal:
		var key := ""
		match a["k"]:
			"dev":
				key = "dev%d" % a["c"]
			"prod":
				key = "prod%d" % a["c"]
			_:
				key = a["k"] + str(a.get("i", a.get("m", "")))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(a)
	for key in groups:
		var acts: Array = groups[key]
		var a0: Dictionary = acts[0]
		var label := ""
		var tip := ""
		match a0["k"]:
			"dev":
				var l := engine.next_inv(s, a0["c"])
				var cost := []
				for g in engine._inv_cost(s, a0["c"], l):
					cost.append(D.GOODS[g]["name"].to_lower())
				label = "Sviluppa %s" % D.INV[a0["c"]][l]["name"]
				tip = "Paga %s e ottieni il cilindro dell'invenzione." % ", ".join(cost)
			"prod":
				label = "Produci (%s)" % D.CRAFT_SHORT[a0["c"]]
				tip = _prod_preview(s, a0["c"])
			"cave":
				label = "Costruisci la caverna"
				tip = "Legno, argilla e pietra: riparo per il 5°-7° paesano e un cilindro."
			"explore":
				label = "Esplora"
				tip = "Fino a %d movimenti (terra o mare), poi azioni opzionali." % (4 if D.TRIBES[p["tribe"]]["name"] == "Agana" else 3)
			"idol":
				label = "Usa: %s" % D.IDOLS[a0["i"]]["name"]
				tip = D.IDOL_TEXT[D.IDOLS[a0["i"]]["key"]]
			"sell":
				label = "Vendi idolo (%s)" % D.IDOLS[a0["i"]]["name"].replace("Idolo ", "")
				tip = "Ottieni una risorsa a scelta."
			"buy":
				var cost2 := []
				for g in engine._market_cost(s, a0["m"]):
					cost2.append(D.GOODS[g]["name"].to_lower())
				label = "Compra: %s" % D.MARKET[a0["m"]]["name"]
				tip = "%s Costo: %s." % [D.MARKET[a0["m"]]["text"], ", ".join(cost2)]
			"majos":
				label = "Offerta dei Majos"
				tip = "Una volta per era: offerta senza segnalino e senza nobile sul vulcano, +1 dalla riserva."
			"pass":
				label = "Passa (fine era per te)"
				tip = "Non potrai più agire fino alla prossima era."
			"end":
				label = "Fine turno"
				tip = "Ti fermi a una sola azione in questo turno."
		if a0.has("tok"):
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 0)
			for a in acts:
				var tk: String = a["tok"]
				var b := UI.button(("%s · cubo" % label) if tk == "cube" else "×2 cilindro", 0, 46, 19)
				b.tooltip_text = tip
				if tk == "cyl":
					b.add_theme_stylebox_override("normal", UI.panel_style(Color("#3a2c1e"), UI.OCHRE, 2, 7))
				var aa: Dictionary = a
				b.pressed.connect(func(): _provide(aa))
				row.add_child(b)
			if acts.size() == 1 and acts[0]["tok"] == "cyl":
				(row.get_child(0) as Button).text = "%s · ×2 cilindro" % label
			bar_btns.add_child(row)
		else:
			var aa: Dictionary = a0
			var b := _btn(label, func(): _provide(aa), a0["k"] in ["pass", "end"] and false, true, tip)
			if a0["k"] in ["pass", "end"]:
				b.add_theme_color_override("font_color", UI.TERRA_L)


func _prod_preview(s: int, c: int) -> String:
	var e := engine
	var mine := e.controlled(s, D.SETTLE[c])
	var pae := 0
	var anim := 0
	for x in mine:
		pae += e.cells[x]["nat"][s][1]
		anim += e.cells[x]["anim"]
	var p: Dictionary = e.players[s]
	match c:
		0:
			return "%d insediamenti di pesca controllati: %d pesce%s." % [mine.size(), pae, (", %d sale" % mine.size()) if p["inv"][0][0] else ""]
		1:
			return "%d allevamenti: %d letame%s." % [mine.size(), mine.size(), (", stinchi dai suini macellati (%d suini)" % anim) if p["inv"][1][0] else ""]
		2:
			return "%d greggi con %d capre: %d latte%s." % [mine.size(), anim, anim, ", corno e carne dalle capre macellate" if p["inv"][2][0] else ""]
		3:
			return "%d campi di grano: %d fichi%s." % [mine.size(), pae, (", %d paglia e %d cereali" % [mine.size(), mine.size()]) if p["inv"][3][0] else ""]
	return ""


# ---------------------------------------------------------------- esplorazione

func _move_bar(req: Dictionary) -> void:
	var s: int = req["seat"]
	_clear_bar()
	var hl := {}
	if ex_from == NONE:
		bar_title.text = _who(s) + req["title"] + ": clicca un esagono con i tuoi nativi (in giallo)."
		for c in engine.cells:
			var a: Array = engine.cells[c]["nat"][s]
			if a[0] + a[1] > 0 and not engine.explore_ctx.get("frozen", []).has(c):
				hl[c] = Color(1, 0.85, 0.2, 0.45)
		board.set_marks({})
	else:
		var a: Array = engine.cells[ex_from]["nat"][s]
		bar_title.text = _who(s) + "%s: da %s muovi %s. Clicca la destinazione (verde: a piedi, viola: via mare, rosso: fortino)." % [req["title"], engine.cell_name(ex_from), engine._grp(ex_nob, ex_pae) if ex_nob + ex_pae > 0 else "nessuno"]
		var lb := UI.label("Nobili", 19, Color.WHITE, UI.font_head)
		bar_btns.add_child(lb)
		_btn("−", func():
			ex_nob = maxi(0, ex_nob - 1)
			_move_bar(req), false, ex_nob > 0)
		bar_btns.add_child(UI.label(" %d / %d " % [ex_nob, a[0]], 20, Color.WHITE, UI.font_head))
		_btn("+", func():
			ex_nob = mini(a[0], ex_nob + 1)
			_move_bar(req), false, ex_nob < a[0])
		bar_btns.add_child(UI.label("   Paesani", 19, Color.WHITE, UI.font_head))
		_btn("−", func():
			ex_pae = maxi(0, ex_pae - 1)
			_move_bar(req), false, ex_pae > 0)
		bar_btns.add_child(UI.label(" %d / %d " % [ex_pae, a[1]], 20, Color.WHITE, UI.font_head))
		_btn("+", func():
			ex_pae = mini(a[1], ex_pae + 1)
			_move_bar(req), false, ex_pae < a[1])
		_btn("Cambia gruppo", func():
			ex_from = NONE
			_move_bar(req))
		ex_dests = engine.move_dests(s, ex_from, ex_nob, ex_pae)
		for d in ex_dests:
			var c: Vector2i = d["to"]
			var col := Color(0.3, 0.9, 0.4, 0.5) if d["sea"].is_empty() else Color(0.8, 0.45, 1.0, 0.55)
			if engine.cells[c]["conq"] > 0:
				col = Color(1, 0.3, 0.25, 0.55)
			elif ex_pae > 0 and not engine.pae_can_end(s, c):
				col = col.darkened(0.45)
			if not hl.has(c) or d["sea"].is_empty():
				hl[c] = col
		board.set_marks({ex_from: Color(1, 0.85, 0.2, 0.7)})
		if ex_dests.is_empty() and ex_nob + ex_pae > 0:
			bar_title.text += "\nNessuna destinazione: per andare per mare serve un nobile (al massimo 5 nativi) e una canoa o 1 legno."
	board.set_highlights(hl)
	var bad := engine._transit_bad(s)
	var done := _btn("Fine esplorazione", func(): _provide({"done": true}), true)
	if not bad.is_empty():
		done.tooltip_text = "Alcuni paesani sono su insediamenti dove non possono fermarsi: spostali ancora."
		_btn("Fine (riportali indietro)", func(): _provide({"done": true, "force": true}))
	bar_btns.add_child(UI.label("  Movimenti rimasti: %d" % req["left"], 18, UI.MUTED))


func _on_cell_click(c: Vector2i) -> void:
	if pending.is_empty():
		return
	var s: int = pending["seat"]
	match pending["type"]:
		"move":
			if ex_from == NONE or (c != ex_from and not _is_dest(c)):
				var a: Array = engine.cells[c]["nat"][s]
				if a[0] + a[1] > 0 and not engine.explore_ctx.get("frozen", []).has(c):
					ex_from = c
					ex_nob = mini(1, a[0])
					ex_pae = 0 if a[0] > 0 else 1
					_move_bar(pending)
				return
			if c == ex_from:
				ex_from = NONE
				_move_bar(pending)
				return
			for d in ex_dests:
				if d["to"] == c and d["sea"].is_empty():
					_provide({"from": ex_from, "to": c, "nob": ex_nob, "pae": ex_pae, "sea": []})
					return
			for d in ex_dests:
				if d["to"] == c:
					_provide({"from": ex_from, "to": c, "nob": ex_nob, "pae": ex_pae, "sea": d["sea"]})
					return
		"cell":
			if pending["allowed"].has(c):
				_provide(c)
		"opt":
			# un clic su una cella mostra solo le azioni di quella cella
			pass


func _is_dest(c: Vector2i) -> bool:
	for d in ex_dests:
		if d["to"] == c:
			return true
	return false


func _opt_bar(req: Dictionary) -> void:
	var s: int = req["seat"]
	bar_title.text = _who(s) + "Azioni opzionali dove i tuoi nativi hanno terminato l'esplorazione (gratuite):"
	var hl := {}
	for a in req["legal"]:
		var label := ""
		match a["k"]:
			"collect":
				var raw: Dictionary = engine.cells[a["cell"]]["raw"]
				label = "Raccogli %s" % {"argilla": "argilla", "legno": "legno", "minini": "minerali", "minvul": "minerali vulcanici"}[raw["k"]]
			"build":
				label = "Costruisci %s" % D.SETTLE_NAME[a["set"]].to_lower()
			"herd":
				label = "Raduna %d %s" % [a["q"], "suin%s" % ("o" if a["q"] == 1 else "i") if engine.cells[a["cell"]]["set"] == "suini" else "capr%s" % ("a" if a["q"] == 1 else "e")]
			"offer":
				label = "Fai offerte agli dèi"
			"barter":
				label = "Baratta con %s" % engine.players[a["with"]]["name"]
			"dote":
				label = "Dote (adotta un paesano)"
			"done":
				label = "Fatto"
		if a.has("cell"):
			label += " — " + engine.cell_name(a["cell"])
			hl[a["cell"]] = Color(1, 0.8, 0.3, 0.45)
		var aa: Dictionary = a
		_btn(label, func(): _provide(aa), a["k"] == "done")
	board.set_highlights(hl)


func _cell_bar(req: Dictionary) -> void:
	var s: int = req["seat"]
	bar_title.text = _who(s) + req["title"] + " (clicca un esagono evidenziato)"
	var hl := {}
	for c in req["allowed"]:
		hl[c] = Color(1, 0.8, 0.25, 0.5)
	board.set_highlights(hl)
	if req.get("skip", false):
		_btn("Salta", func(): _provide(null))


# ---------------------------------------------------------------- finestre

func _clear_modal() -> void:
	for ch in modal.get_children():
		ch.queue_free()
	modal.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _open_modal(title_text: String, w := 700.0) -> VBoxContainer:
	_clear_modal()
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.size = size
	modal.add_child(shade)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.panel_style(Color("#1a1612f6"), UI.OCHRE, 2, 12))
	box.custom_minimum_size = Vector2(w, 0)
	modal.add_child(box)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	box.add_child(vb)
	vb.add_child(UI.wrap(UI.label(title_text, 25, Color.WHITE, UI.font_head), w - 30))
	_center.call_deferred(box)
	return vb


func _center(box: Control) -> void:
	if not is_instance_valid(box):
		return
	box.reset_size()
	box.position = Vector2(LW + (RX - LW) * 0.5, 470) - box.size / 2.0
	box.position.y = maxf(20, box.position.y)


func _pick_modal(req: Dictionary) -> void:
	var s: int = req["seat"]
	var opts: Array = req["options"]
	var vb := _open_modal(_who(s) + req["title"], 760)
	var cards: Array = req.get("cards", [])
	if req["ctx"] == "secret" and not cards.is_empty():
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 20)
		hb.alignment = BoxContainer.ALIGNMENT_CENTER
		for i in opts.size():
			var v := VBoxContainer.new()
			v.add_child(UI.icon_rect(UI.card("sec_%d" % cards[i]), Vector2(200, 290)))
			var ii := i
			var b := UI.button(opts[i]["label"], 200, 50, 18)
			b.pressed.connect(func(): _provide(ii))
			v.add_child(b)
			hb.add_child(v)
		vb.add_child(hb)
		return
	if req.has("card") and req["ctx"] == "token":
		vb.add_child(UI.icon_rect(UI.card("sec_%d" % req["card"]), Vector2(160, 230)))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	flow.custom_minimum_size = Vector2(720, 0)
	for i in opts.size():
		var o: Dictionary = opts[i]
		var ii := i
		var b := UI.button(o["label"], 0, 52, 20)
		if o.has("g") and UI.icon(o["g"]) != null:
			b.icon = UI.icon(o["g"])
			b.expand_icon = true
			b.custom_minimum_size = Vector2(170, 56)
		b.pressed.connect(func(): _provide(ii))
		if i == opts.size() - 1 and opts.size() == 2 and not req.get("goods", false):
			UI.primary(b)
		flow.add_child(b)
	vb.add_child(flow)


func _num_modal(req: Dictionary) -> void:
	var s: int = req["seat"]
	var vb := _open_modal(_who(s) + req["title"], 640)
	var val: int = req["def"]
	var lbl := UI.label(str(val), 40, UI.OCHRE, UI.font_head)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 16)
	var sl := HSlider.new()
	sl.min_value = req["min"]
	sl.max_value = req["max"]
	sl.step = 1
	sl.value = val
	sl.custom_minimum_size = Vector2(420, 40)
	sl.value_changed.connect(func(v): lbl.text = str(int(v)))
	var minus := UI.button("−", 54, 54, 26)
	minus.pressed.connect(func(): sl.value -= 1)
	var plus := UI.button("+", 54, 54, 26)
	plus.pressed.connect(func(): sl.value += 1)
	hb.add_child(minus)
	hb.add_child(sl)
	hb.add_child(plus)
	vb.add_child(lbl)
	vb.add_child(hb)
	var ok := UI.primary(UI.button("Conferma", 220, 56, 24))
	ok.pressed.connect(func(): _provide(int(sl.value)))
	vb.add_child(ok)


func _offer_modal(req: Dictionary) -> void:
	var s: int = req["seat"]
	var vb := _open_modal(_who(s) + req["title"] + ": quanto dai per ogni richiesta? (i sacrifici valgono come qualsiasi bene)", 820)
	var needs: Array = req["needs"]
	var have: Dictionary = req["have"]
	var sac: Dictionary = req["sac"]
	var sac_tot: int = int(sac.get("prison", 0)) + int(sac.get("pae", 0)) + int(sac.get("nob", 0))
	var vals := {}
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	for h in ["Dio", "Bene", "Manca", "Dai", "Sacrifici"]:
		grid.add_child(UI.label(h, 18, UI.OCHRE, UI.font_head))
	var info := UI.label("", 18, UI.MUTED)
	var update_info := func():
		var used := 0
		for k in vals:
			if k.ends_with(":sac"):
				used += int(vals[k].value)
		info.text = "Sacrifici disponibili: %d prigionieri%s%s (usati %d)" % [sac.get("prison", 0), (", %d paesani sul vulcano" % sac["pae"]) if sac.get("pae", 0) > 0 else "", (", %d nobili" % sac["nob"]) if sac.get("nob", 0) > 0 else "", used]
	for o in needs:
		var key: String = o["g"] + ":" + o["good"]
		grid.add_child(UI.label("Acoran" if o["g"] == "A" else "Moneiba", 19, UI.ACORAN if o["g"] == "A" else UI.MONEIBA, UI.font_head))
		var gb := HBoxContainer.new()
		var ic: Texture2D = UI.icon(o["good"])
		if ic == null:
			ic = UI.meeple_tex("goat" if o["good"] == "capra" else "pig", 0)
		gb.add_child(UI.icon_rect(ic, Vector2(36, 30)))
		gb.add_child(UI.label("%s (hai %d)" % [engine._good_name(o["good"]), have.get(o["good"], 0)], 18, Color.WHITE))
		grid.add_child(gb)
		grid.add_child(UI.label(str(o["need"]), 19, Color.WHITE))
		var sp := SpinBox.new()
		sp.min_value = 0
		sp.max_value = mini(int(o["need"]), int(have.get(o["good"], 0)))
		sp.value = 0
		sp.custom_minimum_size = Vector2(110, 0)
		grid.add_child(sp)
		vals[key] = sp
		var sp2 := SpinBox.new()
		sp2.min_value = 0
		sp2.max_value = mini(int(o["need"]), sac_tot)
		sp2.value = 0
		sp2.custom_minimum_size = Vector2(110, 0)
		sp2.editable = sac_tot > 0
		sp2.value_changed.connect(func(_v): update_info.call())
		grid.add_child(sp2)
		vals[key + ":sac"] = sp2
	vb.add_child(grid)
	update_info.call()
	vb.add_child(info)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var ok := UI.primary(UI.button("Offri", 200, 54, 24))
	ok.pressed.connect(func():
		var r := {}
		for k in vals:
			r[k] = int(vals[k].value)
		_provide(r))
	hb.add_child(ok)
	var all := UI.button("Tutto il possibile", 260, 54, 20)
	all.pressed.connect(func():
		for k in vals:
			if not k.ends_with(":sac"):
				vals[k].value = vals[k].max_value)
	hb.add_child(all)
	var no := UI.button("Niente", 160, 54, 20)
	no.pressed.connect(func(): _provide({}))
	hb.add_child(no)
	vb.add_child(hb)


func _barter_modal(req: Dictionary) -> void:
	var s: int = req["seat"]
	var q: int = req["with"]
	var vb := _open_modal(_who(s) + "Baratto con %s: stesso numero di risorse in entrambe le direzioni (niente bestiame né prigionieri)." % engine.pname(q), 960)
	var give := {}
	var get_ := {}
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 30)
	for side in [[s, give, "Dai"], [q, get_, "Ricevi"]]:
		var v := VBoxContainer.new()
		v.add_child(UI.label("%s (%s)" % [side[2], engine.players[side[0]]["name"]], 20, UI.OCHRE, UI.font_head))
		var grid := GridContainer.new()
		grid.columns = 3
		for g in D.GOOD_ORDER:
			var have: int = engine.players[side[0]]["res"][g]
			if have <= 0:
				continue
			grid.add_child(UI.icon_rect(UI.icon(g), Vector2(34, 28)))
			grid.add_child(UI.label("%s (%d)" % [D.GOODS[g]["name"], have], 16, Color.WHITE))
			var sp := SpinBox.new()
			sp.max_value = have
			sp.custom_minimum_size = Vector2(90, 0)
			grid.add_child(sp)
			side[1][g] = sp
		v.add_child(grid)
		cols.add_child(v)
	vb.add_child(cols)
	var msgl := UI.label("", 18, UI.TERRA_L)
	vb.add_child(msgl)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var ok := UI.primary(UI.button("Proponi", 200, 54, 24))
	ok.pressed.connect(func():
		var r := {"give": {}, "get": {}}
		var tg := 0
		var tr := 0
		for g in give:
			if give[g].value > 0:
				r["give"][g] = int(give[g].value)
				tg += int(give[g].value)
		for g in get_:
			if get_[g].value > 0:
				r["get"][g] = int(get_[g].value)
				tr += int(get_[g].value)
		if tg != tr or tg == 0:
			msgl.text = "Le quantità devono essere uguali (1:1) e maggiori di zero."
			return
		_provide(r))
	hb.add_child(ok)
	var no := UI.button("Annulla", 160, 54, 20)
	no.pressed.connect(func(): _provide({}))
	hb.add_child(no)
	vb.add_child(hb)


func _curtain(s: int, then: Callable) -> void:
	_clear_modal()
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.04, 0.05, 0.97)
	shade.size = size
	modal.add_child(shade)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	box.position = Vector2(660, 380)
	modal.add_child(box)
	box.add_child(UI.title("Tocca a %s" % engine.pname(s), 64, _tab_color(s)))
	box.add_child(UI.label("Una scelta segreta: gli altri non guardino.", 24, Color.WHITE))
	var b := UI.primary(UI.button("Sono pronto", 300, 64, 28))
	b.pressed.connect(func():
		_clear_modal()
		then.call())
	box.add_child(b)


# =================================================================== effetti

func _on_fx(kind: String, data: Dictionary) -> void:
	if engine.headless or (online != null and online.catchup):
		return
	board.mark_dirty()
	match kind:
		"eruption":
			board.flash(engine.area(data["cell"], data["rings"]), Color(1, 0.25, 0.1, 0.65), 2.4)
			_banner("Eruzione!", UI.TERRA_L)
		"tsunami":
			board.flash(engine.area(data["cell"], data["rings"]), Color(0.2, 0.6, 1, 0.6), 2.4)
			_banner("Tsunami!", UI.MONEIBA)
		"catastrophe":
			board.flash(data["cells"], Color(0.6, 0.2, 0.8, 0.55), 2.4)
			_banner(D.CAT_A[0]["name"] if false else ("Acoran: " if data["g"] == "A" else "Moneiba: ") + engine.cur_cat(data["g"])["name"], UI.ACORAN if data["g"] == "A" else UI.MONEIBA)
		"ship":
			board.flash(data["cells"], Color(0.85, 0.85, 0.9, 0.6), 2.0)
			_banner("Nave %s!" % D.SHIP_NAME[data["k"]], Color("#e6e6e6"))
		"battle":
			board.flash([data["cell"]], Color(0.3, 1, 0.4, 0.7) if data["win"] else Color(1, 0.2, 0.2, 0.7), 1.6)
		"build":
			board.flash([data["cell"]], Color(1, 0.9, 0.4, 0.6), 1.0)


func _banner(text: String, col: Color) -> void:
	var l := UI.title(text, 84, col)
	l.position = Vector2(LW + 40, 380)
	l.size = Vector2(RX - LW - 80, 120)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 0.0, 1.0).set_delay(1.4)
	tw.tween_callback(l.queue_free)


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
		if pending.get("type", "") == "move" and ex_from != NONE:
			ex_from = NONE
			_move_bar(pending)


# =================================================================== fine partita e menu

func _on_game_end(r: Dictionary) -> void:
	if online != null:
		online.finish()
		online_status("")
	pending = {}
	refresh()
	_clear_modal()
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.03, 0.04, 0.88)
	shade.size = size
	modal.add_child(shade)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.panel_style(Color("#1a1612f8"), UI.OCHRE, 2, 14))
	box.custom_minimum_size = Vector2(900, 0)
	modal.add_child(box)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	box.add_child(vb)
	if r.get("lose", false):
		vb.add_child(UI.title("Il tramonto del paradiso", 64, UI.TERRA_L))
		vb.add_child(UI.wrap(UI.label(str(r.get("why", "")), 24, Color.WHITE), 860))
		vb.add_child(UI.label("Tutti i giocatori perdono.", 22, UI.MUTED))
	elif r.has("scores"):
		var sc: Dictionary = r["scores"]
		var names := []
		for w in sc["winner"]:
			names.append(engine.pname(w))
		vb.add_child(UI.title("%s, favorit%s degli dèi!" % [" e ".join(names), "o" if names.size() == 1 else "i"], 54, UI.OCHRE))
		var grid := GridContainer.new()
		grid.columns = 8
		grid.add_theme_constant_override("h_separation", 14)
		for h in ["Tribù", "Solid.", "Monopoli", "Idoli", "Nobili", "Comuni", "Segreti", "Totale"]:
			grid.add_child(UI.label(h, 18, UI.OCHRE, UI.font_head))
		var order: Array = sc.get("order", sc["surv"])
		for s in order:
			var d: Dictionary = sc["detail"][s]
			grid.add_child(UI.label(engine.pname(s), 19, _tab_color(s), UI.font_head))
			for k in ["base", "mono", "idol", "nob", "common", "secret"]:
				grid.add_child(UI.label("%+d" % d[k] if k != "base" else str(d[k]), 19, Color.WHITE))
			grid.add_child(UI.label(str(sc["total"][s]), 22, UI.OCHRE, UI.font_head))
		vb.add_child(grid)
		for s in engine.n:
			if not sc["surv"].has(s):
				vb.add_child(UI.label("%s non è sopravvissuta ed è esclusa dal punteggio." % engine.pname(s), 19, UI.TERRA_L))
	else:
		vb.add_child(UI.title("Avete superato la sfida di Tindaya!", 58, UI.GREEN))
		vb.add_child(UI.wrap(UI.label(str(r.get("why", "")), 24, Color.WHITE), 860))
	var br := HBoxContainer.new()
	br.add_theme_constant_override("separation", 16)
	br.alignment = BoxContainer.ALIGNMENT_CENTER
	if online == null:
		var again := UI.primary(UI.button("Rigioca", 220, 60, 26))
		again.pressed.connect(func():
			var cfg := config.duplicate(true)
			cfg.erase("seed")
			main.start_game(cfg))
		br.add_child(again)
	var see := UI.button("Guarda la mappa", 280, 60, 24)
	see.pressed.connect(func():
		_clear_modal()
		_idle_bar())
	br.add_child(see)
	var menu := UI.button("Menu", 180, 60, 26)
	menu.pressed.connect(func(): main.show_menu())
	br.add_child(menu)
	vb.add_child(br)
	_center_full.call_deferred(box)


func _center_full(box: Control) -> void:
	if not is_instance_valid(box):
		return
	box.reset_size()
	box.position = Vector2(960, 540) - box.size / 2.0


func _ask_quit() -> void:
	var layer := Control.new()
	layer.size = size
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.size = layer.size
	layer.add_child(shade)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.panel_style(Color("#1a1612f8"), UI.OCHRE, 2, 12))
	box.position = Vector2(660, 400)
	layer.add_child(box)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	box.add_child(vb)
	vb.add_child(UI.title("Tornare al menu?", 48))
	vb.add_child(UI.label("La partita in corso andrà persa." if online == null else "Potrai rientrare nella stanza con lo stesso codice.", 22))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	var yes := UI.primary(UI.button("Sì, al menu", 240, 56, 22))
	yes.pressed.connect(func(): main.show_menu())
	hb.add_child(yes)
	var no := UI.button("Continua a giocare", 280, 56, 22)
	no.pressed.connect(func(): layer.queue_free())
	hb.add_child(no)
	vb.add_child(hb)


func _show_rules_popup() -> void:
	var layer := Control.new()
	layer.size = size
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)
	var rv := preload("res://scripts/ui/rules_view.gd").new()
	rv.embedded = true
	rv.on_close = func(): layer.queue_free()
	layer.add_child(rv)


# =================================================================== online

func _build_online_label() -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.panel_style(Color("#000000cc"), UI.OCHRE, 2, 8))
	p.position = Vector2(LW + 20, BAR_Y - 60)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	online_lbl = UI.label("", 21, Color.WHITE)
	p.add_child(online_lbl)
	add_child(p)
	p.visible = false
	online_lbl.set_meta("box", p)


func online_status(t: String) -> void:
	if online_lbl == null:
		return
	online_lbl.text = t
	(online_lbl.get_meta("box") as Control).visible = t != ""


func online_waiting(seat: int, is_slow: bool) -> void:
	if seat < 0:
		online_status("")
		return
	var t := "Online · stanza %s · tocca a %s" % [online.code, engine.pname(seat)]
	if is_slow:
		t += " (sta pensando da più di un minuto)"
	online_status(t)


func online_caught_up() -> void:
	online_status("")
	refresh()


## L'IA ha già giocato al posto di questo giocatore: si chiude il dialogo aperto.
func online_cancel_decision(t: String) -> void:
	pending = {}
	_clear_modal()
	_clear_bar()
	board.set_highlights({})
	refresh()
	online_status(t)
