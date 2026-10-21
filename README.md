# Tindaya — adattamento digitale (Godot 4)

Versione digitale per uso personale di **Tindaya** di Lolo González (illustrazioni di Javier G. «Inkgolem»,
Red Mojo Games / Cranio Creations per l'edizione italiana). Componenti, illustrazioni e regole © dei rispettivi
autori: le immagini vengono dalle scansioni della copia fisica e non vanno distribuite pubblicamente.

**Gioca nel browser:** https://tannoiser2.github.io/Tindaya/

## Avvio
1. Apri Godot 4 (testato su 4.7) → *Importa* → seleziona `project.godot`.
2. Premi **F5**. F11 alterna schermo intero e finestra.

## Cosa c'è
- **Da 1 a 4 tribù** (Rosso, Verde, Blu, Giallo), ognuna Umana o IA; più persone sullo stesso dispositivo
  giocano a turno (le scelte segrete passano da una schermata «tocca a…»).
- **Modalità Alleanza** (cooperativa, 1-4, con le 5 missioni) e **Dominio** (competitiva, 2-4, con
  solidarietà, priorità, 10 obiettivi comuni, 18 obiettivi segreti con i segnalini punteggio, monopoli).
- **Tre livelli di difficoltà**: lati rossi/neri delle basi (0, 2 o 4 vulcani attivi), carte evento per livello,
  requisiti della missione e capienza dei depositi di materie prime.
- **Regole complete** del regolamento italiano: le 3 ere con fase strategica (navi, profezie di Tibiabin e
  Tamonante, fuoco ai veggenti), fase azioni (sviluppare, produrre con macellazione e conservazione, caverna,
  esplorazione per terra e per mare con canoe in linea retta, raccolta, baratto 1:1, offerte e sacrifici umani,
  costruzione, bestiame, riconquista con armi ed eroi, idoli, mercato dell'artigianato), fine dell'era
  (riproduzione, sfamare, rifiuti, riparo, offerte con ricompense, eruzioni che uniscono le isole, tsunami,
  le 10 catastrofi di Acoran e Moneiba con muri e protezioni, navi con battaglie, apprendimento dei mestieri,
  sopravvivenza, controllo dell'arcipelago), le 9 tribù con i loro poteri, i 22 idoli, le 7 carte del mercato,
  la partita in solitario (insediamenti neutrali) e la variante **La dote**.
- **Tavolo 3D completo**: in fondo il **pannello del Monte Tindaya** in piedi, con le carte catastrofe di
  Acoran e Moneiba e la carta evento nelle loro sagome, e la base con le carte offerta (dischi dei contributori),
  i termometri dell'ira e la mano del fuoco; accanto il **pannello delle Terre selvagge** (lato Dominio o Alleanza)
  con animali, rifiuti, tracciato solidarietà, obiettivi comuni o missione. Davanti a ogni giocatore la **plancia
  mestieri** e la **plancia tribù** scansionate, con cubi, cilindri, beni, materie prime, prigione e riserva dei
  paesani, più carta tribù, idoli e carte del mercato. Pulsanti di inquadratura: Tavolo, Mappa, Tindaya,
  Terre selvagge, La plancia; *Schede* apre il riepilogo 2D della tribù.
- **Mappa 3D** dell'arcipelago con le tessere scansionate (vulcani e abissi numerati di ogni base), si ruota e si
  zooma; meeple estrusi dalle sagome fotografate (nobili, paesani, capre, suini, conquistadores) e le figure 3D
  di Acoran, Moneiba, eruzione, tsunami, navi e muri (modelli Meshy, alleggeriti per il web).
- **IA**: pianifica l'esplorazione con obiettivi (materie prime, vulcani per le offerte, insediamenti da
  costruire o controllare, mestieri da imparare, fortini da riconquistare), si allontana dalle catastrofi
  annunciate e dalle navi, concentra le offerte sul dio più facile da accontentare (tutte le IA sullo stesso),
  bada a cibo, riparo e rifiuti.
- **Regole in breve** dal menu e in partita.

## Comandi
- Mappa: trascina con il tasto sinistro per ruotare, con il destro per spostarla, rotella per lo zoom; ⟲ rimette a posto.
- Esplorare: clicca un esagono con i tuoi nativi, scegli quanti nobili e paesani muovere (− / +), poi clicca la
  destinazione (verde a piedi, viola via mare, rosso fortino). *Fine esplorazione* quando hai finito.
- Passa sulle carte per ingrandirle e sugli esagoni per vedere cosa c'è.

## Gioco online
Dal menu, **Gioca online** (anche dalla versione web). Usa lo stesso progetto Firebase degli altri giochi della
ludoteca, con le stanze sotto `tindaya/rooms`: la sezione generica `$game` di `firebase/database.rules.json` lo
copre già, non serve cambiare le regole.

- Chi crea la stanza sceglie prima nel menu tribù e opzioni: i colori su UMANO diventano i posti per gli amici
  (il primo è il suo). Gli amici entrano con il codice di 4 lettere. I posti liberi li gioca l'IA.
- Ogni decisione è una mossa numerata nel database: tutti i dispositivi fanno girare lo stesso motore con lo
  stesso seme, quindi la partita è identica ovunque. Se cade la linea si rientra con lo stesso codice; se un
  giocatore tace per un minuto, al suo posto gioca l'IA finché non rientra.
- Il baratto online: la proposta arriva all'altro giocatore, che accetta o rifiuta.

## Struttura
```
scripts/data/td_data.gd      beni, invenzioni, tribù, basi della mappa, eventi, profezie, offerte, catastrofi,
                             idoli, mercato, missioni, obiettivi (tutti letti dalle carte scansionate)
scripts/core/engine.gd       motore delle regole (nessuna dipendenza dalla UI)
scripts/core/ai.gd           IA
scripts/net/                 Firebase (REST) e partita online in lockstep
scripts/ui/                  menu, vista di gioco, mappa 3D, regole
tests/sim.gd                 godot --headless -s res://tests/sim.gd -- 10 3 dominio 1   (partite IA contro IA)
tests/shot.gd                xvfb-run godot -s res://tests/shot.gd -- game               (screenshot)
tests/online_play.gd         due istanze sul finto Firebase (tests/firebase_mock.py)
assets/                      tessere, carte, icone dei beni, meeple, modelli 3D, font OFL (Caveat Brush, Alegreya Sans)
```

## Scelte da verificare
- **Mappa**: le 8 isole si generano a caso attorno ai vulcani (ognuna con almeno una foresta, una costa e una
  montagna), con lati rossi a coppie e vulcani non adiacenti; i relitti dei lati rossi non sono rappresentati.
- **Ira**: termometro a 5 caselle (giallo, arancione, arancione, rosso, catastrofe), si parte dalla seconda.
- **Offerte in Dominio**: miglior offerente +2, secondo +1, gli altri una risorsa a scelta (le icone delle
  ricompense non si leggono bene dal regolamento).
- **Ricompense dei segnalini legno**: valore del segnalino + numero dell'era; minerali iniziali e vulcanici
  con le proporzioni indicate sulla tabella del regolamento.
- **Eruzione**: chi è sui terreni coperti dalla lava muore (come per lo tsunami).
- **Muro**: si costruisce su un terreno dove si è presenti.
- **Sacrifici umani**: il paesano o il nobile sacrificato deve trovarsi sul vulcano dell'offerta.
- Il traditore (variante) non c'è ancora.
- L'IA è prudente ma la difficoltà del gioco è alta: con sole IA molte partite finiscono con l'ira degli dèi.
