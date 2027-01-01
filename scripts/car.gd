extends CharacterBody3D
## Аркадная машина: W — газ, S — тормоз/задний ход, A/D — руль,
## Space — ручник (дрифт). Стены — move_and_slide (CharacterBody3D),
## вертикаль — аналитическая по высоте города: бордюры машина
## «заползает» плавно, без лишней физики. Модель — из примитивов;
## body_kind: 0 — седан, 1 — фургон, 2 — компакт.
## far_mode (дальние боты): без коллизий и анимации — позиция
## интегрируется напрямую, а вместо модели машину рисует общий
## MultiMesh в traffic.gd. Шаг физики тот же: AI-шаг + «холостой»
## шаг из _physics_process, как у ближних машин.

const ACC := 11.0            # разгон, м/с²
const BRAKE := 18.0
const MAX_F := 26.0          # ~94 км/ч
const MAX_R := 8.0
const DRAG := 3.2            # выбег
const TURN := 1.35           # рад/с руля
const GRIP := 7.0            # сцепление (как быстро скорость выравнивается по курсу)
const GRIP_DRIFT := 1.8      # сцепление с ручником — отсюда дрифт
const WHEEL_R := 0.32

# слои физики — синхронно с city.gd
const L_WORLD := 1
const L_CAR := 4

var city_data := {}
var driven := false
var paint_color := Color(0.25, 0.6, 0.9)
var body_kind := 0        # 0 седан · 1 фургон · 2 компакт
var heading := 0.0        # куда смотрит корпус
var speed := 0.0          # вдоль курса (со знаком)
var steer := 0.0

# --- боты и полиция (заполняет scripts/traffic.gd) ---
var bot := false
var police := false
var bdir := 0             # направление: 0=-Z, 1=+X, 2=+Z, 3=-X
var bi := 0               # индексы следующего перекрёстка (k*46)
var bj := 0
var bplan := -1            # выбранное направление на перекрёстке
var bstage := 0
var bwp := Vector3.ZERO    # текущая путевая точка
var bcap := 11.0          # предел скорости бота
var cop_leave := false
var leave_t := 0.0
var far_mode := false      # дальний LOD (только боты)
var ai_active := true      # бот включён по плотности
var jam_t := 0.0           # сколько стоим в заторе
var creep := 0.0           # сколько ещё «протискиваемся» сквозь затор

# программные входы для автотеста (--selftest)
var use_override := false
var o_throttle := 0.0
var o_steer := 0.0
var o_hand := false

var _ground: Callable
var _model: Node3D
var _front_pivots: Array = []
var _wheels: Array = []
var _tail_mat: StandardMaterial3D
var _head_nodes: Array = []
var _pool: MeshInstance3D
var _pol_blue: StandardMaterial3D
var _pol_red: StandardMaterial3D
var _flash_t := 0.0
var _spin := 0.0


func _ready() -> void:
	add_to_group("cars")
	collision_layer = L_CAR
	collision_mask = L_WORLD | L_CAR
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(1.7, 0.9, 4.1)
	cs.shape = sh
	# низ бокса (0.3) выше бордюра (0.18) — тротуары машина проходит «по верхам»
	cs.position = Vector3(0.0, 0.75, 0.0)
	add_child(cs)
	_build_model()
	_ground = city_data.get("ground", Callable())


func _physics_process(delta: float) -> void:
	if far_mode:
		# дальний бот: «холостой» кинематический шаг (как у ближних —
		# второй шаг после AI), но без move_and_slide
		drive_step(delta, 0.0, 0.0, false, true)
		return
	if not ai_active and not driven and not use_override:
		return
	var throttle := 0.0
	var st := 0.0
	var hand := false
	if use_override:
		throttle = o_throttle
		st = o_steer
		hand = o_hand
	elif driven:
		throttle = Input.get_axis("move_back", "move_forward")
		st = Input.get_axis("move_left", "move_right")
		hand = Input.is_action_pressed("jump")
	drive_step(delta, throttle, st, hand)


func drive_step(delta: float, throttle: float, st: float, hand: bool, far := false) -> void:
	steer += (clampf(st, -1.0, 1.0) - steer) * (1.0 - exp(-8.0 * delta))

	# разгон / тормоз / задний ход
	if throttle > 0.1:
		speed += ACC * delta * (1.0 if speed >= 0.0 else 2.2)
	elif throttle < -0.1:
		if speed > 0.5:
			speed -= BRAKE * delta
		else:
			speed -= ACC * 0.7 * delta
	else:
		speed -= signf(speed) * minf(absf(speed), DRAG * delta)
	if hand:
		speed -= signf(speed) * minf(absf(speed), 9.0 * delta)
	speed = clampf(speed, -MAX_R, MAX_F)

	# повороты: разворот на скорости, на заднем ходе — обратный знак
	var steer_eff := steer * clampf(absf(speed) / 9.0, 0.0, 1.0) * signf(speed)
	heading -= steer_eff * TURN * (1.6 if hand else 1.0) * delta

	# сцепление: скорость тянется к курсу; на ручнике тянется медленно = скольжение
	var fwd := Vector3(-sin(heading), 0.0, -cos(heading))
	var k := 1.0 - exp(-(GRIP_DRIFT if hand else GRIP) * delta)
	velocity.x += (fwd.x * speed - velocity.x) * k
	velocity.z += (fwd.z * speed - velocity.z) * k
	velocity.y = 0.0
	if far:
		position += velocity * delta
	else:
		move_and_slide()
		if is_on_wall():
			# скольжение вдоль стены уже спроецировано в velocity — берём из него
			speed = clampf(velocity.dot(fwd), -MAX_R, MAX_F)

	# бордюр: земля поднимается под машину
	var gh := 0.0
	if _ground.is_valid():
		gh = float(_ground.call(position.x, position.z))
	position.y = lerpf(position.y, gh, 1.0 - exp(-9.0 * delta))
	if not far:
		_visual(delta, throttle, hand)


## Дальний/ближний режим: модель прячет MultiMesh-импостер в traffic.gd.
func set_far(on: bool) -> void:
	if far_mode == on:
		return
	far_mode = on
	_model.visible = not on
	if not on:
		_model.rotation.y = heading


func lights_on(on: bool) -> void:
	for n in _head_nodes:
		n.visible = on
	_pool.visible = on


## «Тычок» от попадания/столкновения: импульс скорости.
func knock(impulse: Vector3) -> void:
	velocity += impulse
	var fwd := Vector3(-sin(heading), 0.0, -cos(heading))
	speed = clampf(velocity.dot(fwd), -MAX_R, MAX_F * 1.4)


func _visual(delta: float, throttle: float, hand: bool) -> void:
	_flash_t += delta
	_model.rotation.y = heading
	# крен в повороте и клевок при торможении
	var roll := steer * clampf(absf(speed) / MAX_F, 0.0, 1.0) * 0.07
	var pitch := 0.0
	if throttle < -0.1 and speed > 0.5:
		pitch = 0.02
	elif throttle > 0.1:
		pitch = -0.012
	var k := 1.0 - exp(-8.0 * delta)
	_model.rotation.z = lerpf(_model.rotation.z, roll, k)
	_model.rotation.x = lerpf(_model.rotation.x, pitch, k)
	# колёса: вращение и поворот передних
	_spin += (speed / WHEEL_R) * delta
	for w in _wheels:
		w.rotation.x = _spin
	for p in _front_pivots:
		p.rotation.y = -steer * 0.45
	# стоп-сигналы ярче при торможении и ручнике
	_tail_mat.emission_energy_multiplier = 2.6 if (throttle < -0.1 and speed > 0.5) or hand else 0.7
	# полицейская мигалка: синий/красный попеременно
	if police:
		var blue_on := fmod(_flash_t * 2.4, 1.0) < 0.5
		_pol_blue.emission_energy_multiplier = 7.0 if blue_on else 0.3
		_pol_red.emission_energy_multiplier = 0.3 if blue_on else 7.0


func _box(size: Vector3, mat: Material, at: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.material_override = mat
	m.position = at
	_model.add_child(m)
	return m


func _build_model() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)

	# материалы: металлик-краска, тонированное стекло,
	# тёмный пластик деталей, литые диски
	# (clearcoat не включаем: на UHD 630 фрагментная цена не оправдывает
	# себя — металлик и лак-roughness уже дают «автомобильный» вид)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = paint_color
	paint.metallic = 0.55
	paint.roughness = 0.28
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.05, 0.06)
	dark.metallic = 0.15
	dark.roughness = 0.65
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.04, 0.06)
	glass.metallic = 0.75
	glass.roughness = 0.12
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.03, 0.03, 0.035)
	rubber.roughness = 0.95
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.62, 0.64, 0.66)
	rim.metallic = 0.8
	rim.roughness = 0.35
	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(0.45, 0.04, 0.04)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1.0, 0.08, 0.05)
	_tail_mat.emission_energy_multiplier = 0.7
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.85, 0.88, 0.92)
	head_mat.emission_enabled = true
	head_mat.emission = Color(0.85, 0.92, 1.0)
	head_mat.emission_energy_multiplier = 5.0

	# геометрия по кузовам: 0 — седан, 1 — высокий фургон, 2 — компакт
	var len := 4.05
	var wid := 1.72
	var hgt := 0.5
	var body_y := 0.62
	var glass_size := Vector3(1.48, 0.34, 1.9)
	var glass_at := Vector3(0.0, 1.04, 0.2)
	var roof_size := Vector3(1.4, 0.07, 1.8)
	var roof_at := Vector3(0.0, 1.245, 0.2)
	var wheel_z := 1.35
	var mirror_at := Vector3(0.95, 1.0, -0.55)
	var grille_size := Vector3(0.95, 0.14, 0.06)
	var grille_y := 0.55
	match body_kind:
		1:
			len = 4.6
			wid = 1.78
			hgt = 0.95
			body_y = 0.85
			glass_size = Vector3(1.5, 0.42, 0.7)
			glass_at = Vector3(0.0, 1.14, -1.6)
			roof_size = Vector3(1.72, 0.06, 4.4)
			roof_at = Vector3(0.0, 1.355, 0.0)
			wheel_z = 1.6
			mirror_at = Vector3(0.97, 1.15, -1.0)
			grille_size = Vector3(0.8, 0.3, 0.06)
			grille_y = 0.6
		2:
			len = 3.25
			wid = 1.6
			glass_size = Vector3(1.4, 0.34, 1.5)
			glass_at = Vector3(0.0, 1.02, 0.35)
			roof_size = Vector3(1.32, 0.07, 1.4)
			roof_at = Vector3(0.0, 1.225, 0.35)
			wheel_z = 1.0
			mirror_at = Vector3(0.87, 0.98, -0.35)

	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	var fz := len * 0.5

	# корпус и крыша — один меш краски (минус draw call)
	_merged(paint, unit, [
		[Vector3(wid, hgt, len), Vector3(0.0, body_y, 0.0)],
		[roof_size, roof_at],
	])
	# стекло салона / лобовое
	_box(glass_size, glass, glass_at)
	# детали одним мешем: юбка-порог, бампера, решётка, зеркала, выхлоп
	_merged(dark, unit, [
		[Vector3(wid - 0.12, 0.22, len - 0.15), Vector3(0.0, 0.35, 0.0)],
		[Vector3(wid + 0.04, 0.24, 0.34), Vector3(0.0, 0.42, -(fz - 0.10))],
		[Vector3(wid + 0.04, 0.24, 0.34), Vector3(0.0, 0.42, fz - 0.10)],
		[grille_size, Vector3(0.0, grille_y, -(fz + 0.005))],
		[Vector3(0.26, 0.09, 0.1), Vector3(mirror_at.x, mirror_at.y, mirror_at.z)],
		[Vector3(0.26, 0.09, 0.1), Vector3(-mirror_at.x, mirror_at.y, mirror_at.z)],
		[Vector3(0.07, 0.07, 0.14), Vector3(0.42, 0.36, fz + 0.03)],
		[Vector3(0.07, 0.07, 0.14), Vector3(-0.42, 0.36, fz + 0.03)],
	]).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# свет «полосой»: спереди холодная DRL, сзади красная
	var head_bar := _box(Vector3(wid - 0.34, 0.06, 0.07), head_mat, Vector3(0.0, 0.74, -(fz + 0.02)))
	head_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head_nodes.push_back(head_bar)
	var tail_bar := _box(Vector3(wid - 0.34, 0.055, 0.07), _tail_mat, Vector3(0.0, 0.76, fz + 0.02))
	tail_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# литые диски одним мешем (диск круглый — вращение не видно)
	var disc := CylinderMesh.new()
	disc.top_radius = 0.19
	disc.bottom_radius = 0.19
	disc.height = 0.28
	disc.radial_segments = 10
	var rim_xfms: Array = []
	for x in [-0.84, 0.84]:
		for z in [-wheel_z, wheel_z]:
			rim_xfms.push_back(Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), Vector3(x, 0.34, z)))
	_merged_xfms(rim, disc, rim_xfms).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# колёса: пивот (передние поворачиваются) + узел вращения + меш
	for x in [-0.84, 0.84]:
		for z in [-wheel_z, wheel_z]:
			var pivot := Node3D.new()
			pivot.position = Vector3(x, 0.34, z)
			_model.add_child(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			var w := MeshInstance3D.new()
			var wm := CylinderMesh.new()
			wm.top_radius = WHEEL_R
			wm.bottom_radius = WHEEL_R
			wm.height = 0.26
			wm.radial_segments = 12
			w.mesh = wm
			w.material_override = rubber
			w.rotation.z = PI * 0.5
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			spin.add_child(w)
			_wheels.push_back(spin)
			if z < 0.0:
				_front_pivots.push_back(pivot)

	if police:
		# мигалка на крыше
		_pol_blue = StandardMaterial3D.new()
		_pol_blue.albedo_color = Color(0.1, 0.2, 0.7)
		_pol_blue.emission_enabled = true
		_pol_blue.emission = Color(0.25, 0.5, 1.0)
		_pol_blue.emission_energy_multiplier = 7.0
		_pol_red = StandardMaterial3D.new()
		_pol_red.albedo_color = Color(0.7, 0.1, 0.1)
		_pol_red.emission_enabled = true
		_pol_red.emission = Color(1.0, 0.15, 0.1)
		_pol_red.emission_energy_multiplier = 7.0
		var bar := _box(Vector3(0.28, 0.12, 0.4), _pol_blue, Vector3(-0.3, 1.36, -0.1))
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var bar2 := _box(Vector3(0.28, 0.12, 0.4), _pol_red, Vector3(0.3, 1.36, -0.1))
		bar2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# чёрные «двери» на белом кузове
		var door_mat := StandardMaterial3D.new()
		door_mat.albedo_color = Color(0.06, 0.07, 0.09)
		_box(Vector3(1.74, 0.28, 1.3), door_mat, Vector3(0.0, 0.55, 0.3)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# пятно света фар на асфальте (аддитивное, без источников света)
	var pool := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(5.6, 8.5)
	pool.mesh = pm
	var pmat := ShaderMaterial.new()
	pmat.shader = load("res://shaders/pool.gdshader")
	pool.material_override = pmat
	pool.position = Vector3(0.0, 0.07, -6.4)
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(pool)
	_pool = pool

	lights_on(false)


## Несколько боксов одним мешем — детали почти бесплатно по draw call'ам.
func _merged(mat: Material, base: Mesh, parts: Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.set_material(mat)
	for p in parts:
		st.append_from(base, 0, Transform3D(Basis.from_scale(p[0]), p[1]))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	_model.add_child(mi)
	return mi


func _merged_xfms(mat: Material, base: Mesh, xfms: Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.set_material(mat)
	for xf in xfms:
		st.append_from(base, 0, xf)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	_model.add_child(mi)
	return mi
