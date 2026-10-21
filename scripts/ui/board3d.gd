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
	e.ambient_light_energy = 0.38
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = false
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 0.82
	sun.light_color = Color("#fff1d8")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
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
	pm.size = Vector2(240, 240)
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
	half_w = (mx.x - mn.x) * 0.5 + S
	half_d = (mx.z - mn.z) * 0.5 + S
	dist = maxf(mx.x - mn.x, (mx.z - mn.z) * 1.5) * 0.95
	_update_cam()


var half_w := 10.0
var half_d := 9.0
var _tw: Tween


## Inquadrature preimpostate: "mappa", "tavolo", "tindaya", "selvagge", "plancia".
func view(name: String) -> void:
	var c := Vector3.ZERO
	var y := 0.0
	var p := 58.0
	var d := 26.0
	match name:
		"mappa":
			d = maxf(half_w * 2.0, half_d * 3.0) * 0.95
		"tavolo":
			p = 56.0
			d = maxf(half_w * 2.0 + 14.0, half_d * 2.0 + 20.0)
			c = Vector3(0, 0, 1.5)
		"tindaya":
			c = tindaya_pos + Vector3(0, 1.6, 0)
			p = 28.0
			d = 15.0
		"selvagge":
			c = wild_pos + Vector3(0, 1.4, 0)
			p = 32.0
			d = 14.0
		"plancia":
			var sp: Dictionary = seat_place.get(viewer, {})
			if sp.is_empty():
				return
			c = sp["pos"]
			y = rad_to_deg(sp["yaw"])
			p = 55.0
			d = 15.0
	if _tw != null:
		_tw.kill()
	_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# l'angolo va per la via più breve
	var dy := wrapf(y - yaw, -180.0, 180.0)
	_tw.tween_method(func(v): center = v; _update_cam(), center, c, 0.6)
	_tw.tween_method(func(v): yaw = v; _update_cam(), yaw, yaw + dy, 0.6)
	_tw.tween_method(func(v): pitch = v; _update_cam(), pitch, p, 0.6)
	_tw.tween_method(func(v): dist = v; _update_cam(), dist, d, 0.6)


func _update_cam() -> void:
	pitch = clampf(pitch, 8.0, 89.0)
	dist = clampf(dist, 4.0, 110.0)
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
	_build_table()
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


# ================================================================ il tavolo: Monte Tindaya, Terre selvagge, plance

var tindaya_pos := Vector3.ZERO
var wild_pos := Vector3.ZERO
var seat_place := {}           # posto -> {"pos", "yaw"}

const MEST_W := 8.0
const MEST_H := 8.0 * 822.0 / 1822.0
const TRIB_H := MEST_H
const TRIB_W := TRIB_H * 1285.0 / 1088.0


## Una tavola (cartone) con la scansione sopra. Restituisce il nodo: coordinate locali x da -w/2 a w/2,
## z da -h/2 (alto dell'immagine) a h/2; i pezzi si appoggiano a y = 0.06.
func _board(tex: String, w: float, h: float, pos: Vector3, yaw_ := 0.0, standing := false) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw_
	dyn.add_child(n)
	var body := Node3D.new()
	n.add_child(body)
	if standing:
		# in piedi, leggermente inclinata all'indietro, con la base appoggiata al tavolo
		body.rotation.x = PI / 2.0 - 0.22
		body.position = Vector3(0, h * 0.5 * cos(0.22), 0)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.05, h)
	box.mesh = bm
	box.position = Vector3(0, 0.025, 0)
	box.material_override = _col_mat(Color("#3b3026"))
	body.add_child(box)
	var top := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, h)
	top.mesh = pm
	top.position = Vector3(0, 0.052, 0)
	var tm: StandardMaterial3D = _mat(tex)[0]
	tm.albedo_color = Color(0.86, 0.86, 0.86)
	top.material_override = tm
	body.add_child(top)
	n.set_meta("body", body)
	n.set_meta("w", w)
	n.set_meta("h", h)
	return n


## Punto locale (sulla faccia della tavola) da coordinate u, v (0..1 sull'immagine).
func _uv(b: Node3D, u: float, v: float, y := 0.06) -> Vector3:
	return Vector3((u - 0.5) * float(b.get_meta("w")), y, (v - 0.5) * float(b.get_meta("h")))


func _body(b: Node3D) -> Node3D:
	return b.get_meta("body")


## Carta appoggiata sulla tavola (o nella sua sagoma, se la tavola è in piedi).
func _card_on(b: Node3D, key: String, u: float, v: float, w: float, rot := 0.0) -> void:
	var t := UI.card(key)
	if t == null:
		return
	var h := w * float(t.get_height()) / float(t.get_width())
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, h)
	mi.mesh = pm
	mi.position = _uv(b, u, v, 0.075)
	mi.rotation.y = rot
	mi.material_override = _mat("res://assets/cards/%s.jpg" % key)[0]
	_body(b).add_child(mi)


## Numero stampato in piano sulla tavola (si legge dal lato del giocatore).
func _num(b: Node3D, text: String, u: float, v: float, col := Color.WHITE, size := 64, outline := 12) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UI.font_head
	l.font_size = size
	l.outline_size = outline
	l.modulate = col
	l.outline_modulate = Color(0, 0, 0, 0.95)
	l.pixel_size = 0.0045
	l.rotation.x = -PI / 2.0
	l.position = _uv(b, u, v, 0.09)
	l.double_sided = true
	_body(b).add_child(l)


func _disc_on(b: Node3D, col: Color, u: float, v: float, r := 0.17, h := 0.07) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	mi.mesh = cm
	mi.material_override = _col_mat(col, 0.5)
	mi.position = _uv(b, u, v, 0.06 + h * 0.5)
	_body(b).add_child(mi)


func _cube_on(b: Node3D, col: Color, u: float, v: float, sz := 0.22, dx := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(sz, sz, sz)
	mi.mesh = bm
	mi.material_override = _col_mat(col, 0.55)
	mi.position = _uv(b, u, v, 0.06 + sz * 0.5) + Vector3(dx, 0, 0)
	mi.rotation.y = 0.2
	_body(b).add_child(mi)


func _cyl_on(b: Node3D, col: Color, u: float, v: float, dx := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.11
	cm.bottom_radius = 0.11
	cm.height = 0.26
	mi.mesh = cm
	mi.material_override = _col_mat(col.lightened(0.1), 0.5)
	mi.position = _uv(b, u, v, 0.06 + 0.13) + Vector3(dx, 0, 0)
	_body(b).add_child(mi)


func _meeple_on(b: Node3D, key: String, hgt: float, u: float, v: float, dx := 0.0) -> void:
	_meeple(key, hgt, _uv(b, u, v, 0.06) + Vector3(dx, 0, 0), _body(b))


func _build_table() -> void:
	var e = engine
	var back := -half_d - 1.6
	# ---- Monte Tindaya: sagoma con le carte in piedi e base con offerte, ira e fuoco
	var tw := 11.0
	var base_h := tw * 591.0 / 2048.0
	var front_h := tw * 926.0 / 2048.0
	var tx := -half_w * 0.45
	tindaya_pos = Vector3(tx, 0, back - base_h * 0.5)
	var base := _board("res://assets/boards/tindaya_base.jpg", tw, base_h, tindaya_pos)
	var front := _board("res://assets/boards/tindaya_front.jpg", tw, front_h, tindaya_pos + Vector3(0, 0, -base_h * 0.5 - 0.15), 0.0, true)
	if e.era >= 1:
		var ev_i: int = e.events[e.era - 1]
		_card_on(front, "ev%d_%d" % [e.era, ev_i], 0.5, 0.75, 3.55)
		for g in ["A", "M"]:
			var known: bool = e.cat_known[g]
			var key := ("cat_%s%d" % ["a" if g == "A" else "m", e.cat_cards[g][e.era - 1]]) if known else ("back_cat_%s" % ("a" if g == "A" else "m"))
			_card_on(front, key, 0.181 if g == "A" else 0.818, 0.628, 2.2)
		# carte offerta con quanto è già stato offerto
		for g in ["A", "M"]:
			var cu := 0.243 if g == "A" else 0.751
			_card_on(base, "off_%d" % e.off_cards[g][e.era - 1], cu, 0.54, 3.3, 0.0)
			var card: Array = D.OFFERINGS[e.off_cards[g][e.era - 1]]
			for slot in 4:
				var su: float = cu + (slot - 1.5) * 0.073
				if not D.OFFER_SLOTS[e.era].has(slot):
					_num(base, "—", su, 0.36, Color(0.7, 0.7, 0.7), 44)
					continue
				var tot: int = e._offer_total(g, card[slot])
				_num(base, "%d/%d" % [tot, e.n], su, 0.33, UI.GREEN if tot >= e.n else Color.WHITE, 52)
				# dischi dei contributori
				var k := 0
				var arr: Array = e.offers[g].get(card[slot], [])
				for s in arr.size():
					for i in mini(int(arr[s]), 4):
						_disc_on(base, UI.pcol(e.players[s]["color"]), su, 0.62, 0.1, 0.05)
						_body(base).get_child(_body(base).get_child_count() - 1).position.y += 0.05 * k
						k += 1
	# termometri dell'ira
	var lv := [0.832, 0.668, 0.522, 0.375, 0.237]
	for g in ["A", "M"]:
		var u := 0.035 if g == "A" else 0.951
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.16
		tm.outer_radius = 0.26
		mi.mesh = tm
		mi.material_override = _col_mat(Color("#1a1a1a"), 0.4)
		mi.position = _uv(base, u, lv[mini(e.ira[g], 4)], 0.1)
		_body(base).add_child(mi)
	# fuoco consegnato ai veggenti
	for i in e.fire_hand.size():
		var s: int = e.fire_hand[i]
		_disc_on(base, UI.pcol(e.players[s]["color"]), 0.47 + 0.05 * i, 0.72)
	# ---- Terre selvagge
	var ww := 10.0
	var wtop_h := ww * 908.0 / 2048.0
	var wbase_h := ww * 622.0 / 2048.0
	var side := "dominio" if e.dominio() else "alleanza"
	wild_pos = Vector3(half_w * 0.55, 0, back - wbase_h * 0.5)
	var wb := _board("res://assets/boards/wild_base_%s.jpg" % side, ww, wbase_h, wild_pos)
	var wt := _board("res://assets/boards/wild_top_%s.jpg" % side, ww, wtop_h, wild_pos + Vector3(0, 0, -wbase_h * 0.5 - 0.15), 0.0, true)
	var pig_u := 0.231 if e.dominio() else 0.24
	var goat_u := 0.768 if e.dominio() else 0.76
	for k in ["suino", "capra"]:
		var u: float = pig_u if k == "suino" else goat_u
		var q: int = e.wild[k]
		for i in mini(q, 5):
			_meeple_on(wb, "pig" if k == "suino" else "goat", 0.45, u + (i - 2) * 0.035, 0.42 + 0.06 * (i % 2))
		_num(wb, str(q), u, 0.72, Color.WHITE, 60)
	var wt_tot := 0
	for v in e.waste:
		wt_tot += v
	_num(wb, "rifiuti %d/%d" % [wt_tot, e.n], 0.5, 0.72, UI.TERRA_L if wt_tot > e.n else Color.WHITE, 44)
	if e.dominio():
		# segnalini solidarietà sul tracciato
		var stack := {}
		for s in e.priority():
			var sv: int = e.players[s]["sol"]
			var pos := Vector2(0.051, 0.869)
			if sv >= 1 and sv <= 15:
				pos = Vector2(0.108 + 0.0604 * (sv - 1), 0.869)
			elif sv >= 16:
				pos = Vector2(0.953, [0.672, 0.475, 0.278][mini(sv - 16, 2)])
			elif sv <= -1:
				pos = Vector2(0.051, [0.672, 0.475, 0.278][mini(-sv - 1, 2)])
			var k := str(pos)
			var h: int = stack.get(k, 0)
			stack[k] = h + 1
			_disc_on(wb, UI.pcol(e.players[s]["color"]), pos.x, pos.y, 0.15, 0.06)
			_body(wb).get_child(_body(wb).get_child_count() - 1).position.y += 0.065 * h
		for i in e.common.size():
			_card_on(wt, "com_%d" % e.common[i], 0.185 if i == 0 else 0.84, 0.6, 1.9)
	elif e.mission >= 0:
		_card_on(wt, "mis_%d" % e.mission, 0.185, 0.6, 1.9)
	# ---- conquistadores nella riserva (accanto alle terre selvagge)
	# ---- plance dei giocatori
	_build_seats()


func _seat_layout() -> Array:
	var e = engine
	var order := []
	for i in e.n:
		order.append((viewer + i) % e.n)
	var pair_w := MEST_W + TRIB_W + 7.6
	var front := half_d + 1.2 + MEST_H * 0.5
	var out := []
	match e.n:
		1:
			out = [[order[0], Vector3(0, 0, front), 0.0]]
		2:
			out = [[order[0], Vector3(-pair_w * 0.52, 0, front), 0.0], [order[1], Vector3(pair_w * 0.52, 0, front), 0.0]]
		_:
			out = [[order[0], Vector3(-pair_w * 0.52, 0, front), 0.0], [order[1], Vector3(pair_w * 0.52, 0, front), 0.0]]
			var sx := half_w + 1.6 + MEST_H * 0.5
			out.append([order[2], Vector3(-sx, 0, 1.5), -PI / 2.0])
			if e.n > 3:
				out.append([order[3], Vector3(sx, 0, 1.5), PI / 2.0])
	return out


func _build_seats() -> void:
	var e = engine
	seat_place = {}
	for entry in _seat_layout():
		var s: int = entry[0]
		var pos: Vector3 = entry[1]
		var yw: float = entry[2]
		seat_place[s] = {"pos": pos, "yaw": yw}
		var root := Node3D.new()
		root.position = pos
		root.rotation.y = yw
		dyn.add_child(root)
		var p: Dictionary = e.players[s]
		var col := UI.pcol(p["color"])
		# plancia mestieri a sinistra, plancia tribù a destra, carta tribù e idoli oltre
		var left := -(MEST_W + TRIB_W + 5.8) * 0.5
		var mest := _board("res://assets/boards/mestieri.jpg", MEST_W, MEST_H, Vector3(left + MEST_W * 0.5, 0, 0))
		var trib := _board("res://assets/boards/tribu.jpg", TRIB_W, TRIB_H, Vector3(left + MEST_W + 0.3 + TRIB_W * 0.5, 0, 0))
		for b in [mest, trib]:
			dyn.remove_child(b)
			root.add_child(b)
		_fill_mestieri(mest, s, col)
		_fill_tribu(trib, s, col)
		# targa con il nome
		var l := Label3D.new()
		l.text = "%s · %s%s" % [p["name"], D.TRIBES[p["tribe"]]["name"], ("   solidarietà %+d" % p["sol"]) if e.dominio() else ""]
		l.font = UI.font_title
		l.font_size = 96
		l.outline_size = 16
		l.modulate = col.lightened(0.25)
		l.outline_modulate = Color(0, 0, 0, 0.9)
		l.pixel_size = 0.006
		l.rotation.x = -PI / 2.0
		l.position = Vector3(left + (MEST_W + TRIB_W + 0.3) * 0.5, 0.05, -MEST_H * 0.5 - 0.45)
		root.add_child(l)
		if e.current == s and e.phase != "over":
			var ring := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(MEST_W + TRIB_W + 0.8, 0.02, MEST_H + 0.5)
			ring.mesh = bm
			ring.material_override = _col_mat(Color(col.r, col.g, col.b, 0.35))
			ring.position = Vector3(left + (MEST_W + TRIB_W + 0.3) * 0.5, 0.005, 0)
			root.add_child(ring)
		# carta tribù, idoli e carte del mercato accanto
		var right := left + MEST_W + 0.3 + TRIB_W + 0.25
		var cards := ["tribe_%d" % p["tribe"]]
		var see_all: bool = online_seat < 0 or online_seat == s or e.game_over
		for i in p["idols"]:
			cards.append(D.IDOLS[i]["img"] if see_all and (local_humans.has(s) or e.game_over) else "back_idol")
		for x in p["idols_out"]:
			cards.append(D.IDOLS[x["i"]]["img"])
		for m in p["market"]:
			cards.append("mkt_%d" % m)
		for i in cards.size():
			var t := UI.card(cards[i])
			if t == null:
				continue
			var w := 1.25 if i == 0 else 0.9
			var hh := w * float(t.get_height()) / float(t.get_width())
			var mi := MeshInstance3D.new()
			var pm := PlaneMesh.new()
			pm.size = Vector2(w, hh)
			mi.mesh = pm
			var row := 0 if i == 0 else (i - 1) / 4
			var colx := 0 if i == 0 else (i - 1) % 4
			mi.position = Vector3(right + 0.65 + (0.0 if i == 0 else 1.45 + colx * 0.98), 0.02 + 0.002 * i, -MEST_H * 0.5 + hh * 0.5 + row * 1.35)
			mi.material_override = _mat("res://assets/cards/%s.jpg" % cards[i])[0]
			root.add_child(mi)


var online_seat := -1
var local_humans: Array = []


const COL0 := [210.0, 655.0, 1098.0, 1542.0]


func _mu(x: float, y: float) -> Vector2:
	return Vector2((x * 1.02 - 213.0) / 1822.0, y * 1.02 / 822.0)


func _fill_mestieri(b: Node3D, s: int, col: Color) -> void:
	var e = engine
	var p: Dictionary = e.players[s]
	for c in 4:
		var ox: float = COL0[c]
		# conoscenza: cubo se il mestiere non è ancora conosciuto
		if not p["known"][c]:
			var k := _mu(ox + 95, 255)
			_cube_on(b, col, k.x, k.y, 0.26)
		# invenzioni: il cilindro resta finché non si sviluppa
		for l in 2:
			if not p["inv"][c][l]:
				var k := _mu(ox + 115, 460 if l == 0 else 690)
				_cyl_on(b, col, k.x, k.y)
		# segnalini azione usati in quest'era
		if p["strip"]["dev"][c]:
			var k := _mu(ox + 80, 50)
			_cube_on(b, col, k.x, k.y, 0.24)
		if p["strip"]["prod"][c]:
			var k := _mu(ox + 370, 50)
			_cube_on(b, col, k.x, k.y, 0.24)
		# beni
		var goods: Array = D.CRAFT_GOODS[c]
		var pos := []
		match c:
			0, 1:
				pos = [Vector2(ox + 280, 225), Vector2(ox + 280, 445), Vector2(ox + 280, 650)]
			2:
				pos = [Vector2(ox + 280, 225), Vector2(ox + 192, 430), Vector2(ox + 362, 430), Vector2(ox + 280, 650)]
			3:
				pos = [Vector2(ox + 280, 225), Vector2(ox + 203, 440), Vector2(ox + 363, 440), Vector2(ox + 280, 650)]
		for i in goods.size():
			var q: int = p["res"][goods[i]]
			if q <= 0:
				continue
			var k := _mu(pos[i].x, pos[i].y)
			_disc_on(b, col, k.x, k.y + 0.06, 0.16, 0.06)
			_num(b, str(q), k.x, k.y + 0.06, Color.WHITE, 72)


func _tu(x: float, y: float) -> Vector2:
	return Vector2(x / 1285.0, y / 1088.0)


func _fill_tribu(b: Node3D, s: int, col: Color) -> void:
	var e = engine
	var p: Dictionary = e.players[s]
	for g in [["legno", 275, 300], ["argilla", 755, 300], ["pietra", 190, 600], ["ossidiana", 515, 600]]:
		var q: int = p["res"][g[0]]
		if q <= 0:
			continue
		var k := _tu(g[1], g[2])
		_disc_on(b, col, k.x, k.y + 0.08, 0.16, 0.06)
		_num(b, str(q), k.x, k.y + 0.08, Color.WHITE, 72)
	# prigione
	var pr: int = p["prison"]
	for i in mini(pr, 3):
		_meeple_on(b, "conq", 0.42, 840.0 / 1285.0, 600.0 / 1088.0, (i - 1) * 0.28)
	if pr > 3:
		_num(b, "×%d" % pr, 840.0 / 1285.0, 0.72, Color.WHITE, 60)
	# segnalini materia prima raccolti
	for r in [["legno", 140, "tok_legno"], ["min", 390, "tok_minini"], ["argilla", 650, "tok_argilla"]]:
		var q: int = p["raw"][r[0]]
		if q <= 0:
			continue
		var k := _tu(1150, r[1])
		for i in mini(q, 6):
			var mi := MeshInstance3D.new()
			mi.mesh = _box_tile(0.42, 0.04)
			mi.set_surface_override_material(0, _mat("res://assets/tiles/%s.png" % r[2])[0])
			mi.set_surface_override_material(1, _col_mat(Color("#6a5a46")))
			mi.position = _uv(b, k.x, k.y, 0.06 + 0.042 * i)
			mi.rotation.y = 0.15 * (i % 3)
			_body(b).add_child(mi)
		_num(b, str(q), k.x + 0.06, k.y + 0.07, Color.WHITE, 56)
	# deposito azioni: cubi e cilindri disponibili
	var k2 := _tu(1150, 920)
	for i in p["cubes"]:
		_cube_on(b, col, k2.x - 0.04 + 0.045 * (i % 3), k2.y - 0.05 + 0.07 * (i / 3), 0.22)
	for i in p["cyl"]:
		_cyl_on(b, col, k2.x - 0.04 + 0.045 * (i % 3), k2.y + 0.1 + 0.06 * (i / 3))
	# riserva dei paesani: occupano le caselle più alte
	var slots := [140, 265, 390, 515, 685, 810, 935]
	var res: int = mini(p["pae_res"], 7)
	for i in res:
		var sx: float = slots[6 - i]
		_meeple_on(b, "paes_%s" % D.COLOR_KEY[p["color"]], 0.42, sx / 1285.0, 825.0 / 1088.0)
	# seconda caverna: il cilindro resta finché non si costruisce
	if not p["cave"]:
		_cyl_on(b, col, 690.0 / 1285.0, 980.0 / 1088.0)
