class_name TDAI
extends RefCounted
## Intelligenza artificiale di Tindaya. Ragiona per obiettivi: nutrire i paesani, placare gli dèi con le
## offerte, sviluppare le invenzioni, raccogliere materie prime, costruire insediamenti, imparare mestieri,
## difendersi dai conquistadores e allontanarsi dalle catastrofi annunciate dai veggenti.
## level: 0 facile, 1 normale, 2 difficile.

const D = preload("res://scripts/data/td_data.gd")

var level := 1
var rng := RandomNumberGenerator.new()
var plan := {}          # obiettivo dell'esplorazione in corso


func _init(lvl := 1, seed_ := 0) -> void:
	level = lvl
	rng.seed = seed_


func decide(e, s: int, req: Dictionary):
	match req["type"]:
		"pick":
			return _pick(e, s, req)
		"cell":
			return _cell(e, s, req)
		"num":
			return _num(e, s, req)
		"turn":
			return _turn(e, s, req)
		"move":
			return _move(e, s, req)
		"opt":
			return _opt(e, s, req)
		"offer":
			return _offer(e, s, req)
		"barter":
			return {}
	return 0


# ================================================================ valutazioni

## Valore di un bene per questo giocatore, adesso.
func good_value(e, s: int, g: String) -> float:
	var p: Dictionary = e.players[s]
	var v := 1.0
	var gd: Dictionary = D.GOODS.get(g, {})
	if gd.get("food", 0) > 0:
		v = 0.8 * gd["food"]
		if gd.get("per", false):
			v *= 0.8
	if gd.get("raw", false):
		v = 1.4
	if gd.get("weapon", false):
		v += 0.6
		if e.weapons(s) < 3:
			v += 1.2
	if gd.get("fire", false):
		v += 0.3
	# serve alle offerte?
	if e.era >= 1 and e.phase == "actions":
		var fg := focus_god(e)
		for o in e.offer_needs():
			if o["good"] == g:
				# quanto manca ancora, togliendo quello che c'è già nei depositi di tutti
				var stock := 0
				for q in e.n:
					stock += e.players[q]["res"].get(g, 0)
				var w := 1.0 if o["g"] == fg else 0.4
				v += (3.0 if stock < o["need"] else 1.0) * w
				if e.ira[o["g"]] >= 2:
					v += 1.0 * w
	# serve per la seconda caverna?
	if not p["cave"] and D.CAVE_COST.has(g) and p["res"][g] == 0:
		v += 2.0
	# serve per le invenzioni?
	for c in 4:
		if p["known"][c]:
			var l: int = e.next_inv(s, c)
			if l >= 0 and D.INV[c][l]["cost"].has(g):
				v += 0.8
	return v


var _dg_cache := {}
var _dg_key := ""


func dg_pre(e) -> Dictionary:
	var k := "%d-%s-%d" % [e.era, e.phase, e.log_lines.size()]
	if k != _dg_key:
		_dg_key = k
		_dg_cache = danger(e)
	return _dg_cache


## Celle che le navi di quest'era attaccheranno (insediamenti dell'isola più vicina a ogni nave).
func ship_threats(e) -> Array:
	var out := []
	if e.phase != "actions" and e.phase != "strategy":
		return out
	var isl: Dictionary = e.islands()
	for k in ["W", "G", "B"]:
		if not e.figs.has(k):
			continue
		var id: int = e.ship_target(e.figs[k])
		if id == -1:
			continue
		var cs: Array = e.island_cells(isl, id)
		var any := false
		for c in cs:
			if e.cells[c]["set"] != "" and e.cells[c]["conq"] == 0:
				any = true
				if not out.has(c):
					out.append(c)
		if not any:
			for t in ["forest", "coast", "mountain"]:
				var found := false
				for c in cs:
					if e.cells[c]["t"] == t and e.cells[c]["conq"] == 0:
						if not out.has(c):
							out.append(c)
						found = true
						break
				if found:
					break
	return out


## Un insediamento attaccato si può difendere? Servono 2 nativi e 2 armi di chi è presente.
func _defensible(e, c: Vector2i) -> bool:
	if e.nat_total(c) < 2:
		return false
	var w := 0
	for q in e.n:
		var a: Array = e.cells[c]["nat"][q]
		if a[0] + a[1] > 0:
			w += mini(e.weapons(q), a[0] + a[1])
	return w >= 2


func food_need(e, s: int) -> int:
	var births := 0
	for c in e.cells:
		if e.cells[c]["set"] != "" and e.cells[c]["conq"] == 0 and e.cells[c]["nat"][s][1] >= 2:
			births += 1
	return e.pae_on_map(s) + mini(births, e.players[s]["pae_res"])


func pred_rings(e, g: String) -> int:
	return D.IRA_RINGS[mini(e.ira[g] + 1, 4)]


## Il dio su cui concentrare le offerte in quest'era (tutte le IA scelgono lo stesso: coordinamento).
func focus_god(e) -> String:
	var key := "%d-%d-%d" % [e.era, e.log_lines.size(), e.ira["A"] * 10 + e.ira["M"]]
	if key == _fg_key:
		return _fg
	_fg_key = key
	var need := {"A": 0, "M": 0}
	var missing := {"A": 0.0, "M": 0.0}
	for o in e.offer_needs():
		need[o["g"]] += o["need"]
		missing[o["g"]] += maxf(0.0, o["need"] - _supply(e, o["good"]))
	if need["A"] == 0:
		_fg = "M"
	elif need["M"] == 0:
		_fg = "A"
	else:
		# il dio più facile da accontentare; a parità quello più arrabbiato
		var sa: float = missing["A"] - 0.6 * e.ira["A"]
		var sm: float = missing["M"] - 0.6 * e.ira["M"]
		_fg = "A" if sa < sm else "M"
	return _fg


var _fg := "M"
var _fg_key := ""


## Quante unità di un bene le tribù possono ragionevolmente mettere insieme in quest'era.
func _supply(e, g: String) -> float:
	var t := 0.0
	for q in e.n:
		var p: Dictionary = e.players[q]
		if g in ["capra", "suino"]:
			t += e._offer_have(q, g) * 0.6
			continue
		t += p["res"].get(g, 0)
		for c in 4:
			if not p["known"][c]:
				continue
			var goods: Array = D.CRAFT_GOODS[c]
			var idx := goods.find(g)
			if idx < 0:
				continue
			var lvl := 0
			if c == 2:
				lvl = 0 if idx == 0 else (1 if idx < 3 else 2)
			else:
				lvl = idx
			if lvl == 0 or (lvl == 1 and p["inv"][c][0]) or (lvl == 2 and p["inv"][c][1]):
				t += 1.5 if lvl == 0 else 1.0
	return t


func food_gap(e, s: int) -> int:
	return food_need(e, s) - e.food_value(s)


## Celle in pericolo per le catastrofi annunciate (o probabili) di quest'era.
func danger(e) -> Dictionary:
	var out := {}
	if e.phase != "actions":
		return out
	for k in ["E", "T"]:
		if e.figs.has(k):
			var g := "A" if k == "E" else "M"
			for c in e.area(e.figs[k], pred_rings(e, g)):
				out[c] = out.get(c, 0) + 3
	# vulcani: se la profezia di Tibiabin è ignota, qualunque vulcano può eruttare
	if not e.proph_known and "E" in e.event_seq():
		for c in e.cells:
			if e.cells[c]["t"] == "volcano":
				out[c] = out.get(c, 0) + 2
	# navi: gli insediamenti dell'isola bersaglio che non si possono difendere
	for c in ship_threats(e):
		var cl: Dictionary = e.cells[c]
		if cl["wall"]:
			continue
		if not _defensible(e, c):
			out[c] = out.get(c, 0) + 2
	for g in ["A", "M"]:
		if e.figs.has(g) and e.cat_known[g]:
			var key: String = e.cur_cat(g)["key"]
			for c in e.cat_islands(g):
				var w := 0
				match key:
					"guayota":
						w = 3 if e.cells[c]["t"] != "volcano" else 0
					"borondon":
						w = 3
					"pirati":
						w = 2
					"terremoto", "tornado":
						w = 2 if e.cells[c]["set"] == "gregge" else 0
					"siccita":
						w = 2 if e.cells[c]["set"] == "grano" else 0
					"incendio":
						w = 2 if e.cells[c]["set"] == "suini" else 0
					"tempesta":
						w = 2 if e.cells[c]["set"] == "pesca" else 0
				if w > 0:
					out[c] = out.get(c, 0) + w
	return out


# ================================================================ scelte semplici

func _pick(e, s: int, req: Dictionary) -> int:
	var opts: Array = req["options"]
	match req["ctx"]:
		"reconquest", "fire", "protect", "protect_ship", "hero":
			return 1
		"barter_answer":
			var give: Dictionary = req.get("give", {})
			var get_: Dictionary = req.get("get", {})
			var vin := 0.0
			var vout := 0.0
			for g in give:
				vin += good_value(e, s, g) * int(give[g])
			for g in get_:
				vout += good_value(e, s, g) * int(get_[g])
			return 1 if vin >= vout * 0.95 else 0
		"dote_answer":
			return 1 if e.pae_on_map(s) > 3 else 0
		"seer":
			return 0
		"secret":
			return _pick_secret(e, s, req)
		"token":
			var best := 0
			for i in opts.size():
				if opts[i]["v"] > opts[best]["v"]:
					best = i
			return best
		"sell", "reward":
			var best := 0
			var bv := -1.0
			for i in opts.size():
				var v := good_value(e, s, opts[i]["g"])
				if v > bv:
					bv = v
					best = i
			return best
		"idol_prod":
			return _best_prod_option(e, s, opts)
		"idol_ira":
			return 0 if e.ira["A"] >= e.ira["M"] else 1
		"idol_ship":
			return 0
		"idol_raw":
			return 1 if opts.size() > 1 else 0
		"idol_disl":
			return 0
	return 0


func _pick_secret(e, s: int, req: Dictionary) -> int:
	var cards: Array = req.get("cards", [])
	var best := 0
	var bv := -999.0
	for i in cards.size():
		var w: Array = e.secret_winners(cards[i], range(e.n))
		var v := 2.0 if w.has(s) else 0.0
		if w.size() == 1 and w[0] == s:
			v += 1.0
		if v > bv:
			bv = v
			best = i
	return best


func _best_prod_option(e, s: int, opts: Array) -> int:
	var best := 0
	var bv := -1.0
	for i in opts.size():
		var v := prod_value(e, s, opts[i]["c"])
		if v > bv:
			bv = v
			best = i
	return best


func _num(e, s: int, req: Dictionary) -> int:
	var lo: int = req["min"]
	var hi: int = req["max"]
	match req["ctx"]:
		"slaughter":
			var c: int = req.get("craft", 2)
			var kind: String = D.SETTLE[c]
			var mine: Array = e.controlled(s, kind)
			var keep := 2 * mine.size()
			var total := 0
			for x in mine:
				total += e.cells[x]["anim"]
			var k := maxi(0, total - keep)
			# beni chiesti dagli dèi (stinco, carne di capra, corno)
			var want := 0
			for o in e.offer_needs():
				if (c == 1 and o["good"] == "stinco") or (c == 2 and o["good"] in ["carne_capra", "corno"]):
					want = maxi(want, o["need"] - int(e.players[s]["res"][o["good"]]))
				if (c == 1 and o["good"] == "suino") or (c == 2 and o["good"] == "capra"):
					keep += o["need"]
			if want > 0:
				k = maxi(k, mini(want, total - mine.size()))
			if food_gap(e, s) > 0:
				k = maxi(k, mini(total - mine.size(), (food_gap(e, s) + 2) / (3 if c == 1 else 1)))
			# alla fine della partita conviene macellare tutto quello che non serve alla missione
			if e.era == 3 and e.dominio():
				k = maxi(k, total - mine.size())
			if c == 2 and e.weapons(s) < 3:
				k = maxi(k, mini(total - mine.size(), 3 - e.weapons(s)))
			return clampi(k, lo, hi)
		"convert":
			var c: int = req.get("craft", 0)
			var to: String = D.CONVERT[c]["to"]
			if e.players[s]["recipiente"]:
				return hi
			# niente oltre la capacità del recipiente (3), il resto finirebbe nei rifiuti
			var room := maxi(0, 3 - int(e.players[s]["res"][to]))
			# il deperibile serve comunque come cibo: si converte solo l'eccedenza o fino a riempire il recipiente
			return clampi(room, lo, hi)
		"hero", "defend", "pirates":
			return hi
	return req.get("def", lo)


func _cell(e, s: int, req: Dictionary):
	var allowed: Array = req["allowed"]
	match req["ctx"]:
		"start":
			return _best_start(e, s, allowed)
		"start_pae":
			# privilegia gli insediamenti dove i paesani producono (pesca, grano) e la riproduzione
			var best: Vector2i = allowed[0]
			var bv := -1.0
			for c in allowed:
				var cl: Dictionary = e.cells[c]
				var v := 0.0
				var q: int = cl["nat"][s][1]
				if q == 0:
					v += 5
				elif q == 1:
					v += 3
				if cl["set"] in ["pesca", "grano"]:
					v += 1.5
				v += rng.randf() * 0.2
				if v > bv:
					bv = v
					best = c
			return best
		"wall":
			var dg := danger(e)
			var best: Vector2i = allowed[0]
			var bv := -1.0
			var th := ship_threats(e)
			for c in allowed:
				var v := 0.0
				if e.controller(c) == s:
					v += 3
				v += dg.get(c, 0)
				if th.has(c):
					v += 5
				if v > bv:
					bv = v
					best = c
			return best
		"idol_disl_to":
			# lontano dai propri nativi
			var best: Vector2i = allowed[0]
			var bv := -999.0
			for c in allowed:
				var v := 0.0
				for x in e.cells:
					if e.present(x, s):
						v += mini(4, e.hdist(c, x))
				if v > bv:
					bv = v
					best = c
			return best
	return allowed[rng.randi_range(0, allowed.size() - 1)]


func _best_start(e, s: int, allowed: Array) -> Vector2i:
	var isl: Dictionary = e.islands()
	var best: Vector2i = allowed[0]
	var bv := -999.0
	for c in allowed:
		var id = isl.get(c, -1)
		var v := 0.0
		for x in e.island_cells(isl, id):
			var cl: Dictionary = e.cells[x]
			if cl["conq"] > 0:
				v -= 4
			if not cl["raw"].is_empty() and x != c:
				v += 0.6
			if cl["set"] != "":
				var own := false
				for q in e.n:
					if cl["nat"][q][0] > 0:
						own = q == s
				v += 1.0 if own else -0.6
		# vicino al vulcano: offerte più facili
		v -= 0.3 * e.hdist(c, e.base_at[int(id)]["v"]) if e.base_at.has(int(id)) else 0.0
		v += rng.randf() * 0.5
		if v > bv:
			bv = v
			best = c
	return best


# ================================================================ turno

func prod_value(e, s: int, c: int) -> float:
	var p: Dictionary = e.players[s]
	var kind: String = D.SETTLE[c]
	var mine: Array = e.controlled(s, kind)
	if mine.is_empty():
		return 0.0
	var pae := 0
	var anim := 0
	for x in mine:
		pae += e.cells[x]["nat"][s][1]
		anim += e.cells[x]["anim"]
	var v := 0.0
	var gap := food_gap(e, s)
	match c:
		0:
			v += _perish_value(e, s, "pesce", pae, gap)
			if p["inv"][0][0]:
				v += mine.size() * good_value(e, s, "sale")
		1:
			v += mine.size() * good_value(e, s, "letame")
			if p["inv"][1][0]:
				v += _perish_value(e, s, "stinco", maxi(0, anim - 2 * mine.size()), gap)
		2:
			v += _perish_value(e, s, "latte", anim, gap)
			if p["inv"][2][0]:
				var k := maxi(0, anim - 2 * mine.size())
				v += k * good_value(e, s, "corno") + _perish_value(e, s, "carne_capra", k, gap - anim)
		3:
			v += _perish_value(e, s, "fico", pae, gap)
			if p["inv"][3][0]:
				v += mine.size() * (good_value(e, s, "paglia") + good_value(e, s, "cereali"))
	return v


## Valore di q unità di un bene deperibile: utile finché sfama o serve alle offerte (o si può conservare),
## dannoso se finirà nei rifiuti.
func _perish_value(e, s: int, g: String, q: int, gap: int) -> float:
	if q <= 0:
		return 0.0
	var f: int = D.GOODS[g]["food"]
	var v := 0.0
	var offer_need := 0
	var fg := focus_god(e)
	for o in e.offer_needs():
		if o["good"] == g and (o["g"] == fg or e.ira[o["g"]] >= 2):
			offer_need += o["need"]
	# si può trasformare in cibo non deperibile?
	var keep := 0
	for c in 4:
		if D.CONVERT[c]["from"] == g and e.players[s]["inv"][c][1]:
			keep = 3 - e.players[s]["res"][D.CONVERT[c]["to"]]
			if e.players[s]["recipiente"]:
				keep = 99
	for i in q:
		if gap > 0:
			v += 1.6 * f + 0.5
			gap -= f
		elif offer_need > 0:
			v += 3.0
			offer_need -= 1
		elif keep > 0:
			v += 0.9 * f
			keep -= 1
		else:
			v -= 0.9
	return v


## Viveri che una produzione darebbe (stima).
func _prod_food(e, s: int, c: int) -> int:
	var mine: Array = e.controlled(s, D.SETTLE[c])
	var pae := 0
	var anim := 0
	for x in mine:
		pae += e.cells[x]["nat"][s][1]
		anim += e.cells[x]["anim"]
	match c:
		0, 3:
			return pae
		1:
			return 3 * maxi(0, anim - 2 * mine.size()) if e.players[s]["inv"][1][0] else 0
		2:
			return anim + (maxi(0, anim - 2 * mine.size()) if e.players[s]["inv"][2][0] else 0)
	return 0


func dev_value(e, s: int, c: int) -> float:
	var l: int = e.next_inv(s, c)
	if l < 0:
		return 0.0
	var v := 5.0   # il cilindro
	var mine: Array = e.controlled(s, D.SETTLE[c])
	v += 2.0 * mine.size()
	if l == 1:
		v += 1.0
	return v


func _turn(e, s: int, req: Dictionary):
	var legal: Array = req["legal"]
	var p: Dictionary = e.players[s]
	var best: Dictionary = {}
	var bv := 0.0
	var cyl_ok: bool = p["cyl"] > 1 or e.era == 3 or level == 0 or p["cubes"] == 0
	for a in legal:
		var v := 0.0
		var tok: String = a.get("tok", "")
		match a["k"]:
			"dev":
				v = dev_value(e, s, a["c"])
				if tok == "cyl":
					var l: int = e.next_inv(s, a["c"])
					v = v * 2.0 - 4.5 if l == 0 and e._can_pay(s, D.INV[a["c"]][0]["cost"] + D.INV[a["c"]][1]["cost"]) else -1.0
			"prod":
				v = prod_value(e, s, a["c"])
				var fg := food_gap(e, s)
				if fg > 0 and _prod_food(e, s, a["c"]) > 0:
					v += 6.0 + 2.0 * mini(fg, _prod_food(e, s, a["c"]) * (2 if tok == "cyl" else 1))
				if tok == "cyl":
					v = v * 1.6 - 4.0 if cyl_ok else -1.0
			"cave":
				var proj := food_need(e, s)
				v = 6.0 + (9.0 if proj > 4 else (5.0 if proj == 4 else 0.0))
				if tok == "cyl":
					v -= 5.0
			"explore":
				var ev := explore_value(e, s, 3 if tok == "cube" else 6)
				v = ev
				if tok == "cyl":
					v = v * 1.3 - 4.0 if cyl_ok else -1.0
			"idol":
				v = idol_value(e, s, a["i"])
			"sell":
				v = 0.4 if (D.IDOLS[a["i"]]["key"] in ["fert_bestiame", "materie", "visioni"] and e.era == 3) else -1.0
			"buy":
				var m: Dictionary = D.MARKET[a["m"]]
				var cost := 0.0
				for g in m["cost"]:
					cost += good_value(e, s, g)
				var gain := 3.0
				if m["key"] == "muro":
					gain = 2.0
					for c in ship_threats(e):
						if e.controller(c) == s and not e.cells[c]["wall"] and not _defensible(e, c):
							gain = 6.0
				elif m["key"] == "recipiente":
					gain = 2.0
				v = gain * 1.6 - cost * 0.6
			"majos":
				v = 4.0 if _offer_possible_value(e, s) > 0 else -1.0
			"pass":
				v = 0.5
				if food_gap(e, s) > 0:
					v = -3.0
			"end":
				v = 0.3
		if level == 0:
			v += rng.randf() * 3.0
		else:
			v += rng.randf() * 0.3
		if best.is_empty() or v > bv:
			bv = v
			best = a
	return best


func idol_value(e, s: int, i: int) -> float:
	match D.IDOLS[i]["key"]:
		"produzione":
			var mx := 0.0
			for c in 4:
				if e.players[s]["known"][c]:
					mx = maxf(mx, prod_value(e, s, c))
			return mx - 1.0
		"movimento":
			return explore_value(e, s, 3) - 1.0
		"ira":
			return 3.0 + 2.0 * maxi(e.ira["A"], e.ira["M"]) - 2.0
		"fert_paesani":
			var t := 0
			for c in e.cells:
				if e.cells[c]["set"] != "" and e.cells[c]["nat"][s][1] >= 2:
					t += 1
			return 2.0 * t - (2.0 if food_gap(e, s) > 0 else 0.0)
		"fert_bestiame":
			var t := 0
			for c in e.cells:
				if e.cells[c]["anim"] >= 2 and e.controller(c) == s:
					t += 1
			return 1.5 * t
		"offerta":
			return 4.0 if not e.offer_needs().is_empty() else -1.0
		"apprendimento":
			return 5.0
		"relitto":
			return 4.0 if e.era >= 2 else 2.0
		"dislocazione":
			return 1.0
		"materie":
			return 2.0 if e.era == 3 and e.dominio() else -1.0
		"cancellazione", "visioni":
			return 1.0 if e.era == 3 else -1.0
	return -1.0


func _offer_possible_value(e, s: int) -> int:
	var needs: Array = e.offer_needs()
	if needs.is_empty():
		return 0
	var have := {}
	for o in needs:
		have[o["good"]] = e._offer_have(s, o["good"])
	var plan_ := _offer(e, s, {"needs": needs, "have": have, "sac": {"prison": 0}})
	var t := 0
	for k in plan_:
		t += int(plan_[k])
	return t


# ================================================================ esplorazione

## Obiettivi raggiungibili: [{cell, who: "nob"/"pae"/"any", v}]
func targets(e, s: int) -> Array:
	var out := []
	var p: Dictionary = e.players[s]
	var isl: Dictionary = e.islands()
	var dg := danger(e)
	var offer_v := _offer_possible_value(e, s)
	var threats := ship_threats(e)
	var safe_ctrl := 0
	for c in e.controlled(s):
		if not threats.has(c) and dg_pre(e).get(c, 0) == 0:
			safe_ctrl += 1
	var threat_isl := {}
	for c in threats:
		threat_isl[isl.get(c, -1)] = true
	for c in e.cells:
		var cl: Dictionary = e.cells[c]
		if not e.is_land(c):
			continue
		var d: int = dg.get(c, 0)
		if d >= 3:
			continue
		var pen := 1.5 * d
		# materie prime
		if not cl["raw"].is_empty() and cl["conq"] == 0 and e._can_collect(s, c, isl):
			var v := 1.5
			match cl["raw"]["k"]:
				"legno":
					v += 2.0 * good_value(e, s, "legno") - (0.8 if e.era == 1 else 0.0)
				"argilla":
					v += 2.0 * good_value(e, s, "argilla")
				_:
					v += good_value(e, s, "pietra") + good_value(e, s, "ossidiana")
					if e.weapons(s) < 4:
						v += 1.0
			if e._last_token_of_island(c, isl):
				v -= 2.0
			out.append({"cell": c, "who": "any", "v": v - pen})
		# offerte
		if cl["t"] == "volcano" and offer_v > 0:
			out.append({"cell": c, "who": "nob", "offer": true, "v": 3.0 + 2.2 * mini(offer_v, 6)})
		# difesa dalle navi: portare nativi dove ci sono armi sufficienti
		if threats.has(c) and not cl["wall"] and e.weapons(s) >= 2 and e.nat_total(c) < 2:
			out.append({"cell": c, "who": "any", "v": 8.0 if (e.controller(c) == s or e.present(c, s)) else 5.0})
		# costruzione
		if e.is_terrain(c) and cl["set"] == "" and cl["conq"] == 0 and not threat_isl.has(isl.get(c, -1)) and d == 0:
			for kind in D.SETTLE:
				if D.SETTLE_TERRAIN[kind] == cl["t"] and p["known"][D.SETTLE_CRAFT[kind]] and e.set_res[kind] > 0 and e._build_ok(s, c, kind):
					var empty := 0
					for x in e.cells:
						if e.cells[x]["set"] != "" and e.cells[x]["conq"] == 0 and e.cells[x]["nat"][s][0] > 0 and e.controller(x) == -1:
							empty += 1
					var v: float = 4.5 - 0.4 * e.controlled(s).size() - 1.5 * empty
					if not cl["raw"].is_empty() and not e._can_collect(s, c, isl):
						continue
					# un insediamento vuoto è un regalo ai conquistadores: si costruisce portando anche un paesano
					if cl["nat"][s][1] > 0:
						out.append({"cell": c, "who": "nob", "v": v - pen})
					else:
						out.append({"cell": c, "who": "nobgroup", "need": 2, "v": v - pen})
					break
		# controllo e produzione degli insediamenti
		if cl["set"] != "" and cl["conq"] == 0 and e.pae_can_end(s, c) and d < 2:
			var mine: int = cl["nat"][s][1]
			var others := false
			for q in e.n:
				if q != s and cl["nat"][q][1] > 0:
					others = true
			if not others:
				var v := 0.0
				var crowd: bool = not p["cave"] and e.pae_on_map(s) >= 4
				if mine == 0:
					v = 6.0 if e.controller(c) == -1 else 0.0
					if safe_ctrl == 0 and e.controller(c) == -1:
						v = 14.0
				elif mine == 1:
					v = -1.0 if crowd else 3.0
				elif cl["set"] in ["pesca", "grano"] and mine < 4:
					v = 1.2
				if cl["set"] in ["pesca", "grano"] and food_gap(e, s) > 0 and not crowd:
					v += 2.5
				if v > 0:
					out.append({"cell": c, "who": "pae", "v": v - pen})
		# apprendimento: nobile su insediamento di un mestiere ignoto con paesani di chi lo conosce
		if cl["set"] != "" and cl["conq"] == 0 and not p["known"][D.SETTLE_CRAFT[cl["set"]]]:
			var teach: bool = cl["neutral"] > 0
			for q in e.n:
				if q != s and cl["nat"][q][1] > 0 and e.players[q]["known"][D.SETTLE_CRAFT[cl["set"]]]:
					teach = true
			if teach:
				out.append({"cell": c, "who": "nob", "v": 6.5 - pen})
		# riconquista
		if cl["conq"] > 0 and e.weapons(s) >= cl["conq"]:
			out.append({"cell": c, "who": "nobgroup", "need": cl["conq"], "v": 9.0 + 2.0 * cl["conq"]})
		# radunare
		if cl["set"] in ["suini", "gregge"] and cl["anim"] == 0 and p["known"][D.SETTLE_CRAFT[cl["set"]]] and e.wild[e.anim_kind(c)] > (0 if e.dominio() else 1) and e.controller(c) in [s, -1]:
			var hv := 3.0
			for o in e.offer_needs():
				if o["good"] == e.anim_kind(c):
					hv += 3.0
			out.append({"cell": c, "who": "any", "v": hv - pen})
	return out


## Distanze da una cella ad ogni altra, muovendosi per terra (nativi) — BFS limitata.
func land_dist(e, s: int, from: Vector2i, maxd: int, nob: int, pae: int) -> Dictionary:
	var dist := {from: 0}
	var q := [from]
	while not q.is_empty():
		var x: Vector2i = q.pop_front()
		if dist[x] >= maxd:
			continue
		if x != from and e.cells[x]["conq"] > 0:
			continue
		for y in e.nb(x):
			if dist.has(y) or not e.can_enter(s, y, nob, pae):
				continue
			dist[y] = dist[x] + 1
			q.append(y)
	return dist


func explore_value(e, s: int, moves: int) -> float:
	var t := _plan(e, s, moves)
	if t.is_empty():
		return 0.0
	return t["v"]


## Sceglie il miglior gruppo e la migliore destinazione raggiungibile con i movimenti a disposizione.
func _plan(e, s: int, moves: int) -> Dictionary:
	var tg := targets(e, s)
	if tg.is_empty():
		return {}
	var dg := danger(e)
	var best := {}
	var bv := 0.0
	# obiettivi dei nobili già occupati da un altro nobile della tribù: non servono due nobili
	var nob_at := {}
	for c in e.cells:
		if e.cells[c]["nat"][s][0] > 0:
			nob_at[c] = true
	var learning := {}
	for c in e.cells:
		var cl: Dictionary = e.cells[c]
		if cl["nat"][s][0] > 0 and cl["set"] != "" and not e.players[s]["known"][D.SETTLE_CRAFT[cl["set"]]]:
			learning[D.SETTLE_CRAFT[cl["set"]]] = c
	for c in e.cells:
		var a: Array = e.cells[c]["nat"][s]
		if a[0] + a[1] == 0:
			continue
		if e.explore_ctx.get("frozen", []).has(c):
			continue
		var groups := []
		if a[0] > 0:
			groups.append([1, 0])
			if a[1] > 0:
				groups.append([1, mini(a[1], 4)])
		if a[1] > 0:
			# non lasciare un insediamento senza controllo
			var spare: int = a[1]
			if e.cells[c]["set"] != "" and e.controller(c) == s:
				spare -= 1
			if dg.get(c, 0) >= 2:
				spare = a[1]
			if spare > 0:
				groups.append([0, 1])
		for gr in groups:
			var nob: int = gr[0]
			var pae: int = gr[1]
			var dist := land_dist(e, s, c, moves, nob, pae)
			# via mare (un movimento)
			var sea := {}
			if nob > 0:
				for d in e.move_dests(s, c, nob, pae):
					if not d["sea"].is_empty() and not dist.has(d["to"]):
						sea[d["to"]] = d
			var leave_pen := 0.0
			if dg.get(c, 0) >= 2:
				leave_pen = -2.0 * dg[c] * (nob + pae)
			# valore di restare dove si è
			var stay := 0.0
			for t in tg:
				if t["cell"] == c and _fits(t, nob, pae) and (not t.get("offer", false) or e.explore_ctx.get("ends", []).has(c)):
					stay = maxf(stay, t["v"])
			for t in tg:
				var who: String = t["who"]
				if not _fits(t, nob, pae):
					continue
				if who == "nob" and nob_at.has(t["cell"]):
					continue
				var tcl: Dictionary = e.cells[t["cell"]]
				if who == "nob" and tcl["set"] != "" and learning.has(D.SETTLE_CRAFT[tcl["set"]]) and learning[D.SETTLE_CRAFT[tcl["set"]]] != t["cell"] and not e.players[s]["known"][D.SETTLE_CRAFT[tcl["set"]]]:
					continue
				if who == "nob" and nob == 0:
					continue
				# i paesani che producono cibo non vanno a raccogliere materie prime
				if nob == 0 and who != "pae" and e.cells[c]["set"] in ["pesca", "grano"] and e.controller(c) == s:
					continue
				if who == "pae" and pae == 0:
					continue
				if who == "nobgroup" and (nob == 0 or nob + pae < t["need"]):
					continue
				var cell: Vector2i = t["cell"]
				var steps := -1
				if cell == c:
					# un nobile già sul vulcano deve scendere e risalire per fare l'offerta
					if not t.get("offer", false) or moves < 2:
						continue
					steps = 2
				elif dist.has(cell):
					steps = dist[cell]
				elif sea.has(cell):
					steps = 1
				if steps < 0 or steps > moves:
					continue
				if pae > 0 and e.cells[cell]["conq"] == 0 and not e.pae_can_end(s, cell):
					continue
				var v: float = t["v"] - 0.6 * steps - leave_pen - stay
				if sea.has(cell) and e.cells[sea[cell]["sea"][0]]["canoe"] <= 0 and not e.players[s]["canoe_free"]:
					v -= 1.0
				# lasciare un insediamento sguarnito costa
				if e.cells[c]["set"] != "" and pae > 0 and e.cells[c]["nat"][s][1] - pae <= 0 and e.controller(c) == s and dg.get(c, 0) < 2:
					v -= 5.0
				if e.cells[c]["set"] != "" and e.cells[c]["conq"] == 0 and e.nat_total(c) - nob - pae <= 0 and dg.get(c, 0) < 2:
					v -= 3.0 + (2.0 if e.cells[c]["anim"] > 0 else 0.0)
				if v > bv:
					bv = v
					best = {"from": c, "nob": nob, "pae": pae, "to": cell, "steps": steps, "v": v, "sea": sea.has(cell) and not dist.has(cell)}
	# evacuazione: nativi in pericolo verso la cella sicura più vicina
	var safe_ctrl := 0
	for c in e.controlled(s):
		if dg.get(c, 0) == 0:
			safe_ctrl += 1
	for c in e.cells:
		var a: Array = e.cells[c]["nat"][s]
		if a[0] + a[1] == 0 or dg.get(c, 0) < 2:
			continue
		var lethal: bool = dg[c] >= 3
		if safe_ctrl == 0 and e.controller(c) == s and not lethal and a[0] == 0:
			continue
		# i nobili si salvano per primi (senza nobili la tribù è perduta); i paesani se il pericolo è mortale
		var groups := []
		if a[0] > 0:
			groups.append([a[0], a[1] if lethal or safe_ctrl > 0 else 0])
		elif lethal or safe_ctrl > 0:
			groups.append([0, a[1]])
		for gr in groups:
			var gn: int = gr[0]
			var gp: int = gr[1]
			if gn + gp == 0:
				continue
			var w: float = (6.0 if lethal else 2.0) * (2.5 * gn + gp)
			if gn > 0 and e.nob_on_map(s) <= gn:
				w *= 2.0
			var dist := land_dist(e, s, c, moves, gn, gp)
			var cands := {}
			for x in dist:
				cands[x] = {"steps": dist[x], "sea": []}
			if gn > 0:
				for d in e.move_dests(s, c, gn, gp):
					if not cands.has(d["to"]):
						cands[d["to"]] = {"steps": 1, "sea": d["sea"]}
			for x in cands:
				if dg.get(x, 0) == 0 and x != c and e.cells[x]["conq"] == 0 and (gp == 0 or e.pae_can_end(s, x)):
					var v: float = w - 0.5 * cands[x]["steps"]
					if v > bv:
						bv = v
						best = {"from": c, "nob": gn, "pae": gp, "to": x, "steps": cands[x]["steps"], "v": v, "sea": not cands[x]["sea"].is_empty()}
	return best


func _fits(t: Dictionary, nob: int, pae: int) -> bool:
	match t["who"]:
		"nob":
			return nob > 0
		"pae":
			return pae > 0
		"nobgroup":
			return nob > 0 and nob + pae >= t.get("need", 1)
	return true


func _move(e, s: int, req: Dictionary):
	var left: int = req["left"]
	var t := _plan(e, s, left)
	if t.is_empty() or t["v"] <= 0.2:
		return {"done": true, "force": true}
	var from: Vector2i = t["from"]
	var nob: int = t["nob"]
	var pae: int = t["pae"]
	if t["sea"]:
		for d in e.move_dests(s, from, nob, pae):
			if d["to"] == t["to"] and not d["sea"].is_empty():
				return {"from": from, "to": t["to"], "nob": nob, "pae": pae, "sea": d["sea"]}
	if t["to"] == from:
		for y in e.nb(from):
			if e.is_land(y) and e.cells[y]["conq"] == 0:
				return {"from": from, "to": y, "nob": nob, "pae": pae, "sea": []}
		return {"done": true, "force": true}
	# primo passo del percorso via terra
	var dist := land_dist(e, s, t["to"], 6, nob, pae)
	var step: Vector2i = t["to"]
	var bd := 999
	for y in e.nb(from):
		if dist.has(y) and e.can_enter(s, y, nob, pae) and dist[y] < bd:
			# il passo intermedio deve essere percorribile e, se è l'ultimo movimento, valido
			if y != t["to"] and e.cells[y]["conq"] > 0:
				continue
			if pae > 0 and y != t["to"] and not e.pae_can_end(s, y) and left <= 1:
				continue
			bd = dist[y]
			step = y
	if step == t["to"] and e.hdist(from, step) > 1:
		return {"done": true, "force": true}
	return {"from": from, "to": step, "nob": nob, "pae": pae, "sea": []}


func _opt(e, s: int, req: Dictionary):
	var legal: Array = req["legal"]
	var dg := danger(e)
	var best: Dictionary = {"k": "done"}
	var bv := 0.0
	for a in legal:
		var v := 0.0
		match a["k"]:
			"collect":
				v = 5.0
				if e._last_token_of_island(a["cell"], e.islands()):
					v = 0.5 if e.era == 3 else 1.5
			"build":
				var bc: Vector2i = a["cell"]
				var th_isl := {}
				var isl2: Dictionary = e.islands()
				for x in ship_threats(e):
					th_isl[isl2.get(x, -1)] = true
				if e.cells[bc]["nat"][s][1] == 0 or th_isl.has(isl2.get(bc, -1)) or dg.get(bc, 0) > 0:
					continue
				v = 4.0
				# preferisce il mestiere con l'invenzione già sviluppata
				var cr: int = D.SETTLE_CRAFT[a["set"]]
				if e.players[s]["inv"][cr][0]:
					v += 1.0
				v -= 0.6 * e.controlled(s, a["set"]).size()
			"herd":
				v = 3.0 + a["q"]
			"offer":
				v = 2.0 * _offer_possible_value(e, s)
			_:
				v = -1.0
		if v > bv:
			bv = v
			best = a
	return best


func _offer(e, s: int, req: Dictionary) -> Dictionary:
	var out := {}
	var have: Dictionary = req["have"].duplicate()
	var p: Dictionary = e.players[s]
	var food_reserve := food_need(e, s)
	var food_left: int = e.food_value(s)
	var fg := focus_god(e)
	var needs: Array = req["needs"].duplicate()
	needs.sort_custom(func(a, b): return a["g"] == fg and b["g"] != fg)
	for o in needs:
		var g: String = o["good"]
		var key: String = o["g"] + ":" + g
		var q := mini(int(o["need"]), int(have.get(g, 0)))
		# non lasciare i paesani senza cibo
		if D.GOODS.has(g) and D.GOODS[g].get("food", 0) > 0 and not (o["g"] == fg and e.ira[fg] >= 2 and D.GOODS[g].get("per", false)):
			var after: int = food_left - q * D.GOODS[g]["food"]
			while q > 0 and after < food_reserve:
				q -= 1
				after += D.GOODS[g]["food"]
			food_left -= q * D.GOODS[g]["food"]
		if g in ["capra", "suino"] and o["g"] != fg:
			q = mini(q, maxi(0, int(have.get(g, 0)) - 2 * e.controlled(s, "gregge" if g == "capra" else "suini").size()))
		if q > 0:
			out[key] = q
			have[g] = int(have.get(g, 0)) - q
	# sacrifici di prigionieri: per completare l'offerta di un dio
	var pris: int = req["sac"]["prison"]
	var keep_pris := 0
	if e.mission >= 0 and D.MISSIONS[e.mission]["key"] == "guerrieri":
		keep_pris = e.mission_value()
	pris = maxi(0, pris - keep_pris)
	for g in ["A", "M"]:
		var missing := 0
		for o in req["needs"]:
			if o["g"] == g:
				missing += o["need"] - int(out.get(o["g"] + ":" + o["good"], 0))
		if missing <= 0 or (missing > pris and e.era < 3 and e.ira[g] < 2):
			continue
		for o in req["needs"]:
			if o["g"] != g:
				continue
			var key: String = o["g"] + ":" + o["good"]
			var left: int = o["need"] - int(out.get(key, 0))
			while left > 0 and pris > 0:
				out[key + ":sac"] = int(out.get(key + ":sac", 0)) + 1
				pris -= 1
				left -= 1
	return out
