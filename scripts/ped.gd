extends CharacterBody3D
## Пешеход-NPC: ходит по периметру тротуара своего квартала (одиночки и
## небольшие группы задаёт peds.gd), пугается выстрелов и несущихся машин,
## от попадания/наезда падает. Лёгкий: без теней, коллизии только с миром,
## слой 8. Дальняя (simplified) версия — для массовки: без move_and_slide
## и анимации конечностей; торс и голову такой фигуры рисует общий
## MultiMesh из peds.gd (2 draw call на всю толпу).

const WALK_SPEED := 1.7
const FLEE_SPEED := 4.6
const GRAVITY := 16.0
const CAP_R := 0.3
const CAP_H := 1.7
const RING := 14.4

enum { WALKING, FLEEING, DOWN, GONE }

var city_data := {}
var center := Vector3.ZERO
var corner := 0
var dir_sign := 1.0
var state := WALKING
var jacket := Color(0.7, 0.5, 0.3)
var pants_col := Color(0.1, 0.1, 0.13)
var skin_col := Color(0.82, 0.6, 0.48)
var flee_from := Vector3.ZERO
var flee_timer := 0.0
var down_timer := 0.0

# --- массовка: заполняет peds.gd ---
var deactivated := false
var simplified := false
var speed_scale := 1.0      # группы идут в одном темпе
var walk_off := Vector2.ZERO  # офсет от угла — чтобы группа шла «рядом»

var _ground: Callable
var _model: Node3D
var _face := 0.0
var _phase := 0.0
var _leg_l: Node3D
var _leg_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _coat_mat: StandardMaterial3D
var _pants_mat: StandardMaterial3D
var _skin_mat: StandardMaterial3D


func configure(data: Dictionary, block_center: Vector3, rng: RandomNumberGenerator) -> void:
	city_data = data
	center = block_center
	corner = rng.randi() % 4
	dir_sign = -1.0 if rng.randf() < 0.5 else 1.0
	jacket = Color.from_hsv(rng.randf(), 0.5, rng.randf_range(0.55, 0.9))
	pants_col = Color.from_hsv(rng.randf(), rng.randf_range(0.1, 0.35), rng.randf_range(0.15, 0.3))
	skin_col = Color(1.0, 0.88, 0.74).lerp(Color(0.55, 0.38, 0.26), rng.randf_range(0.05, 0.6))
	_ground = data.get("ground", Callable())
	apply_colors()


## Перекрасить материалы (после первого _ready они уже есть — переиспользование
## пула меняет одежду без пересоздания узлов).
func apply_colors() -> void:
	if _coat_mat:
		_coat_mat.albedo_color = jacket
		_pants_mat.albedo_color = pants_col
		_skin_mat.albedo_color = skin_col


func corner_pos(i: int) -> Vector3:
	var sx := -1.0 if i == 0 or i == 3 else 1.0
	var sz := -1.0 if i <= 1 else 1.0
	return center + Vector3(sx * RING + walk_off.x, 0.0, sz * RING + walk_off.y)


func panic(threat: Vector3) -> void:
	if state == WALKING or state == FLEEING:
		state = FLEEING
		flee_timer = 2.8
		flee_from = threat


func hit_by(impulse: Vector3) -> void:
	if state == DOWN or state == GONE:
		return
	state = DOWN
	down_timer = 0.0
	velocity = impulse


## Ближний/дальний режим: дальнего рисует MultiMesh-массовка,
## модель прячем (и наоборот).
func set_detail(on: bool) -> void:
	simplified = not on
	_model.visible = on
	if on and state == DOWN:
		_model.rotation.x = -1.45


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	add_to_group("peds")
	var cs := CollisionShape3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = CAP_R
	sh.height = CAP_H
	cs.shape = sh
	add_child(cs)
	_build_model()


func _physics_process(delta: float) -> void:
	if deactivated or state == GONE:
		return
	if simplified:
		_step_simple(delta)
		return
	var gh := 0.0
	if _ground.is_valid():
		gh = float(_ground.call(position.x, position.z))
	var feet := position.y - CAP_H * 0.5

	if state == DOWN:
		velocity.y -= GRAVITY * delta
		var damp := 1.0 - clampf(6.0 * delta, 0.0, 1.0)
		velocity.x *= damp
		velocity.z *= damp
		move_and_slide()
		_model.rotation.x -= 7.0 * delta
		if is_on_floor() and velocity.length() < 1.5:
			_model.rotation.x = -1.45
			down_timer += delta
			if down_timer > 5.0:
				state = GONE
		return

	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	var target := Vector3.ZERO
	var speed := WALK_SPEED * speed_scale
	if state == FLEEING:
		flee_timer -= delta
		var away := position - flee_from
		away.y = 0.0
		if away.length() < 0.01:
			away = Vector3(1.0, 0.0, 0.0)
		target = position + away.normalized() * 10.0
		speed = FLEE_SPEED
		if flee_timer <= 0.0:
			state = WALKING
	else:
		target = corner_pos(corner)
		if position.distance_to(target) < 1.2:
			corner = wrapi(corner + int(dir_sign), 0, 4)
			target = corner_pos(corner)

	var dir := target - position
	dir.y = 0.0
	if dir.length() > 0.01:
		dir = dir.normalized()
	var k := 1.0 - exp(-10.0 * delta)
	velocity.x += (dir.x * speed - velocity.x) * k
	velocity.z += (dir.z * speed - velocity.z) * k

	# бордюр — мини-подскок
	if is_on_wall() and is_on_floor() and gh > feet + 0.02 and gh - feet < 0.45:
		velocity.y = 3.0

	move_and_slide()
	_animate(delta)


## Дальняя версия: та же «походка по углам», но без физики и анимации —
## позиция интегрируется напрямую, поворот нужен MultiMesh-массовке.
func _step_simple(delta: float) -> void:
	var gh := 0.0
	if _ground.is_valid():
		gh = float(_ground.call(position.x, position.z))

	if state == DOWN:
		var damp := 1.0 - clampf(4.0 * delta, 0.0, 1.0)
		velocity.x *= damp
		velocity.z *= damp
		position += Vector3(velocity.x, 0.0, velocity.z) * delta
		position.y = lerpf(position.y, gh + CAP_H * 0.5, 1.0 - exp(-6.0 * delta))
		down_timer += delta
		if down_timer > 5.0:
			state = GONE
		return

	var target := Vector3.ZERO
	var speed := WALK_SPEED * speed_scale
	if state == FLEEING:
		flee_timer -= delta
		var away := position - flee_from
		away.y = 0.0
		if away.length() < 0.01:
			away = Vector3(1.0, 0.0, 0.0)
		target = position + away.normalized() * 10.0
		speed = FLEE_SPEED
		if flee_timer <= 0.0:
			state = WALKING
	else:
		target = corner_pos(corner)
		if position.distance_to(target) < 1.2:
			corner = wrapi(corner + int(dir_sign), 0, 4)
			target = corner_pos(corner)

	var dir := target - position
	dir.y = 0.0
	if dir.length() > 0.01:
		dir = dir.normalized()
		position += dir * speed * delta
		_face = lerp_angle(_face, atan2(-dir.x, -dir.y), 1.0 - exp(-10.0 * delta))
	position.y = gh + CAP_H * 0.5


func _animate(delta: float) -> void:
	var v := Vector2(velocity.x, velocity.z)
	if v.length() > 0.3:
		_face = lerp_angle(_face, atan2(-v.x, -v.y), 1.0 - exp(-10.0 * delta))
	_model.rotation.y = _face
	_phase += delta * (2.0 + v.length() * 2.2)
	var swing := sin(_phase) * clampf(v.length() / 3.0, 0.0, 1.0) * 0.55
	if v.length() < 0.3:
		swing *= 0.12
	_leg_l.rotation.x = swing
	_leg_r.rotation.x = -swing
	_arm_l.rotation.x = -swing * 0.8
	if state == FLEEING:
		# руки вверх
		_arm_l.rotation.x = -2.6
		_arm_r.rotation.x = -2.6
	else:
		_arm_r.rotation.x = swing * 0.8


func _part(res: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = res
	m.material_override = mat
	m.position = at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(m)
	return m


func _build_model() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)

	_coat_mat = StandardMaterial3D.new()
	_coat_mat.albedo_color = jacket
	_coat_mat.roughness = 0.85
	_pants_mat = StandardMaterial3D.new()
	_pants_mat.albedo_color = pants_col
	_skin_mat = StandardMaterial3D.new()
	_skin_mat.albedo_color = skin_col
	var hair := StandardMaterial3D.new()
	hair.albedo_color = Color.from_hsv(0.08, 0.35, 0.14)

	var torso_res := CapsuleMesh.new()
	torso_res.radius = 0.19
	torso_res.height = 0.66
	_part(torso_res, _coat_mat, Vector3(0.0, 1.12, 0.0))

	var head_res := SphereMesh.new()
	head_res.radius = 0.14
	head_res.height = 0.28
	_part(head_res, _skin_mat, Vector3(0.0, 1.6, 0.0))

	var hair_res := SphereMesh.new()
	hair_res.radius = 0.15
	hair_res.height = 0.18
	_part(hair_res, hair, Vector3(0.0, 1.66, 0.0))

	_leg_l = _limb(_pants_mat, Vector3(0.1, 0.8, 0.14), Vector3(-0.095, 0.82, 0.0))
	_leg_r = _limb(_pants_mat, Vector3(0.1, 0.8, 0.14), Vector3(0.095, 0.82, 0.0))
	_arm_l = _limb(_coat_mat, Vector3(0.09, 0.58, 0.11), Vector3(-0.27, 1.38, 0.0))
	_arm_r = _limb(_coat_mat, Vector3(0.09, 0.58, 0.11), Vector3(0.27, 1.38, 0.0))


func _limb(mat: Material, size: Vector3, at: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	_model.add_child(pivot)
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.material_override = mat
	m.position = Vector3(0.0, -size.y * 0.5, 0.0)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(m)
	return pivot
