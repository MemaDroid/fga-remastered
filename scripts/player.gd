extends CharacterBody3D
## Персонаж от третьего лица: WASD относительно камеры, Shift — бег,
## Space — прыжок. Коллизии — физика Godot (город на слое 1, машины на 4).
## Модель собрана из примитивов; ноги-руки качаются при беге, корпус
## слегка наклоняется вперёд. Бордюры — «шаг» мини-подскоком.

const WALK := 4.4
const RUN := 8.5
const JUMP := 5.4
const GRAVITY := 16.0
const CAP_R := 0.35
const CAP_H := 1.75

# слои физики — синхронно с city.gd
const L_WORLD := 1
const L_CAR := 4

var city_data := {}
var cam_yaw := 0.0      # выставляет main каждый кадр (направление камеры)
var frozen := false
var hidden_in_car := false
var aiming := 0.0        # >0: рука с пистолетом поднята (таймер)

# --- внешний вид (выбор персонажа в главном меню) ---
var look_jacket := Color(0.98, 0.45, 0.1)
var look_pants := Color(0.1, 0.1, 0.13)
var look_skin := Color(0.85, 0.62, 0.5)
var look_cap := Color(0.08, 0.07, 0.09)
var _m_jacket: StandardMaterial3D
var _m_pants: StandardMaterial3D
var _m_skin: StandardMaterial3D
var _m_cap: StandardMaterial3D


## Перекрасить персонажа (после _ready материалы уже созданы).
func apply_look() -> void:
	if _m_jacket == null:
		return
	_m_jacket.albedo_color = look_jacket
	_m_jacket.emission = look_jacket * 0.22
	_m_pants.albedo_color = look_pants
	_m_skin.albedo_color = look_skin
	_m_cap.albedo_color = look_cap

var _ground: Callable
var _model: Node3D
var _face := 0.0
var _phase := 0.0
var _leg_l: Node3D
var _leg_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _muzzle: Marker3D


func get_muzzle() -> Vector3:
	return _muzzle.global_position


func _ready() -> void:
	collision_layer = 2
	collision_mask = L_WORLD | L_CAR
	var cs := CollisionShape3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = CAP_R
	sh.height = CAP_H
	cs.shape = sh
	add_child(cs)
	_ground = city_data.get("ground", Callable())
	_build_model()


func _physics_process(delta: float) -> void:
	if frozen or hidden_in_car:
		return
	var gh := 0.0
	if _ground.is_valid():
		gh = float(_ground.call(position.x, position.z))
	var feet := position.y - CAP_H * 0.5

	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	# движение относительно камеры
	var fwd := Input.get_axis("move_back", "move_forward")
	var side := Input.get_axis("move_left", "move_right")
	var dir := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw)) * fwd
	dir += Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw)) * side
	if dir.length_squared() > 1.0:
		dir = dir.normalized()
	var speed := RUN if Input.is_action_pressed("sprint") else WALK
	var k := 1.0 - exp(-12.0 * delta)
	velocity.x += (dir.x * speed - velocity.x) * k
	velocity.z += (dir.z * speed - velocity.z) * k

	if is_on_floor() and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP

	# бордюр: упёрлись в стену, а земля чуть выше — маленький подскок
	if is_on_wall() and is_on_floor() and gh > feet + 0.02 and gh - feet < 0.45:
		velocity.y = 3.2

	move_and_slide()
	_update_model(delta)


func _update_model(delta: float) -> void:
	var v := Vector2(velocity.x, velocity.z)
	var moving := v.length() > 0.4
	if moving:
		_face = lerp_angle(_face, atan2(-v.x, -v.y), 1.0 - exp(-12.0 * delta))
	_model.rotation.y = _face
	_phase += delta * (2.0 + v.length() * 1.7)
	var swing := sin(_phase) * clampf(v.length() / RUN, 0.0, 1.0) * 0.6
	if not moving:
		swing *= 0.15
	_leg_l.rotation.x = swing
	_leg_r.rotation.x = -swing
	_arm_l.rotation.x = -swing * 0.85
	_arm_r.rotation.x = swing * 0.85
	# с пистолетом: правая рука вперёд, стоим лицом к камере
	if aiming > 0.0:
		aiming -= delta
		_arm_r.rotation.x = -1.35
		if not moving:
			_face = lerp_angle(_face, cam_yaw, 1.0 - exp(-14.0 * delta))
	# наклон корпуса вперёд на скорости
	var lean := clampf(v.length() / RUN, 0.0, 1.0) * 0.09
	_model.rotation.x = lerpf(_model.rotation.x, lean, 1.0 - exp(-8.0 * delta))


func _build_model() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)

	_m_jacket = StandardMaterial3D.new()
	_m_jacket.albedo_color = look_jacket
	_m_jacket.emission_enabled = true
	_m_jacket.emission = look_jacket * 0.22
	_m_jacket.roughness = 0.8
	_m_pants = StandardMaterial3D.new()
	_m_pants.albedo_color = look_pants
	_m_pants.roughness = 0.9
	_m_skin = StandardMaterial3D.new()
	_m_skin.albedo_color = look_skin
	_m_cap = StandardMaterial3D.new()
	_m_cap.albedo_color = look_cap

	# торс и голова
	var torso := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.21
	tm.height = 0.72
	torso.mesh = tm
	torso.material_override = _m_jacket
	torso.position = Vector3(0.0, 1.18, 0.0)
	_model.add_child(torso)

	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.155
	hm.height = 0.31
	head.mesh = hm
	head.material_override = _m_skin
	head.position = Vector3(0.0, 1.68, 0.0)
	_model.add_child(head)

	var cap := MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 0.165
	cm.height = 0.2
	cap.mesh = cm
	cap.material_override = _m_cap
	cap.position = Vector3(0.0, 1.73, 0.01)
	_model.add_child(cap)

	# конечности: пивот в суставе, меш вниз
	_leg_l = _limb(_m_pants, Vector3(0.11, 0.85, 0.15), Vector3(-0.105, 0.85, 0.0))
	_leg_r = _limb(_m_pants, Vector3(0.11, 0.85, 0.15), Vector3(0.105, 0.85, 0.0))
	_arm_l = _limb(_m_jacket, Vector3(0.1, 0.62, 0.12), Vector3(-0.3, 1.45, 0.0))
	_arm_r = _limb(_m_jacket, Vector3(0.1, 0.62, 0.12), Vector3(0.3, 1.45, 0.0))

	# пистолет в правой руке
	var gun := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.06, 0.1, 0.3)
	gun.mesh = gm
	var gun_mat := StandardMaterial3D.new()
	gun_mat.albedo_color = Color(0.07, 0.07, 0.08)
	gun_mat.roughness = 0.5
	gun_mat.metallic = 0.4
	gun.material_override = gun_mat
	gun.position = Vector3(0.0, -0.58, -0.12)
	_arm_r.add_child(gun)
	_muzzle = Marker3D.new()
	_muzzle.position = Vector3(0.0, -0.58, -0.33)
	_arm_r.add_child(_muzzle)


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
	pivot.add_child(m)
	return pivot
