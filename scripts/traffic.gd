extends RefCounted
## Трафик города: машины-боты ездят по правым полосам сетки дорог,
## выбирают направление на перекрёстках, уступают тому, кто уже
## внутри перекрёстка, тормозят перед препятствиями рейкастом.
## Плотность: Низкая/Средняя/Высокая = 8/18/30 активных ботов из пула
## в 30 машин (переиспользование, никакого instantiate/queue_free).
## Полиция (1–2 машины) появляется по уровню розыска и пытается
## догнать и заблокировать игрока. Езда — через аркадный drive_step()
## из car.gd, коллизии между машинами — мягкое расталкивание.
##
## Оптимизация под встроенную графику: дальние боты (> 60 м) ездят
## кинематически без коллизий и рейкастов, а вместо ~13 мешей модели
## их рисует один общий MultiMesh-импостер (1 draw call на всех).

const DIRS := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]  # -Z, +X, +Z, -X
const LANE_OFF := [Vector2(3, 0), Vector2(0, 3), Vector2(-3, 0), Vector2(0, -3)]
const MAX_BOTS := 30
const BOT_CAP := 11.0
const MIN_CAR_D := 3.6
const K_MIN := -7
const K_MAX := 7
const DETAIL_DIST := 60.0      # дальше — кинематика и импостер
const DENS := [8, 18, 30]

const CarG := preload("res://scripts/car.gd")

var root: Node3D
var city_data := {}
var player_cars: Array = []      # машины игрока (включая активную)
var player: CharacterBody3D
var bots: Array = []
var cops: Array = []
var wanted_cb: Callable          #(main, n) — игрок совершил наезд
var spark_cb: Callable            #(main, pos) — машины столкнулись
var lights_state := true          # фары ботов включены (закат/ночь)

var bot_target := MAX_BOTS       # сколько ботов активны (плотность)
var _ppos := Vector3.ZERO
var _P := 46.0
var _mm_cars: MultiMeshInstance3D
var _car_buf := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()

# снапшоты позиций за кадр: доступ к .position через Variant дорог,
# а парные циклы (расталкивание, наезды, «кто впереди») — на чистых float
var _bx := PackedFloat32Array()
var _bz := PackedFloat32Array()
var _bh := PackedFloat32Array()
var _sx := PackedFloat32Array()
var _sz := PackedFloat32Array()
var _sr: Array = []
var _px := PackedFloat32Array()
var _pz := PackedFloat32Array()
var _pr: Array = []


func setup(root_node: Node3D, data: Dictionary, player_node: CharacterBody3D, p_cars: Array) -> void:
	root = root_node
	city_data = data
	player = player_node
	player_cars = p_cars
	_ppos = player_node.position
	_rng.seed = 424242
	_build_impostor()
	_bx.resize(MAX_BOTS)
	_bz.resize(MAX_BOTS)
	_bh.resize(MAX_BOTS)
	var colors := [Color(0.55, 0.55, 0.6), Color(0.2, 0.45, 0.25), Color(0.7, 0.65, 0.25),
		Color(0.3, 0.3, 0.5), Color(0.6, 0.3, 0.15), Color(0.25, 0.35, 0.5), Color(0.5, 0.5, 0.2),
		Color(0.65, 0.63, 0.58), Color(0.15, 0.2, 0.28), Color(0.42, 0.28, 0.5)]
	var kinds := [0, 0, 0, 1, 2]
	for i in MAX_BOTS:
		var bot := CarG.new()
		bot.city_data = data
		bot.bot = true
		bot.paint_color = colors[i % colors.size()]
		bot.body_kind = kinds[i % kinds.size()]
		root.add_child(bot)
		bots.push_back(bot)
	for bot in bots:
		_respawn_bot(bot, player_node.position)
	for bot in bots:
		bot.lights_on(lights_state)


## Клавиша P в main.gd: Низкая/Средняя/Высокая плотность.
func set_density(level: int) -> void:
	var want: int = DENS[clampi(level, 0, 2)]
	if want == bot_target:
		return
	var ppos := player.position if is_instance_valid(player) else _ppos
	if want > bot_target:
		for i in range(bot_target, want):
			var bot = bots[i]
			bot.visible = true
			bot.ai_active = true
			_respawn_bot(bot, ppos)
	else:
		# выключаем самых дальних, активные остаются в голове пула
		var arr: Array = bots.slice(0, bot_target)
		arr.sort_custom(func(a, b): return a.position.distance_squared_to(ppos) < b.position.distance_squared_to(ppos))
		var drop: Array = arr.slice(want, arr.size())
		for bot in drop:
			bot.visible = false
			bot.ai_active = false
			bot.set_far(false)
			bot.position = Vector3(0.0, -200.0, 0.0)
			bot.velocity = Vector3.ZERO
			bot.speed = 0.0
		var kept: Array = arr.slice(0, want)
		kept.append_array(drop)
		kept.append_array(bots.slice(bot_target, bots.size()))
		bots = kept
	bot_target = want


func active_bots() -> int:
	return bot_target


## Вызов из main._physics_process. ppos — позиция игрока (в машине или пешком).
func update(delta: float, ppos: Vector3, drive_mode: bool, peds_mgr) -> void:
	_ppos = ppos
	var far_d2 := DETAIL_DIST * DETAIL_DIST
	var far := 0
	for i in bot_target:
		var bot = bots[i]
		if ppos.distance_to(bot.position) > 175.0:
			_respawn_bot(bot, ppos)
		var bp: Vector3 = bot.position
		_bx[i] = bp.x
		_bz[i] = bp.z
		_bh[i] = bot.heading
		var is_far := ppos.distance_squared_to(bp) > far_d2
		bot.set_far(is_far)
		_bot_ai(bot, delta, is_far, i)
		if is_far:
			# импостер: бокс с цветом кузова вместо ~13 мешей модели.
			# Важно: инстансы обновляются ТОЛЬКО через mm.buffer —
			# set_instance_transform после создания в этом билде Godot
			# ломает отрисовку мультимеши.
			var b := Basis(Vector3.UP, bot.heading)
			var o := far * 16
			_car_buf[o] = b.x.x
			_car_buf[o + 1] = b.y.x
			_car_buf[o + 2] = b.z.x
			_car_buf[o + 3] = bp.x
			_car_buf[o + 4] = b.x.y
			_car_buf[o + 5] = b.y.y
			_car_buf[o + 6] = b.z.y
			_car_buf[o + 7] = bp.y + 0.7
			_car_buf[o + 8] = b.x.z
			_car_buf[o + 9] = b.y.z
			_car_buf[o + 10] = b.z.z
			_car_buf[o + 11] = bp.z
			_car_buf[o + 12] = bot.paint_color.r
			_car_buf[o + 13] = bot.paint_color.g
			_car_buf[o + 14] = bot.paint_color.b
			_car_buf[o + 15] = 1.0
			far += 1
	for i in range(far, MAX_BOTS):
		_park_slot(_car_buf, i)
	_mm_cars.multimesh.buffer = _car_buf
	for i in range(cops.size() - 1, -1, -1):
		var cop = cops[i]
		if cop.cop_leave:
			cop.leave_t += delta
		_cop_ai(cop, delta, ppos, drive_mode)
	_separate()
	_runover(peds_mgr)


## Видит ли полиция игрока (для сброса розыска).
func player_seen(ppos: Vector3) -> bool:
	var space := root.get_world_3d().direct_space_state
	for cop in cops:
		if cop.cop_leave:
			continue
		if cop.position.distance_to(ppos) < 34.0:
			var q := PhysicsRayQueryParameters3D.create(
				cop.position + Vector3(0, 1.0, 0), ppos + Vector3(0, 1.2, 0), 1)
			if space.intersect_ray(q).is_empty():
				return true
	return false


## Уровень розыска -> сколько полицейских машин держать.
func set_wanted(level: int, ppos: Vector3) -> void:
	var want := 0
	if level >= 4:
		want = 2
	elif level >= 1:
		want = 1
	if want == 0:
		for cop in cops:
			if not cop.cop_leave:
				cop.cop_leave = true
				cop.leave_t = 0.0
	else:
		for cop in cops:
			cop.cop_leave = false
		while cops.size() < want:
			_spawn_cop(ppos)
	for cop in cops:
		cop.bcap = 12.5 + level * 1.3


## Фары всего трафика (день — выключены, закат/ночь — включены).
func set_lights(on: bool) -> void:
	lights_state = on
	for i in bot_target:
		bots[i].lights_on(on)
	for cop in cops:
		cop.lights_on(on)


func _spawn_cop(ppos: Vector3) -> void:
	var cop := CarG.new()
	cop.city_data = city_data
	cop.police = true
	cop.bot = true
	cop.paint_color = Color(0.88, 0.9, 0.95)
	root.add_child(cop)
	cop.lights_on(lights_state)
	cops.push_back(cop)
	# поставить на дорогу в 60–90 м от игрока
	for attempt in 20:
		var vertical := _rng.randf() < 0.5
		var k := _rng.randi_range(K_MIN, K_MAX)
		var along := clampf(ppos.z if vertical else ppos.x, -300.0, 300.0) + _rng.randf_range(-90.0, 90.0)
		along = clampf(along, -300.0, 300.0)
		var d := 0
		var pos := Vector3.ZERO
		if vertical:
			d = 0 if along < ppos.z else 2
			pos = Vector3(float(k) * _P + LANE_OFF[d].x, 0.0, along)
		else:
			d = 3 if along < ppos.x else 1
			pos = Vector3(along, 0.0, float(k) * _P + LANE_OFF[d].y)
		var away := ppos.distance_to(pos)
		if away < 45.0 or away > 120.0:
			continue
		cop.position = pos
		cop.heading = atan2(-DIRS[d].x, -DIRS[d].y)
		cop.bdir = d
		cop.speed = 6.0
		break


# ------------------------------------------------------------------- боты
func _bot_ai(car, delta: float, far: bool, idx: int) -> void:
	var inter := Vector3(float(car.bi) * _P, 0.0, float(car.bj) * _P)
	var aim := Vector3.ZERO
	if car.bplan >= 0:
		aim = car.bwp
		if car.position.distance_to(aim) < 6.5:
			if car.bstage == 0:
				car.bstage = 1
				car.bwp = inter + Vector3(DIRS[car.bplan].x, 0.0, DIRS[car.bplan].y) * 23.0 \
					+ Vector3(LANE_OFF[car.bplan].x, 0.0, LANE_OFF[car.bplan].y)
			else:
				var d2: int = car.bplan
				car.bdir = d2
				car.bi += int(DIRS[d2].x)
				car.bj += int(DIRS[d2].y)
				car.bplan = -1
				car.bstage = 0
				aim = _lane_aim(car)
	else:
		if car.position.distance_to(inter) < 15.0:
			_decide(car)
			aim = car.bwp
		else:
			aim = _lane_aim(car)

	var to: Vector3 = aim - car.position
	var desired := atan2(-to.x, -to.z)
	var err: float = wrapf(desired - car.heading, -PI, PI)
	var st := clampf(-err * 2.2, -1.0, 1.0)
	var throttle := 1.0 if absf(car.speed) < car.bcap else 0.0
	if absf(err) > 0.6:
		throttle = minf(throttle, 0.4)

	if far:
		# дальний LOD: без рейкастов — просто не догоняем идущего впереди
		if _far_blocked(idx):
			throttle = 0.0
		car.drive_step(delta, throttle, st, false, true)
		return

	if car.creep > 0.0:
		car.creep -= delta
	else:
		# помеха впереди: игрок / машины / пешеходы — тормозим
		var fwd := Vector3(-sin(car.heading), 0.0, -cos(car.heading))
		var from: Vector3 = car.position + fwd * 2.8 + Vector3(0.0, 0.7, 0.0)
		var q := PhysicsRayQueryParameters3D.create(from, from + fwd * (6.0 + absf(car.speed) * 0.6), 2 | 4 | 8)
		q.exclude = [car.get_rid()]
		if not root.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			throttle = -1.0
		# на перекрёстке уступаем тому, кто уже внутри
		var to_inter: float = car.position.distance_to(inter)
		if throttle > 0.0 and to_inter > 6.0 and to_inter < 16.0 and _intersection_busy(inter):
			throttle = -1.0
	# анти-затор: долго стоим под тормозом — ползём сквозь или уезжаем
	if absf(car.speed) < 1.0 and throttle <= 0.0:
		car.jam_t += delta
	else:
		car.jam_t = 0.0
	if car.jam_t > 6.0:
		car.jam_t = 0.0
		if car.position.distance_to(_ppos) > 60.0:
			_respawn_bot(car, _ppos)
			return
		car.creep = 2.5
	if car.creep > 0.0:
		throttle = maxf(throttle, 0.35)
	car.drive_step(delta, throttle, st, false, false)


func _lane_aim(car) -> Vector3:
	var d: Vector2 = DIRS[car.bdir]
	if d.x == 0:
		return Vector3(float(car.bi) * _P + LANE_OFF[car.bdir].x, 0.0, car.position.z + d.y * 12.0)
	return Vector3(car.position.x + d.x * 12.0, 0.0, float(car.bj) * _P + LANE_OFF[car.bdir].y)


func _decide(car) -> void:
	# на перекрёстке (bi, bj): прямо 55%, направо 25%, налево 20%, не выезжая за город
	var options := [car.bdir, (car.bdir + 1) % 4, (car.bdir + 3) % 4]
	var weights := [0.55, 0.25, 0.2]
	var d2: int = car.bdir
	for attempt in 3:
		var roll := _rng.randf()
		var acc := 0.0
		var pick: int = options[2]
		for i in options.size():
			acc += weights[i]
			if roll <= acc:
				pick = options[i]
				break
		var ni: int = car.bi + int(DIRS[pick].x)
		var nj: int = car.bj + int(DIRS[pick].y)
		if ni >= K_MIN and ni <= K_MAX and nj >= K_MIN and nj <= K_MAX:
			d2 = pick
			break
	# не разворачиваемся: если выбор «назад» (единственный выход) — берём направо
	if (car.bi + int(DIRS[d2].x) == car.bi - int(DIRS[car.bdir].x)) and (car.bj + int(DIRS[d2].y) == car.bj - int(DIRS[car.bdir].y)):
		d2 = (car.bdir + 1) % 4
	var inter := Vector3(float(car.bi) * _P, 0.0, float(car.bj) * _P)
	car.bplan = d2
	car.bstage = 0
	car.bwp = inter + Vector3(DIRS[d2].x, 0.0, DIRS[d2].y) * 6.0 \
		+ Vector3(LANE_OFF[d2].x, 0.0, LANE_OFF[d2].y)


## Дальний бот: кто-то впереди в своей полосе в 12 м — сбрасываем газ
## (без рейкаста, чистая арифметика по снапшоту позиций).
func _far_blocked(idx: int) -> bool:
	var fx := -sin(_bh[idx])
	var fz := -cos(_bh[idx])
	var cx := _bx[idx]
	var cz := _bz[idx]
	for j in bot_target:
		if j == idx:
			continue
		var dx := _bx[j] - cx
		if absf(dx) > 12.0:
			continue
		var dz := _bz[j] - cz
		if absf(dz) > 12.0:
			continue
		var ahead := dx * fx + dz * fz
		if ahead < 0.5 or ahead > 12.0:
			continue
		if absf(dx * -fz + dz * fx) < 2.2:
			return true
	return false


## В зоне перекрёстка кто-то есть (бот или игрок) — подъезжающие уступают.
func _intersection_busy(inter: Vector3) -> bool:
	var ix := inter.x
	var iz := inter.z
	var lim := 7.0 * 7.0
	var dx := _ppos.x - ix
	var dz := _ppos.z - iz
	if dx * dx + dz * dz < lim:
		return true
	for j in bot_target:
		var jx := _bx[j] - ix
		var jz := _bz[j] - iz
		if jx * jx + jz * jz < lim:
			return true
	return false


func _respawn_bot(car, ppos: Vector3) -> void:
	for attempt in 16:
		var vertical := _rng.randf() < 0.5
		var k := _rng.randi_range(K_MIN, K_MAX)
		var d := 0
		var pos := Vector3.ZERO
		if vertical:
			d = 0 if _rng.randf() < 0.5 else 2
			var along := clampf(ppos.z + _rng.randf_range(-110.0, 110.0), -300.0, 300.0)
			pos = Vector3(float(k) * _P + LANE_OFF[d].x, 0.0, along)
		else:
			d = 1 if _rng.randf() < 0.5 else 3
			var along := clampf(ppos.x + _rng.randf_range(-110.0, 110.0), -300.0, 300.0)
			pos = Vector3(along, 0.0, float(k) * _P + LANE_OFF[d].y)
		var away := ppos.distance_to(pos)
		if away < 38.0 or away > 140.0:
			continue
		if not _spot_free(pos):
			continue
		_place_bot(car, pos, d, k)
		return
	# не нашли место — ставим где есть
	_place_bot(car, ppos + Vector3(60.0, 0.0, 0.0), 1, clampi(int(round((ppos.x + 60.0) / _P)), K_MIN, K_MAX))


func _place_bot(car, pos: Vector3, d: int, k: int) -> void:
	car.position = pos
	car.velocity = Vector3.ZERO
	car.speed = 0.0
	car.heading = atan2(-DIRS[d].x, -DIRS[d].y)
	car.bdir = d
	car.bplan = -1
	car.bstage = 0
	car.jam_t = 0.0
	car.creep = 0.0
	var dv: Vector2 = DIRS[d]
	if dv.x == 0:
		car.bi = k
		car.bj = clampi(int(floorf((pos.z - 2.0) / _P)) if dv.y < 0 else int(ceilf((pos.z + 2.0) / _P)), K_MIN, K_MAX)
	else:
		car.bj = k
		car.bi = clampi(int(floorf((pos.x - 2.0) / _P)) if dv.x < 0 else int(ceilf((pos.x + 2.0) / _P)), K_MIN, K_MAX)
	car.lights_on(lights_state)


func _spot_free(pos: Vector3) -> bool:
	for i in bot_target:
		if bots[i].position.distance_to(pos) < 9.0:
			return false
	for other in cops + player_cars:
		if other.position.distance_to(pos) < 9.0:
			return false
	return true


func reset_bot(car, pos: Vector3, d: int, k: int) -> void:
	_place_bot(car, pos, d, k)


# ------------------------------------------------------------------- полиция
func _cop_ai(cop, delta: float, ppos: Vector3, drive_mode: bool) -> void:
	var target := ppos
	if cop.cop_leave:
		var away: Vector3 = cop.position - ppos
		if away.length() < 0.01:
			away = Vector3(1.0, 0.0, 0.0)
		target = cop.position + away.normalized() * 80.0
		if cop.leave_t > 8.0 or cop.position.distance_to(ppos) > 130.0:
			cops.erase(cop)
			root.remove_child(cop)
			cop.queue_free()
			return
	var to: Vector3 = target - cop.position
	var dist := to.length()
	var desired := atan2(-to.x, -to.z)
	var err: float = wrapf(desired - cop.heading, -PI, PI)
	var st := clampf(-err * 2.4, -1.0, 1.0)
	var throttle := 1.0
	if not drive_mode and not cop.cop_leave:
		# игрок пешком: подъехать и встать рядом (блокировка)
		throttle = clampf((dist - 2.2) * 0.4, -1.0, 0.9)
	cop.drive_step(delta, throttle, st, false)


# ------------------------------------------------------------- расталкивание
func _separate() -> void:
	# снапшот позиций: пары считаются на float, запись назад — только при толчке
	var n := bot_target + cops.size() + player_cars.size()
	if _sx.size() < n:
		_sx.resize(n)
		_sz.resize(n)
		_sr.resize(n)
	var k := 0
	for i in bot_target:
		var p: Vector3 = bots[i].position
		_sr[k] = bots[i]
		_sx[k] = p.x
		_sz[k] = p.z
		k += 1
	for cop in cops:
		var p: Vector3 = cop.position
		_sr[k] = cop
		_sx[k] = p.x
		_sz[k] = p.z
		k += 1
	for car in player_cars:
		var p: Vector3 = car.position
		_sr[k] = car
		_sx[k] = p.x
		_sz[k] = p.z
		k += 1
	for i in n:
		var xi := _sx[i]
		var zi := _sz[i]
		var a = _sr[i]
		for j in range(i + 1, n):
			var dx := xi - _sx[j]
			var dz := zi - _sz[j]
			var dist := sqrt(dx * dx + dz * dz)
			if dist >= MIN_CAR_D or dist < 0.001:
				continue
			var push := (MIN_CAR_D - dist) * 0.5
			var nx := dx / dist
			var nz := dz / dist
			var b = _sr[j]
			# небольшой «тычок» и мягкое разведение
			a.position.x = xi + nx * push * 0.5
			a.position.z = zi + nz * push * 0.5
			b.position.x = _sx[j] - nx * push * 0.5
			b.position.z = _sz[j] - nz * push * 0.5
			a.velocity.x += nx * 1.5
			a.velocity.z += nz * 1.5
			b.velocity.x -= nx * 1.5
			b.velocity.z -= nz * 1.5
			xi = a.position.x
			zi = a.position.z
			_sx[i] = xi
			_sz[i] = zi
			_sx[j] = b.position.x
			_sz[j] = b.position.z
			if push > 0.35 and spark_cb.is_valid():
				spark_cb.call((a.position + b.position) * 0.5)


# ------------------------------------------------------------------- наезды
func _runover(peds_mgr) -> void:
	var alive: Array = peds_mgr.alive()
	if alive.is_empty():
		return
	var pn := alive.size()
	if _px.size() < pn:
		_px.resize(pn)
		_pz.resize(pn)
		_pr.resize(pn)
	for i in pn:
		var ped = alive[i]
		var p: Vector3 = ped.position
		_pr[i] = ped
		_px[i] = p.x
		_pz[i] = p.z
	var movers: Array = bots.slice(0, bot_target)
	movers.append_array(cops)
	movers.append_array(player_cars)
	for car in movers:
		var sp: float = absf(car.speed)
		if sp < 4.5:
			continue
		var fx: float = -sin(car.heading)
		var fz: float = -cos(car.heading)
		var cx: float = car.position.x
		var cz: float = car.position.z
		for i in pn:
			# быстрый отсев по осям — без distance_to на каждой паре
			var dx := _px[i] - cx
			if absf(dx) > 7.0:
				continue
			var dz := _pz[i] - cz
			if absf(dz) > 7.0:
				continue
			var d2 := dx * dx + dz * dz
			if d2 < 49.0 and sp > 6.0:
				_pr[i].panic(car.position)
			if d2 < 3.61:
				_pr[i].hit_by(Vector3(fx, 0.0, fz) * maxf(4.0, sp * 0.8) + Vector3(0, 3.5, 0))
				peds_mgr.panic(car.position, 14.0)
				if car.driven and wanted_cb.is_valid():
					wanted_cb.call(1)


## Один MultiMesh на все дальние машины: бокс с цветом кузова.
## Инстансы обновляются через mm.buffer (bulk-путь): set_instance_transform
## после создания в этом билде Godot ломает отрисовку мультимеши.
func _build_impostor() -> void:
	_mm_cars = MultiMeshInstance3D.new()
	_mm_cars.name = "FarCars"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3(1.72, 0.95, 4.05)
	mm.mesh = box
	mm.instance_count = MAX_BOTS
	_car_buf.resize(MAX_BOTS * 16)
	for i in MAX_BOTS:
		_park_slot(_car_buf, i)
	mm.buffer = _car_buf
	_mm_cars.multimesh = mm
	# AABB Godot не пересчитывает при переносе инстансов — задаём вручную
	_mm_cars.custom_aabb = AABB(Vector3(-340.0, -30.0, -340.0), Vector3(680.0, 80.0, 680.0))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true   # цвет инстанса = цвет кузова
	_mm_cars.material_override = mat
	_mm_cars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(_mm_cars)


## Скрытый слот: идентичная база, позиция глубоко под землёй.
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
