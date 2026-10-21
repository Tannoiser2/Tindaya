extends SubViewportContainer
## Mappa 3D dell'arcipelago: tessere esagonali con le scansioni del gioco, insediamenti, segnalini,
## meeple estrusi dalle sagome fotografate, figure 3D (Acoran, Moneiba, tsunami, eruzione, navi, muri).
## Si ruota trascinando con il tasto sinistro, si sposta con il destro, si avvicina con la rotella.

signal cell_clicked(c: Vector2i)
signal cell_hovered(c: Vector2i)

const D = preload("res://scripts/data/td_data.gd")
const S := 1.0
const HX := 0.8660254 * S
const HZ := 1.5 * S
const LAND_H := 0.14
const NONE := Vector2i(-999, -999)

var engine
var viewer := 0
var vp: SubViewport
var cam: Camera3D
var world: Node3D
var dyn: Node3D
var fx_layer: Node3D
var hl_layer: Node3D
var highlights := {}          # cella -> colore
var marks := {}               # cella -> colore (selezione)
var hover := NONE
var center := Vector3.ZERO
var yaw := 0.0
var pitch := 58.0
var dist := 26.0
var _drag := false
var _drag_btn := 0
var _press_pos := Vector2.ZERO
var _moved := false
var _dirty := true
var _mats := {}
var _meshes := {}
var _models := {}
var _hex_mesh: ArrayMesh
var _land_mesh: ArrayMesh
var _hl_mesh: ArrayMesh
var _disc_mesh: ArrayMesh


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	vp = SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_2X
	vp.own_world_3d = true
	vp.transparent_bg = false
	add_child(vp)
	world = Node3D.new()
	vp.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#0c2a30")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#d8e6ea")
	e.ambient_light_energy = 0.5
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = false
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.05
	sun.light_color = Color("#fff1d8")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	world.add_child(sun)
	cam = Camera3D.new()
	cam.fov = 40
	world.add_child(cam)
	_hex_mesh = _make_hex(0.04, 0.985)
	_land_mesh = _make_hex(LAND_H, 0.97)
	_hl_mesh = _make_ring(0.02, 0.93, 0.74)
	_disc_mesh = _make_disc(0.56, 0.07)
	var base := Node3D.new()
	world.add_child(base)
	# mare profondo sotto le basi
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(160, 160)
	sea.mesh = pm
	sea.position = Vector3(0, -0.06, 0)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color("#0e3b44")
	sm.roughness = 0.6
	sea.material_override = sm
	base.add_child(sea)
	dyn = Node3D.new()
	world.add_child(dyn)
	hl_layer = Node3D.new()
	world.add_child(hl_layer)
	fx_layer = Node3D.new()
	world.add_child(fx_layer)
	_fit_camera()


func setup(e) -> void:
	engine = e
	_fit_camera()
	_dirty = true


func cell_pos(c: Vector2i) -> Vector3:
	return Vector3(c.x * HX, 0, c.y * HZ) - center_offset


var center_offset := Vector3.ZERO


func _fit_camera() -> void:
	if engine == null or engine.cells.is_empty():
		_update_cam()
		return
	var mn := Vector3(1e9, 0, 1e9)
	var mx := Vector3(-1e9, 0, -1e9)
	for c in engine.cells:
		var p := Vector3(c.x * HX, 0, c.y * HZ)
		mn.x = minf(mn.x, p.x)
		mn.z = minf(mn.z, p.z)
		mx.x = maxf(mx.x, p.x)
		mx.z = maxf(mx.z, p.z)
	center_offset = (mn + mx) * 0.5
	dist = maxf(mx.x - mn.x, (mx.z - mn.z) * 1.5) * 0.95
	_update_cam()


func _update_cam() -> void:
	pitch = clampf(pitch, 20.0, 89.0)
	dist = clampf(dist, 6.0, 60.0)
	var r := deg_to_rad(pitch)
	var y := deg_to_rad(yaw)
	var off := Vector3(sin(y) * cos(r), sin(r), cos(y) * cos(r)) * dist
	cam.look_at_from_position(center + off, center, Vector3.UP)


func reset_view() -> void:
	yaw = 0.0
	pitch = 58.0
	center = Vector3.ZERO
	_fit_camera()


func zoom(f: float) -> void:
	dist *= f
	_update_cam()


func mark_dirty() -> void:
	_dirty = true


func _process(_d: float) -> void:
	if _dirty and engine != null:
		_dirty = false
		_rebuild()


# ================================================================ input

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			zoom(0.9)
			accept_event()
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			zoom(1.11)
			accept_event()
		elif ev.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if ev.pressed:
				_drag = true
				_drag_btn = ev.button_index
				_press_pos = ev.position
				_moved = false
			else:
				if _drag and not _moved and ev.button_index == MOUSE_BUTTON_LEFT:
					var c := pick(ev.position)
					if c != NONE:
						cell_clicked.emit(c)
				_drag = false
	elif ev is InputEventMouseMotion:
		if _drag:
			if ev.position.distance_to(_press_pos) > 6:
				_moved = true
			if _moved:
				if _drag_btn == MOUSE_BUTTON_LEFT:
					yaw -= ev.relative.x * 0.3
					pitch += ev.relative.y * 0.25
				else:
					var f := dist / 900.0
					var y := deg_to_rad(yaw)
					var right := Vector3(cos(y), 0, -sin(y))
					var fwd := Vector3(-sin(y), 0, -cos(y))
					center -= right * ev.relative.x * f
					center -= fwd * ev.relative.y * f
				_update_cam()
		else:
			var c := pick(ev.position)
			if c != hover:
				hover = c
				_draw_highlights()
				cell_hovered.emit(c)
	elif ev is InputEventMagnifyGesture:
		zoom(1.0 / ev.factor)
	elif ev is InputEventPanGesture:
		yaw -= ev.delta.x * 2.0
		pitch += ev.delta.y * 2.0
		_update_cam()


## Cella sotto il punto dello schermo (coordinate del contenitore).
func pick(pos: Vector2) -> Vector2i:
	if engine == null:
		return NONE
	var scale_ := Vector2(vp.size) / size if size.x > 0 else Vector2.ONE
	var p := pos * scale_
	var o := cam.project_ray_origin(p)
	var dvec := cam.project_ray_normal(p)
	if absf(dvec.y) < 0.0001:
		return NONE
	var t := (LAND_H - o.y) / dvec.y
	var hit := o + dvec * t + center_offset
	var best := NONE
	var bd := 1e9
	for c in engine.cells:
		var cp := Vector3(c.x * HX, 0, c.y * HZ)
		var d2 := Vector2(cp.x - hit.x, cp.z - hit.z).length()
		if d2 < bd:
			bd = d2
			best = c
	return best if bd < S * 0.95 else NONE


## Posizione sullo schermo (coordinate del contenitore) del centro di una cella.
func screen_pos(c: Vector2i) -> Vector2:
	var p: Vector2 = cam.unproject_position(cell_pos(c) + Vector3(0, LAND_H, 0))
	var scale_ := size / Vector2(vp.size) if vp.size.x > 0 else Vector2.ONE
	return p * scale_


# ================================================================ mesh

func _make_hex(h: float, k: float, flat := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := []
	for i in 6:
		var a := deg_to_rad(60 * i - 30)
		pts.append(Vector3(cos(a) * S * k, h, sin(a) * S * k))
	var uvof := func(p: Vector3) -> Vector2:
		return Vector2(0.5 + p.x / (2.0 * HX * k), 0.5 + p.z / (2.0 * S * k))
	# faccia superiore
	st.set_normal(Vector3.UP)
	for i in 6:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % 6]
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(Vector3(0, h, 0))
		st.set_uv(uvof.call(a))
		st.add_vertex(a)
		st.set_uv(uvof.call(b))
		st.add_vertex(b)
	var top := st.commit()
	if flat:
		return top
	# lati (secondo materiale)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % 6]
		var a0 := Vector3(a.x, 0, a.z)
		var b0 := Vector3(b.x, 0, b.z)
		var nrm := ((a + b) * 0.5 - Vector3(0, h, 0)).normalized()
		st2.set_normal(nrm)
		st2.add_vertex(a)
		st2.add_vertex(b0)
		st2.add_vertex(b)
		st2.add_vertex(a)
		st2.add_vertex(a0)
		st2.add_vertex(b0)
	st2.commit(top)
	return top


## Anello esagonale (contorno di evidenziazione).
func _make_ring(h: float, k_out: float, k_in: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in 6:
		var a0 := deg_to_rad(60 * i - 30)
		var a1 := deg_to_rad(60 * (i + 1) - 30)
		var o0 := Vector3(cos(a0) * S * k_out, h, sin(a0) * S * k_out)
		var o1 := Vector3(cos(a1) * S * k_out, h, sin(a1) * S * k_out)
		var i0 := Vector3(cos(a0) * S * k_in, h, sin(a0) * S * k_in)
		var i1 := Vector3(cos(a1) * S * k_in, h, sin(a1) * S * k_in)
		for v in [o0, o1, i1, o0, i1, i0]:
			st.add_vertex(v)
	# velo interno leggero
	var m := st.commit()
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	st2.set_normal(Vector3.UP)
	for i in 6:
		var a0 := deg_to_rad(60 * i - 30)
		var a1 := deg_to_rad(60 * (i + 1) - 30)
		st2.add_vertex(Vector3(0, h, 0))
		st2.add_vertex(Vector3(cos(a0) * S * k_in, h, sin(a0) * S * k_in))
		st2.add_vertex(Vector3(cos(a1) * S * k_in, h, sin(a1) * S * k_in))
	st2.commit(m)
	return m


func _make_disc(r: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 28
	st.set_normal(Vector3.UP)
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		var pa := Vector3(cos(a) * r, h, sin(a) * r)
		var pb := Vector3(cos(b) * r, h, sin(b) * r)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(Vector3(0, h, 0))
		st.set_uv(Vector2(0.5 + cos(a) * 0.5, 0.5 + sin(a) * 0.5))
		st.add_vertex(pa)
		st.set_uv(Vector2(0.5 + cos(b) * 0.5, 0.5 + sin(b) * 0.5))
		st.add_vertex(pb)
	var m := st.commit()
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		var pa := Vector3(cos(a) * r, h, sin(a) * r)
		var pb := Vector3(cos(b) * r, h, sin(b) * r)
		st2.set_normal(Vector3(cos((a + b) * 0.5), 0, sin((a + b) * 0.5)))
		st2.add_vertex(pa)
		st2.add_vertex(Vector3(pb.x, 0, pb.z))
		st2.add_vertex(pb)
		st2.add_vertex(pa)
		st2.add_vertex(Vector3(pa.x, 0, pa.z))
		st2.add_vertex(Vector3(pb.x, 0, pb.z))
	st2.commit(m)
	return m


func _box_tile(w: float, h: float) -> ArrayMesh:
	var key := "box%.2f" % w
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := w * 0.5
	st.set_normal(Vector3.UP)
	var q := [Vector3(-hw, h, -hw), Vector3(hw, h, -hw), Vector3(hw, h, hw), Vector3(-hw, h, hw)]
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for idx in [0, 2, 1, 0, 3, 2]:
		st.set_uv(uv[idx])
		st.add_vertex(q[idx])
	var m := st.commit()
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var a: Vector3 = q[i]
		var b: Vector3 = q[(i + 1) % 4]
		st2.set_normal(((a + b) * 0.5 - Vector3(0, h, 0)).normalized())
		for v in [a, Vector3(b.x, 0, b.z), b, a, Vector3(a.x, 0, a.z), Vector3(b.x, 0, b.z)]:
			st2.add_vertex(v)
	st2.commit(m)
	_meshes[key] = m
	return m


func _mat(path: String, side := Color("#3a3028")) -> Array:
	if _mats.has(path):
		return _mats[path]
	var m := StandardMaterial3D.new()
	m.albedo_texture = UI.tex(path)
	if path.ends_with("sea_base.png"):
		m.albedo_color = Color(0.62, 0.78, 0.82)
	m.roughness = 0.85
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var ms := StandardMaterial3D.new()
	ms.albedo_color = side
	ms.roughness = 0.9
	_mats[path] = [m, ms]
	return _mats[path]


func _col_mat(c: Color, rough := 0.7) -> StandardMaterial3D:
	var key := "c" + c.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m


func _inst(mesh: Mesh, mats: Array, pos: Vector3, parent: Node3D, rot := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	for i in mats.size():
		if i < mesh.get_surface_count():
			mi.set_surface_override_material(i, mats[i])
	mi.position = pos
	mi.rotation.y = rot
	parent.add_child(mi)
	return mi


## Meeple estruso dalla sagoma (shapes.json) con la foto sulle due facce.
func _meeple_mesh(key: String, height: float) -> Array:
	var mk := "%s@%.2f" % [key, height]
	if _meshes.has(mk):
		return _meshes[mk]
	var shp: Dictionary = UI.shapes().get(key, {})
	if shp.is_empty():
		var bm := BoxMesh.new()
		bm.size = Vector3(height * 0.6, height, height * 0.2)
		_meshes[mk] = [bm, [_col_mat(Color.GRAY)]]
		return _meshes[mk]
	var w: float = shp["w"]
	var h: float = shp["h"]
	var sc := height / h
	var thick := height * 0.22
	var poly := PackedVector2Array()
	for p in shp["poly"]:
		poly.append(Vector2(p[0], p[1]))
	var tri := Geometry2D.triangulate_polygon(poly)
	if tri.is_empty():
		poly.reverse()
		tri = Geometry2D.triangulate_polygon(poly)
	var to3 := func(p: Vector2, z: float) -> Vector3:
		return Vector3((p.x - w * 0.5) * sc, (h - p.y) * sc, z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# fronte e retro
	for face in [1, -1]:
		st.set_normal(Vector3(0, 0, face))
		for i in range(0, tri.size(), 3):
			var ids := [tri[i], tri[i + 1], tri[i + 2]]
			if face == -1:
				ids.reverse()
			for k in ids:
				var p: Vector2 = poly[k]
				st.set_uv(Vector2(p.x / w, p.y / h))
				st.add_vertex(to3.call(p, thick * 0.5 * face))
	var m := st.commit()
	# bordo
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in poly.size():
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % poly.size()]
		var a1: Vector3 = to3.call(a, thick * 0.5)
		var b1: Vector3 = to3.call(b, thick * 0.5)
		var a2: Vector3 = to3.call(a, -thick * 0.5)
		var b2: Vector3 = to3.call(b, -thick * 0.5)
		var nrm := (b1 - a1).cross(Vector3(0, 0, 1)).normalized()
		st2.set_normal(nrm)
		for v in [a1, b1, b2, a1, b2, a2]:
			st2.add_vertex(v)
	st2.generate_normals()
	st2.commit(m)
	var front := StandardMaterial3D.new()
	front.albedo_texture = UI.tex("res://assets/meeples/%s.png" % key)
	front.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	front.alpha_scissor_threshold = 0.3
	front.roughness = 0.75
	front.cull_mode = BaseMaterial3D.CULL_DISABLED
	var c: Array = shp.get("color", [150, 150, 150])
	var side := StandardMaterial3D.new()
	side.albedo_color = Color8(int(c[0]), int(c[1]), int(c[2])).darkened(0.12)
	side.roughness = 0.8
	side.cull_mode = BaseMaterial3D.CULL_DISABLED
	_meshes[mk] = [m, [front, side]]
	return _meshes[mk]


func _meeple(key: String, height: float, pos: Vector3, parent: Node3D, tint := Color.WHITE) -> void:
	var mm: Array = _meeple_mesh(key, height)
	var mi := MeshInstance3D.new()
	mi.mesh = mm[0]
	var mats: Array = mm[1]
	for i in mats.size():
		if i < mi.mesh.get_surface_count():
			var mat: StandardMaterial3D = mats[i]
			if tint != Color.WHITE:
				mat = mat.duplicate()
				mat.albedo_color = mat.albedo_color * tint
			mi.set_surface_override_material(i, mat)
	mi.position = pos
	# le sagome guardano la telecamera di lato, leggermente ruotate
	mi.rotation.y = deg_to_rad(yaw) + randf_range(-0.15, 0.15)
	parent.add_child(mi)


func _model(name: String, col: Color, height: float, pos: Vector3, parent: Node3D, rot := 0.0) -> void:
	var scene: Node3D
	if not _models.has(name):
		var ps = load("res://assets/models/%s.glb" % name)
		_models[name] = ps.instantiate() if ps is PackedScene else null
	var proto: Node3D = _models[name]
	if proto == null:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.height = height
		cm.top_radius = 0.1
		cm.bottom_radius = 0.3
		mi.mesh = cm
		mi.material_override = _col_mat(col)
		mi.position = pos + Vector3(0, height * 0.5, 0)
		parent.add_child(mi)
		return
	scene = proto.duplicate()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.55
	mat.metallic = 0.05
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = mat
	# i modelli Meshy sono alti circa 1.9 unità e poggiano a -0.95
	var s := height / 1.9
	scene.scale = Vector3(s, s, s)
	scene.position = pos + Vector3(0, 0.95 * s, 0)
	scene.rotation.y = rot
	parent.add_child(scene)


func _label3d(text: String, pos: Vector3, parent: Node3D, col := Color.WHITE, size := 48) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UI.font_head
	l.font_size = size
	l.outline_size = 10
	l.modulate = col
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.006
	l.position = pos
	parent.add_child(l)


# ================================================================ costruzione della scena

func _rebuild() -> void:
	for ch in dyn.get_children():
		ch.queue_free()
	if center_offset == Vector3.ZERO:
		_fit_camera()
	var e = engine
	seed(hash(e.era) + 7)
	for c in e.cells:
		var cl: Dictionary = e.cells[c]
		var p := cell_pos(c)
		var t: String = cl["t"]
		var rot := 0.0
		match t:
			"sea":
				var mats := _mat("res://assets/tiles/sea_base.png", Color("#0e4650"))
				_inst(_hex_mesh, mats, p, dyn, deg_to_rad(60 * ((c.x * 7 + c.y * 3) % 6)))
			"abyss":
				_inst(_hex_mesh, _mat("res://assets/tiles/a%d%s.jpg" % [cl["n"], cl.get("side", "n")], Color("#0e4650")), p, dyn)
			"volcano":
				_inst(_hex_mesh, _mat("res://assets/tiles/sea_base.png"), p, dyn)
				_inst(_land_mesh, _mat("res://assets/tiles/v%d%s.jpg" % [cl["n"], cl.get("side", "n")], Color("#3b3026")), p + Vector3(0, 0.02, 0), dyn)
			_:
				_inst(_hex_mesh, _mat("res://assets/tiles/sea_base.png"), p, dyn)
				_inst(_land_mesh, _mat("res://assets/tiles/hex_%s.png" % t, Color("#4a3c2c")), p + Vector3(0, 0.02, 0), dyn)
		var top := p + Vector3(0, LAND_H + 0.02, 0)
		if t == "sea" or t == "abyss":
			top = p + Vector3(0, 0.05, 0)
		_pieces(c, cl, top)
	# figure: catastrofi e navi
	var figs: Dictionary = e.figs
	for k in figs:
		var c: Vector2i = figs[k]
		if not e.cells.has(c):
			continue
		var p := cell_pos(c) + Vector3(0, LAND_H + 0.02 if e.is_land(c) else 0.05, 0)
		match k:
			"A":
				_model("Amber_Guardian", UI.ACORAN, 1.25, p + Vector3(0.25, 0, -0.25), dyn, 0.4)
			"M":
				_model("Blue_Ganesha_Reflecti", UI.MONEIBA, 1.25, p + Vector3(-0.25, 0, -0.25), dyn, -0.4)
			"E":
				_model("Orange_Blossom_Statue", Color("#c4442a"), 1.0, p + Vector3(0, 0, 0.25), dyn)
			"T":
				_model("Blue_Meltfall", Color("#5fc6d6"), 1.0, p + Vector3(0, 0, -0.2), dyn)
			"W", "G", "B":
				var col: Color = {"W": Color("#eeeae0"), "G": Color("#8a8f94"), "B": Color("#2a2a2e")}[k]
				var off: Vector3 = {"W": Vector3(-0.3, 0, 0.25), "G": Vector3(0.3, 0, 0.25), "B": Vector3(0, 0, 0.45)}[k]
				_model("Ivory_Toy_Ship", col, 0.95, p + off, dyn, 0.6)
	_draw_highlights()


func _pieces(c: Vector2i, cl: Dictionary, top: Vector3) -> void:
	var e = engine
	var slots := []
	if cl["conq"] > 0:
		var ft := "fort_coast" if cl["t"] == "coast" else ("fort_mountain" if cl["t"] == "mountain" else "fort_forest")
		_inst(_disc_mesh, _mat("res://assets/tiles/%s.png" % ft, Color("#5a4a38")), top, dyn)
		top += Vector3(0, 0.07, 0)
		var q: int = cl["conq"]
		for i in mini(q, 3):
			_meeple("conq", 0.62, top + Vector3(-0.22 + 0.22 * i, 0, 0.12 * (i % 2)), dyn)
		if q > 3:
			_label3d("×%d" % q, top + Vector3(0, 0.7, 0), dyn, Color("#dddddd"))
	elif cl["set"] != "":
		_inst(_disc_mesh, _mat("res://assets/tiles/set_%s.png" % cl["set"], Color("#5a4a38")), top, dyn)
		top += Vector3(0, 0.07, 0)
	if cl["wall"]:
		_model("Ceramic_Cobblestone_B", Color("#8b8378"), 0.32, top + Vector3(0, 0, 0.42), dyn)
	if not cl["raw"].is_empty():
		var k: String = cl["raw"]["k"]
		_inst(_box_tile(0.42, 0.05), _mat("res://assets/tiles/tok_%s.png" % k, Color("#6a5a46")), top + Vector3(0.42, 0, -0.2), dyn, 0.3)
	if cl["canoe"] > 0:
		for i in mini(cl["canoe"], 3):
			_canoe(top + Vector3(-0.2 + i * 0.2, 0, 0.1 * i))
	# animali
	if cl["anim"] > 0:
		var key := "pig" if cl["set"] == "suini" else "goat"
		for i in mini(cl["anim"], 3):
			_meeple(key, 0.4, top + Vector3(0.3 - 0.2 * i, 0, 0.34), dyn)
		if cl["anim"] > 3:
			_label3d("×%d" % cl["anim"], top + Vector3(0.2, 0.45, 0.35), dyn, Color("#f2e6c8"), 40)
	# nativi
	var groups := []
	for p in e.n:
		var a: Array = cl["nat"][p]
		if a[0] > 0:
			groups.append(["nob", p, a[0]])
		if a[1] > 0:
			groups.append(["paes", p, a[1]])
	if cl["neutral"] > 0:
		groups.append(["neutral", -1, cl["neutral"]])
	var ng := groups.size()
	for gi in ng:
		var g: Array = groups[gi]
		var ang := TAU * gi / maxf(1.0, ng) + 0.6
		var rad := 0.0 if ng == 1 else 0.32
		var base := top + Vector3(cos(ang) * rad, 0, sin(ang) * rad - 0.05)
		var kind: String = g[0]
		var q: int = g[2]
		var key: String
		var tint := Color.WHITE
		if kind == "neutral":
			key = "paes_yellow"
			tint = Color(0.55, 0.55, 0.55)
		else:
			key = "%s_%s" % [kind, D.COLOR_KEY[e.players[g[1]]["color"]]]
		var hgt := 0.72 if kind == "nob" else 0.58
		for i in mini(q, 3):
			_meeple(key, hgt, base + Vector3(-0.09 * i, 0, 0.07 * i), dyn, tint)
		if q > 1:
			_label3d("%d" % q, base + Vector3(0, hgt + 0.28, 0), dyn, UI.pcol(e.players[g[1]]["color"]) if g[1] >= 0 else Color.WHITE, 44)


func _canoe(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.07
	cm.height = 0.5
	mi.mesh = cm
	mi.rotation_degrees = Vector3(0, 30, 90)
	mi.scale = Vector3(1, 1, 0.6)
	mi.position = pos + Vector3(0, 0.05, 0)
	mi.material_override = _col_mat(Color("#8a5a32"))
	dyn.add_child(mi)


func _draw_highlights() -> void:
	for ch in hl_layer.get_children():
		ch.queue_free()
	if engine == null:
		return
	var all := highlights.duplicate()
	for c in marks:
		all[c] = marks[c]
	if hover != NONE and engine.cells.has(hover):
		all[hover] = all.get(hover, Color(1, 1, 1, 0.0)).lerp(Color(1, 1, 0.8, 0.55), 0.6) if all.has(hover) else Color(1, 1, 0.85, 0.28)
	for c in all:
		if not engine.cells.has(c):
			continue
		var h := LAND_H + 0.05 if engine.is_land(c) else 0.07
		var col: Color = all[c]
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(col.r, col.g, col.b, minf(1.0, col.a * 1.8))
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var m2 := StandardMaterial3D.new()
		m2.albedo_color = Color(col.r, col.g, col.b, col.a * 0.3)
		m2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var mi := MeshInstance3D.new()
		mi.mesh = _hl_mesh
		mi.set_surface_override_material(0, m)
		mi.set_surface_override_material(1, m2)
		mi.position = cell_pos(c) + Vector3(0, h, 0)
		hl_layer.add_child(mi)


func set_highlights(h: Dictionary) -> void:
	highlights = h
	_draw_highlights()


func set_marks(m: Dictionary) -> void:
	marks = m
	_draw_highlights()


## Lampo colorato su un gruppo di celle (eventi).
func flash(cs: Array, col: Color, secs := 1.6) -> void:
	for c in cs:
		if engine == null or not engine.cells.has(c):
			continue
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var mi := MeshInstance3D.new()
		mi.mesh = _hl_mesh
		mi.material_override = m
		mi.scale = Vector3(1.0, 1.0, 1.0)
		mi.position = cell_pos(c) + Vector3(0, LAND_H + 0.09, 0)
		fx_layer.add_child(mi)
		var tw := create_tween()
		tw.tween_property(m, "albedo_color:a", 0.0, secs)
		tw.tween_callback(mi.queue_free)
