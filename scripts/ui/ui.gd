class_name UI
extends RefCounted
## Helper grafici condivisi: palette delle Canarie (oceano, sabbia, pietra lavica, terracotta) e i caratteri
## a pennello come quelli delle carte di Tindaya.

const D = preload("res://scripts/data/td_data.gd")

const SEA := Color("#1f6f7a")
const SEA_D := Color("#0d3940")
const SAND := Color("#e9d8b0")
const SAND_D := Color("#b59a68")
const LAVA := Color("#2a2420")
const LAVA_L := Color("#3c342e")
const TERRA := Color("#c2562e")
const TERRA_L := Color("#e37a4c")
const OCHRE := Color("#e2a94a")
const GREEN := Color("#8cc865")
const TEXT := Color("#f3ead6")
const MUTED := Color("#bfb39a")
const INK := Color("#3a2b1e")
const ACORAN := Color("#d9773a")
const MONEIBA := Color("#3fa7c4")

static var _tex := {}
static var font_title: Font
static var font_head: Font
static var font_body: Font
static var font_bold: Font
static var font_italic: Font


static func init_fonts() -> void:
	if font_title != null:
		return
	font_title = load("res://assets/fonts/CaveatBrush-Regular.ttf")
	font_head = _var(load("res://assets/fonts/AlegreyaSans-Bold.ttf"))
	font_body = _var(load("res://assets/fonts/AlegreyaSans-Regular.ttf"))
	font_bold = font_head
	font_italic = _var(load("res://assets/fonts/AlegreyaSans-Italic.ttf"))


## Cifre allineate (Alegreya usa cifre in stile antico).
static func _var(f: Font) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = f
	var ts := TextServerManager.get_primary_interface()
	fv.opentype_features = {ts.name_to_tag("lnum"): 1}
	return fv


static func tex(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]


static func icon(g: String) -> Texture2D:
	return tex("res://assets/icons/%s.png" % g)


static func card(name: String) -> Texture2D:
	return tex("res://assets/cards/%s.jpg" % name)


static func pcol(color_id: int) -> Color:
	return D.COLOR_RGB[color_id]


static func panel_style(bg: Color, border: Color, bw := 1, radius := 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(10)
	return sb


static func label(text: String, size := 20, col := TEXT, font: Font = null) -> Label:
	init_fonts()
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if font != null:
		l.add_theme_font_override("font", font)
	return l


static func title(text: String, size := 48, col := SAND) -> Label:
	init_fonts()
	var l := label(text, size, col, font_title)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	return l


static func heading(text: String, size := 24, col := OCHRE) -> Label:
	init_fonts()
	return label(text, size, col, font_head)


static func wrap(l: Label, w: float) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = w
	return l


static func icon_rect(t: Texture2D, sz: Vector2) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = sz
	r.size = sz
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func button(text: String, w := 200.0, h := 50.0, size := 22) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, h)
	b.add_theme_font_size_override("font_size", size)
	return b


static func primary(b: Button) -> Button:
	var n := panel_style(TERRA, OCHRE, 2, 8)
	n.shadow_color = Color(0, 0, 0, 0.4)
	n.shadow_size = 4
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", panel_style(TERRA_L, Color("#ffe1a0"), 2, 8))
	b.add_theme_stylebox_override("pressed", panel_style(OCHRE, OCHRE, 2, 8))
	b.add_theme_color_override("font_color", Color("#fff6e4"))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	return b


static func chip(b: Button, on: bool) -> void:
	b.add_theme_stylebox_override("normal", panel_style(OCHRE if on else Color("#2b2621"), OCHRE if on else Color("#5a4c3c"), 2, 6))
	b.add_theme_stylebox_override("hover", panel_style(OCHRE if on else Color("#3a322a"), OCHRE, 2, 6))
	b.add_theme_color_override("font_color", INK if on else Color("#efe4cc"))
	b.add_theme_color_override("font_hover_color", INK if on else OCHRE)


## Meeple disegnato (per l'interfaccia 2D): sagoma dal file delle forme.
static var _shapes := {}


static func shapes() -> Dictionary:
	if _shapes.is_empty():
		var f := FileAccess.open("res://assets/meeples/shapes.json", FileAccess.READ)
		if f != null:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_shapes = d
	return _shapes


static func meeple_tex(kind: String, color_id: int) -> Texture2D:
	var key := kind
	if kind in ["paes", "nob", "disc"]:
		key = "%s_%s" % [kind, D.COLOR_KEY[color_id]]
	return tex("res://assets/meeples/%s.png" % key)


static func make_theme() -> Theme:
	init_fonts()
	var th := Theme.new()
	th.default_font = font_body
	th.default_font_size = 20
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#2f2822")
	sb.border_color = Color("#7a6248")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(7)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 6
	th.set_stylebox("normal", "Button", sb)
	var sbh := sb.duplicate()
	sbh.bg_color = Color("#433629")
	sbh.border_color = OCHRE
	th.set_stylebox("hover", "Button", sbh)
	var sbp := sb.duplicate()
	sbp.bg_color = OCHRE
	th.set_stylebox("pressed", "Button", sbp)
	var sbd := sb.duplicate()
	sbd.bg_color = Color("#1d1915")
	sbd.border_color = Color("#3e352c")
	th.set_stylebox("disabled", "Button", sbd)
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_color", "Button", Color("#f6ecd6"))
	th.set_color("font_hover_color", "Button", Color("#ffe1a0"))
	th.set_color("font_pressed_color", "Button", INK)
	th.set_color("font_disabled_color", "Button", Color("#6f6355"))
	th.set_font("font", "Button", font_head)
	th.set_font_size("font_size", "Button", 21)
	th.set_color("font_color", "Label", TEXT)
	var pn := StyleBoxFlat.new()
	pn.bg_color = Color("#1c1916")
	th.set_stylebox("panel", "Panel", pn)
	th.set_stylebox("panel", "PanelContainer", pn)
	th.set_font("normal_font", "RichTextLabel", font_body)
	th.set_font("bold_font", "RichTextLabel", font_bold)
	th.set_font("italics_font", "RichTextLabel", font_italic)
	th.set_font_size("normal_font_size", "RichTextLabel", 19)
	th.set_font_size("bold_font_size", "RichTextLabel", 19)
	th.set_font_size("italics_font_size", "RichTextLabel", 19)
	th.set_color("default_color", "RichTextLabel", TEXT)
	th.set_font("font", "LineEdit", font_bold)
	th.set_font_size("font_size", "LineEdit", 24)
	th.set_stylebox("normal", "LineEdit", panel_style(Color("#14110e"), Color("#7a6248"), 1, 6))
	th.set_stylebox("focus", "LineEdit", panel_style(Color("#14110e"), OCHRE, 2, 6))
	th.set_font("font", "TooltipLabel", font_body)
	th.set_font_size("font_size", "TooltipLabel", 18)
	var tp := StyleBoxFlat.new()
	tp.bg_color = Color("#16120fee")
	tp.border_color = OCHRE
	tp.set_border_width_all(1)
	tp.set_content_margin_all(8)
	th.set_stylebox("panel", "TooltipPanel", tp)
	var sc := StyleBoxFlat.new()
	sc.bg_color = Color("#6b5a46")
	sc.set_corner_radius_all(4)
	th.set_stylebox("grabber", "VScrollBar", sc)
	th.set_stylebox("grabber_highlight", "VScrollBar", sc)
	var sct := StyleBoxFlat.new()
	sct.bg_color = Color("#00000040")
	th.set_stylebox("scroll", "VScrollBar", sct)
	return th
