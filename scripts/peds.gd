extends RefCounted
## Пул пешеходов вокруг игрока: Низкая/Средняя/Высокая плотность —
## 16/32/56 активных. Все фигуры создаются один раз и переиспользуются
## (дальние и «полежавшие» переносятся к ближним кварталам — никакого
## instantiate/queue_free в игровом цикле).
## Ближние (< 40 м) — полные анимированные модели; дальние — «толпа»:
## торс и голову рисуют два общих MultiMesh (2 draw call на всех),
## а шагает такая фигура кинематически, без move_and_slide.
## Пешеходы ходят и поодиночке, и небольшими группами (2–3) в одном
## темпе со своим офсетом от угла — компания на тротуаре.

const PedG := preload("res://scripts/ped.gd")

const MAX_PEDS := 56
const DETAIL_DIST := 40.0
const DESPAWN := 110.0
const RING := 14.4
const DENS := [16, 32, 56]

var root: Node3D
var city_data := {}
var player: CharacterBody3D
var pool: Array = []
var active_count := 0
var _rng := RandomNumberGenerator.new()
var _P := 46.0
var _N := 14
var _EXTENT := 322.0
var _mm_body: MultiMeshInstance3D
var _mm_head: MultiMeshInstance3D
var _body_buf := PackedFloat32Array()
var _head_buf := PackedFloat32Array()
var _far_n := 0


func setup(root_node: Node3D, data: Dictionary, player_node: CharacterBody3D) -> void:
	root = root_node
	city_data = data
	player = player_node
	_rng.seed = 777
	_build_crowd()
	for i in MAX_PEDS:
		var ped := PedG.new()
		ped.deactivated = true
		ped.visible = false
		ped.collision_layer = 0
		ped.collision_mask = 0
		ped.position = Vector3(0.0, -200.0, 0.0)
		root.add_child(ped)
		pool.push_back(ped)


## Клавиша P в main.gd: Низкая/Средняя/Высокая.
func set_density(level: int) -> void:
	var want: int = DENS[clampi(level, 0, 2)]
	if want == active_count:
		return
	var ppos := player.position if is_instance_valid(player) else Vector3.ZERO
	if want > active_count:
		for i in range(active_count, want):
			_wake(pool[i], ppos)
	else:
		# выключаем самых дальних, активные остаются в голове пула
		var arr: Array = pool.slice(0, active_count)
		arr.sort_custom(func(a, b): return a.position.distance_squared_to(ppos) < b.position.distance_squared_to(ppos))
		var drop: Array = arr.slice(want, arr.size())
		for ped in drop:
			_park(ped)
		var kept: Array = arr.slice(0, want)
		kept.append_array(drop)
		kept.append_array(pool.slice(active_count, pool.size()))
		pool = kept
	active_count = want


## Вызов из main._process: перенос ушедших/упавших, ближний/дальний режим,
## обновление MultiMesh-массовки.
func update(ppos: Vector3) -> void:
	var far_d2 := DETAIL_DIST * DETAIL_DIST
	var desp_d2 := DESPAWN * DESPAWN
	var far := 0
	for i in active_count:
		var ped = pool[i]
		var pp: Vector3 = ped.position
		var ddx := pp.x - ppos.x
		var ddz := pp.z - ppos.z
		var pd2 := ddx * ddx + ddz * ddz
		if ped.state == 3 or pd2 > desp_d2:
			_respawn_one(ped, ppos)
			pp = ped.position
			ddx = pp.x - ppos.x
			ddz = pp.z - ppos.z
			pd2 = ddx * ddx + ddz * ddz
		if pd2 > far_d2:
			if not ped.simplified:
				ped.set_detail(false)
			_write_far(far, ped)
			far += 1
		elif ped.simplified:
			ped.set_detail(true)
	# неиспользуемые слоты — под землю, буфер целиком в мультимешу
	for i in range(far, MAX_PEDS):
		_park_slot(_body_buf, i)
		_park_slot(_head_buf, i)
	_mm_body.multimesh.buffer = _body_buf
	_mm_head.multimesh.buffer = _head_buf
	_far_n = far


func alive() -> Array:
	var out: Array = []
	for i in active_count:
		var ped = pool[i]
		if ped.state == 0 or ped.state == 1:
			out.push_back(ped)
	return out


func panic(pos: Vector3, radius: float) -> void:
	for i in active_count:
		var ped = pool[i]
		if (ped.state == 0 or ped.state == 1) and ped.position.distance_squared_to(pos) < radius * radius:
			ped.panic(pos)


# ------------------------------------------------------------- внутреннее
func _wake(ped, ppos: Vector3) -> void:
	ped.deactivated = false
	ped.visible = true
	ped.collision_layer = 8
	ped.collision_mask = 1
	_respawn_one(ped, ppos)


func _park(ped) -> void:
	ped.deactivated = true
	ped.visible = false
	ped.simplified = false
	ped.state = 3
	ped.collision_layer = 0
	ped.collision_mask = 0
	ped.position = Vector3(0.0, -200.0, 0.0)
	ped.velocity = Vector3.ZERO


## Перенос фигуры на свежее место: одиночка или (35%) компания 2–3.
func _respawn_one(ped, ppos: Vector3) -> void:
	if _rng.randf() < 0.35:
		var members: Array = [ped]
		var want := _rng.randi_range(2, 3)
		var partners: Array = []
		for i in active_count:
			var other = pool[i]
			if other == ped or other.deactivated:
				continue
			if other.state == 3:
				partners.push_front(other)
			elif other.position.distance_squared_to(ppos) > 75.0 * 75.0:
				partners.push_back(other)
		while partners.size() > 0 and members.size() < want:
			members.push_back(partners.pop_front())
		_spawn_group(members, ppos)
		return
	ped.configure(city_data, _pick_block(ppos), _rng)
	ped.speed_scale = _rng.randf_range(0.85, 1.15)
	ped.walk_off = Vector2(_rng.randf_range(-0.7, 0.7), _rng.randf_range(-0.7, 0.7))
	_place(ped)


## Компания: один квартал, один темп, соседние оттенки одежды.
func _spawn_group(members: Array, ppos: Vector3) -> void:
	var center := _pick_block(ppos)
	var corner := _rng.randi() % 4
	var dir := -1.0 if _rng.randf() < 0.5 else 1.0
	var pace := _rng.randf_range(0.9, 1.15)
	var hue := _rng.randf()
	var offs := [Vector2(0.8, 0.4), Vector2(-0.9, 0.7), Vector2(0.4, -1.0)]
	for i in members.size():
		var ped = members[i]
		ped.configure(city_data, center, _rng)
		ped.corner = corner
		ped.dir_sign = dir
		ped.speed_scale = pace
		ped.walk_off = offs[i % offs.size()]
		ped.jacket = Color.from_hsv(fposmod(hue + _rng.randf_range(-0.03, 0.03), 1.0), 0.5,
			_rng.randf_range(0.55, 0.9))
		ped.apply_colors()
		_place(ped)


func _place(ped) -> void:
	var pos: Vector3 = ped.corner_pos(ped.corner)
	var ground_fn: Callable = city_data["ground"]
	var gh := float(ground_fn.call(pos.x, pos.z))
	ped.position = pos + Vector3(0.0, gh + 0.95, 0.0)
	ped.velocity = Vector3.ZERO
	ped.state = 0
	ped.down_timer = 0.0
	ped.flee_timer = 0.0
	ped.visible = true
	if ped.has_node("Model"):
		ped.get_node("Model").rotation = Vector3.ZERO


## Слот MultiMesh-массовки: торс (цвет — одежда) и голова (цвет — кожа).
## Пишем прямо в буфер (12 float базиса+позиции, 4 float цвета) —
## set_instance_transform после создания здесь ломает отрисовку.
func _write_far(i: int, ped) -> void:
	var b := Basis(Vector3.UP, ped._face)
	var off := 1.12
	var lying: bool = ped.state == 2
	if lying:
		b = b.rotated(b.x, -1.45)
		off = 0.35
	var p: Vector3 = ped.position
	var o := i * 16
	_body_buf[o] = b.x.x
	_body_buf[o + 1] = b.y.x
	_body_buf[o + 2] = b.z.x
	_body_buf[o + 3] = p.x
	_body_buf[o + 4] = b.x.y
	_body_buf[o + 5] = b.y.y
	_body_buf[o + 6] = b.z.y
	_body_buf[o + 7] = p.y + off
	_body_buf[o + 8] = b.x.z
	_body_buf[o + 9] = b.y.z
	_body_buf[o + 10] = b.z.z
	_body_buf[o + 11] = p.z
	_body_buf[o + 12] = ped.jacket.r
	_body_buf[o + 13] = ped.jacket.g
	_body_buf[o + 14] = ped.jacket.b
	_body_buf[o + 15] = 1.0
	if lying:
		_park_slot(_head_buf, i)
		return
	_head_buf[o] = b.x.x
	_head_buf[o + 1] = b.y.x
	_head_buf[o + 2] = b.z.x
	_head_buf[o + 3] = p.x
	_head_buf[o + 4] = b.x.y
	_head_buf[o + 5] = b.y.y
	_head_buf[o + 6] = b.z.y
	_head_buf[o + 7] = p.y + 1.6
	_head_buf[o + 8] = b.x.z
	_head_buf[o + 9] = b.y.z
	_head_buf[o + 10] = b.z.z
	_head_buf[o + 11] = p.z
	_head_buf[o + 12] = ped.skin_col.r
	_head_buf[o + 13] = ped.skin_col.g
	_head_buf[o + 14] = ped.skin_col.b
	_head_buf[o + 15] = 1.0


## Скрытый слот: под землёй.
func _park_slot(buf: PackedFloat32Array, i: int) -> void:
	var o := i * 16
	buf[o] = 1.0
	buf[o + 1] = 0.0
	buf[o + 2] = 0.0
	buf[o + 3] = 0.0
	buf[o + 4] = 0.0
	buf[o + 5] = 1.0
	buf[o + 6] = 0.0
	buf[o + 7] = -500.0
	buf[o + 8] = 0.0
	buf[o + 9] = 0.0
	buf[o + 10] = 1.0
	buf[o + 11] = 0.0
	buf[o + 12] = 1.0
	buf[o + 13] = 1.0
	buf[o + 14] = 1.0
	buf[o + 15] = 1.0


## Квартал в 35–105 м от игрока: не мелькают перед носом и не пропадают
## на краю тумана.
func _pick_block(ppos: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var best_d := -1.0
	for attempt in 10:
		var kx := clampi(int(floor((ppos.x + _EXTENT) / _P)) + _rng.randi_range(-2, 2), 0, _N - 1)
		var kz := clampi(int(floor((ppos.z + _EXTENT) / _P)) + _rng.randi_range(-2, 2), 0, _N - 1)
		var c := Vector3((float(kx) - (_N - 1) * 0.5) * _P, 0.0, (float(kz) - (_N - 1) * 0.5) * _P)
		var d := c.distance_to(Vector3(ppos.x, 0.0, ppos.z))
		if d > 35.0 and d < 105.0:
			return c
		if d > best_d:
			best_d = d
			best = c
	return best


## Два MultiMesh на всю толпу: торс-капсула и голова-сфера.
## Инстансы обновляются через mm.buffer (bulk-путь): set_instance_transform
## после создания в этом билде Godot ломает отрисовку мультимеши.
func _build_crowd() -> void:
	for pair in [["body", 0.19, 0.66], ["head", 0.14, 0.28]]:
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Crowd" + pair[0]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		if pair[0] == "body":
			var cap := CapsuleMesh.new()
			cap.radius = pair[1]
			cap.height = pair[2]
			cap.radial_segments = 8
			cap.rings = 4
			mm.mesh = cap
		else:
			var sph := SphereMesh.new()
			sph.radius = pair[1]
			sph.height = pair[2]
			sph.radial_segments = 8
			sph.rings = 3
			mm.mesh = sph
		mm.instance_count = MAX_PEDS
		if pair[0] == "body":
			_body_buf.resize(MAX_PEDS * 16)
			for i in MAX_PEDS:
				_park_slot(_body_buf, i)
			mm.buffer = _body_buf
		else:
			_head_buf.resize(MAX_PEDS * 16)
			for i in MAX_PEDS:
				_park_slot(_head_buf, i)
			mm.buffer = _head_buf
		mmi.multimesh = mm
		# AABB Godot не пересчитывает при переносе инстансов — задаём вручную
		mmi.custom_aabb = AABB(Vector3(-340.0, -30.0, -340.0), Vector3(680.0, 80.0, 680.0))
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true   # цвет инстанса = одежда/кожа
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
		if pair[0] == "body":
			_mm_body = mmi
		else:
			_mm_head = mmi
