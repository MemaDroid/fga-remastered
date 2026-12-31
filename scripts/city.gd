extends RefCounted
## Процедурная генерация города (Godot 4). Один проход, вся статика — в MultiMesh:
## весь город занимает ~16 draw call и один направленный свет.
## Сетка: дороги каждые P метров, квартал BLOCK×BLOCK с приподнятой тротуарной
## платформой. Районы: башни в центре, жилые ближе к середине, магазины и киоски
## по краям, плюс парки и центральная площадь с обелиском.

const P := 46.0            # шаг сетки: квартал + дорога
const ROAD := 12.0         # ширина дороги
const BLOCK := 34.0        # размер квартала (с тротуарным кольцом)
const N := 14              # кварталов на сторону
const EXTENT := P * N * 0.5
const PH := 0.18           # высота тротуара
const FLOOR := 3.0         # высота этажа

# слои физики: мир / пешеход / машина (битовые значения)
const L_WORLD := 1
const L_PLAYER := 2
const L_CAR := 4

const NEON_HUES := [0.0, 0.06, 0.10, 0.33, 0.50, 0.58, 0.72, 0.88]

var rng := RandomNumberGenerator.new()
var _root: Node3D
var _cgrid: Dictionary = {}
var _platforms: Array = []
var B := {}

# ---- общие меши и материалы (по одному на весь город) ----
var m_box: BoxMesh
var m_cyl: CylinderMesh
var m_cone: CylinderMesh
var m_sph: SphereMesh
var m_ob: CylinderMesh

var sm_ground: ShaderMaterial
var sm_side: ShaderMaterial
var sm_grass: ShaderMaterial
var sm_build: ShaderMaterial
var sm_neon: ShaderMaterial
var sm_beacon: ShaderMaterial
var sm_cone: ShaderMaterial
var mat_cap: StandardMaterial3D
var mat_kiosk: StandardMaterial3D
var mat_vent: StandardMaterial3D
var mat_tank: StandardMaterial3D
var mat_ant: StandardMaterial3D
var mat_pole: StandardMaterial3D
var mat_head: StandardMaterial3D
var mat_trunk: StandardMaterial3D
var mat_crown: StandardMaterial3D
var mat_ob: StandardMaterial3D


class Batch:
	var xfms: Array = []
	var cols: Array = []
	var custs: Array = []
	var use_cols := false
	var use_custs := false

	func add(xfm: Transform3D) -> void:
		xfms.push_back(xfm)

	func addc(xfm: Transform3D, col: Color) -> void:
		xfms.push_back(xfm)
		cols.push_back(col)
		use_cols = true

	func addf(xfm: Transform3D, col: Color, cust: Color) -> void:
		xfms.push_back(xfm)
		cols.push_back(col)
		custs.push_back(cust)
		use_cols = true
		use_custs = true


func build(root: Node3D, world_seed: int) -> Dictionary:
	rng.seed = world_seed
	_root = root
	for key in ["build", "cap", "vent", "tank", "ant", "beac", "sign", "kiosk",
			"pole", "arm", "head", "cone", "plat", "gplat", "trunk", "crown"]:
		B[key] = Batch.new()
	_setup_assets()
	_ground()

	var plaza_i := Vector2i(N / 2, N / 2)
	var park_i := Vector2i(N / 2 - 1, N / 2 - 1)
	for bx in N:
		for bz in N:
			var cx := (float(bx) - (N - 1) * 0.5) * P
			var cz := (float(bz) - (N - 1) * 0.5) * P
			var r := Vector2(cx, cz).length() / EXTENT
			if Vector2i(bx, bz) == plaza_i:
				_plaza(bx, bz, cx, cz)
			elif Vector2i(bx, bz) == park_i or rng.randf() < 0.05:
				_park(cx, cz)
			elif r < 0.30:
				_tower_block(bx, bz, cx, cz)
			elif r < 0.62:
				_resi_block(bx, bz, cx, cz)
			else:
				_low_block(bx, bz, cx, cz)
	_lamps()
	_finish_all()
	return {
		"grid": _cgrid,
		"pitch": P,
		"ext": EXTENT,
		"spawn": Vector3(ROAD * 0.5 + 2.2, PH, ROAD * 0.5 + 2.2),
		"ground": Callable(self, "ground_height_at"),
		"car_spots": [
			# [позиция, курс] — парковка у бордюра у центрального перекрёстка
			[Vector3(ROAD * 0.5 - 1.6, 0.0, 11.5), 0.0],
			[Vector3(-(ROAD * 0.5 - 1.6), 0.0, -11.5), PI],
			[Vector3(11.5, 0.0, -(ROAD * 0.5 - 1.6)), -PI * 0.5],
		],
		"layers": {"world": L_WORLD, "player": L_PLAYER, "car": L_CAR},
		# материалы, параметрами которых управляет цикл суток (daycycle.gd)
		"mats": {
			"build": sm_build, "ground": sm_ground, "side": sm_side, "grass": sm_grass,
			"cone": sm_cone, "neon": sm_neon, "head": mat_head,
		},
	}


## Статическая физика города: бесконечная земля-плоскость + по одному
## StaticBody3D на квартал (платформа + все его здания). Дёшево для
## broadphase: ~200 тел вместо полутора тысяч.
func build_physics(root: Node3D) -> void:
	var ground := StaticBody3D.new()
	ground.name = "GroundPlane"
	ground.collision_layer = L_WORLD
	var gs := CollisionShape3D.new()
	gs.shape = WorldBoundaryShape3D.new()
	ground.add_child(gs)
	root.add_child(ground)

	var bodies: Dictionary = {}
	for c in _platforms:
		var key := Vector2i(int(floor((c.x + EXTENT) / P)), int(floor((c.z + EXTENT) / P)))
		var body: StaticBody3D = _block_body(bodies, key, root)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(BLOCK, PH, BLOCK)
		cs.shape = sh
		cs.position = Vector3(c.x, PH * 0.5, c.z)
		body.add_child(cs)
	for key in _cgrid:
		var body: StaticBody3D = _block_body(bodies, key, root)
		for box in _cgrid[key]:
			var b: AABB = box
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = b.size
			cs.shape = sh
			cs.position = b.position + b.size * 0.5
			body.add_child(cs)


func _block_body(bodies: Dictionary, key: Vector2i, root: Node3D) -> StaticBody3D:
	if bodies.has(key):
		return bodies[key]
	var body := StaticBody3D.new()
	body.name = "block_%d_%d" % [key.x, key.y]
	body.collision_layer = L_WORLD
	root.add_child(body)
	bodies[key] = body
	return body


## Высота земли: на тротуарной платформе квартала — PH, на дороге — 0.
func ground_height_at(x: float, z: float) -> float:
	var dx := absf(x - roundf(x / P) * P)
	var dz := absf(z - roundf(z / P) * P)
	if dx > ROAD * 0.5 and dz > ROAD * 0.5 and maxf(absf(x), absf(z)) <= EXTENT - ROAD * 0.5:
		return PH
	return 0.0


# ---------------------------------------------------------------- меши/материалы
func _setup_assets() -> void:
	m_box = BoxMesh.new()
	m_box.size = Vector3.ONE
	m_cyl = CylinderMesh.new()
	m_cyl.top_radius = 1.0
	m_cyl.bottom_radius = 1.0
	m_cyl.height = 1.0
	m_cyl.radial_segments = 12
	m_cone = CylinderMesh.new()
	m_cone.top_radius = 0.04
	m_cone.bottom_radius = 1.0
	m_cone.height = 1.0
	m_cone.radial_segments = 10
	m_sph = SphereMesh.new()
	m_sph.radius = 1.0
	m_sph.height = 2.0
	m_sph.radial_segments = 9
	m_sph.rings = 5
	m_ob = CylinderMesh.new()
	m_ob.top_radius = 0.5
	m_ob.bottom_radius = 2.9
	m_ob.height = 1.0
	m_ob.radial_segments = 4

	sm_ground = _smat("res://shaders/ground.gdshader")
	sm_side = _smat("res://shaders/platform.gdshader")
	sm_grass = _smat("res://shaders/platform.gdshader")
	sm_grass.set_shader_parameter("park", 1.0)
	sm_build = _smat("res://shaders/building.gdshader")
	sm_neon = _smat("res://shaders/neon.gdshader")
	sm_beacon = _smat("res://shaders/neon.gdshader")
	sm_beacon.set_shader_parameter("blink", 1.0)
	sm_cone = _smat("res://shaders/cone.gdshader")

	mat_cap = _std(Color(0.55, 0.55, 0.57), 0.95, 0.0, true)
	mat_kiosk = _std(Color(0.55, 0.54, 0.52), 0.9, 0.0, true)
	mat_vent = _std(Color(0.16, 0.165, 0.18), 0.9, 0.1)
	mat_tank = _std(Color(0.13, 0.14, 0.16), 0.55, 0.55)
	mat_ant = _std(Color(0.10, 0.105, 0.12), 0.7, 0.2)
	mat_pole = _std(Color(0.11, 0.115, 0.13), 0.5, 0.6)
	mat_head = _std(Color(0.04, 0.04, 0.05), 0.4, 0.0)
	mat_head.emission_enabled = true
	mat_head.emission = Color(1.0, 0.78, 0.5)
	mat_head.emission_energy_multiplier = 6.0
	mat_trunk = _std(Color(0.05, 0.035, 0.028), 0.95, 0.0)
	mat_crown = _std(Color(0.9, 1.0, 0.85), 0.95, 0.0, true)
	mat_ob = _std(Color(0.42, 0.40, 0.38), 0.9, 0.0)


func _smat(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	return m


func _std(albedo: Color, rough: float, metal: float, vertex_colors := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	m.metallic = metal
	m.vertex_color_use_as_albedo = vertex_colors
	return m


func _ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2600.0, 2600.0)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = sm_ground
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(mi)


func _platform(cx: float, cz: float, grass := false) -> void:
	var b: Batch = B["gplat"] if grass else B["plat"]
	b.add(Transform3D(Basis.from_scale(Vector3(BLOCK, PH, BLOCK)), Vector3(cx, PH * 0.5, cz)))
	_platforms.push_back(Vector3(cx, 0.0, cz))


# ------------------------------------------------------------------- кварталы
func _tower_block(bx: int, bz: int, cx: float, cz: float) -> void:
	_platform(cx, cz)
	for i in 2:
		for j in 2:
			if rng.randf() < 0.10:
				continue
			var lx := cx + (float(i) - 0.5) * 13.2
			var lz := cz + (float(j) - 0.5) * 13.2
			var w := rng.randf_range(8.6, 10.8)
			var d := rng.randf_range(8.6, 10.8)
			var fl := rng.randi_range(13, 30)
			var commercial := 1.0 if rng.randf() < 0.75 else 0.0
			_building(bx, bz, lx, lz, w, d, fl, 0, commercial, rng.randf() < 0.45, PH)
			if rng.randf() < 0.6:
				# ступенчатая башня: второй ярус уже и выше
				var fl2 := rng.randi_range(4, 9)
				_building(bx, bz, lx, lz, w * rng.randf_range(0.62, 0.78), d * rng.randf_range(0.62, 0.78),
					fl2, 0, 0.0, rng.randf() < 0.5, PH + fl * FLOOR)
	if rng.randf() < 0.35:
		_edge_trees(cx, cz)


func _resi_block(bx: int, bz: int, cx: float, cz: float) -> void:
	_platform(cx, cz)
	for i in 3:
		for j in 3:
			if rng.randf() < 0.16:
				continue
			var lx := cx + (float(i) - 1.0) * 9.0
			var lz := cz + (float(j) - 1.0) * 9.0
			var w := rng.randf_range(6.2, 7.9)
			var d := rng.randf_range(6.2, 7.9)
			var fl := rng.randi_range(4, 10)
			var kind := 1
			var commercial := 0.0
			if rng.randf() < 0.18:
				kind = 2
				commercial = 1.0
				fl = maxi(2, fl - 2)
			_building(bx, bz, lx, lz, w, d, fl, kind, commercial, rng.randf() < 0.22, PH)
	if rng.randf() < 0.30:
		_edge_trees(cx, cz)


func _low_block(bx: int, bz: int, cx: float, cz: float) -> void:
	_platform(cx, cz)
	for i in 3:
		for j in 3:
			if rng.randf() < 0.10:
				continue
			var lx := cx + (float(i) - 1.0) * 9.0
			var lz := cz + (float(j) - 1.0) * 9.0
			var w := rng.randf_range(5.6, 8.4)
			var d := rng.randf_range(5.6, 8.4)
			var fl := rng.randi_range(2, 3)
			_building(bx, bz, lx, lz, w, d, fl, 2, 1.0, rng.randf() < 0.30, PH)
	if rng.randf() < 0.35:
		_edge_trees(cx, cz)


func _park(cx: float, cz: float) -> void:
	_platform(cx, cz, true)
	for t in rng.randi_range(9, 15):
		var tx := cx + rng.randf_range(-12.0, 12.0)
		var tz := cz + rng.randf_range(-12.0, 12.0)
		if absf(tx - cx) < 2.5 and absf(tz - cz) < 2.5:
			continue
		_tree(tx, tz)


func _plaza(bx: int, bz: int, cx: float, cz: float) -> void:
	_platform(cx, cz)
	# обелиск — ориентир в центре города
	var oh := 24.0
	var ob := MeshInstance3D.new()
	ob.mesh = m_ob
	ob.material_override = mat_ob
	_root.add_child(ob)
	ob.position = Vector3(cx, PH + oh * 0.5, cz)
	ob.rotation.y = TAU * 0.125
	B["beac"].addc(Transform3D(Basis.from_scale(Vector3(0.7, 0.7, 0.7)),
		Vector3(cx, PH + oh + 0.4, cz)), Color(1.0, 0.1, 0.06))
	_collider(bx, bz, AABB(Vector3(cx - 1.7, PH, cz - 1.7), Vector3(3.4, oh, 3.4)))
	# киоски по углам площади
	for sx in 2:
		for sz in 2:
			var kx := cx + (9.5 if sx == 0 else -9.5)
			var kz := cz + (9.5 if sz == 0 else -9.5)
			_kiosk(cx, cz, kx, kz)
	_edge_trees(cx, cz)


func _kiosk(px: float, pz: float, x: float, z: float) -> void:
	var w := 3.4
	var h := 2.9
	B["kiosk"].addc(Transform3D(Basis.from_scale(Vector3(w, h, w)),
		Vector3(x, PH + h * 0.5, z)), _tint(2))
	var bx := int(floor((x + EXTENT) / P))
	var bz := int(floor((z + EXTENT) / P))
	_collider(bx, bz, AABB(Vector3(x - w * 0.5, PH, z - w * 0.5), Vector3(w, h, w)))
	var sx := signf(x - px)
	var sz := signf(z - pz)
	if absf(x - px) > absf(z - pz):
		B["sign"].addc(Transform3D(Basis.from_scale(Vector3(0.3, 0.7, 2.6)),
			Vector3(x + sx * (w * 0.5 + 0.16), PH + h + 0.4, z)), _neon())
	else:
		B["sign"].addc(Transform3D(Basis.from_scale(Vector3(2.6, 0.7, 0.3)),
			Vector3(x, PH + h + 0.4, z + sz * (w * 0.5 + 0.16))), _neon())


# ------------------------------------------------------------------ здания
func _building(bx: int, bz: int, x: float, z: float, w: float, d: float, floors: int,
		kind: int, commercial: float, accent_on: bool, y0: float) -> void:
	var h := floors * FLOOR
	var tint := _tint(kind)
	var xf := Transform3D(Basis.from_scale(Vector3(w, h, d)), Vector3(x, y0 + h * 0.5, z))
	var accent := rng.randf() if accent_on else -1.0
	B["build"].addf(xf, Color(tint, (y0 + h) / 250.0),
		Color(rng.randf() * 64.0, commercial, rng.randf_range(0.25, 0.5), accent))
	_collider(bx, bz, AABB(Vector3(x - w * 0.5, y0, z - d * 0.5), Vector3(w, h, d)))

	var roof := y0 + h

	# парапет
	B["cap"].addc(Transform3D(Basis.from_scale(Vector3(w + 0.5, 0.55, d + 0.5)),
		Vector3(x, roof + 0.22, z)), tint * 0.5 + Color(0.04, 0.04, 0.045))

	# крышная мелочь: вентшахты, водяные баки, антенны с маячком
	if kind != 2:
		for v in rng.randi_range(1, 3):
			var vw := rng.randf_range(0.9, 2.0)
			var vh := rng.randf_range(0.7, 1.6)
			B["vent"].add(Transform3D(Basis.from_scale(Vector3(vw, vh, vw * rng.randf_range(0.7, 1.3))),
				Vector3(x + rng.randf_range(-w * 0.35, w * 0.35), roof + vh * 0.5 + 0.28,
					z + rng.randf_range(-d * 0.35, d * 0.35))))
		if kind == 1 and rng.randf() < 0.14 and minf(w, d) > 6.5:
			B["tank"].add(Transform3D(Basis.from_scale(Vector3(1.5, 2.7, 1.5)),
				Vector3(x + rng.randf_range(-w * 0.25, w * 0.25), roof + 1.63,
					z + rng.randf_range(-d * 0.25, d * 0.25))))
	if kind == 0 and h > 45.0 and rng.randf() < 0.6:
		var ah := rng.randf_range(5.0, 9.0)
		var ax := x + (w * 0.5 - 0.8) * (1.0 if rng.randf() < 0.5 else -1.0)
		var az := z + (d * 0.5 - 0.8) * (1.0 if rng.randf() < 0.5 else -1.0)
		B["ant"].add(Transform3D(Basis.from_scale(Vector3(0.22, ah, 0.22)),
			Vector3(ax, roof + ah * 0.5 + 0.5, az)))
		B["beac"].addc(Transform3D(Basis.from_scale(Vector3(0.6, 0.6, 0.6)),
			Vector3(ax, roof + ah + 0.9, az)), Color(1.0, 0.12, 0.08))

	# вывески
	if commercial > 0.5:
		_shop_sign(x, z, w, d, y0)
	if kind == 0 and rng.randf() < 0.22:
		var sl := rng.randf_range(5.0, 9.0)
		var sx := 1.0 if rng.randf() < 0.5 else -1.0
		var sz := 1.0 if rng.randf() < 0.5 else -1.0
		B["sign"].addc(Transform3D(Basis.from_scale(Vector3(0.3, sl, 0.3)),
			Vector3(x + sx * (w * 0.5 + 0.18), y0 + h * 0.55, z + sz * (d * 0.5 + 0.18))), _neon())


func _shop_sign(x: float, z: float, w: float, d: float, y0: float) -> void:
	# горизонтальная вывеска над витриной, со стороны ближайшего края квартала
	var bcx := (floorf(x / P) + 0.5) * P
	var bcz := (floorf(z / P) + 0.5) * P
	var ox := x - bcx
	var oz := z - bcz
	if absf(ox) > absf(oz):
		var len := clampf(d * 0.62, 2.0, 5.0)
		var sx := signf(ox)
		B["sign"].addc(Transform3D(Basis.from_scale(Vector3(0.38, 0.8, len)),
			Vector3(x + sx * (w * 0.5 + 0.2), y0 + FLOOR + 0.55, z)), _neon())
	else:
		var len := clampf(w * 0.62, 2.0, 5.0)
		var sz := signf(oz)
		B["sign"].addc(Transform3D(Basis.from_scale(Vector3(len, 0.8, 0.38)),
			Vector3(x, y0 + FLOOR + 0.55, z + sz * (d * 0.5 + 0.2))), _neon())


# ------------------------------------------------------------------ деревья
func _edge_trees(cx: float, cz: float) -> void:
	var off := BLOCK * 0.5 - 1.8
	var xs := [off, 0.0, -off, 0.0]
	var zs := [0.0, off, 0.0, -off]
	for t in 4:
		_tree(cx + float(xs[t]), cz + float(zs[t]))


func _tree(x: float, z: float) -> void:
	var th := rng.randf_range(1.6, 2.6)
	B["trunk"].add(Transform3D(Basis.from_scale(Vector3(0.18, th, 0.18)), Vector3(x, PH + th * 0.5, z)))
	var col := Color(rng.randf_range(0.35, 0.6), rng.randf_range(0.55, 0.9), rng.randf_range(0.25, 0.45))
	var cr := rng.randf_range(1.7, 2.6)
	B["crown"].addc(Transform3D(Basis.from_scale(Vector3(cr, cr * 0.9, cr)),
		Vector3(x, PH + th + cr * 0.45, z)), col)
	var cr2 := cr * rng.randf_range(0.5, 0.7)
	B["crown"].addc(Transform3D(Basis.from_scale(Vector3(cr2, cr2, cr2)),
		Vector3(x + rng.randf_range(-0.5, 0.5), PH + th + cr * 1.05, z + rng.randf_range(-0.5, 0.5))), col * 0.85)


# ------------------------------------------------------------------ фонари
func _lamps() -> void:
	# Фонари: вдоль каждой дороги через 46 м, парой друг напротив друга,
	# со сдвигом 23 м от перекрёстков. Формула зеркалит lamp_glow() в
	# ground/platform шейдерах — пятна света точно под лампами.
	var off := ROAD * 0.5 + 1.2
	var arm_len := 0.8
	for axis in 2:
		for k in N + 1:
			var line := -EXTENT + float(k) * P
			for m in range(-7, 7):
				var s := (float(m) * 2.0 + 1.0) * P * 0.5
				for side_i in [-1.0, 1.0]:
					var side := float(side_i)
					var pos := Vector3(line + side * off, 0.0, s) if axis == 0 else Vector3(s, 0.0, line + side * off)
					var ax := Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)
					var toward := -side
					B["pole"].add(Transform3D(Basis.from_scale(Vector3(0.09, 5.0, 0.09)), pos + Vector3(0, 2.5, 0)))
					var arm_scale := Vector3(arm_len, 0.08, 0.08) if axis == 0 else Vector3(0.08, 0.08, arm_len)
					B["arm"].add(Transform3D(Basis.from_scale(arm_scale),
						pos + ax * (toward * arm_len * 0.5) + Vector3(0, 4.86, 0)))
					var head_scale := Vector3(0.6, 0.16, 0.28) if axis == 0 else Vector3(0.28, 0.16, 0.6)
					var head_pos := pos + ax * (toward * (arm_len + 0.1)) + Vector3(0, 4.78, 0)
					B["head"].add(Transform3D(Basis.from_scale(head_scale), head_pos))
					var conel := 4.6
					B["cone"].add(Transform3D(Basis.from_scale(Vector3(2.1, conel, 2.1)),
						head_pos - Vector3(0, conel * 0.5 + 0.06, 0)))


# ------------------------------------------------------------------ сборка
func _finish_all() -> void:
	_mm("build", m_box, sm_build, true)
	_mm("cap", m_box, mat_cap, true)
	_mm("vent", m_box, mat_vent, false)
	_mm("tank", m_cyl, mat_tank, false)
	_mm("ant", m_box, mat_ant, false)
	_mm("beac", m_box, sm_beacon, false)
	_mm("sign", m_box, sm_neon, false)
	_mm("kiosk", m_box, mat_kiosk, true)
	_mm("pole", m_cyl, mat_pole, false)
	_mm("arm", m_box, mat_pole, false)
	_mm("head", m_box, mat_head, false)
	_mm("cone", m_cone, sm_cone, false)
	_mm("plat", m_box, sm_side, false)
	_mm("gplat", m_box, sm_grass, false)
	_mm("trunk", m_cyl, mat_trunk, false)
	_mm("crown", m_sph, mat_crown, true)


func _mm(bname: String, mesh: Mesh, mat: Material, cast: bool) -> void:
	var b: Batch = B[bname]
	if b.xfms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.mesh = mesh
	mm.transform_format = MultiMesh.TRANSFORM_3D
	if b.use_cols:
		mm.use_colors = true
	if b.use_custs:
		mm.use_custom_data = true
	mm.instance_count = b.xfms.size()
	for i in mm.instance_count:
		mm.set_instance_transform(i, b.xfms[i])
		if b.use_cols:
			mm.set_instance_color(i, b.cols[i])
		if b.use_custs:
			mm.set_instance_custom_data(i, b.custs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = bname
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(mmi)


func _collider(bx: int, bz: int, box: AABB) -> void:
	var key := Vector2i(bx, bz)
	if not _cgrid.has(key):
		_cgrid[key] = []
	(_cgrid[key] as Array).push_back(box)


func _tint(kind: int) -> Color:
	var arr: Array
	if kind == 0:
		arr = [Color(0.30, 0.33, 0.38), Color(0.20, 0.25, 0.33), Color(0.26, 0.28, 0.32), Color(0.13, 0.15, 0.20)]
	elif kind == 1:
		arr = [Color(0.36, 0.34, 0.31), Color(0.32, 0.27, 0.23), Color(0.28, 0.29, 0.31), Color(0.38, 0.36, 0.33), Color(0.29, 0.25, 0.28)]
	else:
		arr = [Color(0.33, 0.31, 0.28), Color(0.30, 0.26, 0.22), Color(0.35, 0.34, 0.31), Color(0.27, 0.26, 0.30)]
	var c: Color = arr[rng.randi() % arr.size()]
	return c * rng.randf_range(0.85, 1.2)


func _neon() -> Color:
	return Color.from_hsv(NEON_HUES[rng.randi() % NEON_HUES.size()], 0.85, 1.0)
