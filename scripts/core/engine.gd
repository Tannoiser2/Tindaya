class_name TDEngine
extends Node
## Motore delle regole di Tindaya, senza dipendenze dalla UI.
## Ogni scelta passa da `decide()`: l'IA risponde subito; per i giocatori umani viene emesso
## `decision_requested` e si attende `provide_decision()`. Online le scelte viaggiano nel registro di
## mosse (OnlineSession): con lo stesso seme ogni dispositivo ottiene la stessa partita.
##
## Mappa: esagoni a punta in su, coordinate "doppie" Vector2i(x2, riga); vicini (±2,0) e (±1,±1).

signal changed
signal log_added(text: String)
signal decision_requested(req: Dictionary)
signal decision_provided(result)
signal game_ended(results: Dictionary)
signal fx(kind: String, data: Dictionary)

const D = preload("res://scripts/data/td_data.gd")
const DIRS := [Vector2i(2, 0), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-2, 0), Vector2i(-1, -1), Vector2i(1, -1)]
const PERISH := ["pesce", "stinco", "latte", "carne_capra", "fico"]
const JARS := ["pesce_aff", "carne_salata", "formaggio", "farina"]
const FIRE := ["letame", "legno", "paglia"]
const WEAPONS := ["corno", "ossidiana"]

var rng := RandomNumberGenerator.new()
var ai_delay := 0.0
var headless := false
var ais := {}
var online = null
var abort := false

# ---- configurazione
var mode := "dominio"           # "alleanza" (cooperativa) o "dominio" (competitiva)
var diff := 1                   # 0 basso, 1 medio, 2 alto
var solo := false
var dote := false

# ---- stato
var players: Array = []
var n := 0
var cells := {}                 # Vector2i -> cella
var base_at := {}               # numero vulcano/abisso -> {"v": Vector2i, "a": Vector2i}
var figs := {}                  # "M","A","T","E","W","G","B" -> Vector2i (oppure assente)
var era := 0
var phase := ""                 # setup, strategy, actions, endera, over
var current := -1
var acting := -1
var turn_order: Array = []      # posti in ordine di turno
var stamp := 0                  # per la pila del tracciato solidarietà
var ira := {"A": 1, "M": 1}
var events: Array = []          # carta evento di ogni era (indice in D.EVENTS[era])
var off_cards := {"A": [], "M": []}   # 3 carte offerta per dio (indici in D.OFFERINGS)
var offers := {"A": {}, "M": {}}       # bene -> [quantità per giocatore]
var first_offer := {"A": -1, "M": -1}
var cat_cards := {"A": [], "M": []}   # 3 catastrofi per dio
var cat_known := {"A": false, "M": false}
var proph_known := false
var prophecy := -1
var proph_deck: Array = []
var fire_hand: Array = []       # chi ha dato il fuoco ai veggenti (0, 1 o 2 voci)
var seer_choice := ""
var idol_deck: Array = []
var market: Array = []
var mission := -1
var common := []                # [verde, blu]
var secret_deck: Array = []
var score_tokens: Array = []
var wild := {"capra": 0, "suino": 0}
var animal_res := {"capra": 12, "suino": 12}
var set_res := {"pesca": 6, "suini": 6, "gregge": 6, "grano": 6}
var terrain_res := 0            # tessere terreno di riserva (diventano montagne)
var conq_res := 18
var vul_tokens: Array = []
var raw_tokens := {"argilla": [], "legno": [], "minini": []}
var waste: Array = []           # risorse di ogni giocatore nel deposito rifiuti
var log_lines: Array = []
var game_over := false
var result := {}
var explore_ctx := {}           # stato dell'esplorazione in corso (per UI e IA)


# ================================================================ preparazione

func setup(config: Dictionary) -> void:
	players = []
	for s in config["seats"]:
		players.append({"color": int(s["color"]), "ai": bool(s["ai"]), "name": str(s["name"]), "level": int(s.get("level", 1))})
	n = players.size()
	if config.has("seed"):
		rng.seed = int(config["seed"])
	else:
		rng.randomize()
	ai_delay = float(config.get("ai_delay", 0.0))
	mode = str(config.get("mode", "dominio"))
	if n == 1:
		mode = "alleanza"
	solo = n == 1
	diff = clampi(int(config.get("diff", 1)), 0, 2)
	dote = bool(config.get("dote", false))
	for i in n:
		var p: Dictionary = players[i]
		p["known"] = [false, false, false, false]
		p["inv"] = [[false, false], [false, false], [false, false], [false, false]]
		p["cave"] = false
		p["cubes"] = 0
		p["cyl"] = 0
		p["strip"] = {"dev": [false, false, false, false], "prod": [false, false, false, false]}
		p["res"] = {}
		for g in D.GOODS:
			p["res"][g] = 0
		p["raw"] = {"legno": 0, "argilla": 0, "min": 0}
		p["prison"] = 0
		p["pae_res"] = 7
		p["nob"] = 2
		p["idols"] = []
		p["idols_out"] = []
		p["market"] = []
		p["sol"] = 0
		p["sol_t"] = i
		p["secrets"] = []
		p["passed"] = false
		p["majos"] = false
		p["canoe_free"] = false
		p["recipiente"] = false
		p["tribe"] = -1
	waste = []
	for i in n:
		waste.append(0)
	_setup_map(config)
	_setup_players()
	_setup_tindaya()
	_setup_wild()
	_setup_initial_settlements()
	_setup_conquistadores()
	phase = "setup"
	changed.emit()


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


func pname(s: int) -> String:
	if s < 0 or s >= n:
		return "?"
	return "%s (%s)" % [players[s]["name"], D.TRIBES[players[s]["tribe"]]["name"]] if players[s]["tribe"] >= 0 else str(players[s]["name"])


func log_msg(t: String) -> void:
	log_lines.append(t)
	log_added.emit(t)


func dominio() -> bool:
	return mode == "dominio"


# ---------------------------------------------------------------- mappa

func _setup_map(config: Dictionary) -> void:
	cells = {}
	base_at = {}
	# lati rossi: 0 / 2 / 4 a seconda della difficoltà
	var reds: int = [0, 2, 4][diff]
	var nums := [1, 2, 3, 4, 5, 6, 7, 8]
	for attempt in 200:
		_shuffle(nums)
		var sides := []
		for i in 8:
			sides.append("r" if i < reds else "n")
		_shuffle(sides)
		cells = {}
		base_at = {}
		var ok := true
		for slot in 8:
			var off := Vector2i(D.SLOTS[slot][0], D.SLOTS[slot][1])
			var b: int = nums[slot]
			var vb: Array = D.BASES[b][sides[slot]]
			var vpos := Vector2i(vb[0][0], vb[0][1]) + off
			var apos := Vector2i(vb[1][0], vb[1][1]) + off
			for sh in D.SHAPE:
				var c := Vector2i(sh[0], sh[1]) + off
				cells[c] = _new_cell("sea")
				cells[c]["base"] = b
				cells[c]["side"] = sides[slot]
			cells[vpos]["t"] = "volcano"
			cells[vpos]["n"] = b
			cells[apos]["t"] = "abyss"
			cells[apos]["n"] = b
			base_at[b] = {"v": vpos, "a": apos}
		for b in base_at:
			for d in DIRS:
				var c2: Vector2i = base_at[b]["v"] + d
				if cells.has(c2) and cells[c2]["t"] == "volcano":
					ok = false
		if ok:
			break
	# segnalini materia prima
	raw_tokens = {"argilla": D.ARGILLA.duplicate(), "legno": D.LEGNO.duplicate(), "minini": D.MIN_INI.duplicate(true)}
	for k in raw_tokens:
		_shuffle(raw_tokens[k])
	vul_tokens = D.MIN_VUL.duplicate(true)
	_shuffle(vul_tokens)
	# isole: terreni attorno a ogni vulcano
	var counts: Array = D.SETUP_TERRAIN[n]
	_place_islands(counts[0], counts[1], counts[2])
	terrain_res = 48 - (counts[0] + counts[1] + counts[2])


func _new_cell(t: String) -> Dictionary:
	var nat := []
	for i in n:
		nat.append([0, 0])
	return {"t": t, "n": 0, "raw": {}, "set": "", "fort": false, "ftile": "", "anim": 0, "conq": 0,
		"wall": false, "nat": nat, "canoe": 0, "neutral": 0}


## Crea 8 isole separate, ognuna con almeno un terreno di ogni tipo attorno al suo vulcano.
func _place_islands(nf: int, nm: int, nc: int) -> void:
	for attempt in 400:
		for c in cells:
			if cells[c]["t"] in ["forest", "mountain", "coast"]:
				cells[c]["t"] = "sea"
		var bag := []
		var vols := []
		for b in range(1, 9):
			vols.append(b)
		# ogni isola parte con un terreno per tipo
		var per := {}
		for b in vols:
			per[b] = ["forest", "mountain", "coast"]
		var rest := []
		for i in nf - 8:
			rest.append("forest")
		for i in nm - 8:
			rest.append("mountain")
		for i in nc - 8:
			rest.append("coast")
		_shuffle(rest)
		var bi := 0
		for t in rest:
			per[vols[bi % 8]].append(t)
			bi += 1
		var ok := true
		var owner := {}   # cella -> isola
		for b in vols:
			owner[base_at[b]["v"]] = b
		for b in vols:
			var want: Array = per[b]
			_shuffle(want)
			var isl := [base_at[b]["v"]]
			for t in want:
				var cand := []
				for c in isl:
					for d in DIRS:
						var c2: Vector2i = c + d
						if not cells.has(c2) or cells[c2]["t"] != "sea" or owner.has(c2):
							continue
						# non deve toccare altre isole
						var bad := false
						for d2 in DIRS:
							var c3: Vector2i = c2 + d2
							if owner.has(c3) and owner[c3] != b:
								bad = true
							if cells.has(c3) and cells[c3]["t"] == "abyss" and false:
								bad = true
						if not bad and not cand.has(c2):
							cand.append(c2)
				if cand.is_empty():
					ok = false
					break
				# preferisce celle compatte
				var best: Vector2i = cand[rng.randi_range(0, cand.size() - 1)]
				var bscore := -1.0
				for c2 in cand:
					var nn := 0
					for d in DIRS:
						if owner.get(c2 + d, -1) == b:
							nn += 1
					var sc := nn + rng.randf() * 1.5
					if sc > bscore:
						bscore = sc
						best = c2
				cells[best]["t"] = t
				owner[best] = b
				isl.append(best)
			if not ok:
				break
		if ok:
			break
	# segnalini sui terreni
	for c in cells:
		var t: String = cells[c]["t"]
		if t == "coast":
			cells[c]["raw"] = {"k": "argilla", "v": raw_tokens["argilla"].pop_back()}
		elif t == "forest":
			cells[c]["raw"] = {"k": "legno", "v": raw_tokens["legno"].pop_back()}
		elif t == "mountain" and not raw_tokens["minini"].is_empty():
			cells[c]["raw"] = {"k": "minini", "v": raw_tokens["minini"].pop_back()}


func nb(c: Vector2i) -> Array:
	var out := []
	for d in DIRS:
		if cells.has(c + d):
			out.append(c + d)
	return out


static func hdist(a: Vector2i, b: Vector2i) -> int:
	var dy := absi(a.y - b.y)
	var dx := absi(a.x - b.x)
	return dy + maxi(0, (dx - dy) / 2)


func is_land(c: Vector2i) -> bool:
	return cells.has(c) and cells[c]["t"] in ["forest", "coast", "mountain", "volcano"]


func is_terrain(c: Vector2i) -> bool:
	return cells.has(c) and cells[c]["t"] in ["forest", "coast", "mountain"]


func is_water(c: Vector2i) -> bool:
	return cells.has(c) and cells[c]["t"] in ["sea", "abyss"]


func is_fort(c: Vector2i) -> bool:
	return cells.has(c) and cells[c]["conq"] > 0


## Isola di ogni cella di terra (terreni e vulcani collegati). Restituisce {cella: id}, id = più piccolo numero di vulcano.
func islands() -> Dictionary:
	var out := {}
	var next := 100
	for c in cells:
		if not is_land(c) or out.has(c):
			continue
		var comp := [c]
		var q := [c]
		out[c] = -1
		while not q.is_empty():
			var x: Vector2i = q.pop_back()
			for y in nb(x):
				if is_land(y) and not out.has(y):
					out[y] = -1
					comp.append(y)
					q.append(y)
		var id := 999
		for x in comp:
			if cells[x]["t"] == "volcano":
				id = mini(id, int(cells[x]["n"]))
		if id == 999:
			id = next
			next += 1
		for x in comp:
			out[x] = id
	return out


func island_cells(isl: Dictionary, id: int) -> Array:
	var out := []
	for c in isl:
		if isl[c] == id:
			out.append(c)
	return out


func island_name(id: int) -> String:
	return "isola %d" % id if id < 100 else "isolotto"


func cell_name(c: Vector2i) -> String:
	if not cells.has(c):
		return "?"
	var cl: Dictionary = cells[c]
	var t: String = D.TERRAIN_NAME.get(cl["t"], cl["t"])
	if cl["t"] in ["volcano", "abyss"]:
		return "%s %d" % [t, cl["n"]]
	var isl := islands()
	var s := t
	if cl["conq"] > 0:
		s = "Fortino"
	elif cl["set"] != "":
		s = D.SETTLE_NAME[cl["set"]]
	return "%s (%s)" % [s, island_name(isl.get(c, 0))]


# ---------------------------------------------------------------- nativi

func nat(c: Vector2i, p: int) -> Array:
	return cells[c]["nat"][p]


func nat_total(c: Vector2i) -> int:
	var t := 0
	for p in n:
		t += cells[c]["nat"][p][0] + cells[c]["nat"][p][1]
	return t + int(cells[c]["neutral"])


func present(c: Vector2i, p: int) -> bool:
	return cells[c]["nat"][p][0] + cells[c]["nat"][p][1] > 0


## Chi controlla l'insediamento (chi ha paesani sopra), -1 nessuno, -2 paesano neutrale.
func controller(c: Vector2i) -> int:
	var cl: Dictionary = cells[c]
	if cl["set"] == "" or cl["conq"] > 0:
		return -1
	for p in n:
		if cl["nat"][p][1] > 0:
			return p
	if cl["neutral"] > 0:
		return -2
	return -1


func controlled(p: int, kind := "") -> Array:
	var out := []
	for c in cells:
		if controller(c) == p and (kind == "" or cells[c]["set"] == kind):
			out.append(c)
	return out


func pae_on_map(p: int) -> int:
	var t := 0
	for c in cells:
		t += cells[c]["nat"][p][1]
	return t


func nob_on_map(p: int) -> int:
	var t := 0
	for c in cells:
		t += cells[c]["nat"][p][0]
	return t


func natives_alive(p: int) -> int:
	return pae_on_map(p) + nob_on_map(p)


func add_nat(c: Vector2i, p: int, nob: int, pae: int) -> void:
	cells[c]["nat"][p][0] += nob
	cells[c]["nat"][p][1] += pae


## Uccide i nativi di una cella (paesani in riserva, nobili fuori dal gioco).
func kill_nat(c: Vector2i, p: int, nob: int, pae: int, why := "") -> void:
	var a: Array = cells[c]["nat"][p]
	nob = mini(nob, a[0])
	pae = mini(pae, a[1])
	if nob + pae <= 0:
		return
	a[0] -= nob
	a[1] -= pae
	players[p]["pae_res"] += pae
	players[p]["nob"] -= nob
	var parts := []
	if nob > 0:
		parts.append("%d nobil%s" % [nob, "e" if nob == 1 else "i"])
	if pae > 0:
		parts.append("%d paesan%s" % [pae, "o" if pae == 1 else "i"])
	log_msg("   %s: muoiono %s%s." % [pname(p), " e ".join(parts), (" (" + why + ")") if why != "" else ""])
	fx.emit("death", {"cell": c, "p": p})


func kill_all(c: Vector2i, why := "", only_pae := false) -> void:
	for p in n:
		var a: Array = cells[c]["nat"][p]
		kill_nat(c, p, 0 if only_pae else a[0], a[1], why)
	if not only_pae:
		cells[c]["neutral"] = 0


## Bestiame di insediamenti senza più nativi: torna selvatico.
func check_abandoned() -> void:
	for c in cells:
		var cl: Dictionary = cells[c]
		if cl["set"] in ["suini", "gregge"] and cl["anim"] > 0 and nat_total(c) == 0 and cl["conq"] == 0:
			var k := "suino" if cl["set"] == "suini" else "capra"
			wild[k] += cl["anim"]
			log_msg("   Il bestiame di %s, abbandonato, torna nelle terre selvagge." % cell_name(c))
			cl["anim"] = 0


func anim_kind(c: Vector2i) -> String:
	return "suino" if cells[c]["set"] == "suini" else "capra"


# ---------------------------------------------------------------- solidarietà e priorità

func add_sol(p: int, d: int, why := "") -> void:
	if not dominio() or d == 0:
		return
	players[p]["sol"] += d
	stamp += 1
	players[p]["sol_t"] = stamp
	log_msg("   %s: %+d solidarietà%s." % [pname(p), d, (" (" + why + ")") if why != "" else ""])


## Ordine di priorità: alleanza = ordine di turno; dominio = meno solidarietà prima, a parità chi è arrivato prima.
func priority() -> Array:
	var out := turn_order.duplicate()
	if dominio():
		out.sort_custom(func(a, b):
			if players[a]["sol"] != players[b]["sol"]:
				return players[a]["sol"] < players[b]["sol"]
			return players[a]["sol_t"] < players[b]["sol_t"])
	return out


# ---------------------------------------------------------------- giocatori

func _setup_players() -> void:
	var sc: Array = D.SETUP_CRAFTS[n]
	var tok: Array = D.SETUP_TOKENS[n]
	turn_order = []
	for i in n:
		turn_order.append(i)
	var tribes := []
	for t in D.TRIBES.size():
		if solo and D.TRIBES[t].get("nosolo", false):
			continue
		tribes.append(t)
	_shuffle(tribes)
	for i in n:
		var p: Dictionary = players[i]
		var cr: Array = sc[i]
		p["known"][cr[0]] = true
		p["known"][cr[1]] = true
		p["inv"][cr[0]][0] = true
		p["cubes"] = tok[0]
		p["cyl"] = tok[1]
		p["start_crafts"] = cr.duplicate()
		# carta tribù (Orone e Taoro solo se conoscono il mestiere)
		var t := -1
		for k in tribes.size():
			var cand: int = tribes[k]
			var need = D.TRIBES[cand].get("craft", -1)
			if need == -1 or p["known"][need]:
				t = cand
				tribes.remove_at(k)
				break
		if t == -1:
			t = tribes.pop_back()
		p["tribe"] = t
		for g in D.TRIBES[t]["res"]:
			p["res"][g] += 1
		var tn: String = D.TRIBES[t]["name"]
		if tn == "Tedote":
			p["cave"] = true
			p["cyl"] += 1
		elif tn == "Taoro" or tn == "Orone":
			var c := 3 if tn == "Taoro" else 0
			var lvl := 0 if not p["inv"][c][0] else 1
			p["inv"][c][lvl] = true
			p["cyl"] += 1
		elif tn == "Agana":
			p["canoe_free"] = true


func _setup_tindaya() -> void:
	ira = {"A": D.IRA_START, "M": D.IRA_START}
	var idx := [0, 1, 2, 3, 4, 5, 6, 7]
	_shuffle(idx)
	off_cards = {"A": [idx[0], idx[1], idx[2]], "M": [idx[3], idx[4], idx[5]]}
	var a := [0, 1, 2, 3, 4]
	var m := [0, 1, 2, 3, 4]
	_shuffle(a)
	_shuffle(m)
	cat_cards = {"A": a.slice(0, 3), "M": m.slice(0, 3)}
	events = []
	for e in [1, 2, 3]:
		var cand := []
		for i in D.EVENTS[e].size():
			if D.EVENTS[e][i]["lvl"] <= diff + 1:
				cand.append(i)
		events.append(cand[rng.randi_range(0, cand.size() - 1)])
	proph_deck = [0, 1, 2, 3, 4, 5, 6, 7]
	_shuffle(proph_deck)
	idol_deck = []
	for i in D.IDOLS.size():
		if dominio() or not D.IDOLS[i].get("sun", false):
			idol_deck.append(i)
	_shuffle(idol_deck)
	market = [0, 1, 2, 3, 4, 5, 6]
	if dominio():
		var g: Array = D.COMMON_GREEN.duplicate()
		var b: Array = D.COMMON_BLUE.duplicate()
		_shuffle(g)
		_shuffle(b)
		common = [g[0], b[0]]
		secret_deck = []
		for i in D.SECRET.size():
			secret_deck.append(i)
		_shuffle(secret_deck)
		score_tokens = D.SCORE_TOKENS[n].duplicate()
	else:
		mission = rng.randi_range(0, D.MISSIONS.size() - 1)
	fire_hand = []


func _setup_wild() -> void:
	animal_res = {"capra": 12, "suino": 12}
	wild = {"capra": n + 2, "suino": n + 2}
	animal_res["capra"] -= n + 2
	animal_res["suino"] -= n + 2
	set_res = {"pesca": 6, "suini": 6, "gregge": 6, "grano": 6}
	conq_res = 18


## Insediamenti iniziali: li piazza il motore (in ordine di turno, poi a ritroso), con le regole di piazzamento.
func _setup_initial_settlements() -> void:
	pass   # fatto in run() perché richiede decisioni


func _setup_conquistadores() -> void:
	pass   # fatto in run(), dopo gli insediamenti


# ================================================================ decisioni

func any_local_human() -> bool:
	if online != null:
		return true
	for p in players:
		if not p["ai"]:
			return true
	return false


func decide(seat: int, req: Dictionary):
	req["seat"] = seat
	current = seat
	changed.emit()
	if abort:
		return ais[seat].decide(self, seat, req)
	if online != null:
		var r0 = await online.decide(self, seat, req)
		return r0
	if players[seat]["ai"]:
		if ai_delay > 0.0 and not headless and is_inside_tree():
			await get_tree().create_timer(ai_delay).timeout
		return ais[seat].decide(self, seat, req)
	decision_requested.emit(req)
	var r = await decision_provided
	return r


func provide_decision(r) -> void:
	decision_provided.emit(r)


func pick(seat: int, ctx: String, title: String, options: Array, extra := {}) -> int:
	var req := {"type": "pick", "ctx": ctx, "title": title, "options": options}
	for k in extra:
		req[k] = extra[k]
	var c = await decide(seat, req)
	return clampi(int(c) if (c is int or c is float) else 0, 0, options.size() - 1)


func yesno(seat: int, ctx: String, title: String, extra := {}, no_label := "No", yes_label := "Sì") -> bool:
	return await pick(seat, ctx, title, [{"label": no_label}, {"label": yes_label}], extra) == 1


func pick_cell(seat: int, ctx: String, title: String, allowed: Array, skip := false, extra := {}) -> Vector2i:
	if allowed.is_empty():
		return Vector2i(-999, -999)
	var req := {"type": "cell", "ctx": ctx, "title": title, "allowed": allowed, "skip": skip}
	for k in extra:
		req[k] = extra[k]
	var c = await decide(seat, req)
	if c is Vector2i and allowed.has(c):
		return c
	if skip:
		return Vector2i(-999, -999)
	return allowed[0]


func pick_num(seat: int, ctx: String, title: String, lo: int, hi: int, def: int, extra := {}) -> int:
	if hi <= lo:
		return lo
	var req := {"type": "num", "ctx": ctx, "title": title, "min": lo, "max": hi, "def": def}
	for k in extra:
		req[k] = extra[k]
	var c = await decide(seat, req)
	return clampi(int(c) if (c is int or c is float) else def, lo, hi)


# ================================================================ svolgimento

func run() -> void:
	log_msg("— Tindaya: modalità %s, difficoltà %s, %d giocator%s —" % ["Dominio" if dominio() else "Alleanza", ["bassa", "media", "alta"][diff], n, "e" if n == 1 else "i"])
	await _initial_settlements()
	_initial_conquistadores()
	if solo:
		_solo_setup()
	for e in [1, 2, 3]:
		era = e
		await _strategy()
		if game_over:
			return
		await _actions()
		if game_over:
			return
		var go_on: bool = await _end_era()
		if game_over:
			return
		if not go_on:
			break
	_final()


func _initial_settlements() -> void:
	phase = "setup"
	for round_i in 2:
		for s in turn_order:
			var cr: int = players[s]["start_crafts"][round_i]
			var kind: String = D.SETTLE[cr]
			var allowed := []
			for c in cells:
				var cl: Dictionary = cells[c]
				if cl["t"] == D.SETTLE_TERRAIN[kind] and cl["set"] == "" and nat_total(c) == 0:
					allowed.append(c)
			var c: Vector2i = await pick_cell(s, "start", "Dove piazzi il tuo %s iniziale?" % D.SETTLE_NAME[kind].to_lower(), allowed, false, {"kind": kind})
			_collect_raw(s, c, true)
			_make_settlement(c, kind)
			add_nat(c, s, 1, 0)
			if kind == "gregge" or kind == "suini":
				var k := "capra" if kind == "gregge" else "suino"
				var q := mini(2, animal_res[k])
				animal_res[k] -= q
				cells[c]["anim"] = q
			log_msg("%s piazza %s." % [pname(s), cell_name(c)])
			changed.emit()
	# paesani iniziali: 3 (4 per i Tedote) distribuiti fra i propri insediamenti
	for s in turn_order:
		var mine := []
		for c in cells:
			if cells[c]["nat"][s][0] > 0:
				mine.append(c)
		var k := 4 if D.TRIBES[players[s]["tribe"]]["name"] == "Tedote" else 3
		for i in k:
			var c: Vector2i = await pick_cell(s, "start_pae", "Dove metti il paesano %d di %d?" % [i + 1, k], mine)
			add_nat(c, s, 0, 1)
			players[s]["pae_res"] -= 1
			changed.emit()


func _make_settlement(c: Vector2i, kind: String) -> void:
	cells[c]["set"] = kind
	set_res[kind] -= 1


func _initial_conquistadores() -> void:
	var d := rng.randi_range(1, 8)
	var isl := islands()
	var vid: int = d
	var cand := []
	for t in ["forest", "coast", "mountain"]:
		for c in island_cells(isl, vid):
			if cells[c]["t"] == t and cells[c]["set"] == "" and nat_total(c) == 0:
				cand.append(c)
		if not cand.is_empty():
			break
	if cand.is_empty():
		return
	var c: Vector2i = cand[rng.randi_range(0, cand.size() - 1)]
	cells[c]["raw"] = {}
	_place_fort(c, 2)
	log_msg("Il dado indica il vulcano %d: i conquistadores costruiscono un fortino su %s." % [d, cell_name(c)])


func _place_fort(c: Vector2i, q: int) -> void:
	var cl: Dictionary = cells[c]
	if cl["set"] != "":
		cl["ftile"] = cl["set"]
		cl["set"] = ""
	else:
		var best := "pesca"
		for k in set_res:
			if set_res[k] > set_res[best]:
				best = k
		cl["ftile"] = best
		set_res[best] = maxi(0, set_res[best] - 1)
	cl["fort"] = true
	q = mini(q, conq_res)
	cl["conq"] = q
	conq_res -= q
	cl["anim"] = 0


func _remove_fort(c: Vector2i) -> void:
	var cl: Dictionary = cells[c]
	conq_res += cl["conq"]
	cl["conq"] = 0
	cl["fort"] = false
	if cl["ftile"] != "":
		set_res[cl["ftile"]] += 1
	cl["ftile"] = ""


func _remove_settlement(c: Vector2i, animals_die := false) -> void:
	var cl: Dictionary = cells[c]
	if cl["set"] == "":
		return
	if cl["anim"] > 0:
		var k := anim_kind(c)
		if animals_die:
			animal_res[k] += cl["anim"]
		else:
			wild[k] += cl["anim"]
		cl["anim"] = 0
	set_res[cl["set"]] += 1
	cl["set"] = ""


func _solo_setup() -> void:
	var card: int = proph_deck[0]
	var nums := [D.PROPHECY[card]["M"][0], D.PROPHECY[card]["T"][0], D.PROPHECY[card]["A"][0]]
	var isl := islands()
	var plan := [["suini", "forest"], ["pesca", "coast"]]
	for i in 2:
		var cand := []
		for c in island_cells(isl, nums[i]):
			if cells[c]["t"] == plan[i][1] and cells[c]["set"] == "" and nat_total(c) == 0 and cells[c]["conq"] == 0:
				cand.append(c)
		if cand.is_empty():
			continue
		var c: Vector2i = cand[rng.randi_range(0, cand.size() - 1)]
		cells[c]["raw"] = {}
		_make_settlement(c, plan[i][0])
		cells[c]["neutral"] = 1
		if plan[i][0] == "suini":
			cells[c]["anim"] = 2
			animal_res["suino"] -= 2
		log_msg("Insediamento neutrale: %s." % cell_name(c))
	var cand2 := []
	for t in ["forest", "coast"]:
		for c in island_cells(isl, nums[2]):
			if cells[c]["t"] == t and cells[c]["set"] == "" and nat_total(c) == 0 and cells[c]["conq"] == 0:
				cand2.append(c)
		if not cand2.is_empty():
			break
	if not cand2.is_empty():
		var c: Vector2i = cand2[rng.randi_range(0, cand2.size() - 1)]
		cells[c]["raw"] = {}
		_place_fort(c, 2)
		log_msg("Fortino aggiuntivo su %s." % cell_name(c))
	_shuffle(proph_deck)


# ================================================================ A. fase strategica

func event_seq() -> Array:
	if era < 1:
		return []
	return D.EVENTS[era][events[era - 1]]["seq"]


func _strategy() -> void:
	phase = "strategy"
	log_msg("══ Era %d — fase strategica ══" % era)
	figs = {}
	# Tihuya: un idolo a inizio era
	for s in n:
		if D.TRIBES[players[s]["tribe"]]["name"] == "Tihuya":
			_gain_idol(s, "Tihuya")
		players[s]["majos"] = false
		players[s]["passed"] = false
	# 1.1 navi
	for k in ["W", "G", "B"]:
		if k in event_seq():
			var d := rng.randi_range(1, 8)
			figs[k] = base_at[d]["a"]
			log_msg("Nave %s: il dado dà %d, si piazza sull'abisso %d." % [D.SHIP_NAME[k], d, d])
	# profezie
	prophecy = proph_deck.pop_back() if not proph_deck.is_empty() else 0
	proph_known = false
	cat_known = {"A": false, "M": false}
	var seers := 2 if era == 1 else fire_hand.size()
	if seers == 2:
		_reveal_tibiabin()
		_reveal_tamonante()
	elif seers == 1:
		var s: int = fire_hand[0]
		var ch := await pick(s, "seer", "Hai dato il fuoco a un solo veggente: quale profezia vuoi conoscere?",
			[{"label": "Tibiabin: dove avverranno le catastrofi"}, {"label": "Tamonante: quali catastrofi manderanno gli dèi"}])
		if ch == 0:
			_reveal_tibiabin()
		else:
			_reveal_tamonante()
	else:
		if era > 1:
			log_msg("Nessun fuoco: i veggenti tacciono. Le catastrofi resteranno ignote fino alla fine dell'era.")
	fire_hand = []
	changed.emit()
	# 3. obiettivi segreti (dominio, ere 1 e 2)
	if dominio() and era <= 2:
		await _secret_objectives()
	phase = "strategy"
	changed.emit()


func _reveal_tibiabin() -> void:
	proph_known = true
	var seq := event_seq()
	var pr: Dictionary = D.PROPHECY[prophecy]
	for k in ["M", "T", "A", "E"]:
		if k in seq:
			var num: int = pr[k][era - 1]
			if not base_at.has(num):
				continue
			var pos: Vector2i = base_at[num]["a"] if k == "T" else base_at[num]["v"]
			if k != "T" and (not cells.has(pos) or cells[pos]["t"] != "volcano"):
				log_msg("La profezia indica il vulcano %d, che non esiste più: %s non avverrà." % [num, D.EV_NAME[k].to_lower()])
				continue
			figs[k] = pos
	log_msg("Tibiabin legge il fumo: %s." % ", ".join(_fig_summary()))


func _fig_summary() -> Array:
	var out := []
	for k in ["M", "T", "A", "E"]:
		if figs.has(k):
			out.append("%s su %s %d" % [D.EV_NAME[k], "abisso" if k == "T" else "vulcano", cells[figs[k]]["n"]])
	return out


func _reveal_tamonante() -> void:
	cat_known = {"A": true, "M": true}
	log_msg("Tamonante vede nel fumo: Acoran manderà «%s», Moneiba «%s»." % [cur_cat("A")["name"], cur_cat("M")["name"]])


func cur_cat(g: String) -> Dictionary:
	var i: int = cat_cards[g][mini(era - 1, 2)]
	return D.CAT_A[i] if g == "A" else D.CAT_M[i]


func _secret_objectives() -> void:
	for s in priority():
		if secret_deck.size() < 2 or score_tokens.is_empty():
			break
		var cards := [secret_deck.pop_back(), secret_deck.pop_back()]
		var opts := []
		for c in cards:
			opts.append({"label": D.SECRET[c]["name"], "card": c})
		var i := await pick(s, "secret", "Scegli l'obiettivo segreto da tenere", opts, {"cards": cards, "secret": true})
		var keep: int = cards[i]
		var topts := []
		var vals := []
		for t in score_tokens:
			if not vals.has(t):
				vals.append(t)
		vals.sort()
		for v in vals:
			topts.append({"label": "%+d" % v, "v": v})
		var ti := await pick(s, "token", "Scegli il segnalino punteggio per «%s»" % D.SECRET[keep]["name"], topts, {"card": keep, "secret": true})
		var tv: int = topts[ti]["v"]
		score_tokens.erase(tv)
		players[s]["secrets"].append({"card": keep, "tok": tv})
		log_msg("%s sceglie un obiettivo segreto con segnalino %+d." % [pname(s), tv])


# ================================================================ B. fase azioni

func _actions() -> void:
	phase = "actions"
	log_msg("══ Era %d — fase azioni ══" % era)
	for s in n:
		players[s]["passed"] = false
	var guard := 0
	while true:
		var any := false
		for s in turn_order:
			if players[s]["passed"]:
				continue
			any = true
			acting = s
			await _turn(s)
			if game_over:
				return
		guard += 1
		if not any or guard > 200:
			break
	acting = -1
	if OS.get_environment("TD_DEBUG") != "":
		for o in offer_needs():
			var h := []
			for q in n:
				h.append(_offer_have(q, o["good"]))
			log_msg("   [debug] manca %s %s: %d, i giocatori hanno %s" % [o["g"], o["good"], o["need"], str(h)])
		for q in n:
			log_msg("   [debug] %s avanza %d cubi, %d cilindri" % [pname(q), players[q]["cubes"], players[q]["cyl"]])


## Azioni possibili per un giocatore (done = azioni già fatte in questo turno).
func legal_actions(s: int, done: int) -> Array:
	var p: Dictionary = players[s]
	var out := []
	var toks := []
	if p["cubes"] > 0:
		toks.append("cube")
	if p["cyl"] > 0:
		toks.append("cyl")
	for c in 4:
		if not p["known"][c]:
			continue
		for t in toks:
			if not p["strip"]["dev"][c] and _can_develop(s, c):
				out.append({"k": "dev", "c": c, "tok": t})
			if not p["strip"]["prod"][c] and _has_settlement_or_goods(s, c):
				out.append({"k": "prod", "c": c, "tok": t})
	for t in toks:
		if not p["cave"] and _can_pay(s, D.CAVE_COST):
			out.append({"k": "cave", "tok": t})
		out.append({"k": "explore", "tok": t})
	for i in p["idols"]:
		var key: String = D.IDOLS[i]["key"]
		if D.IDOLS[i]["when"] == "a" and _idol_usable(s, i):
			out.append({"k": "idol", "i": i})
		if key != "solidarieta" or true:
			out.append({"k": "sell", "i": i})
	for m in market:
		if _can_pay(s, _market_cost(s, m)):
			out.append({"k": "buy", "m": m})
	if D.TRIBES[p["tribe"]]["name"] == "Majos" and not p["majos"]:
		out.append({"k": "majos"})
	if done == 0:
		out.append({"k": "pass"})
	else:
		out.append({"k": "end"})
	return out


func _turn(s: int) -> void:
	var done := 0
	while done < 2:
		var legal := legal_actions(s, done)
		var r = await decide(s, {"type": "turn", "ctx": "turn", "title": "Era %d — scegli %s azione" % [era, "la prima" if done == 0 else "la seconda"], "legal": legal, "done": done})
		var a: Dictionary = r if r is Dictionary else {"k": "pass" if done == 0 else "end"}
		if not _legal_has(legal, a):
			a = {"k": "pass" if done == 0 else "end"}
		if a["k"] == "pass":
			players[s]["passed"] = true
			log_msg("%s passa." % pname(s))
			changed.emit()
			return
		if a["k"] == "end":
			return
		await _do_action(s, a)
		done += 1
		changed.emit()
		if game_over:
			return


func _legal_has(legal: Array, a: Dictionary) -> bool:
	for l in legal:
		var same := true
		for k in l:
			if not a.has(k) or str(a[k]) != str(l[k]):
				same = false
				break
		if same:
			return true
	return false


func _use_token(s: int, tok: String) -> int:
	var p: Dictionary = players[s]
	if tok == "cyl":
		p["cyl"] -= 1
		return 2
	p["cubes"] -= 1
	p["cubes_used"] = int(p.get("cubes_used", 0)) + 1
	return 1


func _do_action(s: int, a: Dictionary) -> void:
	var p: Dictionary = players[s]
	match a["k"]:
		"dev":
			var times := _use_token(s, a["tok"])
			p["strip"]["dev"][a["c"]] = true
			for t in times:
				if not _can_develop(s, a["c"]):
					break
				await _develop(s, a["c"])
		"prod":
			var times := _use_token(s, a["tok"])
			p["strip"]["prod"][a["c"]] = true
			for t in times:
				await _produce(s, a["c"], t)
		"cave":
			_use_token(s, a["tok"])
			_pay(s, D.CAVE_COST)
			p["cave"] = true
			p["cyl"] += 1
			log_msg("%s costruisce la seconda caverna e ottiene un cilindro." % pname(s))
		"explore":
			var times := _use_token(s, a["tok"])
			for t in times:
				await explore(s, "esplorazione %d di %d" % [t + 1, times] if times > 1 else "esplorazione")
				if game_over:
					return
		"idol":
			await _use_idol(s, a["i"])
		"sell":
			p["idols"].erase(a["i"])
			p["idols_out"].append({"i": a["i"], "sold": true})
			var opts := []
			for g in D.GOOD_ORDER:
				opts.append({"label": D.GOODS[g]["name"], "g": g})
			var gi := await pick(s, "sell", "Vendi «%s»: scegli una risorsa" % D.IDOLS[a["i"]]["name"], opts, {"goods": true})
			p["res"][opts[gi]["g"]] += 1
			log_msg("%s vende un idolo e prende 1 %s." % [pname(s), D.GOODS[opts[gi]["g"]]["name"].to_lower()])
		"buy":
			await _buy(s, a["m"])
		"majos":
			p["majos"] = true
			await offer_flow(s, Vector2i(-999, -999), true)


# ---------------------------------------------------------------- risorse

func _can_pay(s: int, cost: Array) -> bool:
	var need := {}
	for g in cost:
		need[g] = need.get(g, 0) + 1
	for g in need:
		if players[s]["res"].get(g, 0) < need[g]:
			return false
	return true


func _pay(s: int, cost: Array) -> void:
	for g in cost:
		players[s]["res"][g] -= 1


func _inv_cost(s: int, c: int, lvl: int) -> Array:
	var cost: Array = D.INV[c][lvl]["cost"].duplicate()
	if lvl == 1 and D.TRIBES[players[s]["tribe"]]["name"] == "Arucas":
		# una materia prima in meno: quella che manca o la più scarsa
		var best := 0
		for i in cost.size():
			if players[s]["res"][cost[i]] < players[s]["res"][cost[best]]:
				best = i
		cost.remove_at(best)
	return cost


func next_inv(s: int, c: int) -> int:
	var inv: Array = players[s]["inv"][c]
	if not inv[0]:
		return 0
	if not inv[1]:
		return 1
	return -1


func _can_develop(s: int, c: int) -> bool:
	var lvl := next_inv(s, c)
	return lvl >= 0 and _can_pay(s, _inv_cost(s, c, lvl))


func _has_settlement_or_goods(s: int, c: int) -> bool:
	return players[s]["known"][c]


func _develop(s: int, c: int) -> void:
	var lvl := next_inv(s, c)
	_pay(s, _inv_cost(s, c, lvl))
	players[s]["inv"][c][lvl] = true
	players[s]["cyl"] += 1
	log_msg("%s sviluppa %s e ottiene un cilindro." % [pname(s), D.INV[c][lvl]["name"]])
	fx.emit("develop", {"p": s, "c": c, "lvl": lvl})


func inv_count(s: int) -> int:
	var t := 0
	for c in 4:
		for l in 2:
			if players[s]["inv"][c][l]:
				t += 1
	return t


func inv2_count(s: int) -> int:
	var t := 0
	for c in 4:
		if players[s]["inv"][c][1]:
			t += 1
	return t


## Una produzione di un mestiere (idx: 0 la prima, 1 la seconda con un cilindro).
func _produce(s: int, c: int, idx := 0) -> void:
	var p: Dictionary = players[s]
	var res: Dictionary = p["res"]
	var got := {}
	var tn: String = D.TRIBES[p["tribe"]]["name"]
	var kind: String = D.SETTLE[c]
	var mine := controlled(s, kind)
	match c:
		0:
			var pae := 0
			for x in mine:
				pae += cells[x]["nat"][s][1]
			got["pesce"] = pae
			if p["inv"][0][0]:
				got["sale"] = mine.size() + (1 if tn == "Orone" else 0)
		1:
			got["letame"] = mine.size()
			if p["inv"][1][0]:
				var avail := 0
				for x in mine:
					avail += cells[x]["anim"]
				if avail > 0:
					var k := await pick_num(s, "slaughter", "Quanti suini macelli? (1 stinco ciascuno)", 0, avail, 0, {"craft": c})
					got["stinco"] = k
					_slaughter(s, mine, k)
		2:
			var goats := 0
			for x in mine:
				goats += cells[x]["anim"]
			got["latte"] = goats
			if p["inv"][2][0] and goats > 0:
				var k := await pick_num(s, "slaughter", "Quante capre macelli? (1 corno e 1 carne ciascuna)", 0, goats, 0, {"craft": c})
				got["corno"] = k
				got["carne_capra"] = k
				_slaughter(s, mine, k)
		3:
			var pae := 0
			for x in mine:
				pae += cells[x]["nat"][s][1]
			got["fico"] = pae
			if p["inv"][3][0]:
				got["paglia"] = mine.size() + (1 if tn == "Taoro" else 0)
				got["cereali"] = mine.size()
	var parts := []
	for g in got:
		if got[g] > 0:
			res[g] += got[g]
			parts.append("%d %s" % [got[g], D.GOODS[g]["name"].to_lower()])
	log_msg("%s produce (%s)%s." % [pname(s), D.CRAFT_SHORT[c], (": " + ", ".join(parts)) if not parts.is_empty() else ": niente"])
	fx.emit("produce", {"p": s, "c": c, "got": got})
	# conversione in cibo non deperibile
	if p["inv"][c][1]:
		var cv: Dictionary = D.CONVERT[c]
		if res[cv["from"]] > 0 and res[cv["pay"]] > 0:
			var q := await pick_num(s, "convert", "Paghi 1 %s per trasformare %s in %s: quante unità? (0 = nessuna)" % [D.GOODS[cv["pay"]]["name"].to_lower(), D.GOODS[cv["from"]]["name"].to_lower(), D.GOODS[cv["to"]]["name"].to_lower()], 0, res[cv["from"]], res[cv["from"]], {"craft": c})
			if q > 0:
				res[cv["pay"]] -= 1
				res[cv["from"]] -= q
				res[cv["to"]] += q
				log_msg("   e trasforma %d %s in %s." % [q, D.GOODS[cv["from"]]["name"].to_lower(), D.GOODS[cv["to"]]["name"].to_lower()])


func _slaughter(s: int, mine: Array, k: int) -> void:
	# macella prima dagli insediamenti più popolosi, lasciando se possibile 2 capi
	var left := k
	while left > 0:
		var best := Vector2i(-999, -999)
		var bv := -1
		for x in mine:
			if cells[x]["anim"] > bv:
				bv = cells[x]["anim"]
				best = x
		if bv <= 0:
			break
		cells[best]["anim"] -= 1
		animal_res[anim_kind(best)] += 1
		left -= 1


func food_value(s: int) -> int:
	var t := 0
	for g in D.GOODS:
		t += players[s]["res"][g] * int(D.GOODS[g].get("food", 0))
	return t


func fire_units(s: int) -> int:
	var t := 0
	for g in FIRE:
		t += players[s]["res"][g]
	return t


func weapons(s: int) -> int:
	return players[s]["res"]["corno"] + players[s]["res"]["ossidiana"]


## Spende un'arma (prima i corni, poi l'ossidiana).
func spend_weapon(s: int) -> void:
	if players[s]["res"]["corno"] > 0:
		players[s]["res"]["corno"] -= 1
	elif players[s]["res"]["ossidiana"] > 0:
		players[s]["res"]["ossidiana"] -= 1


## Spende k unità di fuoco: prima ciò che serve meno (letame, paglia, poi legno).
func spend_fire(s: int, k: int) -> void:
	for g in ["letame", "paglia", "legno"]:
		while k > 0 and players[s]["res"][g] > 0:
			players[s]["res"][g] -= 1
			k -= 1


# ---------------------------------------------------------------- idoli e mercato

func _gain_idol(s: int, why := "") -> void:
	if idol_deck.is_empty():
		return
	var i: int = idol_deck.pop_back()
	players[s]["idols"].append(i)
	log_msg("   %s ottiene un idolo%s." % [pname(s), (" (" + why + ")") if why != "" else ""])


func _market_cost(s: int, m: int) -> Array:
	var cost: Array = D.MARKET[m]["cost"].duplicate()
	if D.TRIBES[players[s]["tribe"]]["name"] == "Jandia":
		var best := 0
		for i in cost.size():
			if players[s]["res"][cost[i]] < players[s]["res"][cost[best]]:
				best = i
		cost.remove_at(best)
	return cost


func _buy(s: int, m: int) -> void:
	_pay(s, _market_cost(s, m))
	market.erase(m)
	players[s]["market"].append(m)
	var key: String = D.MARKET[m]["key"]
	log_msg("%s compra al mercato: %s." % [pname(s), D.MARKET[m]["name"]])
	if key == "recipiente":
		players[s]["recipiente"] = true
	elif key == "idolo":
		_gain_idol(s, "mercato")
	elif key == "muro":
		await _place_wall(s)


func _place_wall(s: int) -> void:
	var allowed := []
	for c in cells:
		if is_terrain(c) and present(c, s) and not cells[c]["wall"]:
			allowed.append(c)
	if allowed.is_empty():
		log_msg("   Nessun terreno dove costruire il muro: va perso.")
		return
	var c := await pick_cell(s, "wall", "Su quale terreno costruisci il muro?", allowed)
	cells[c]["wall"] = true
	log_msg("   Muro costruito su %s." % cell_name(c))


func _idol_usable(s: int, i: int) -> bool:
	var key: String = D.IDOLS[i]["key"]
	var p: Dictionary = players[s]
	match key:
		"produzione":
			for c in 4:
				if p["known"][c]:
					return true
			return false
		"movimento", "ira", "materie", "fert_bestiame", "fert_paesani":
			return true
		"offerta":
			return true
		"apprendimento":
			return not _learnable(s).is_empty()
		"relitto":
			for k in ["W", "G", "B"]:
				if figs.has(k):
					return true
			return false
		"dislocazione":
			return figs.has("A") or figs.has("M")
		"cancellazione", "visioni":
			for q in n:
				if not players[q]["secrets"].is_empty() and (q != s or key == "cancellazione"):
					return true
			return false
	return false


func _expose(s: int, i: int) -> void:
	players[s]["idols"].erase(i)
	players[s]["idols_out"].append({"i": i, "sold": false})


func _use_idol(s: int, i: int) -> void:
	var key: String = D.IDOLS[i]["key"]
	_expose(s, i)
	log_msg("%s espone %s." % [pname(s), D.IDOLS[i]["name"]])
	match key:
		"produzione":
			var opts := []
			for c in 4:
				if players[s]["known"][c]:
					opts.append({"label": D.CRAFTS[c], "c": c})
			var k := await pick(s, "idol_prod", "Quale mestiere fai produrre?", opts)
			await _produce(s, opts[k]["c"])
		"movimento":
			await explore(s, "esplorazione dell'idolo")
		"ira":
			var opts := [{"label": "Acoran (ira %d)" % ira["A"], "g": "A"}, {"label": "Moneiba (ira %d)" % ira["M"], "g": "M"}]
			var k := await pick(s, "idol_ira", "Di quale dio diminuisci l'ira?", opts)
			var g: String = opts[k]["g"]
			ira[g] = maxi(0, ira[g] - 1)
			log_msg("   L'ira di %s scende." % ("Acoran" if g == "A" else "Moneiba"))
			_gain_idol(s, "ira divina")
		"materie":
			for t in 2:
				var opts := [{"label": "Nessuno"}]
				for k in ["legno", "argilla", "min"]:
					if players[s]["raw"][k] > 0:
						opts.append({"label": {"legno": "Legno", "argilla": "Argilla", "min": "Minerali"}[k], "k": k})
				if opts.size() == 1:
					break
				var ch := await pick(s, "idol_raw", "Quale segnalino materia prima rimuovi?", opts)
				if ch == 0:
					break
				players[s]["raw"][opts[ch]["k"]] -= 1
		"fert_paesani":
			_reproduce_pae(s)
		"fert_bestiame":
			_reproduce_anim(s)
		"offerta":
			await _idol_offer(s, D.IDOLS[i].get("god", "AM"))
		"apprendimento":
			var l := _learnable(s)
			var opts := []
			for c in l:
				opts.append({"label": D.CRAFTS[c], "c": c})
			var k := await pick(s, "idol_learn", "Quale mestiere apprendi?", opts)
			_learn(s, opts[k]["c"])
		"relitto":
			var opts := []
			for k in ["W", "G", "B"]:
				if figs.has(k):
					opts.append({"label": "Nave " + D.SHIP_NAME[k], "k": k})
			var k := await pick(s, "idol_ship", "Quale nave rimuovi?", opts)
			figs.erase(opts[k]["k"])
			log_msg("   La nave %s affonda: non ci sarà la sua invasione." % D.SHIP_NAME[opts[k]["k"]])
		"dislocazione":
			var opts := []
			for g in ["A", "M"]:
				if figs.has(g):
					opts.append({"label": "Acoran" if g == "A" else "Moneiba", "g": g})
			var k := await pick(s, "idol_disl", "Quale figura sposti?", opts)
			var g: String = opts[k]["g"]
			var allowed := []
			for c in cells:
				if cells[c]["t"] == "volcano" and c != figs[g]:
					allowed.append(c)
			var c := await pick_cell(s, "idol_disl_to", "Su quale vulcano sposti %s?" % opts[k]["label"], allowed)
			figs[g] = c
			log_msg("   %s si sposta sul vulcano %d." % [opts[k]["label"], cells[c]["n"]])
		"cancellazione":
			var opts := []
			for q in n:
				for j in players[q]["secrets"].size():
					opts.append({"label": "%s, obiettivo %d (%+d)" % [pname(q), j + 1, players[q]["secrets"][j]["tok"]], "q": q, "j": j})
			var k := await pick(s, "idol_cancel", "Quale obiettivo segreto scarti?", opts)
			players[opts[k]["q"]]["secrets"].remove_at(opts[k]["j"])
			log_msg("   Un obiettivo segreto di %s viene scartato." % pname(opts[k]["q"]))
		"visioni":
			var opts := []
			for q in n:
				if q == s:
					continue
				for j in players[q]["secrets"].size():
					opts.append({"label": "%s, obiettivo %d (%+d)" % [pname(q), j + 1, players[q]["secrets"][j]["tok"]], "q": q, "j": j})
			var k := await pick(s, "idol_vision", "Quale obiettivo segreto guardi?", opts)
			var q: int = opts[k]["q"]
			var sec: Dictionary = players[q]["secrets"][opts[k]["j"]]
			if not players[s]["secrets"].is_empty():
				var o2 := [{"label": "Non scambiare"}]
				for j in players[s]["secrets"].size():
					o2.append({"label": "Scambia con il tuo segnalino %+d" % players[s]["secrets"][j]["tok"], "j": j})
				var k2 := await pick(s, "idol_vision2", "Vedi: «%s» con %+d. Scambi i segnalini?" % [D.SECRET[sec["card"]]["name"], sec["tok"]], o2, {"secret": true})
				if k2 > 0:
					var mine: Dictionary = players[s]["secrets"][o2[k2]["j"]]
					var t: int = mine["tok"]
					mine["tok"] = sec["tok"]
					sec["tok"] = t
					log_msg("   %s scambia un segnalino punteggio con %s." % [pname(s), pname(q)])


func _idol_offer(s: int, gods: String) -> void:
	var opts := []
	for g in gods:
		for slot in D.OFFER_SLOTS[era]:
			var good: String = D.OFFERINGS[off_cards[g][era - 1]][slot]
			var have := _offer_total(g, good)
			if have < n:
				opts.append({"label": "%s: %s (%d/%d)" % ["Acoran" if g == "A" else "Moneiba", _good_name(good), have, n], "g": g, "good": good})
	if opts.is_empty():
		return
	var k := await pick(s, "idol_offer", "Quale richiesta soddisfi per intero?", opts)
	var g: String = opts[k]["g"]
	var good: String = opts[k]["good"]
	var add := n - _offer_total(g, good)
	_offer_add(g, good, s, add)
	log_msg("   %s soddisfa la richiesta di %s per %s." % [pname(s), _good_name(good), "Acoran" if g == "A" else "Moneiba"])


func _good_name(g: String) -> String:
	if g == "capra":
		return "capre"
	if g == "suino":
		return "suini"
	return D.GOODS[g]["name"].to_lower()


# ================================================================ esplorazione

## Una esplorazione: fino a 3 movimenti (4 per gli Agana), poi le azioni opzionali.
func explore(s: int, label := "esplorazione") -> void:
	var moves := 4 if D.TRIBES[players[s]["tribe"]]["name"] == "Agana" else 3
	explore_ctx = {"p": s, "left": moves, "ends": [], "frozen": [], "transit": []}
	log_msg("%s: %s." % [pname(s), label])
	var fails := 0
	while explore_ctx["left"] > 0:
		var r = await decide(s, {"type": "move", "ctx": "move", "title": "Esplorazione: movimento %d di %d" % [moves - explore_ctx["left"] + 1, moves], "left": explore_ctx["left"]})
		if not (r is Dictionary) or r.get("done", false):
			if _transit_bad(s).is_empty():
				break
			# nativi in posizione non valida: l'esplorazione non può finire così
			if (r is Dictionary and r.get("force", false)) or players[s]["ai"] or fails > 2:
				_fix_transit(s)
				break
			fails += 1
			continue
		if not await _apply_move(s, r):
			fails += 1
			if fails > 4 and players[s]["ai"]:
				break
			continue
		explore_ctx["left"] -= 1
		changed.emit()
		if game_over:
			return
	_fix_transit(s)
	check_abandoned()
	changed.emit()
	await _optional_actions(s)
	explore_ctx = {}


## Paesani fermi dove non possono restare (insediamenti di altri o di mestieri sconosciuti).
func _transit_bad(s: int) -> Array:
	var out := []
	for c in explore_ctx.get("ends", []):
		if cells[c]["nat"][s][1] > 0 and not pae_can_end(s, c):
			out.append(c)
	return out


func _fix_transit(s: int) -> void:
	# ultimo rimedio: i paesani in posizione illegale tornano dove erano (restano fermi dove sono ma senza fermarsi)
	for c in _transit_bad(s):
		var q: int = cells[c]["nat"][s][1]
		var back: Vector2i = explore_ctx.get("origin", {}).get(c, Vector2i(-999, -999))
		if cells.has(back) and pae_can_end(s, back):
			cells[c]["nat"][s][1] -= q
			cells[back]["nat"][s][1] += q
		explore_ctx["ends"].erase(c)


## Un paesano può terminare l'esplorazione qui?
func pae_can_end(s: int, c: Vector2i) -> bool:
	var cl: Dictionary = cells[c]
	if cl["conq"] > 0:
		return false
	if cl["set"] == "":
		return true
	for q in n:
		if q != s and cl["nat"][q][1] > 0:
			return false
	if cl["neutral"] > 0:
		return false
	if not players[s]["known"][D.SETTLE_CRAFT[cl["set"]]]:
		# insediamento libero di un mestiere sconosciuto: no
		return false
	return true


func can_enter(s: int, c: Vector2i, nob: int, pae: int) -> bool:
	if not is_land(c):
		return false
	if cells[c]["conq"] > 0:
		return nob > 0
	return true


## Destinazioni di un gruppo: [{"to": cella, "sea": [imbarco, arrivo] o []}].
func move_dests(s: int, from: Vector2i, nob: int, pae: int) -> Array:
	var out := []
	if nob + pae <= 0:
		return out
	for c in nb(from):
		if can_enter(s, c, nob, pae):
			out.append({"to": c, "sea": []})
	if nob > 0 and nob + pae <= 5:
		var seen := {}
		for c in out:
			seen[c["to"]] = true
		var can_build: bool = players[s]["res"]["legno"] > 0 or players[s]["canoe_free"]
		for start in nb(from):
			if not is_water(start):
				continue
			if cells[start]["canoe"] <= 0 and not can_build:
				continue
			var finals := [start]
			for d in DIRS:
				var x: Vector2i = start + d
				while is_water(x):
					finals.append(x)
					x += d
			for f in finals:
				for land in nb(f):
					if land == from and f == start and false:
						continue
					if can_enter(s, land, nob, pae):
						var key := "%s" % land
						if not seen.has(land):
							seen[land] = true
							out.append({"to": land, "sea": [start, f]})
	return out


func _apply_move(s: int, m: Dictionary) -> bool:
	var from: Vector2i = m.get("from", Vector2i(-999, -999))
	var to: Vector2i = m.get("to", Vector2i(-999, -999))
	var nob := int(m.get("nob", 0))
	var pae := int(m.get("pae", 0))
	if not cells.has(from) or not cells.has(to):
		return false
	if explore_ctx["frozen"].has(from):
		return false
	var a: Array = cells[from]["nat"][s]
	if nob > a[0] or pae > a[1] or nob + pae <= 0 or nob < 0 or pae < 0:
		return false
	var dests := move_dests(s, from, nob, pae)
	var chosen := {}
	var sea: Array = m.get("sea", [])
	for d in dests:
		if d["to"] == to and (sea.is_empty() == d["sea"].is_empty()):
			chosen = d
			break
	if chosen.is_empty():
		for d in dests:
			if d["to"] == to:
				chosen = d
				break
	if chosen.is_empty():
		return false
	# paesani che si fermano dove non possono: solo se restano movimenti
	if pae > 0 and not pae_can_end(s, to) and cells[to]["conq"] == 0 and explore_ctx["left"] <= 1:
		return false
	if not chosen["sea"].is_empty():
		var st: Vector2i = chosen["sea"][0]
		var fin: Vector2i = chosen["sea"][1]
		if cells[st]["canoe"] <= 0:
			if players[s]["canoe_free"]:
				players[s]["canoe_free"] = false
				log_msg("   %s mette in mare la canoa degli Agana." % pname(s))
			else:
				players[s]["res"]["legno"] -= 1
				log_msg("   %s costruisce una canoa (1 legno)." % pname(s))
			cells[st]["canoe"] += 1
		cells[st]["canoe"] -= 1
		cells[fin]["canoe"] += 1
	a[0] -= nob
	a[1] -= pae
	add_nat(to, s, nob, pae)
	if not explore_ctx.has("origin"):
		explore_ctx["origin"] = {}
	if not explore_ctx["origin"].has(to):
		explore_ctx["origin"][to] = explore_ctx["origin"].get(from, from)
	if not explore_ctx["ends"].has(to):
		explore_ctx["ends"].append(to)
	if cells[from]["nat"][s][0] + cells[from]["nat"][s][1] == 0:
		explore_ctx["ends"].erase(from)
	fx.emit("move", {"p": s, "from": from, "to": to, "sea": chosen["sea"]})
	log_msg("   %s muove %s da %s a %s%s." % [pname(s), _grp(nob, pae), cell_name(from), cell_name(to), " via mare" if not chosen["sea"].is_empty() else ""])
	if cells[to]["conq"] > 0:
		await _reconquest(s, to)
		explore_ctx["frozen"].append(to)
	return true


func _grp(nob: int, pae: int) -> String:
	var parts := []
	if nob > 0:
		parts.append("%d nobil%s" % [nob, "e" if nob == 1 else "i"])
	if pae > 0:
		parts.append("%d paesan%s" % [pae, "o" if pae == 1 else "i"])
	return " e ".join(parts)


## Riconquista: battaglia contro i conquistadores di un fortino.
func _reconquest(s: int, c: Vector2i) -> void:
	var cl: Dictionary = cells[c]
	var a: Array = cl["nat"][s]
	var natives: int = a[0] + a[1]
	var enemies: int = cl["conq"]
	var w := weapons(s)
	log_msg("   Battaglia per il fortino: %d nativi contro %d conquistadores." % [natives, enemies])
	var can_win := natives >= enemies and w >= enemies
	var win := false
	if can_win:
		win = await yesno(s, "reconquest", "Riconquista: usi %d armi per vincere la battaglia?" % enemies, {"cell": c}, "No, mi arrendo", "Sì, combatto")
	if win:
		for i in enemies:
			spend_weapon(s)
		players[s]["prison"] += enemies
		cl["conq"] = 0
		cl["fort"] = false
		if cl["ftile"] != "":
			set_res[cl["ftile"]] += 1
		cl["ftile"] = ""
		log_msg("   %s vince: %d conquistadores prigionieri, il fortino è rimosso." % [pname(s), enemies])
		add_sol(s, 1, "battaglia vinta")
		fx.emit("battle", {"cell": c, "win": true})
	else:
		var hero := 0
		var maxh := mini(natives, mini(w, enemies))
		if maxh > 0:
			hero = await pick_num(s, "hero", "Battaglia persa: quante armi spendi per uccidere conquistadores? (diventi un eroe e ottieni un idolo)", 0, maxh, 0, {"cell": c})
		kill_all_player(c, s, "battaglia persa")
		if hero > 0:
			for i in hero:
				spend_weapon(s)
			cl["conq"] -= hero
			conq_res += hero
			log_msg("   %s muore da eroe uccidendo %d conquistadores." % [pname(s), hero])
			_gain_idol(s, "eroe")
			if cl["conq"] <= 0:
				_remove_fort(c)
		fx.emit("battle", {"cell": c, "win": false})


func kill_all_player(c: Vector2i, p: int, why: String) -> void:
	var a: Array = cells[c]["nat"][p]
	kill_nat(c, p, a[0], a[1], why)


# ---------------------------------------------------------------- azioni opzionali

func optional_legal(s: int) -> Array:
	var out := []
	var isl := islands()
	for c in explore_ctx.get("ends", []):
		if not cells.has(c) or not present(c, s):
			continue
		var cl: Dictionary = cells[c]
		var a: Array = cl["nat"][s]
		# raccogliere
		if not cl["raw"].is_empty() and _can_collect(s, c, isl):
			out.append({"k": "collect", "cell": c})
		# costruire (nobile)
		if a[0] > 0 and is_terrain(c) and cl["set"] == "" and cl["conq"] == 0:
			for kind in D.SETTLE:
				if D.SETTLE_TERRAIN[kind] == cl["t"] and players[s]["known"][D.SETTLE_CRAFT[kind]] and set_res[kind] > 0 and _build_ok(s, c, kind) and cl["raw"].is_empty():
					out.append({"k": "build", "cell": c, "set": kind})
		# radunare
		if cl["set"] in ["suini", "gregge"] and cl["anim"] == 0 and players[s]["known"][D.SETTLE_CRAFT[cl["set"]]] and controller(c) in [s, -1]:
			var k := anim_kind(c)
			var avail: int = wild[k] - (0 if dominio() else 1)
			if avail >= 1:
				out.append({"k": "herd", "cell": c, "q": 1})
			if avail >= 2:
				out.append({"k": "herd", "cell": c, "q": 2})
		# offrire (nobile sul vulcano)
		if a[0] > 0 and cl["t"] == "volcano" and _offer_possible(s) and not explore_ctx.get("offered", []).has(c):
			out.append({"k": "offer", "cell": c})
		# barattare / dote
		if not solo:
			for q in n:
				if q != s and present(c, q):
					out.append({"k": "barter", "cell": c, "with": q})
					if dote and cl["nat"][q][1] > 0:
						out.append({"k": "dote", "cell": c, "with": q})
		elif cl["neutral"] > 0 and a[0] > 0 and dote:
			out.append({"k": "dote", "cell": c, "with": -2})
	out.append({"k": "done"})
	return out


func _can_collect(s: int, c: Vector2i, isl: Dictionary) -> bool:
	var raw: Dictionary = cells[c]["raw"]
	var dep: String = "min" if raw["k"] in ["minini", "minvul"] else raw["k"]
	if players[s]["raw"][dep] >= D.RAW_LIMIT[diff]:
		return false
	if not dominio() and _last_token_of_island(c, isl):
		return false
	return true


func _last_token_of_island(c: Vector2i, isl: Dictionary) -> bool:
	var id = isl.get(c, -1)
	for x in island_cells(isl, id):
		if x != c and not cells[x]["raw"].is_empty():
			return false
	return true


func _build_ok(s: int, c: Vector2i, kind: String) -> bool:
	var cr: int = D.SETTLE_CRAFT[kind]
	var tribes := []
	for q in n:
		if cells[c]["nat"][q][1] > 0:
			tribes.append(q)
	if tribes.size() > 1:
		return false
	for q in tribes:
		if not players[q]["known"][cr]:
			return false
	return true


func _optional_actions(s: int) -> void:
	var guard := 0
	while guard < 30:
		guard += 1
		var legal := optional_legal(s)
		if legal.size() <= 1:
			return
		var r = await decide(s, {"type": "opt", "ctx": "opt", "title": "Azioni opzionali dell'esplorazione", "legal": legal})
		if not (r is Dictionary) or not _legal_has(legal, r) or r["k"] == "done":
			return
		var c: Vector2i = r["cell"]
		match r["k"]:
			"collect":
				_collect_raw(s, c)
			"build":
				_make_settlement(c, r["set"])
				log_msg("   %s costruisce %s." % [pname(s), cell_name(c)])
				fx.emit("build", {"cell": c})
			"herd":
				var k := anim_kind(c)
				var q: int = r["q"]
				wild[k] -= q
				cells[c]["anim"] += q
				log_msg("   %s raduna %d %s dalle terre selvagge." % [pname(s), q, "capre" if k == "capra" else "suini"])
				if wild[k] == 0:
					add_sol(s, -1, "ultimo animale selvatico")
			"offer":
				if not explore_ctx.has("offered"):
					explore_ctx["offered"] = []
				explore_ctx["offered"].append(c)
				await offer_flow(s, c, false)
			"barter":
				await _barter(s, r["with"], c)
			"dote":
				await _dote(s, r["with"], c)
		changed.emit()


func _collect_raw(s: int, c: Vector2i, setup := false) -> void:
	var raw: Dictionary = cells[c]["raw"]
	if raw.is_empty():
		return
	var isl := islands()
	var last := _last_token_of_island(c, isl)
	var res: Dictionary = players[s]["res"]
	var got := []
	match raw["k"]:
		"argilla":
			res["argilla"] += raw["v"]
			got.append("%d argilla" % raw["v"])
			players[s]["raw"]["argilla"] += 1
		"legno":
			var q: int = raw["v"] + maxi(1, era)
			res["legno"] += q
			got.append("%d legno" % q)
			players[s]["raw"]["legno"] += 1
		"minini", "minvul":
			var v: Array = raw["v"]
			res["ossidiana"] += v[0]
			res["pietra"] += v[1]
			var extra := 1 if D.TRIBES[players[s]["tribe"]]["name"] == "Ecero" else 0
			res["ossidiana"] += extra
			got.append("%d ossidiana e %d pietra" % [v[0] + extra, v[1]])
			players[s]["raw"]["min"] += 1
	cells[c]["raw"] = {}
	log_msg("   %s raccoglie: %s." % [pname(s), ", ".join(got)])
	if last and not setup:
		add_sol(s, -1, "ha esaurito le risorse dell'isola")


# ---------------------------------------------------------------- offerte

func _offer_total(g: String, good: String) -> int:
	var t := 0
	for v in offers[g].get(good, []):
		t += v
	return t


func _offer_add(g: String, good: String, s: int, q: int) -> void:
	if not offers[g].has(good):
		var arr := []
		for i in n:
			arr.append(0)
		offers[g][good] = arr
	offers[g][good][s] += q
	if first_offer[g] == -1 and q > 0:
		first_offer[g] = s
		_gain_idol(s, "prima offerta a %s" % ("Acoran" if g == "A" else "Moneiba"))


## Richieste ancora aperte: [{"g", "good", "need"}].
func offer_needs() -> Array:
	var out := []
	for g in ["A", "M"]:
		var card: Array = D.OFFERINGS[off_cards[g][era - 1]]
		for slot in D.OFFER_SLOTS[era]:
			var good: String = card[slot]
			var need := n - _offer_total(g, good)
			if need > 0:
				out.append({"g": g, "good": good, "need": need})
	return out


func _offer_possible(s: int) -> bool:
	for o in offer_needs():
		if _offer_have(s, o["good"]) > 0:
			return true
	if players[s]["prison"] > 0 and not offer_needs().is_empty():
		return true
	return false


## Quante unità di un bene il giocatore può offrire (beni nei depositi; bestiame dai suoi insediamenti).
func _offer_have(s: int, good: String) -> int:
	if good == "capra" or good == "suino":
		var t := 0
		for c in cells:
			if cells[c]["anim"] > 0 and anim_kind(c) == good and (controller(c) == s or (controller(c) == -1 and cells[c]["nat"][s][0] > 0)):
				t += cells[c]["anim"]
		return t
	return players[s]["res"].get(good, 0)


## Flusso di un'offerta: il giocatore indica quanto dà per ogni richiesta (anche sacrifici).
func offer_flow(s: int, at: Vector2i, majos: bool) -> void:
	var needs := offer_needs()
	if needs.is_empty():
		log_msg("   Le richieste degli dèi sono già tutte soddisfatte.")
		return
	var sac := {"prison": players[s]["prison"], "pae": 0, "nob": 0}
	if cells.has(at):
		sac["pae"] = cells[at]["nat"][s][1]
		sac["nob"] = maxi(0, cells[at]["nat"][s][0] - 1) if nob_on_map(s) > 1 else 0
		if pae_on_map(s) <= 1:
			sac["pae"] = 0
	var have := {}
	for o in needs:
		have[o["good"]] = _offer_have(s, o["good"])
	var r = await decide(s, {"type": "offer", "ctx": "offer", "title": "Offerte agli dèi" + (" (Majos: +1 dalla riserva)" if majos else ""),
		"needs": needs, "have": have, "sac": sac, "majos": majos})
	if not (r is Dictionary):
		return
	var gave := []
	var majos_left := majos
	for o in needs:
		var key: String = o["g"] + ":" + o["good"]
		var q := clampi(int(r.get(key, 0)), 0, o["need"])
		var avail: int = _offer_have(s, o["good"])
		q = mini(q, avail)
		var sq := clampi(int(r.get(key + ":sac", 0)), 0, o["need"] - q)
		# sacrifici
		var done_sac := 0
		for i in sq:
			if players[s]["prison"] > 0:
				players[s]["prison"] -= 1
				conq_res += 1
				done_sac += 1
			elif cells.has(at) and cells[at]["nat"][s][1] > 0 and pae_on_map(s) > 1:
				cells[at]["nat"][s][1] -= 1
				players[s]["pae_res"] += 1
				done_sac += 1
			elif cells.has(at) and cells[at]["nat"][s][0] > 1 and nob_on_map(s) > 1:
				cells[at]["nat"][s][0] -= 1
				players[s]["nob"] -= 1
				done_sac += 1
		if q > 0:
			if o["good"] == "capra" or o["good"] == "suino":
				_take_animals(s, o["good"], q)
			else:
				players[s]["res"][o["good"]] -= q
		var tot := q + done_sac
		if majos_left and tot > 0 and tot < o["need"]:
			tot += 1
			majos_left = false
		if tot > 0:
			_offer_add(o["g"], o["good"], s, tot)
			gave.append("%d %s a %s" % [tot, _good_name(o["good"]), "Acoran" if o["g"] == "A" else "Moneiba"])
	if majos_left:
		# il bonus dei Majos va sulla prima richiesta ancora aperta
		for o in offer_needs():
			_offer_add(o["g"], o["good"], s, 1)
			gave.append("1 %s (Majos)" % _good_name(o["good"]))
			break
	if gave.is_empty():
		log_msg("   %s non offre nulla." % pname(s))
	else:
		log_msg("   %s offre: %s." % [pname(s), ", ".join(gave)])
		fx.emit("offer", {"p": s})


func _take_animals(s: int, good: String, q: int) -> void:
	for c in cells:
		if q <= 0:
			break
		if cells[c]["anim"] > 0 and anim_kind(c) == good and (controller(c) == s or (controller(c) == -1 and cells[c]["nat"][s][0] > 0)):
			var t := mini(q, cells[c]["anim"])
			cells[c]["anim"] -= t
			animal_res[good] += t
			q -= t


# ---------------------------------------------------------------- baratto

func _barter(s: int, q: int, c: Vector2i) -> void:
	var r = await decide(s, {"type": "barter", "ctx": "barter", "title": "Baratto con %s (1:1)" % pname(q), "with": q, "cell": c})
	if not (r is Dictionary):
		return
	var give: Dictionary = r.get("give", {})
	var get_: Dictionary = r.get("get", {})
	var tg := 0
	var tr := 0
	for g in give:
		if not D.GOODS.has(g) or int(give[g]) < 0 or players[s]["res"][g] < int(give[g]):
			return
		tg += int(give[g])
	for g in get_:
		if not D.GOODS.has(g) or int(get_[g]) < 0 or players[q]["res"][g] < int(get_[g]):
			return
		tr += int(get_[g])
	if tg != tr or tg == 0:
		return
	var desc := "%s offre %s in cambio di %s" % [pname(s), _goods_txt(give), _goods_txt(get_)]
	var ok := await yesno(q, "barter_answer", desc + ". Accetti?", {"give": give, "get": get_, "from": s}, "Rifiuta", "Accetta")
	if not ok:
		log_msg("   %s: baratto rifiutato." % pname(q))
		return
	for g in give:
		players[s]["res"][g] -= int(give[g])
		players[q]["res"][g] += int(give[g])
	for g in get_:
		players[q]["res"][g] -= int(get_[g])
		players[s]["res"][g] += int(get_[g])
	log_msg("   Baratto: %s." % desc)


func _goods_txt(d: Dictionary) -> String:
	var parts := []
	for g in d:
		if int(d[g]) > 0:
			parts.append("%d %s" % [int(d[g]), D.GOODS[g]["name"].to_lower()])
	return ", ".join(parts)


## La dote: 3 risorse per adottare un paesano di un'altra tribù (o neutrale, in solitario).
func _dote(s: int, q: int, c: Vector2i) -> void:
	var tot := 0
	for g in D.GOODS:
		tot += players[s]["res"][g]
	if tot < 3 or players[s]["pae_res"] <= 0:
		return
	if q >= 0:
		if not await yesno(q, "dote_answer", "%s offre una dote di 3 risorse per adottare un tuo paesano. Accetti?" % pname(s), {"from": s}, "Rifiuta", "Accetta"):
			return
	var paid := 0
	var order := D.GOOD_ORDER.duplicate()
	order.sort_custom(func(a, b): return players[s]["res"][a] > players[s]["res"][b])
	for g in order:
		while paid < 3 and players[s]["res"][g] > 0:
			players[s]["res"][g] -= 1
			if q >= 0:
				players[q]["res"][g] += 1
			paid += 1
	if q >= 0:
		cells[c]["nat"][q][1] -= 1
		players[q]["pae_res"] += 1
	else:
		cells[c]["neutral"] -= 1
	cells[c]["nat"][s][1] += 1
	players[s]["pae_res"] -= 1
	log_msg("   %s paga la dote e adotta un paesano." % pname(s))


# ================================================================ C. fine era

func _end_era() -> bool:
	phase = "endera"
	log_msg("══ Era %d — fine dell'era ══" % era)
	_step_reproduce()
	_step_feed()
	_step_waste()
	_step_shelter()
	await _step_offerings()
	changed.emit()
	await _step_events()
	if game_over:
		return false
	_step_learn()
	check_abandoned()
	changed.emit()
	# sopravvivenza
	if ira["A"] >= 4 or ira["M"] >= 4:
		log_msg("L'ira degli dèi è al culmine: l'arcipelago è distrutto. Tutti perdono.")
		_finish({"lose": true, "why": "L'ira di %s ha raggiunto il culmine." % ("Acoran" if ira["A"] >= 4 else "Moneiba")})
		return false
	var surv := _survival_ok()
	if not surv["ok"]:
		log_msg("Condizioni di sopravvivenza non soddisfatte: %s. La partita finisce." % surv["why"])
		return false
	if era >= 3:
		return false
	await _step_fire()
	_maintenance()
	return true


func _step_reproduce() -> void:
	log_msg("1. Riproduzione.")
	for s in n:
		_reproduce_pae(s)
		_reproduce_anim(s)
	for k in ["capra", "suino"]:
		if wild[k] >= 2 and animal_res[k] > 0:
			wild[k] += 1
			animal_res[k] -= 1
	for c in cells:
		if cells[c]["conq"] >= 2 and conq_res > 0:
			cells[c]["conq"] += 1
			conq_res -= 1
	changed.emit()


func _reproduce_pae(s: int) -> void:
	var born := 0
	for c in cells:
		if cells[c]["set"] != "" and cells[c]["conq"] == 0 and cells[c]["nat"][s][1] >= 2 and players[s]["pae_res"] > 0:
			cells[c]["nat"][s][1] += 1
			players[s]["pae_res"] -= 1
			born += 1
	if born > 0:
		log_msg("   %s: nascono %d paesan%s." % [pname(s), born, "o" if born == 1 else "i"])


func _reproduce_anim(s: int) -> void:
	for c in cells:
		var cl: Dictionary = cells[c]
		if cl["anim"] >= 2 and (controller(c) == s or (controller(c) == -1 and cl["nat"][s][0] > 0)):
			var k := anim_kind(c)
			if animal_res[k] > 0:
				cl["anim"] += 1
				animal_res[k] -= 1


## Sfama i paesani: consuma prima i deperibili di valore più basso, poi il cibo conservato.
func feed_plan(s: int, need: int) -> Dictionary:
	var res: Dictionary = players[s]["res"]
	var use := {}
	var order := ["fico", "latte", "carne_capra", "pesce", "stinco", "pesce_aff", "formaggio", "carne_salata", "farina"]
	var left := need
	for g in order:
		var f: int = D.GOODS[g]["food"]
		while left > 0 and res[g] - use.get(g, 0) > 0:
			use[g] = use.get(g, 0) + 1
			left -= f
	return {"use": use, "short": maxi(0, left)}


func _step_feed() -> void:
	log_msg("2. Sfamare.")
	for s in priority():
		var need := pae_on_map(s)
		var plan := feed_plan(s, need)
		for g in plan["use"]:
			players[s]["res"][g] -= plan["use"][g]
		var short: int = plan["short"]
		if short > 0 and OS.get_environment("TD_DEBUG") != "":
			var ctl := []
			for c in controlled(s):
				ctl.append("%s:%d" % [cells[c]["set"], cells[c]["nat"][s][1]])
			log_msg("   [debug] %s conosce %s, controlla %s, risorse %s" % [pname(s), str(players[s]["known"]), ", ".join(ctl), str(players[s]["res"])])
		if short > 0:
			log_msg("   %s ha viveri per %d paesani su %d: %d restano senza cibo." % [pname(s), need - short, need, short])
			_kill_some_pae(s, short, "inedia")
			ira["M"] = mini(4, ira["M"] + 1)
			log_msg("   L'ira di Moneiba cresce.")
			add_sol(s, -short, "paesani morti di fame")


## Uccide k paesani scegliendo quelli la cui perdita pesa meno (prima fuori dagli insediamenti, poi dove sono in tanti).
func _kill_some_pae(s: int, k: int, why: String) -> void:
	while k > 0:
		var best := Vector2i(-999, -999)
		var bs := -999.0
		for c in cells:
			var q: int = cells[c]["nat"][s][1]
			if q <= 0:
				continue
			var sc := float(q)
			if cells[c]["set"] == "":
				sc += 10
			elif q == 1:
				sc -= 5
			if sc > bs:
				bs = sc
				best = c
		if not cells.has(best):
			return
		kill_nat(best, s, 0, 1, why)
		k -= 1


func _step_waste() -> void:
	log_msg("3. Rifiuti.")
	for s in n:
		var res: Dictionary = players[s]["res"]
		var w := 0
		for g in PERISH:
			w += res[g]
			res[g] = 0
		if not players[s]["recipiente"]:
			for g in JARS:
				if res[g] > 3:
					w += res[g] - 3
					res[g] = 3
		if w > 0:
			waste[s] += w
			log_msg("   %s getta %d risorse nei rifiuti." % [pname(s), w])
	var tot := 0
	for v in waste:
		tot += v
	var guard := 0
	while tot > n and guard < 50:
		guard += 1
		ira["A"] = mini(4, ira["A"] + 1)
		log_msg("   I rifiuti traboccano: l'ira di Acoran cresce.")
		var rem := n
		while rem > 0 and tot > 0:
			var worst := -1
			for s in priority():
				if worst == -1 or waste[s] > waste[worst] or (waste[s] == waste[worst]):
					if worst == -1 or waste[s] >= waste[worst]:
						worst = s
			if waste[worst] <= 0:
				break
			if rem == n:
				add_sol(worst, -1, "troppi rifiuti")
			var t := mini(rem, waste[worst])
			waste[worst] -= t
			rem -= t
			tot -= t


func _step_shelter() -> void:
	log_msg("4. Riparo.")
	for s in n:
		var pae := pae_on_map(s)
		if pae > 4 and not players[s]["cave"]:
			var k := pae - 4
			log_msg("   %s non ha la seconda caverna: %d paesan%s senza riparo." % [pname(s), k, "o" if k == 1 else "i"])
			_kill_some_pae(s, k, "senza riparo")
			ira["M"] = mini(4, ira["M"] + 1)
			add_sol(s, -k, "paesani senza riparo")


func _step_offerings() -> void:
	log_msg("5. Offerte.")
	for g in ["A", "M"]:
		var gname := "Acoran" if g == "A" else "Moneiba"
		var full := true
		for o in offer_needs():
			if o["g"] == g:
				full = false
		var parts := []
		for slot in D.OFFER_SLOTS[era]:
			var good: String = D.OFFERINGS[off_cards[g][era - 1]][slot]
			parts.append("%s %d/%d" % [_good_name(good), _offer_total(g, good), n])
		log_msg("   %s ha ricevuto: %s." % [gname, ", ".join(parts)])
		if full:
			ira[g] = maxi(0, ira[g] - 1)
			log_msg("   %s riceve l'offerta completa: la sua ira diminuisce." % gname)
		else:
			ira[g] = mini(4, ira[g] + 1)
			log_msg("   L'offerta per %s è incompleta: la sua ira cresce." % gname)
		if dominio():
			var tot := []
			for s in n:
				var t := 0
				for good in offers[g]:
					t += offers[g][good][s]
				tot.append(t)
			var vals := []
			for t in tot:
				if t > 0 and not vals.has(t):
					vals.append(t)
			vals.sort()
			vals.reverse()
			for s in n:
				if tot[s] <= 0:
					continue
				if tot[s] == vals[0]:
					add_sol(s, 2, "miglior offerente per %s" % gname)
				elif vals.size() > 1 and tot[s] == vals[1]:
					add_sol(s, 1, "secondo offerente per %s" % gname)
				else:
					var opts := []
					for gg in D.GOOD_ORDER:
						opts.append({"label": D.GOODS[gg]["name"], "g": gg})
					var gi := await pick(s, "reward", "Ricompensa per l'offerta a %s: scegli una risorsa" % gname, opts, {"goods": true})
					players[s]["res"][opts[gi]["g"]] += 1
					log_msg("   %s riceve 1 %s per l'offerta." % [pname(s), D.GOODS[opts[gi]["g"]]["name"].to_lower()])


# ---------------------------------------------------------------- eventi

func area(center: Vector2i, rings: int) -> Array:
	var out := []
	for c in cells:
		if hdist(c, center) <= rings:
			out.append(c)
	return out


func rings_of(g: String) -> int:
	return D.IRA_RINGS[mini(ira[g], 4)]


func _step_events() -> void:
	log_msg("6. Eventi.")
	if not proph_known:
		_reveal_tibiabin()
	if not cat_known["A"]:
		_reveal_tamonante()
	changed.emit()
	for k in event_seq():
		if game_over:
			return
		match k:
			"E":
				if figs.has("E"):
					await _eruption(figs["E"])
			"T":
				if figs.has("T"):
					await _tsunami(figs["T"])
			"A", "M":
				if figs.has(k) and cells.has(figs[k]) and cells[figs[k]]["t"] == "volcano":
					await _catastrophe(k)
			"W", "G", "B":
				if figs.has(k):
					await _ship(k)
		check_abandoned()
		changed.emit()
		fx.emit("event_done", {"k": k})
	figs = {}


func _clear_cell(c: Vector2i, why: String) -> void:
	var cl: Dictionary = cells[c]
	kill_all(c, why)
	if cl["set"] != "":
		if cl["anim"] > 0:
			animal_res[anim_kind(c)] += cl["anim"]
			cl["anim"] = 0
		set_res[cl["set"]] += 1
		cl["set"] = ""
	if cl["conq"] > 0:
		_remove_fort(c)
	cl["wall"] = false
	cl["raw"] = {}


func _eruption(v: Vector2i) -> void:
	var r := rings_of("A")
	log_msg("ERUZIONE del vulcano %d (raggio %d)." % [cells[v]["n"], r])
	fx.emit("eruption", {"cell": v, "rings": r})
	var ar := area(v, r)
	ar.sort_custom(func(a, b): return hdist(a, v) < hdist(b, v))
	for c in ar:
		var cl: Dictionary = cells[c]
		if c == v:
			kill_all(c, "eruzione")
			continue
		if cl["t"] in ["volcano", "abyss"]:
			continue
		cl["canoe"] = 0
		if cl["t"] == "sea":
			if terrain_res <= 0:
				continue
			terrain_res -= 1
			cl["t"] = "mountain"
		else:
			_clear_cell(c, "eruzione")
			cl["t"] = "mountain"
		if not vul_tokens.is_empty():
			cl["raw"] = {"k": "minvul", "v": vul_tokens.pop_back()}


func _tsunami(a: Vector2i) -> void:
	var r := rings_of("M")
	log_msg("TSUNAMI dall'abisso %d (raggio %d)." % [cells[a]["n"], r])
	fx.emit("tsunami", {"cell": a, "rings": r})
	for c in area(a, r):
		var cl: Dictionary = cells[c]
		if cl["t"] == "sea" or cl["t"] == "abyss":
			cl["canoe"] = 0
			continue
		if cl["t"] == "volcano":
			continue
		_clear_cell(c, "tsunami")
		cl["t"] = "sea"
		terrain_res += 1


## Isole colpite da una catastrofe: tutte quelle con almeno un terreno nell'area.
func cat_islands(g: String) -> Array:
	var isl := islands()
	var ar := area(figs[g], rings_of(g))
	var ids := []
	for c in ar:
		if is_land(c) and not ids.has(isl[c]):
			ids.append(isl[c])
	var out := []
	for id in ids:
		out += island_cells(isl, id)
	return out


func _protect(c: Vector2i, kind: String, what: String) -> bool:
	# il muro protegge senza consumarsi
	if kind == "muro" and cells[c]["wall"]:
		log_msg("   Il muro protegge %s." % cell_name(c))
		return true
	for s in priority():
		if not present(c, s):
			continue
		var can := false
		var label := ""
		match kind:
			"muro":
				can = _has_idol(s, "protezione")
				label = "un idolo di protezione"
			"letame":
				can = players[s]["res"]["letame"] > 0
				label = "1 letame"
			"fuoco":
				can = fire_units(s) >= 2
				label = "2 unità di fuoco"
		if not can:
			continue
		if await yesno(s, "protect", "%s minaccia %s. Spendi %s per salvarlo?" % [what, cell_name(c), label], {"cell": c, "kind": kind}, "No", "Sì, proteggi"):
			match kind:
				"muro":
					_spend_idol(s, "protezione")
				"letame":
					players[s]["res"]["letame"] -= 1
				"fuoco":
					spend_fire(s, 2)
			log_msg("   %s protegge %s con %s." % [pname(s), cell_name(c), label])
			return true
	return false


func _has_idol(s: int, key: String) -> bool:
	for i in players[s]["idols"]:
		if D.IDOLS[i]["key"] == key:
			return true
	return false


func _spend_idol(s: int, key: String) -> void:
	for i in players[s]["idols"]:
		if D.IDOLS[i]["key"] == key:
			_expose(s, i)
			return


func _catastrophe(g: String) -> void:
	var cat := cur_cat(g)
	var cs := cat_islands(g)
	var gname := "Acoran" if g == "A" else "Moneiba"
	log_msg("CATASTROFE di %s: %s (vulcano %d, raggio %d)." % [gname, cat["name"], cells[figs[g]]["n"], rings_of(g)])
	fx.emit("catastrophe", {"g": g, "key": cat["key"], "cells": cs})
	match cat["key"]:
		"guayota":
			for c in cs:
				if cells[c]["t"] == "volcano":
					continue
				kill_all(c, "Guayota")
		"terremoto":
			for c in cs:
				if cells[c]["set"] == "gregge":
					kill_all(c, "terremoto", true)
					_remove_settlement(c, true)
				if not cells[c]["raw"].is_empty() and cells[c]["raw"]["k"] in ["minini", "minvul"]:
					cells[c]["raw"] = {}
		"siccita":
			for c in cs:
				if cells[c]["set"] == "grano":
					if await _protect(c, "letame", "La siccità"):
						continue
					kill_all(c, "siccità", true)
					_remove_settlement(c)
		"tibiceni":
			for c in cs:
				if cells[c]["anim"] > 0:
					if cells[c]["wall"] or await _protect(c, "muro", "I Tibiceni"):
						continue
					animal_res[anim_kind(c)] += cells[c]["anim"]
					cells[c]["anim"] = 0
			for k in ["capra", "suino"]:
				var d: int = wild[k] / 2
				wild[k] -= d
				animal_res[k] += d
		"incendio":
			for c in cs:
				if cells[c]["set"] == "suini":
					kill_all(c, "incendio", true)
					_remove_settlement(c, true)
				if not cells[c]["raw"].is_empty() and cells[c]["raw"]["k"] == "legno":
					cells[c]["raw"] = {}
		"tornado":
			for c in cs:
				if cells[c]["set"] == "gregge":
					if cells[c]["wall"] or await _protect(c, "muro", "Il tornado"):
						continue
					kill_all(c, "tornado", true)
					_remove_settlement(c, true)
			for c in cells:
				if cells[c]["canoe"] > 0:
					for x in nb(c):
						if cs.has(x):
							cells[c]["canoe"] = 0
							break
		"pirati":
			for c in cs:
				var any := false
				for s in n:
					if cells[c]["nat"][s][1] > 0:
						any = true
				if not any:
					continue
				if cells[c]["wall"] or await _protect(c, "muro", "I pirati"):
					continue
				for s in n:
					var q: int = cells[c]["nat"][s][1]
					if q <= 0:
						continue
					var save := 0
					var w := weapons(s)
					if w > 0:
						save = await pick_num(s, "pirates", "I pirati rapiscono i tuoi paesani su %s: quante armi spendi per salvarne? (una per paesano)" % cell_name(c), 0, mini(w, q), mini(w, q), {"cell": c})
					for i in save:
						spend_weapon(s)
					kill_nat(c, s, 0, q - save, "pirati")
		"tempesta":
			for c in cs:
				if cells[c]["set"] == "pesca":
					if cells[c]["wall"] or await _protect(c, "muro", "La tempesta"):
						continue
					kill_all(c, "tempesta", true)
					_remove_settlement(c)
				if not cells[c]["raw"].is_empty() and cells[c]["raw"]["k"] == "argilla":
					cells[c]["raw"] = {}
		"borondon":
			var vols := []
			for c in cs:
				kill_all(c, "San Borondon")
				if cells[c]["set"] != "":
					cells[c]["anim"] = 0
					cells[c]["set"] = ""
				if cells[c]["conq"] > 0:
					cells[c]["conq"] = 0
					cells[c]["fort"] = false
				cells[c]["raw"] = {}
				cells[c]["wall"] = false
				if cells[c]["t"] == "volcano":
					vols.append(cells[c]["n"])
				cells[c]["t"] = "sea"
			for v in vols:
				log_msg("   Il vulcano %d scompare nella nebbia." % v)
				for k in figs.keys():
					if figs[k] == base_at[v]["v"]:
						figs.erase(k)
		"locuste":
			for c in cs:
				if cells[c]["set"] == "grano":
					if await _protect(c, "fuoco", "Le locuste"):
						continue
					_remove_settlement(c)
					log_msg("   Le locuste divorano %s." % cell_name(c))


# ---------------------------------------------------------------- navi

## Isola più vicina all'abisso (con i criteri di spareggio). Restituisce l'id, o -1.
func ship_target(from: Vector2i) -> int:
	var isl := islands()
	var best := []
	var bd := 999
	var ids := []
	for c in isl:
		if not ids.has(isl[c]):
			ids.append(isl[c])
	for id in ids:
		var cs := island_cells(isl, id)
		# serve almeno un esagono non conquistato che non sia il vulcano
		var ok := false
		for c in cs:
			if is_terrain(c) and cells[c]["conq"] == 0:
				ok = true
		if not ok:
			continue
		var d := 999
		for c in cs:
			d = mini(d, hdist(c, from))
		if d < bd:
			bd = d
			best = [id]
		elif d == bd:
			best.append(id)
	if best.is_empty():
		return -1
	if best.size() > 1:
		var sets := {}
		var nats := {}
		for id in best:
			var s := 0
			var nt := 0
			for c in island_cells(isl, id):
				if cells[c]["set"] != "" and cells[c]["conq"] == 0:
					s += 1
				nt += nat_total(c)
			sets[id] = s
			nats[id] = nt
		best.sort_custom(func(a, b):
			if sets[a] != sets[b]:
				return sets[a] > sets[b]
			return nats[a] > nats[b])
	return best[0]


func _ship(k: String) -> void:
	var id := ship_target(figs[k])
	if id == -1:
		log_msg("La nave %s non trova isole da attaccare." % D.SHIP_NAME[k])
		return
	var isl := islands()
	var cs := island_cells(isl, id)
	var targets := []
	for c in cs:
		if cells[c]["set"] != "" and cells[c]["conq"] == 0:
			targets.append(c)
	if targets.is_empty():
		for t in ["forest", "coast", "mountain"]:
			for c in cs:
				if cells[c]["t"] == t and cells[c]["conq"] == 0:
					targets.append(c)
					break
			if not targets.is_empty():
				break
	log_msg("NAVE %s: i conquistadores sbarcano sull'%s." % [D.SHIP_NAME[k].to_upper(), island_name(id)])
	fx.emit("ship", {"k": k, "cells": targets})
	for c in targets:
		await _attack(c)


func _attack(c: Vector2i) -> void:
	var cl: Dictionary = cells[c]
	if cl["wall"]:
		log_msg("   Il muro di %s respinge i conquistadores." % cell_name(c))
		return
	if nat_total(c) > 0:
		for s in priority():
			if present(c, s) and _has_idol(s, "protezione"):
				if await yesno(s, "protect_ship", "I conquistadores attaccano %s. Usi un idolo di protezione per respingerli?" % cell_name(c), {"cell": c}, "No", "Sì"):
					_spend_idol(s, "protezione")
					log_msg("   %s respinge l'attacco con un idolo di protezione." % pname(s))
					return
	if nat_total(c) - int(cl["neutral"]) <= 0:
		log_msg("   %s è indifeso: diventa un fortino." % cell_name(c))
		cl["neutral"] = 0
		cl["raw"] = {}
		if cl["anim"] > 0:
			wild[anim_kind(c)] += cl["anim"]
			cl["anim"] = 0
		_place_fort(c, 2)
		return
	# battaglia: servono 2 nativi e 2 armi
	var spent := {}
	var total := 0
	if nat_total(c) >= 2:
		for s in priority():
			if total >= 2 or not present(c, s):
				continue
			var mx := mini(2 - total, mini(weapons(s), cells[c]["nat"][s][0] + cells[c]["nat"][s][1]))
			if mx <= 0:
				continue
			var q := await pick_num(s, "defend", "I conquistadores attaccano %s: quante armi spendi per difenderlo? (servono 2 armi in tutto)" % cell_name(c), 0, mx, mx, {"cell": c})
			if q > 0:
				spent[s] = q
				total += q
	if total >= 2:
		for s in spent:
			for i in spent[s]:
				spend_weapon(s)
			var took := mini(spent[s], conq_res)
			players[s]["prison"] += took
			conq_res -= took
			add_sol(s, 1, "difesa vittoriosa")
		log_msg("   Battaglia vinta a %s: i conquistadores finiscono in prigione." % cell_name(c))
		fx.emit("battle", {"cell": c, "win": true})
		return
	# sconfitta (con eventuale eroe)
	var hero := -1
	for s in spent:
		hero = s
	if hero == -1:
		for s in priority():
			if present(c, s) and weapons(s) > 0:
				if await yesno(s, "hero", "Battaglia persa a %s. Spendi un'arma per uccidere un conquistador e diventare un eroe (ottieni un idolo)?" % cell_name(c), {"cell": c}, "No", "Sì"):
					spent[s] = 1
					hero = s
				break
	for s in spent:
		for i in spent[s]:
			spend_weapon(s)
	log_msg("   Battaglia persa a %s." % cell_name(c))
	kill_all(c, "conquistadores")
	cl["raw"] = {}
	if cl["anim"] > 0:
		wild[anim_kind(c)] += cl["anim"]
		cl["anim"] = 0
	_place_fort(c, 1 if hero >= 0 else 2)
	if hero >= 0:
		_gain_idol(hero, "eroe")
	fx.emit("battle", {"cell": c, "win": false})


# ---------------------------------------------------------------- apprendimento, sopravvivenza, profezie

func _learnable(s: int) -> Array:
	var out := []
	for c in cells:
		var cl: Dictionary = cells[c]
		if cl["set"] == "" or cl["conq"] > 0 or cl["nat"][s][0] <= 0:
			continue
		var cr: int = D.SETTLE_CRAFT[cl["set"]]
		if players[s]["known"][cr] or out.has(cr):
			continue
		var teacher: bool = cl["neutral"] > 0
		for q in n:
			if q != s and cl["nat"][q][1] > 0 and players[q]["known"][cr]:
				teacher = true
		if teacher:
			out.append(cr)
	return out


func _learn(s: int, cr: int) -> void:
	players[s]["known"][cr] = true
	players[s]["cubes"] += 1
	log_msg("   %s apprende il mestiere dei %s (+1 cubo azione)." % [pname(s), D.CRAFTS[cr]])
	fx.emit("learn", {"p": s, "c": cr})


func _step_learn() -> void:
	log_msg("7. Apprendimento.")
	for s in n:
		for cr in _learnable(s):
			_learn(s, cr)


func survivor(s: int) -> bool:
	return nob_on_map(s) > 0 and pae_on_map(s) > 0


func archipelago_max() -> int:
	var nat_tot := 0
	for s in n:
		nat_tot += natives_alive(s)
	var th: Array = D.CONTROL[n]
	var band := 0
	for i in th.size():
		if nat_tot >= th[i]:
			band = i
	return 6 + band


func conq_on_map() -> int:
	var t := 0
	for c in cells:
		t += cells[c]["conq"]
	return t


## Passo 8 della fine era: ogni tribù deve avere almeno un nobile e un paesano in vita.
## (Il controllo degli insediamenti e dell'arcipelago si verifica solo alla fine della partita.)
func _survival_ok() -> Dictionary:
	for s in n:
		if not survivor(s):
			return {"ok": false, "why": "%s non ha più un nobile e un paesano" % pname(s)}
	return {"ok": true, "why": ""}


func _step_fire() -> void:
	log_msg("9. Profezie: il fuoco ai veggenti.")
	fire_hand = []
	for seer in 2:
		for s in priority():
			if fire_units(s) < 2:
				continue
			if await yesno(s, "fire", "Consegni il fuoco al %s veggente (%s)? Costa 2 fra legno, letame e paglia." % ["primo" if seer == 0 else "secondo", "Tibiabin" if seer == 0 else "Tamonante"], {"seer": seer}, "No", "Sì, consegna il fuoco"):
				spend_fire(s, 2)
				fire_hand.append(s)
				log_msg("   %s consegna il fuoco a %s." % [pname(s), "Tibiabin" if seer == 0 else "Tamonante"])
				add_sol(s, 1, "fuoco ai veggenti")
				break


func _maintenance() -> void:
	for s in n:
		var p: Dictionary = players[s]
		p["cubes"] += int(p.get("cubes_used", 0))
		p["cubes_used"] = 0
		p["strip"] = {"dev": [false, false, false, false], "prod": [false, false, false, false]}
		p["passed"] = false
	offers = {"A": {}, "M": {}}
	first_offer = {"A": -1, "M": -1}
	if dominio():
		turn_order = priority()
	else:
		turn_order.push_back(turn_order.pop_front())
	log_msg("10. Manutenzione: nuovo ordine di turno %s." % ", ".join(turn_order.map(func(x): return players[x]["name"])))


# ================================================================ fine partita

func _final() -> void:
	phase = "over"
	log_msg("══ Fine della partita ══")
	var control := conq_on_map() <= archipelago_max()
	if not control:
		_finish({"lose": true, "why": "I conquistadores hanno preso il controllo dell'arcipelago (%d su un massimo di %d)." % [conq_on_map(), archipelago_max()]})
		return
	if not dominio():
		var ok := true
		var why := []
		for s in n:
			if not survivor(s):
				ok = false
				why.append("%s non è sopravvissuta" % pname(s))
			elif controlled(s).is_empty():
				ok = false
				why.append("%s non controlla insediamenti" % pname(s))
			elif not mission_ok(s):
				ok = false
				why.append("%s non ha completato la missione" % pname(s))
		if ok:
			_finish({"lose": false, "coop": true, "why": "Tutte le tribù sono sopravvissute e hanno completato la missione «%s»." % D.MISSIONS[mission]["name"]})
		else:
			_finish({"lose": true, "coop": true, "why": "; ".join(why) + "."})
		return
	var scores := _final_scores()
	_finish({"lose": false, "scores": scores})


func mission_value() -> int:
	var m: Dictionary = D.MISSIONS[mission]
	var v: Array = m["v34"] if (n >= 3 and m.has("v34")) else m["v"]
	return v[diff]


func mission_progress(s: int) -> int:
	match D.MISSIONS[mission]["key"]:
		"prolifici":
			return pae_on_map(s)
		"allevatori":
			var t := 0
			for c in controlled(s):
				t += cells[c]["anim"]
			return t
		"guerrieri":
			return players[s]["prison"]
		"sviluppatori":
			return inv_count(s)
		"pianificatori":
			var t := 0
			for g in JARS:
				if players[s]["res"][g] > 0:
					t += 1
			return t
	return 0


func mission_ok(s: int) -> bool:
	if mission < 0:
		return true
	var v := mission_value()
	return mission_progress(s) > v if D.MISSIONS[mission].get("gt", false) else mission_progress(s) >= v


func _final_scores() -> Dictionary:
	var surv := []
	for s in n:
		if survivor(s):
			surv.append(s)
	var detail := {}
	for s in n:
		detail[s] = {"base": players[s]["sol"], "mono": 0, "idol": 0, "nob": 0, "common": 0, "secret": 0}
	if surv.is_empty():
		return {"detail": detail, "total": {}, "winner": [], "surv": surv}
	# 1. monopoli
	for k in ["legno", "argilla", "min"]:
		var vals := []
		for s in surv:
			vals.append(players[s]["raw"][k])
		var mx: int = vals.max()
		if mx <= 0:
			continue
		var top := []
		for s in surv:
			if players[s]["raw"][k] == mx:
				top.append(s)
		var second := 0
		for s in surv:
			if players[s]["raw"][k] < mx:
				second = maxi(second, players[s]["raw"][k])
		var pen := 2 if (top.size() == 1 and surv.size() > 1 and mx - second >= 2) else 1
		for s in top:
			detail[s]["mono"] -= pen
	# 2. idoli della solidarietà, 3. nobili
	for s in surv:
		for i in players[s]["idols"]:
			if D.IDOLS[i]["key"] == "solidarieta":
				detail[s]["idol"] += 1
		for e in players[s]["idols_out"]:
			if D.IDOLS[e["i"]]["key"] == "solidarieta" and not e["sold"]:
				detail[s]["idol"] += 1
		detail[s]["nob"] = nob_on_map(s)
	# 4. obiettivi comuni
	for ci in common:
		var vals := {}
		for s in surv:
			vals[s] = common_value(ci, s)
		var mx := -1
		for s in surv:
			mx = maxi(mx, vals[s])
		if mx <= 0:
			continue
		for s in surv:
			if vals[s] == mx:
				detail[s]["common"] += 2
	# 5. obiettivi segreti
	for s in priority():
		for sec in players[s]["secrets"]:
			var winners := secret_winners(sec["card"], surv)
			for w in winners:
				detail[w]["secret"] += sec["tok"]
	var total := {}
	for s in surv:
		var d: Dictionary = detail[s]
		total[s] = d["base"] + d["mono"] + d["idol"] + d["nob"] + d["common"] + d["secret"]
	var order := surv.duplicate()
	order.sort_custom(func(a, b):
		if total[a] != total[b]:
			return total[a] > total[b]
		if inv_count(a) != inv_count(b):
			return inv_count(a) > inv_count(b)
		return controlled(a).size() > controlled(b).size())
	var winner := [order[0]]
	for s in order.slice(1):
		if total[s] == total[order[0]] and inv_count(s) == inv_count(order[0]) and controlled(s).size() == controlled(order[0]).size():
			winner.append(s)
	return {"detail": detail, "total": total, "winner": winner, "surv": surv, "order": order}


func common_value(ci: int, s: int) -> int:
	var isl := islands()
	match D.COMMON[ci]["key"]:
		"collezionisti":
			var kinds := []
			for c in cells:
				if cells[c]["set"] != "" and cells[c]["conq"] == 0 and present(c, s) and not kinds.has(cells[c]["set"]):
					kinds.append(cells[c]["set"])
			return kinds.size()
		"coloni":
			var best := 0
			var seen := {}
			for c in cells:
				if seen.has(c) or not present(c, s):
					continue
				var comp := 0
				var q := [c]
				seen[c] = true
				while not q.is_empty():
					var x: Vector2i = q.pop_back()
					comp += 1
					for y in nb(x):
						if not seen.has(y) and present(y, s):
							seen[y] = true
							q.append(y)
				best = maxi(best, comp)
			return best
		"specialisti":
			var best := 0
			for k in D.SETTLE:
				best = maxi(best, controlled(s, k).size())
			return best
		"esploratori":
			var mine := controlled(s)
			var best := 0
			for a in mine:
				for b in mine:
					best = maxi(best, hdist(a, b))
			return best
		"possidenti":
			return controlled(s).size()
		"viaggiatori":
			var ids := []
			for c in cells:
				if present(c, s) and isl.has(c) and not ids.has(isl[c]):
					ids.append(isl[c])
			return ids.size()
		"adoratori":
			var t := 0
			for c in cells:
				if cells[c]["t"] == "volcano":
					t += cells[c]["nat"][s][0] + cells[c]["nat"][s][1]
			return t
		"saggi":
			var t := 0
			for k in 4:
				if players[s]["known"][k]:
					t += 1
			return t
		"cittadini":
			var size := {}
			for c in isl:
				size[isl[c]] = size.get(isl[c], 0) + 1
			var mx := 0
			for id in size:
				mx = maxi(mx, size[id])
			var t := 0
			for c in controlled(s):
				if size.get(isl.get(c, -1), 0) == mx:
					t += 1
			return t
		"ingegneri":
			return inv2_count(s)
	return 0


func secret_winners(card: int, surv: Array) -> Array:
	var sec: Dictionary = D.SECRET[card]
	var vals := {}
	for s in surv:
		match sec["kind"]:
			"set":
				vals[s] = controlled(s, sec["what"]).size()
			"good":
				vals[s] = players[s]["res"][sec["what"]]
			"least_pae":
				vals[s] = -pae_on_map(s)
			"least_mkt":
				vals[s] = -players[s]["market"].size()
			"least_anim":
				var t := 0
				for c in controlled(s):
					if cells[c]["anim"] > 0 and anim_kind(c) == sec["what"]:
						t += cells[c]["anim"]
				vals[s] = -t
			"least_pris":
				vals[s] = -players[s]["prison"]
			"least_idol":
				var t: int = players[s]["idols"].size()
				for e in players[s]["idols_out"]:
					if not e["sold"]:
						t += 1
				vals[s] = -t
	var mx := -9999
	for s in surv:
		mx = maxi(mx, vals[s])
	if sec["kind"] in ["set", "good"] and mx <= 0:
		return []
	var out := []
	for s in surv:
		if vals[s] == mx:
			out.append(s)
	return out


func _finish(r: Dictionary) -> void:
	game_over = true
	phase = "over"
	result = r
	if r.get("lose", false):
		log_msg("SCONFITTA: " + str(r.get("why", "")))
	elif r.has("scores"):
		var sc: Dictionary = r["scores"]
		var names := []
		for w in sc["winner"]:
			names.append(pname(w))
		log_msg("Vince %s, favorit%s degli dèi." % [" e ".join(names), "o" if names.size() == 1 else "i"])
	else:
		log_msg("VITTORIA: " + str(r.get("why", "")))
	changed.emit()
	game_ended.emit(r)


## Impronta della partita (per verificare che due dispositivi online siano allineati).
func fingerprint() -> String:
	var parts := [str(era), str(ira["A"]), str(ira["M"])]
	for s in n:
		parts.append(str(players[s]["sol"]))
		parts.append(str(pae_on_map(s)))
		parts.append(str(inv_count(s)))
	parts.append(str(conq_on_map()))
	return "-".join(parts)
