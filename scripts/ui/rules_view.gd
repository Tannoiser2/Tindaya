extends Control
## Regole in breve (dal regolamento italiano), consultabili dal menu e durante la partita.

var main
var embedded := false
var on_close: Callable

const TEXT := """[font_size=30][color=#e2a94a][b]Tindaya in breve[/b][/color][/font_size]
Isole Canarie, inizio del XV secolo. Ogni giocatore guida una tribù di Imazighen: [b]2 nobili[/b] e fino a [b]7 paesani[/b]. Si gioca in [b]3 ere[/b]. In ogni era gli dèi [color=#d9773a]Acoran[/color] (terra) e [color=#3fa7c4]Moneiba[/color] (mare) chiedono offerte e minacciano catastrofi; dal mare arrivano le navi dei conquistadores.

[font_size=26][color=#e2a94a]Modalità[/color][/font_size]
• [b]Alleanza[/b] (1-4): cooperativa. Si vince insieme se alla fine ogni tribù ha almeno un nobile e un paesano, controlla un insediamento, i conquistadores non controllano l'arcipelago e ognuno ha completato la [b]missione[/b] al livello di difficoltà scelto.
• [b]Dominio[/b] (2-4): competitiva, ma contro un nemico comune. Se i conquistadores controllano l'arcipelago perdono tutti; altrimenti vince il sopravvissuto con più [b]punti solidarietà[/b]. La priorità va a chi ha meno solidarietà.

[font_size=26][color=#e2a94a]A. Fase strategica[/color][/font_size]
1. Le navi indicate sulla carta evento si piazzano sugli abissi con un dado.
2. I veggenti rivelano le profezie: [b]Tibiabin[/b] dice dove (vulcani e abissi colpiti), [b]Tamonante[/b] quali catastrofi manderanno gli dèi. Nell'era 1 parlano entrambi; poi solo se a fine era precedente qualcuno ha consegnato loro il fuoco (2 fra legno, letame e paglia per veggente).
3. Dominio, ere 1 e 2: ognuno sceglie un obiettivo segreto e un segnalino punteggio.

[font_size=26][color=#e2a94a]B. Fase azioni[/color][/font_size]
In ordine di turno si fanno 1 o 2 azioni, finché tutti passano. Il [b]cubo[/b] fa un'azione e torna a fine era; il [b]cilindro[/b] la fa due volte e si scarta.
• [b]Sviluppare[/b] (1 volta per era per mestiere): paga l'invenzione e prendi il suo cilindro. Il 1° livello permette i beni complessi, il 2° il cibo non deperibile.
• [b]Produrre[/b] (1 volta per era per mestiere): tutti gli insediamenti che controlli di quel mestiere producono.
  - Pesca: 1 pesce per paesano; con la Salina 1 sale per insediamento; con l'Affumicatoio paghi 1 paglia e trasformi il pesce.
  - Suini: 1 letame per allevamento; con la Lama 1 stinco per suino macellato; con il Salatoio paghi 1 sale e fai carne salata.
  - Pastori: 1 latte per capra; con la Lama corno e carne per capra macellata; con la Formaggera paghi 1 legno e fai formaggio.
  - Agricoltura: 1 fico per paesano; con l'Aratro paglia e cereali per campo; con la Pietra da macina paghi 1 legno e fai farina tostata.
• [b]Costruire la caverna[/b] (una volta): legno, argilla, pietra; dà riparo al 5°-7° paesano e un cilindro.
• [b]Esplorare[/b] (illimitato): fino a 3 movimenti (4 per gli Agana). A terra: un gruppo va in un esagono adiacente. Per mare: serve un nobile, al massimo 5 nativi e una canoa (o 1 legno per costruirla); la canoa va in linea retta e si sbarca su una terra adiacente. Alla fine, dove i nativi si sono fermati: raccogliere materie prime, barattare 1:1, fare offerte (nobile sul vulcano), costruire insediamenti (nobile), radunare bestiame selvatico.
  I paesani non possono fermarsi su insediamenti con paesani di altre tribù né su insediamenti liberi di mestieri che non conoscono. Entrare in un fortino (con un nobile) scatena una [b]riconquista[/b]: vinci se hai almeno tanti nativi e spendi tante armi (corno, ossidiana) quanti sono i conquistadores.
• [b]Altre azioni[/b] (senza segnalini ma contano nel turno): esporre o vendere un idolo, comprare al mercato dell'artigianato (grande recipiente, idoli, muri).
Un insediamento è controllato da chi ha paesani sopra. Gli dèi accettano anche [b]sacrifici umani[/b] (prigionieri, paesani, nobili) al posto di qualsiasi bene.

[font_size=26][color=#e2a94a]C. Fine dell'era[/color][/font_size]
1. [b]Riproduzione[/b]: +1 paesano dove ne hai almeno 2 su un insediamento; +1 animale dove ce ne sono almeno 2; +1 conquistador nei fortini con almeno 2.
2. [b]Sfamare[/b]: ogni paesano mangia 1 viveri. Chi non sfama tutti perde i paesani e l'ira di Moneiba sale.
3. [b]Rifiuti[/b]: i beni deperibili avanzati e l'eccesso dei recipienti (più di 3) vanno nei rifiuti; oltre il numero di giocatori l'ira di Acoran sale.
4. [b]Riparo[/b]: senza seconda caverna i paesani oltre il 4° muoiono e l'ira di Moneiba sale.
5. [b]Offerte[/b]: se un dio riceve tutto (una risorsa per giocatore per ogni bene richiesto) la sua ira scende, altrimenti sale.
6. [b]Eventi[/b] nell'ordine della carta: eruzioni (il mare diventa montagna, le isole si uniscono), tsunami (le terre colpite spariscono), catastrofi di Acoran e Moneiba (su intere isole), navi. L'area dipende dall'ira: giallo 1 anello, arancione 2, rosso 3. Le navi attaccano gli insediamenti dell'isola più vicina: per difenderne uno servono 2 nativi e 2 armi; un insediamento indifeso diventa un fortino.
7. [b]Apprendimento[/b]: un nobile su un insediamento di un mestiere che non conosci, insieme a un paesano di chi lo conosce, te lo insegna (+1 cubo).
8. [b]Sopravvivenza[/b]: se l'ira di un dio arriva in fondo al termometro, perdono tutti; se una tribù resta senza nobili o senza paesani, la partita finisce.
9. [b]Profezie[/b]: in ordine di priorità si può consegnare il fuoco ai due veggenti.
10. Manutenzione e nuova era.

[font_size=26][color=#e2a94a]Fine della partita[/color][/font_size]
[b]Controllo dell'arcipelago[/b]: i conquistadores sulla mappa non devono superare il massimo che dipende dal numero di giocatori e di nativi vivi (da 6 a 10, vedi la barra in alto).
Dominio, punteggio: solidarietà accumulata, −1/−2 per i monopoli di segnalini legno, argilla e minerali, +1 per idolo della solidarietà, +1 per nobile vivo, +2 per obiettivo comune raggiunto, segnalini degli obiettivi segreti (contano per chi soddisfa la condizione, chiunque ne sia il proprietario).

[font_size=26][color=#e2a94a]Comandi[/color][/font_size]
Trascina con il tasto sinistro per ruotare la mappa, con il destro per spostarla, rotella per lo zoom. Passa sulle carte per ingrandirle e sugli esagoni per i dettagli. Per esplorare: clicca un esagono con i tuoi nativi, scegli quanti nobili e paesani muovere, poi clicca la destinazione.
"""


func _ready() -> void:
	size = Vector2(1920, 1080)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.06, 0.96)
	shade.size = size
	add_child(shade)
	var t := UI.title("Regole", 72, UI.SAND)
	t.position = Vector2(140, 20)
	add_child(t)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.panel_style(Color("#16130ff4"), Color("#6b5a46"), 1, 12))
	box.position = Vector2(140, 120)
	box.size = Vector2(1640, 860)
	add_child(box)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.text = TEXT
	rt.custom_minimum_size = Vector2(1600, 830)
	rt.add_theme_font_size_override("normal_font_size", 21)
	rt.add_theme_font_size_override("bold_font_size", 21)
	box.add_child(rt)
	var b := UI.primary(UI.button("Chiudi" if embedded else "Torna al menu", 300, 64, 26))
	b.position = Vector2(810, 996)
	b.pressed.connect(func():
		if embedded:
			on_close.call()
		else:
			main.show_menu())
	add_child(b)
