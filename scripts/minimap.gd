extends Control
## Миникарта-радар: сетка дорог вокруг игрока рисуется одним _draw
## на 2D-канвасе — без второго 3D-рендера, стоимость копеечная.
## Север сверху; белая стрелка — куда смотрит игрок; голубые точки —
## припаркованные машины, серые — трафик, полиция мигает синим/
## красным в такт мигалкам, жёлтая пульсирующая точка — метка
## задания (прижимается к краю, если она за пределами круга).

const P := 46.0          # шаг сетки дорог
const ROAD := 12.0       # ширина дороги
const VIEW := 130.0      # метров от центра до края карты
const REDRAW := 1.0 / 30.0   # радар рисуется в 30 Гц — как в классике

var main: Variant = null
var _t := 0.0
var _acc := 0.0


func _process(delta: float) -> void:
	_t += delta
	_acc += delta
	if _acc >= REDRAW:
		_acc = 0.0
		queue_redraw()


func _draw() -> void:
	if main == null or main.player == null or main.traffic == null:
		return
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 2.0
	var k := r / VIEW
	var driving: bool = main.mode == "drive" and main.active_car != null
	var ppos: Vector3 = main.active_car.position if driving else main.player.position
	var yaw: float = main.active_car.heading if driving else main.cam_yaw

	# фон — «кварталы»
	draw_circle(c, r, Color(0.045, 0.05, 0.07, 0.9))

	# дороги сетки — полосы, обрезанные кругом
	var road_col := Color(0.17, 0.18, 0.21)
	var w := ROAD * k
	for kx in range(int(floor((ppos.x - VIEW) / P)), int(ceil((ppos.x + VIEW) / P)) + 1):
		var sx := c.x + (float(kx) * P - ppos.x) * k
		var dx := absf(sx - c.x)
		if dx >= r:
			continue
		var dy := sqrt(r * r - dx * dx)
		draw_rect(Rect2(sx - w * 0.5, c.y - dy, w, dy * 2.0), road_col)
	for kz in range(int(floor((ppos.z - VIEW) / P)), int(ceil((ppos.z + VIEW) / P)) + 1):
		var sy := c.y + (float(kz) * P - ppos.z) * k
		var dyz := absf(sy - c.y)
		if dyz >= r:
			continue
		var dxz := sqrt(r * r - dyz * dyz)
		draw_rect(Rect2(c.x - dxz, sy - w * 0.5, dxz * 2.0, w), road_col)

	# машины игрока (кроме той, в которой сидим — её показывает стрелка)
	for car in main.cars:
		if driving and car == main.active_car:
			continue
		_dot(c, k, r, ppos, car.position, Color(0.75, 0.85, 1.0), 2.2)
	# трафик
	for bot in main.traffic.bots:
		_dot(c, k, r, ppos, bot.position, Color(0.5, 0.52, 0.56), 1.8)
	# полиция — мигает в такт мигалке (2.4 Гц, как в car.gd)
	var blue := fmod(_t * 2.4, 1.0) < 0.5
	var cop_col := Color(0.35, 0.6, 1.0) if blue else Color(1.0, 0.25, 0.2)
	for cop in main.traffic.cops:
		_dot(c, k, r, ppos, cop.position, cop_col, 3.0)

	# метка текущего задания
	if main.missions != null and main.missions.active:
		var p := c + Vector2(main.missions.target.x - ppos.x, main.missions.target.z - ppos.z) * k
		if p.distance_to(c) > r - 7.0:
			p = c + (p - c).normalized() * (r - 7.0)
		draw_circle(p, 3.2 + 0.9 * (0.5 + 0.5 * sin(_t * 3.0)), Color(1.0, 0.83, 0.1))

	# стрелка игрока
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var perp := Vector2(-fwd.y, fwd.x)
	draw_colored_polygon(PackedVector2Array([
		c + fwd * 8.0,
		c - fwd * 4.5 + perp * 3.8,
		c - fwd * 4.5 - perp * 3.8,
	]), Color(0.96, 0.98, 1.0))

	# рамка
	draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 1.5, true)


func _dot(c: Vector2, k: float, r: float, ppos: Vector3, wpos: Vector3, col: Color, rad: float) -> void:
	var p := c + Vector2(wpos.x - ppos.x, wpos.z - ppos.z) * k
	if p.distance_to(c) <= r - rad - 1.0:
		draw_circle(p, rad, col)
