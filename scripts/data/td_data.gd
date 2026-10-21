class_name TD
extends RefCounted
## Dati di Tindaya: beni, mestieri, invenzioni, carte, basi della mappa, tabelle.
## Tutto quello che il motore e l'IA leggono dalle carte e dalle plance sta qui.

# ---------------------------------------------------------------- mestieri
const PESCA := 0
const SUINI := 1
const PASTORI := 2
const AGRI := 3
const CRAFTS := ["Pescatori", "Allevatori di suini", "Pastori", "Agricoltori"]
const CRAFT_SHORT := ["Pesca", "Suini", "Pastori", "Agricoltura"]
## Insediamento di ogni mestiere e terreno su cui si costruisce.
const SETTLE := ["pesca", "suini", "gregge", "grano"]
const SETTLE_NAME := {"pesca": "Insediamento di pesca", "suini": "Allevamento di suini", "gregge": "Gregge", "grano": "Campo di grano"}
const SETTLE_TERRAIN := {"pesca": "coast", "suini": "forest", "gregge": "mountain", "grano": "forest"}
const SETTLE_CRAFT := {"pesca": 0, "suini": 1, "gregge": 2, "grano": 3}
const TERRAIN_NAME := {"forest": "Foresta", "coast": "Costa", "mountain": "Montagna", "volcano": "Vulcano", "abyss": "Abisso", "sea": "Mare"}

# ---------------------------------------------------------------- beni
## food: viveri per unità; per: deperibile (diventa rifiuto); jar: cibo non deperibile (recipiente da 3)
## fire: serve per il fuoco; weapon: arma; raw: materia prima della plancia tribù
const GOODS := {
	"pesce": {"name": "Pesce fresco", "food": 1, "per": true},
	"sale": {"name": "Sale"},
	"pesce_aff": {"name": "Pesce affumicato", "food": 2, "jar": true},
	"letame": {"name": "Letame", "fire": true},
	"stinco": {"name": "Stinco", "food": 3, "per": true},
	"carne_salata": {"name": "Carne salata", "food": 3, "jar": true},
	"latte": {"name": "Latte", "food": 1, "per": true},
	"corno": {"name": "Corno", "weapon": true},
	"carne_capra": {"name": "Carne di capra", "food": 1, "per": true},
	"formaggio": {"name": "Formaggio", "food": 2, "jar": true},
	"fico": {"name": "Fico", "food": 1, "per": true},
	"paglia": {"name": "Paglia", "fire": true},
	"cereali": {"name": "Cereali"},
	"farina": {"name": "Farina tostata", "food": 3, "jar": true},
	"legno": {"name": "Legno", "fire": true, "raw": true},
	"argilla": {"name": "Argilla", "raw": true},
	"pietra": {"name": "Pietra", "raw": true},
	"ossidiana": {"name": "Ossidiana", "weapon": true, "raw": true},
}
const GOOD_ORDER := ["pesce", "sale", "pesce_aff", "letame", "stinco", "carne_salata", "latte", "corno",
	"carne_capra", "formaggio", "fico", "paglia", "cereali", "farina", "legno", "argilla", "pietra", "ossidiana"]
## Beni prodotti da ogni mestiere (per la plancia).
const CRAFT_GOODS := [["pesce", "sale", "pesce_aff"], ["letame", "stinco", "carne_salata"],
	["latte", "corno", "carne_capra", "formaggio"], ["fico", "paglia", "cereali", "farina"]]

# ---------------------------------------------------------------- invenzioni
const INV := [
	[{"name": "Salina", "cost": ["legno", "argilla"]}, {"name": "Affumicatoio", "cost": ["legno", "pietra"]}],
	[{"name": "Lama da allevatore", "cost": ["legno", "ossidiana"]}, {"name": "Salatoio", "cost": ["argilla", "pietra"]}],
	[{"name": "Lama da pastore", "cost": ["legno", "ossidiana"]}, {"name": "Formaggera", "cost": ["argilla", "pietra"]}],
	[{"name": "Aratro", "cost": ["legno", "pietra"]}, {"name": "Pietra da macina", "cost": ["pietra", "pietra"]}],
]
## Conversione in cibo non deperibile (invenzione di 2° livello): da -> a, costo una unità.
const CONVERT := [
	{"from": "pesce", "to": "pesce_aff", "pay": "paglia"},
	{"from": "stinco", "to": "carne_salata", "pay": "sale"},
	{"from": "latte", "to": "formaggio", "pay": "legno"},
	{"from": "cereali", "to": "farina", "pay": "legno"},
]
const CAVE_COST := ["legno", "argilla", "pietra"]

# ---------------------------------------------------------------- tribù
const TRIBES := [
	{"name": "Tedote", "res": ["sale", "pesce_aff", "formaggio", "ossidiana"], "text": "Tribù prolifica: inizia con un 4° paesano sulla mappa e con la seconda caverna già costruita."},
	{"name": "Taoro", "res": ["pesce", "carne_salata", "corno", "letame"], "craft": 3, "text": "Agricoltori esperti: un'invenzione agricola in più (Aratro o Pietra da macina) e +1 paglia a ogni produzione agricola."},
	{"name": "Agana", "res": ["latte", "carne_salata", "paglia", "pietra"], "text": "Viaggiatori: fino a 4 movimenti per esplorazione e una canoa gratuita da mettere in mare."},
	{"name": "Arucas", "res": ["fico", "carne_salata", "corno", "letame"], "text": "Mastri inventori: le invenzioni di 2° livello costano una materia prima in meno."},
	{"name": "Tihuya", "res": ["sale", "pesce", "formaggio", "legno"], "text": "Fedeli ferventi: all'inizio di ogni era prendono un idolo dal mazzo.", "nosolo": true},
	{"name": "Majos", "res": ["latte", "carne_salata", "corno", "ossidiana"], "text": "Tribù devota: una volta per era fa un'offerta senza segnalino azione e senza nobile sul vulcano, con +1 unità dalla riserva.", "nosolo": true},
	{"name": "Orone", "res": ["pesce", "farina", "corno", "pietra"], "craft": 0, "text": "Pescatori esperti: un'invenzione della pesca in più (Salina o Affumicatoio) e +1 sale a ogni produzione della pesca."},
	{"name": "Jandia", "res": ["sale", "pesce", "farina", "argilla"], "text": "Abili commercianti: al mercato dell'artigianato pagano una risorsa in meno."},
	{"name": "Ecero", "res": ["fico", "pesce_aff", "paglia", "argilla"], "text": "Montanari: +1 ossidiana ogni volta che raccolgono un segnalino minerale."},
]

# ---------------------------------------------------------------- preparazione
## Carta riepilogo: per numero di giocatori, i mestieri iniziali di ogni posto [mestiere con invenzione, altro mestiere].
const SETUP_CRAFTS := {
	1: [[2, 3]],
	2: [[0, 1], [2, 3]],
	3: [[0, 3], [1, 3], [2, 3]],
	4: [[0, 1], [1, 3], [2, 0], [3, 2]],
}
## Terreni (foreste, montagne, coste) e segnalini azione iniziali (cubi, cilindri).
const SETUP_TERRAIN := {1: [10, 8, 10], 2: [12, 8, 10], 3: [14, 8, 10], 4: [16, 8, 10]}
const SETUP_TOKENS := {1: [3, 2], 2: [3, 1], 3: [2, 2], 4: [2, 1]}
const RAW_LIMIT := [8, 7, 6]   # capacità dei depositi di materie prime per difficoltà

## Ricompense dei segnalini materia prima (sul retro).
const ARGILLA := [1, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 4]
const LEGNO := [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 3]   # + numero dell'era
## minerali: [ossidiana, pietra]
const MIN_INI := [[0, 3], [0, 3], [1, 2], [1, 2], [1, 2], [1, 2], [2, 1], [2, 1], [3, 0], [3, 0]]
const MIN_VUL := [[0, 3], [0, 3], [1, 2], [1, 2], [1, 2], [1, 2], [1, 2], [2, 1], [2, 1], [2, 1], [2, 1], [2, 1], [2, 1], [2, 1], [2, 1], [3, 0], [3, 0], [3, 0], [3, 0], [3, 0]]

## Controllo dell'arcipelago: per numero di giocatori, soglie di nativi vivi -> massimo conquistadores.
## fascia i (0..4) -> massimo 6+i. Le soglie sono il minimo di nativi per entrare nella fascia.
const CONTROL := {1: [0, 6, 7, 8, 9], 2: [0, 9, 11, 13, 15], 3: [0, 13, 16, 19, 22], 4: [0, 17, 21, 25, 29]}

# ---------------------------------------------------------------- mappa
## Forma di ogni base: 14 esagoni, coordinate "doppie" (x2, riga) con esagoni a punta in su.
const SHAPE := [[3, 0], [5, 0], [2, 1], [4, 1], [6, 1], [1, 2], [3, 2], [5, 2], [7, 2], [2, 3], [4, 3], [6, 3], [3, 4], [5, 4]]
## Posizione di vulcano e abisso su ogni base (n = lato nero dormiente, r = lato rosso).
const BASES := {
	1: {"n": [[4, 3], [5, 0]], "r": [[3, 0], [6, 3]]},
	2: {"n": [[4, 1], [4, 3]], "r": [[5, 4], [6, 1]]},
	3: {"n": [[1, 2], [7, 2]], "r": [[3, 0], [5, 2]]},
	4: {"n": [[5, 2], [2, 1]], "r": [[3, 2], [5, 4]]},
	5: {"n": [[6, 1], [4, 3]], "r": [[2, 3], [3, 0]]},
	6: {"n": [[3, 2], [6, 1]], "r": [[4, 1], [2, 3]]},
	7: {"n": [[1, 2], [4, 1]], "r": [[5, 2], [2, 1]]},
	8: {"n": [[2, 1], [6, 3]], "r": [[4, 1], [2, 3]]},
}
## Posizioni delle 8 basi sulla tavola (traslazioni della forma, che tassella il piano).
const SLOTS := [[0, 0], [6, 2], [11, -1], [17, 1], [1, 5], [7, 7], [12, 4], [18, 6]]

# ---------------------------------------------------------------- eventi
## M = catastrofe di Moneiba, A = di Acoran, T = tsunami, E = eruzione, W/G/B = navi bianca, grigia, nera.
## lvl: livello di difficoltà (1 basso, 2 medio, 3 alto): si usano le carte fino al livello scelto.
const EVENTS := {
	1: [
		{"lvl": 2, "seq": ["M", "A", "T", "W", "G", "E"]},
		{"lvl": 3, "seq": ["M", "T", "W", "G", "B", "A"]},
		{"lvl": 3, "seq": ["M", "A", "W", "G", "B", "T"]},
		{"lvl": 1, "seq": ["M", "T", "W", "A"]},
		{"lvl": 3, "seq": ["E", "T", "W", "G", "M", "A"]},
		{"lvl": 2, "seq": ["M", "W", "G", "B", "E", "A"]},
	],
	2: [
		{"lvl": 2, "seq": ["T", "A", "M", "W", "G", "E", "B"]},
		{"lvl": 1, "seq": ["M", "E", "W", "G", "A"]},
		{"lvl": 3, "seq": ["T", "E", "M", "W", "G", "B", "A"]},
		{"lvl": 2, "seq": ["M", "A", "T", "W", "G", "B", "E"]},
		{"lvl": 3, "seq": ["A", "E", "B", "W", "G", "T", "M"]},
		{"lvl": 3, "seq": ["W", "E", "G", "T", "B", "A", "M"]},
	],
	3: [
		{"lvl": 1, "seq": ["W", "G", "B", "A", "M", "E"]},
		{"lvl": 3, "seq": ["E", "T", "M", "A", "W", "G", "B"]},
		{"lvl": 2, "seq": ["T", "W", "E", "G", "A", "B", "M"]},
		{"lvl": 2, "seq": ["M", "A", "E", "W", "G", "T", "B"]},
		{"lvl": 3, "seq": ["T", "A", "E", "W", "M", "G", "B"]},
		{"lvl": 3, "seq": ["E", "W", "T", "A", "M", "G", "B"]},
	],
}
const EV_NAME := {"M": "Catastrofe di Moneiba", "A": "Catastrofe di Acoran", "T": "Tsunami", "E": "Eruzione",
	"W": "Nave bianca", "G": "Nave grigia", "B": "Nave nera"}
const SHIP_NAME := {"W": "bianca", "G": "grigia", "B": "nera"}

## Profezie di Tibiabin: per ogni carta, numero di vulcano/abisso per era (colonne 1, 2, 3).
const PROPHECY := [
	{"M": [3, 7, 6], "T": [6, 8, 2], "A": [4, 5, 4], "E": [5, 2, 1]},
	{"M": [8, 2, 7], "T": [2, 6, 5], "A": [3, 7, 8], "E": [1, 4, 3]},
	{"M": [5, 8, 1], "T": [1, 3, 3], "A": [2, 4, 6], "E": [4, 7, 8]},
	{"M": [1, 3, 2], "T": [8, 7, 4], "A": [6, 2, 5], "E": [7, 8, 6]},
	{"M": [7, 4, 5], "T": [5, 2, 6], "A": [8, 1, 3], "E": [3, 6, 7]},
	{"M": [6, 5, 8], "T": [4, 1, 7], "A": [7, 8, 1], "E": [2, 3, 4]},
	{"M": [4, 6, 4], "T": [7, 5, 8], "A": [1, 3, 2], "E": [6, 1, 5]},
	{"M": [2, 1, 3], "T": [3, 4, 1], "A": [5, 6, 7], "E": [8, 5, 2]},
]

## Carte offerta: 4 spazi (dal primo all'ultimo). Era 1: spazi 1-2; era 2: 1-3; era 3: 2-4.
const OFFERINGS := [
	["fico", "stinco", "sale", "formaggio"],
	["latte", "suino", "carne_capra", "pesce_aff"],
	["fico", "sale", "latte", "carne_salata"],
	["pesce", "suino", "sale", "formaggio"],
	["ossidiana", "paglia", "stinco", "pesce_aff"],
	["pesce", "cereali", "corno", "carne_salata"],
	["cereali", "ossidiana", "carne_capra", "farina"],
	["pesce", "capra", "suino", "farina"],
]
const OFFER_SLOTS := {1: [0, 1], 2: [0, 1, 2], 3: [1, 2, 3]}

## Catastrofi. prot: cosa protegge ("muro" muri e idoli di protezione, "letame", "fuoco", "arma", "" niente).
const CAT_A := [
	{"key": "guayota", "name": "Guayota", "prot": "", "text": "Tutti i nativi sulle isole colpite muoiono, a meno che non siano sui vulcani a pregare. Il bestiame incustodito fugge nelle terre selvagge. I conquistadores non sono colpiti."},
	{"key": "terremoto", "name": "Terremoto", "prot": "", "text": "Rimuovete le greggi dalle isole colpite: capre e paesani su di esse muoiono. Rimuovete i segnalini minerale dalle isole."},
	{"key": "siccita", "name": "Siccità", "prot": "letame", "text": "Rimuovete i campi di grano dalle isole colpite: i paesani su di essi muoiono. Ogni unità di letame salva un campo."},
	{"key": "tibiceni", "name": "Tibiceni", "prot": "muro", "text": "Tutti gli animali sulle isole colpite muoiono, e metà di quelli di ogni deposito delle terre selvagge. I muri proteggono; un idolo di protezione salva il bestiame di un insediamento."},
	{"key": "incendio", "name": "Incendio", "prot": "", "text": "Rimuovete gli allevamenti di suini e i segnalini legno dalle isole colpite: suini e paesani su di essi muoiono."},
]
const CAT_M := [
	{"key": "tornado", "name": "Tornado", "prot": "muro", "text": "Rimuovete le greggi dalle isole colpite: capre e paesani su di esse muoiono. Rimuovete le canoe adiacenti. Muri e idoli di protezione salvano un gregge."},
	{"key": "pirati", "name": "Pirati", "prot": "arma", "text": "Tutti i paesani sulle isole colpite muoiono e il bestiame fugge. Un'arma salva un paesano; muri e idoli di protezione salvano il terreno."},
	{"key": "tempesta", "name": "Tempesta tropicale", "prot": "muro", "text": "Rimuovete gli insediamenti di pesca e i segnalini argilla dalle isole colpite: i paesani su di essi muoiono. Muri e idoli di protezione salvano un insediamento."},
	{"key": "borondon", "name": "San Borondon", "prot": "", "text": "Le isole colpite scompaiono: tutto ciò che c'è sopra, vulcani compresi, è rimosso dal gioco."},
	{"key": "locuste", "name": "Locuste", "prot": "fuoco", "text": "Rimuovete i campi di grano dalle isole colpite (nessun effetto sulla popolazione). Ogni unità di fuoco (2 fra legno, letame, paglia) salva un campo."},
]

## Ira degli dèi: 0 giallo (1 anello), 1-2 arancione (2 anelli), 3 rosso (3 anelli), 4 catastrofe finale.
const IRA_RINGS := [1, 2, 2, 3, 3]
const IRA_START := 1

# ---------------------------------------------------------------- idoli
## when: "a" fase azioni, "e" fase eventi, "f" fine partita. sun: solo modalità dominio.
const IDOLS := [
	{"key": "protezione", "name": "Idolo di protezione", "when": "e", "img": "idol_0"},
	{"key": "ira", "name": "Idolo dell'ira divina", "when": "a", "img": "idol_1"},
	{"key": "cancellazione", "name": "Idolo della cancellazione", "when": "a", "sun": true, "img": "idol_2"},
	{"key": "visioni", "name": "Idolo delle visioni", "when": "a", "sun": true, "img": "idol_3"},
	{"key": "offerta", "god": "AM", "name": "Idolo dell'offerta", "when": "a", "img": "idol_4"},
	{"key": "apprendimento", "name": "Idolo dell'apprendimento", "when": "a", "img": "idol_5"},
	{"key": "solidarieta", "name": "Idolo della solidarietà", "when": "f", "sun": true, "img": "idol_6"},
	{"key": "offerta", "god": "M", "name": "Idolo dell'offerta (Moneiba)", "when": "a", "img": "idol_7"},
	{"key": "solidarieta", "name": "Idolo della solidarietà", "when": "f", "sun": true, "img": "idol_8"},
	{"key": "produzione", "name": "Idolo di produzione", "when": "a", "img": "idol_9"},
	{"key": "relitto", "name": "Idolo del relitto", "when": "a", "img": "idol_10"},
	{"key": "movimento", "name": "Idolo di movimento", "when": "a", "img": "idol_11"},
	{"key": "solidarieta", "name": "Idolo della solidarietà", "when": "f", "sun": true, "img": "idol_12"},
	{"key": "solidarieta", "name": "Idolo della solidarietà", "when": "f", "sun": true, "img": "idol_13"},
	{"key": "protezione", "name": "Idolo di protezione", "when": "e", "img": "idol_14"},
	{"key": "offerta", "god": "A", "name": "Idolo dell'offerta (Acoran)", "when": "a", "img": "idol_15"},
	{"key": "materie", "name": "Idolo delle materie prime", "when": "a", "img": "idol_16"},
	{"key": "dislocazione", "name": "Idolo della dislocazione", "when": "a", "img": "idol_17"},
	{"key": "solidarieta", "name": "Idolo della solidarietà", "when": "f", "sun": true, "img": "idol_18"},
	{"key": "fert_bestiame", "name": "Idolo della fertilità (bestiame)", "when": "a", "img": "idol_19"},
	{"key": "produzione", "name": "Idolo di produzione", "when": "a", "img": "idol_20"},
	{"key": "fert_paesani", "name": "Idolo della fertilità (paesani)", "when": "a", "img": "idol_21"},
]
const IDOL_TEXT := {
	"protezione": "Protegge un terreno dove sei presente da una catastrofe contro cui valgono i muri, oppure respinge un attacco dei conquistadores. Non protegge da eruzioni e tsunami.",
	"ira": "Diminuisci di un livello l'ira di un dio a scelta e prendi un idolo dal mazzo.",
	"cancellazione": "Scarta un obiettivo segreto (di un altro giocatore o tuo) con il suo segnalino punteggio.",
	"visioni": "Guarda un obiettivo segreto di un altro giocatore; puoi scambiarne il segnalino punteggio con uno dei tuoi.",
	"offerta": "Soddisfa per intero la richiesta di una risorsa sulla carta offerta del dio indicato, con risorse dalla riserva. Non serve un nobile sul vulcano.",
	"apprendimento": "Apprendi subito un mestiere: un tuo nobile deve trovarsi su un insediamento di quel mestiere insieme a un nativo che lo conosce.",
	"solidarieta": "Resta nascosto fino al calcolo finale: +1 punto solidarietà.",
	"produzione": "Esegui una singola produzione di un mestiere che conosci, come con un cubo, senza usare segnalini.",
	"relitto": "Rimuovi una nave a scelta: la sua invasione non avviene.",
	"movimento": "Esegui una singola esplorazione, come con un cubo, senza usare segnalini.",
	"materie": "Rimuovi fino a 2 segnalini materia prima dai tuoi depositi.",
	"dislocazione": "Sposta la figura di Acoran o di Moneiba su un altro vulcano.",
	"fert_bestiame": "Il bestiame dei tuoi insediamenti si riproduce subito (2 o più animali: +1).",
	"fert_paesani": "I tuoi paesani si riproducono subito (2 o più su un insediamento: +1).",
}

# ---------------------------------------------------------------- mercato
const MARKET := [
	{"key": "recipiente", "name": "Grande recipiente", "cost": ["argilla", "argilla", "argilla"], "text": "I tuoi recipienti hanno capacità illimitata."},
	{"key": "idolo", "name": "Idolo", "cost": ["argilla", "argilla", "argilla"], "text": "Prendi un idolo dal mazzo."},
	{"key": "muro", "name": "Muro", "cost": ["letame", "pietra", "argilla"], "text": "Costruisci un muro su un terreno dove sei presente."},
	{"key": "idolo", "name": "Idolo", "cost": ["sale", "sale", "sale"], "text": "Prendi un idolo dal mazzo."},
	{"key": "idolo", "name": "Idolo", "cost": ["argilla", "argilla", "pietra", "pietra"], "text": "Prendi un idolo dal mazzo."},
	{"key": "idolo", "name": "Idolo", "cost": ["pietra", "pietra", "pietra"], "text": "Prendi un idolo dal mazzo."},
	{"key": "muro", "name": "Muro", "cost": ["paglia", "pietra", "argilla"], "text": "Costruisci un muro su un terreno dove sei presente."},
]

# ---------------------------------------------------------------- missioni (alleanza)
## v: valori per difficoltà [basso, medio, alto]; v34: valori con 3-4 giocatori; gt: "più di" invece di "almeno".
const MISSIONS := [
	{"key": "prolifici", "name": "Prolifici", "v": [3, 4, 5], "gt": true, "text": "Ogni tribù deve avere più di %d paesani vivi."},
	{"key": "allevatori", "name": "Allevatori", "v": [1, 2, 3], "gt": true, "text": "Ogni tribù deve avere più di %d animali negli insediamenti che controlla."},
	{"key": "guerrieri", "name": "Guerrieri", "v": [3, 4, 5], "v34": [2, 3, 4], "text": "Ogni tribù deve avere almeno %d conquistadores nella propria prigione."},
	{"key": "sviluppatori", "name": "Sviluppatori", "v": [3, 4, 5], "v34": [4, 5, 6], "text": "Ogni tribù deve avere almeno %d invenzioni sviluppate."},
	{"key": "pianificatori", "name": "Pianificatori", "v": [2, 3, 4], "text": "Ogni tribù deve avere cibo non deperibile di almeno %d tipi diversi."},
]

# ---------------------------------------------------------------- obiettivi comuni (dominio)
const COMMON := [
	{"key": "collezionisti", "name": "Collezionisti", "text": "Essere presenti nel maggior numero di insediamenti di tipo diverso (massimo 4)."},
	{"key": "coloni", "name": "Coloni", "text": "Avere l'area contigua più grande con nativi della propria tribù (terreni, insediamenti e vulcani)."},
	{"key": "specialisti", "name": "Specialisti", "text": "Controllare il maggior numero di insediamenti dello stesso tipo."},
	{"key": "esploratori", "name": "Esploratori", "text": "Controllare i due insediamenti più distanti fra loro."},
	{"key": "possidenti", "name": "Possidenti terrieri", "text": "Controllare il maggior numero di insediamenti."},
	{"key": "viaggiatori", "name": "Viaggiatori", "text": "Essere presenti nel maggior numero di isole."},
	{"key": "adoratori", "name": "Adoratori", "text": "Avere il maggior numero di nativi sui vulcani alla fine della partita."},
	{"key": "saggi", "name": "Saggi", "text": "Conoscere il maggior numero di mestieri."},
	{"key": "cittadini", "name": "Cittadini", "text": "Controllare il maggior numero di insediamenti sull'isola più grande."},
	{"key": "ingegneri", "name": "Ingegneri", "text": "Aver sviluppato il maggior numero di invenzioni di 2° livello."},
]
const COMMON_GREEN := [0, 1, 2, 3, 4]
const COMMON_BLUE := [5, 6, 7, 8, 9]

# ---------------------------------------------------------------- obiettivi segreti (dominio)
## kind: "set" insediamenti controllati, "good" beni, "least_*" chi ne ha meno. Il segnalino scelto dà il punteggio.
const SECRET := [
	{"kind": "least_pae", "name": "Meno paesani"},
	{"kind": "least_mkt", "name": "Meno carte del mercato"},
	{"kind": "least_anim", "what": "capra", "name": "Meno capre"},
	{"kind": "good", "what": "carne_salata", "name": "Più carne salata"},
	{"kind": "least_anim", "what": "suino", "name": "Meno suini"},
	{"kind": "least_pris", "name": "Meno conquistadores prigionieri"},
	{"kind": "set", "what": "pesca", "name": "Più insediamenti di pesca"},
	{"kind": "good", "what": "corno", "name": "Più corni"},
	{"kind": "set", "what": "suini", "name": "Più allevamenti di suini"},
	{"kind": "good", "what": "farina", "name": "Più farina tostata"},
	{"kind": "good", "what": "cereali", "name": "Più cereali"},
	{"kind": "least_idol", "name": "Meno idoli"},
	{"kind": "set", "what": "gregge", "name": "Più greggi"},
	{"kind": "good", "what": "paglia", "name": "Più paglia"},
	{"kind": "set", "what": "grano", "name": "Più campi di grano"},
	{"kind": "good", "what": "pesce_aff", "name": "Più pesce affumicato"},
	{"kind": "good", "what": "formaggio", "name": "Più formaggio"},
	{"kind": "good", "what": "sale", "name": "Più sale"},
]
## Segnalini punteggio disponibili per numero di giocatori.
const SCORE_TOKENS := {1: [2, 1, -1, -2], 2: [2, 1, -1, -2], 3: [2, 1, 1, -1, -1, -2], 4: [2, 2, 1, 1, -1, -1, -2, -2]}

# ---------------------------------------------------------------- colori
const COLORS := ["Rosso", "Verde", "Blu", "Giallo"]
const COLOR_KEY := ["red", "green", "blue", "yellow"]
const COLOR_RGB := [Color("#d9483b"), Color("#7cc435"), Color("#1f8ca3"), Color("#f2c81d")]
