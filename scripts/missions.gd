extends RefCounted
## Простой цикл заданий: на карте появляется жёлтая метка-маяк.
## Виды:
##   0 — «доберись до метки» (пешком или на машине);
##   1 — «доставь машину» — приехать именно за рулём;
##   2 — «успей за время» — доехать/добежать до таймера.
## Награда — деньги (иногда + немного брони). Метка — светящийся
## столб и кольцо на земле: аддитивные шейдеры, ноль источников
## света и ноль дополнительной физики.

const ARRIVE := 5.5        # радиус зачёта, м
const COOLDOWN := 2.5      # пауза между заданиями, с

var root: Node3D
var city_data := {}
var rng := RandomNumberGenerator.new()

var target := Vector3.ZERO
var kind := 0
var active := false
var time_left := 0.0
var reward := 0

var reward_cb := Callable()   # (money, armor)
var msg_cb := Callable()      # (text)

var _cool := 0.0
var _dist := 0
var _in_car := false
var _hint_cd := 0.0
var _beacon: Node3D

var _P := 46.0
var _K := 7


func setup(root_node: Node3D, data: Dictionary, ppos: Vector3) -> void:
	root = root_node
	city_data = data
	rng.seed = 20270101
	_build_beacon()
	_next(ppos)


## Вызов из main._process: ppos — позиция игрока (пешком или в машине).
func update(delta: float, ppos: Vector3, in_car: bool) -> void:
	_in_car = in_car
	_hint_cd = maxf(0.0, _hint_cd - delta)
	if not active:
		_cool -= delta
		if _cool <= 0.0:
			_next(ppos)
		return
	_dist = int(Vector2(ppos.x - target.x, ppos.z - target.z).length())
	if kind == 2:
		time_left -= delta
		if time_left <= 0.0:
			active = false
			_cool = COOLDOWN
			_beacon.visible = false
			if msg_cb.is_valid():
				msg_cb.call("Не успел! Новая метка скоро.")
			return
	if _dist <= ARRIVE and (kind != 1 or in_car):
		_complete()
	elif kind == 1 and not in_car and _dist < 26.0 and _hint_cd <= 0.0:
		_hint_cd = 3.0
		if msg_cb.is_valid():
			msg_cb.call("Доставить нужно машину — сядь за руль")


## Строка для HUD (main кэширует и не перерисовывает лишний раз).
func hud_text() -> String:
	if not active:
		return ""
	match kind:
		1:
			return "Задание: доставь машину к метке · %d м" % _dist
		2:
			return "Задание: успей к метке · %d м · осталось %d с" % [_dist, int(ceil(time_left))]
		_:
			return "Задание: доберись до метки · %d м" % _dist


func _complete() -> void:
	active = false
	_cool = COOLDOWN
	_beacon.visible = false
	var armor_gain := 25 if rng.randf() < 0.3 else 0
	if reward_cb.is_valid():
		reward_cb.call(reward, armor_gain)


func _next(ppos: Vector3) -> void:
	var roll := rng.randf()
	kind = 0 if roll < 0.4 else (1 if roll < 0.75 else 2)
	target = _pick(ppos)
	var dist := int(Vector2(target.x - ppos.x, target.z - ppos.z).length())
	reward = 80 + int(dist * 0.6)
	time_left = dist / 10.5 + 12.0
	active = true
	_dist = dist
	_beacon.position = target
	_beacon.visible = true


## Случайная точка на дороге: перекрёсток или середина ребра квартала,
## в 60–280 м от игрока — и на карте радара, и недалеко пешком.
func _pick(ppos: Vector3) -> Vector3:
	for attempt in 24:
		var kx := rng.randi_range(-_K, _K)
		var kz := rng.randi_range(-_K, _K)
		var pos := Vector3(float(kx) * _P, 0.0, float(kz) * _P)
		if rng.randf() < 0.5:
			var half := _P * 0.5 * (1.0 if rng.randf() < 0.5 else -1.0)
			if rng.randf() < 0.5:
				pos.z += half
			else:
				pos.x += half
		var d := Vector2(pos.x - ppos.x, pos.z - ppos.z).length()
		if d < 60.0 or d > 280.0:
			continue
		return pos
	return Vector3(0.0, 0.0, 0.0)


func _build_beacon() -> void:
	_beacon = Node3D.new()
	_beacon.name = "MissionBeacon"
	root.add_child(_beacon)

	var pillar := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.55
	pm.bottom_radius = 1.1
	pm.height = 56.0
	pm.radial_segments = 16
	pillar.mesh = pm
	var pmat := ShaderMaterial.new()
	pmat.shader = load("res://shaders/beacon.gdshader")
	pillar.material_override = pmat
	pillar.position = Vector3(0.0, 28.0, 0.0)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.add_child(pillar)

	var ring := MeshInstance3D.new()
	var rm := PlaneMesh.new()
	rm.size = Vector2(9.0, 9.0)
	ring.mesh = rm
	var rmat := ShaderMaterial.new()
	rmat.shader = load("res://shaders/ring.gdshader")
	ring.material_override = rmat
	ring.position = Vector3(0.0, 0.07, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.add_child(ring)
