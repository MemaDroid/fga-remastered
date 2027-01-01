extends Node3D
## FGA City — открытый город в духе GTA: персонаж, машины, трафик,
## пешеходы, стрельба и розыск с полицией; миникарта-радар, здоровье/
## броня/деньги, цикл заданий, время суток (День/Закат/Ночь) и
## пауза-меню. Режимы: walk / drive.
## Тестовые режимы:
##   godot --path . -- --shot=1..8   скриншот, выход (8 — главное меню)
##   godot --path . -- --fps         двухфазный замер FPS, выход
##   godot --path . -- --selftest    автопроверка всей геймплейной базы
##   godot --path . -- --seed=123    другой сид генерации

const CityG := preload("res://scripts/city.gd")
const PlayerG := preload("res://scripts/player.gd")
const CarG := preload("res://scripts/car.gd")
const TrafficG := preload("res://scripts/traffic.gd")
const PedsG := preload("res://scripts/peds.gd")
const StarG := preload("res://scripts/star.gd")
const CrossG := preload("res://scripts/crosshair.gd")
const DayG := preload("res://scripts/daycycle.gd")
const MiniG := preload("res://scripts/minimap.gd")
const MissionsG := preload("res://scripts/missions.gd")
const MenuG := preload("res://scripts/menu.gd")
const MainMenuG := preload("res://scripts/mainmenu.gd")

const DEFAULT_SEED := 20261231
const PLATFORM_H := 0.18
const CAM_SENS := 0.0022
const SPRING_WALK := 4.4
const SPRING_DRIVE := 7.4
const ENTER_RADIUS := 3.4
const BAR_W := 232.0
const HP_BAR_W := 150.0
const CAR_MAX := 26.0
const PLAYER_CAP := 1.75
const FIRE_RATE := 0.13
const FIRE_DIST := 90.0
const WANTED_HIDE_TIME := 12.0
const DENSITY_NAMES := ["Низкая", "Средняя", "Высокая"]

## Внешность персонажа (выбор в главном меню)
const LOOKS := [
	{"name": "Куртка", "jacket": Color(0.98, 0.45, 0.1), "pants": Color(0.1, 0.1, 0.13),
		"skin": Color(0.85, 0.62, 0.5), "cap": Color(0.08, 0.07, 0.09)},
	{"name": "Ночной", "jacket": Color(0.18, 0.2, 0.3), "pants": Color(0.08, 0.08, 0.1),
		"skin": Color(0.88, 0.7, 0.58), "cap": Color(0.85, 0.87, 0.92)},
	{"name": "Уличный", "jacket": Color(0.2, 0.65, 0.3), "pants": Color(0.15, 0.25, 0.45),
		"skin": Color(0.72, 0.52, 0.38), "cap": Color(0.75, 0.15, 0.12)},
]
const SAVE_PATH := "user://fga_save.json"

const HUD_TEXT := "WASD — идти · Shift — бег · Space — прыжок · ЛКМ — огонь · F/E — машина · T — время суток · P — плотность\nВ машине: WASD — газ и руль · Space — ручник · Esc — меню · F11 — весь экран"

var city: RefCounted
var city_data := {}
var player: CharacterBody3D
var cars: Array = []
var active_car = null
var mode := "walk"
var sun: DirectionalLight3D
var sun_dir := Vector3(0.42, -0.74, 0.53).normalized()
var env: Environment
var sky_mat: ShaderMaterial

var traffic
var peds
var dayc
var missions

var hud: Label
var hud_timer := 0.0
var fps_label: Label
var prompt: Label
var speed_root: Control
var speed_fill: ColorRect
var speed_label: Label
var stars: Array = []
var crosshair: Control
var busted_label: Label
var minimap: Control
var menu
var money_label: Label
var mission_label: Label
var hp_fill: ColorRect
var armor_fill: ColorRect
var wasted_label: Label
var wasted_dim: ColorRect
var dmg_flash: ColorRect

var cam: Camera3D
var cam_yaw := PI * 0.25
var cam_pitch := 0.16
var cam_pos := Vector3(6.0, 3.0, 6.0)
var cam_look := Vector3.ZERO
var _spring_len := SPRING_WALK
var _follow_pause := 0.0
var _captured := true

# --- стрельба ---
var _firing := false
var _fire_cd := 0.0
var _tracers: Array = []
var _tracer_t: Array = []
var _flashes: Array = []
var _flash_t: Array = []
var _pool_idx := 0

# --- розыск ---
var wanted := 0
var _wanted_hide := 0.0
var _busted_t := 0.0
var _busted_moved := false

# --- состояние игрока: деньги, здоровье, броня ---
var money := 500
var hp := 100.0
var armor := 25.0
var _dmg_cd := 0.0
var _dmg_flash_t := 0.0
var _wasted_t := 0.0
var _wasted_moved := false
var _msg_t := 0.0
var _money_last := -1
var _hp_last := -1.0
var _armor_last := -1.0
var _mission_last := "~"

# --- плотность города (клавиша P): 0 Низкая / 1 Средняя / 2 Высокая ---
var density := 2

# --- главное меню запуска: играть / сохранить / персонаж ---
var in_menu := false
var look_idx := 0
var main_menu

var _shot := -1
var _shot_time := 0.0
var _shot_saved := false
var _shot_cam_pos := Vector3.ZERO
var _shot_cam_look := Vector3.ZERO
var _fps_mode := false
var _fps_phase := 0
var _fps_warm := 0
var _fps_n := 0
var _fps_sum := 0.0
var _fps_min := 1e9

# --- адаптивное разрешение ---
var _adaptive := true
var _scale := 0.75
var _adapt_t := 0.0
var _adapt_frames := 0
var _good_windows := 0
const SCALE_MIN := 0.5
const SCALE_MAX := 0.85


func _ready() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			args["shot"] = int(arg.substr(7))
		elif arg.begins_with("--seed="):
			args["seed"] = int(arg.substr(7))
		elif arg == "--fps":
			args["fps"] = true
		elif arg == "--selftest":
			args["selftest"] = true
	_setup_input()
	_setup_environment()
	city = CityG.new()
	city_data = city.build(self, int(args.get("seed", DEFAULT_SEED)))
	city.build_physics(self)
	_setup_player()
	_setup_cars()
	_setup_camera()
	_setup_hud()
	_setup_combat()
	traffic = TrafficG.new()
	traffic.setup(self, city_data, player, cars)
	traffic.wanted_cb = Callable(self, "_add_wanted")
	traffic.spark_cb = Callable(self, "_spark")
	peds = PedsG.new()
	peds.setup(self, city_data, player)
	traffic.set_density(density)
	peds.set_density(density)
	dayc = DayG.new()
	dayc.setup(sun, env, sky_mat, city_data["mats"], traffic)
	dayc.lights_cb = Callable(self, "_car_lights")
	missions = MissionsG.new()
	missions.setup(self, city_data, player.position)
	missions.reward_cb = Callable(self, "_mission_reward")
	missions.msg_cb = Callable(self, "_show_msg")
	_scale = get_viewport().scaling_3d_scale
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if args.has("shot"):
		_setup_shot(int(args["shot"]))
		_adaptive = false
	elif args.get("selftest", false):
		_adaptive = false
		player.frozen = true
		_selftest()
	elif args.get("fps", false):
		_fps_mode = true
		player.frozen = true
		get_window().mode = Window.MODE_FULLSCREEN
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		_adaptive = false
	else:
		# пауза-меню и главное меню — только в обычном игровом режиме
		menu = MenuG.new()
		menu.on_continue = Callable(self, "_menu_continue")
		add_child(menu)
		_setup_main_menu()


func _process(delta: float) -> void:
	hud_timer += delta
	if hud and hud.modulate.a > 0.35:
		hud.modulate.a = clampf(1.0 - (hud_timer - 9.0) / 4.0, 0.35, 1.0)
	if fps_label:
		fps_label.text = "FPS %d" % Engine.get_frames_per_second()

	if _shot >= 0:
		_shot_time += delta
		if not _shot_saved and _shot_time > 1.5:
			_shot_saved = true
			_save_shot()
		cam.position = _shot_cam_pos
		cam.look_at(_shot_cam_look)
		return

	if _fps_mode and _fps_phase == 0:
		_fps_tick()
	elif _fps_mode and _fps_phase == 1:
		_adapt(delta)
		_fps_phase2()
	elif _adaptive:
		_adapt(delta)

	var ppos: Vector3 = active_car.position if (mode == "drive" and active_car != null) else player.position
	dayc.update(delta, ppos)

	if not _fps_mode:
		_update_camera(delta)
		_update_interact()
		_update_hud()
		_update_wanted(delta)
		_update_pools(delta)
		_update_firing(delta)
		_update_damage(delta)
		crosshair.visible = mode == "walk" and _captured
		peds.update(ppos)
		missions.update(delta, ppos, mode == "drive")
	if _busted_t > 0.0:
		_update_busted(delta)
	if _wasted_t > 0.0:
		_update_wasted(delta)
	if _msg_t > 0.0:
		_msg_t = maxf(0.0, _msg_t - delta)
	if _dmg_flash_t > 0.0:
		_dmg_flash_t = maxf(0.0, _dmg_flash_t - delta)
		dmg_flash.color.a = _dmg_flash_t
		if _dmg_flash_t <= 0.0:
			dmg_flash.visible = false


func _physics_process(delta: float) -> void:
	if _shot >= 0:
		return
	var ppos: Vector3 = active_car.position if (mode == "drive" and active_car != null) else player.position
	traffic.update(delta, ppos, mode == "drive", peds)


# ------------------------------------------------------------------ камера
func _update_camera(delta: float) -> void:
	var pivot: Vector3
	if mode == "drive" and active_car != null:
		pivot = active_car.position + Vector3(0.0, 1.15, 0.0)
		_spring_len = lerpf(_spring_len, SPRING_DRIVE, 1.0 - exp(-6.0 * delta))
		if _follow_pause <= 0.0 and absf(active_car.speed) > 2.0:
			cam_yaw = lerp_angle(cam_yaw, active_car.heading, 1.0 - exp(-2.6 * delta))
	else:
		pivot = player.position + Vector3(0.0, 0.55, 0.0)
		_spring_len = lerpf(_spring_len, SPRING_WALK, 1.0 - exp(-6.0 * delta))

	player.cam_yaw = cam_yaw

	var look := Vector3(-sin(cam_yaw) * cos(cam_pitch), sin(cam_pitch), -cos(cam_yaw) * cos(cam_pitch))
	var desired := pivot - look * _spring_len

	# «пружина»: луч от персонажа к камере не проходит сквозь стены
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pivot, desired, 1)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		desired = hit["position"] + look * 0.4

	cam_pos = cam_pos.lerp(desired, 1.0 - exp(-16.0 * delta))
	cam_look = cam_look.lerp(pivot + look * 5.0, 1.0 - exp(-16.0 * delta))
	cam.position = cam_pos
	cam.look_at(cam_look)
	_follow_pause = maxf(0.0, _follow_pause - delta)


# ------------------------------------------------------------- машина: вход/выход
func _nearest_car():
	var best = null
	var best_d := ENTER_RADIUS
	for car in cars:
		var d := player.position.distance_to(car.position)
		if d < best_d:
			best_d = d
			best = car
	return best


func _toggle_car() -> void:
	if mode == "walk":
		var car: Variant = _nearest_car()
		if car == null:
			return
		active_car = car
		active_car.driven = true
		active_car.lights_on(dayc.night_lights())
		player.visible = false
		player.hidden_in_car = true
		player.collision_layer = 0
		player.collision_mask = 0
		mode = "drive"
		_firing = false
		_follow_pause = 0.8
	else:
		var car: Variant = active_car
		player.collision_layer = 2
		player.collision_mask = 1 | 4
		var ground_fn: Callable = city_data["ground"]
		var gh := float(ground_fn.call(car.position.x, car.position.z))
		var left := Vector3(-cos(car.heading), 0.0, sin(car.heading))
		var back := Vector3(sin(car.heading), 0.0, cos(car.heading))
		var found: Variant = null
		for off in [left * 1.9, -left * 1.9, back * 3.4]:
			var spot: Vector3 = car.position + off + Vector3(0.0, gh + PLAYER_CAP * 0.5 + 0.05, 0.0)
			if not player.test_move(Transform3D(Basis(), spot), Vector3.ZERO):
				found = spot
				break
		if found == null:
			found = car.position + Vector3(0.0, gh + 3.0, 0.0)
		player.position = found
		player.velocity = Vector3.ZERO
		player.visible = true
		player.hidden_in_car = false
		car.driven = false
		car.lights_on(false)
		active_car = null
		mode = "walk"
		cam_yaw = atan2(-(car.position.x - player.position.x), -(car.position.z - player.position.z))


func _update_interact() -> void:
	if _msg_t > 0.0:
		return
	if mode == "drive":
		prompt.visible = true
		prompt.text = "F — выйти из машины"
	elif _nearest_car() != null:
		prompt.visible = true
		prompt.text = "F — сесть в машину"
	else:
		prompt.visible = false


func _update_hud() -> void:
	var driving := mode == "drive" and active_car != null
	speed_root.visible = driving
	if driving:
		var kmh := absf(active_car.speed) * 3.6
		speed_label.text = "%d км/ч" % int(round(kmh))
		var frac := clampf(absf(active_car.speed) / CAR_MAX, 0.0, 1.0)
		speed_fill.size.x = 4.0 + frac * (BAR_W - 8.0)
	# деньги/здоровье/броня — только при изменении
	if money != _money_last:
		_money_last = money
		money_label.text = "$ %d" % money
	if hp != _hp_last or armor != _armor_last:
		_hp_last = hp
		_armor_last = armor
		hp_fill.size.x = 4.0 + (hp / 100.0) * (HP_BAR_W - 8.0)
		hp_fill.color = Color(0.85, 0.2, 0.15).lerp(Color(0.3, 0.85, 0.35), hp / 100.0)
		armor_fill.size.x = 4.0 + (armor / 100.0) * (HP_BAR_W - 8.0)
	# строка текущего задания
	var mt: String = missions.hud_text()
	if mt != _mission_last:
		_mission_last = mt
		mission_label.text = mt


# ------------------------------------------------------------------ стрельба
func _update_firing(delta: float) -> void:
	_fire_cd = maxf(0.0, _fire_cd - delta)
	if _firing and mode == "walk" and _captured and _fire_cd <= 0.0 and _busted_t <= 0.0 and _wasted_t <= 0.0:
		_fire()


func _fire() -> void:
	_fire_cd = FIRE_RATE
	var from := cam.global_position
	var dir := -cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * FIRE_DIST, 1 | 4 | 8)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * FIRE_DIST
	if not hit.is_empty():
		end = hit["position"]

	var muzzle: Vector3 = player.get_muzzle()
	_tracer(muzzle, end)
	_flash(muzzle, 0.09)
	player.aiming = 0.45
	# минимальный откат
	cam_pitch = clampf(cam_pitch + 0.011, -0.45, 1.05)
	cam_yaw += randf_range(-0.004, 0.004)

	if not hit.is_empty():
		var col = hit["collider"]
		_flash(end, 0.16)
		if col.is_in_group("peds"):
			col.hit_by(dir * 7.0 + Vector3(0, 3.5, 0))
			_add_wanted(1)
		elif col.is_in_group("cars"):
			col.knock(dir * 2.5)
	# паника вокруг и рост розыска за стрельбу
	peds.panic(player.position, 18.0)
	_crime()


func _setup_combat() -> void:
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0, 0, 0)
	tmat.emission_enabled = true
	tmat.emission = Color(1.0, 0.85, 0.45)
	tmat.emission_energy_multiplier = 4.0
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 6:
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, 0.05, 1.0)
		m.mesh = bm
		m.material_override = tmat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		add_child(m)
		_tracers.push_back(m)
		_tracer_t.push_back(0.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0, 0, 0)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.7, 0.3)
	fmat.emission_energy_multiplier = 5.0
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 6:
		var m := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.12
		sm.height = 0.24
		m.mesh = sm
		m.material_override = fmat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		add_child(m)
		_flashes.push_back(m)
		_flash_t.push_back(0.0)


func _tracer(from: Vector3, to: Vector3) -> void:
	var i := _pool_idx % _tracers.size()
	_pool_idx += 1
	var m: MeshInstance3D = _tracers[i]
	m.position = (from + to) * 0.5
	m.look_at(to, Vector3.UP)
	m.scale = Vector3(1.0, 1.0, maxf(0.1, from.distance_to(to)))
	m.visible = true
	_tracer_t[i] = 0.05


func _flash(at: Vector3, life: float) -> void:
	var i := _pool_idx % _flashes.size()
	_pool_idx += 1
	var m: MeshInstance3D = _flashes[i]
	m.position = at
	m.visible = true
	_flash_t[i] = life


func _spark(at: Vector3) -> void:
	_flash(at, 0.12)


func _update_pools(delta: float) -> void:
	for i in _tracers.size():
		if _tracer_t[i] > 0.0:
			_tracer_t[i] -= delta
			if _tracer_t[i] <= 0.0:
				_tracers[i].visible = false
	for i in _flashes.size():
		if _flash_t[i] > 0.0:
			_flash_t[i] -= delta
			if _flash_t[i] <= 0.0:
				_flashes[i].visible = false


# ------------------------------------------------------------------ розыск
func _add_wanted(n: int) -> void:
	wanted = clampi(wanted + n, 0, 5)
	_wanted_hide = 0.0
	_update_stars()


## Любое преступление: минимум 1 звезда и обновление «следа».
func _crime() -> void:
	_wanted_hide = 0.0
	if wanted < 1:
		wanted = 1
		_update_stars()


func _update_wanted(delta: float) -> void:
	if _busted_t > 0.0 or _wasted_t > 0.0:
		return
	var ppos: Vector3 = active_car.position if (mode == "drive" and active_car != null) else player.position
	if wanted > 0:
		if traffic.player_seen(ppos + Vector3(0.0, 1.0, 0.0)):
			_wanted_hide = 0.0
		else:
			_wanted_hide += delta
			if _wanted_hide > WANTED_HIDE_TIME:
				wanted = 0
				_update_stars()
				_show_msg("Розыск сброшен")
	traffic.set_wanted(wanted, ppos)
	# арест: коп рядом и не разгоняется, а мы пешком
	if mode == "walk" and wanted > 0:
		for cop in traffic.cops:
			if not cop.cop_leave and player.position.distance_to(cop.position) < 3.0 and absf(cop.speed) < 7.0:
				_busted()
				break


func _update_stars() -> void:
	for i in stars.size():
		stars[i].filled = i < wanted
		stars[i].queue_redraw()


func _busted() -> void:
	if _busted_t > 0.0 or _wasted_t > 0.0:
		return
	_busted_t = 2.0
	_busted_moved = false
	wanted = 0
	_update_stars()
	traffic.set_wanted(0, player.position)
	player.frozen = true
	_firing = false
	busted_label.visible = true


func _update_busted(delta: float) -> void:
	_busted_t -= delta
	if _busted_t < 0.6 and not _busted_moved:
		_busted_moved = true
		# выход «из-под ареста»: переносим игрока к спавну
		if mode == "drive":
			var car: Variant = active_car
			player.collision_layer = 2
			player.collision_mask = 1 | 4
			car.driven = false
			car.lights_on(false)
			active_car = null
			mode = "walk"
		var sp: Vector3 = city_data["spawn"]
		player.position = Vector3(sp.x, sp.y + PLAYER_CAP * 0.5 + 0.05, sp.z)
		player.velocity = Vector3.ZERO
		player.visible = true
		player.hidden_in_car = false
		player.frozen = false
	if _busted_t <= 0.0:
		busted_label.visible = false


# --------------------------------------------------------- состояние игрока
func _show_msg(text: String, dur := 2.2) -> void:
	prompt.text = text
	prompt.visible = true
	_msg_t = dur


func _mission_reward(gain: int, armor_gain: int) -> void:
	money += gain
	if armor_gain > 0:
		armor = minf(100.0, armor + armor_gain)
		_show_msg("Задание выполнено: +$%d, +%d брони" % [gain, armor_gain])
	else:
		_show_msg("Задание выполнено: +$%d" % gain)


func _car_lights(on: bool) -> void:
	if mode == "drive" and active_car != null:
		active_car.lights_on(on)


## Броня поглощает ~2/3 урона, пока не кончится.
func _damage(dmg: float) -> void:
	if _wasted_t > 0.0:
		return
	var absorbed := minf(armor, dmg * 0.65)
	armor = maxf(0.0, armor - absorbed)
	hp = maxf(0.0, hp - (dmg - absorbed))
	dmg_flash.visible = true
	dmg_flash.color.a = 0.3
	_dmg_flash_t = 0.3
	if hp <= 0.0:
		_wasted()


## Урон: пешком — наезд любой машины на скорости; за рулём — таран полиции.
func _update_damage(delta: float) -> void:
	if in_menu:
		return
	if _dmg_cd > 0.0:
		_dmg_cd = maxf(0.0, _dmg_cd - delta)
		return
	if _wasted_t > 0.0 or _busted_t > 0.0:
		return
	if mode == "walk":
		var p := player.position
		var all: Array = traffic.bots.duplicate()
		all.append_array(traffic.cops)
		all.append_array(cars)
		for car in all:
			if absf(car.speed) < 6.0:
				continue
			var d := Vector2(car.position.x - p.x, car.position.z - p.z).length()
			if d < 2.7:
				var fwd := Vector3(-sin(car.heading), 0.0, -cos(car.heading))
				player.velocity += fwd * absf(car.speed) * 0.7 + Vector3(0.0, 3.5, 0.0)
				_dmg_cd = 0.45
				_damage(12.0 + absf(car.speed) * 1.1)
				return
	else:
		var ac = active_car
		if ac == null:
			return
		for cop in traffic.cops:
			if absf(cop.speed) < 7.0:
				continue
			var d := Vector2(cop.position.x - ac.position.x, cop.position.z - ac.position.z).length()
			if d < 4.4:
				_dmg_cd = 0.45
				_damage(9.0)
				return

func _wasted() -> void:
	if _wasted_t > 0.0:
		return
	_wasted_t = 3.6
	_wasted_moved = false
	wanted = 0
	_update_stars()
	traffic.set_wanted(0, player.position)
	player.frozen = true
	_firing = false
	if mode == "drive":
		var car: Variant = active_car
		player.collision_layer = 2
		player.collision_mask = 1 | 4
		car.driven = false
		car.lights_on(false)
		active_car = null
		mode = "walk"
	wasted_dim.visible = true
	wasted_label.visible = true


func _update_wasted(delta: float) -> void:
	_wasted_t -= delta
	var a := clampf((3.6 - _wasted_t) / 0.9, 0.0, 1.0)
	wasted_dim.color.a = 0.8 * a
	wasted_label.modulate.a = a
	if _wasted_t < 1.4 and not _wasted_moved:
		_wasted_moved = true
		# «больница»: возрождение на старте, минус немного денег
		var fee := mini(int(money), 100)
		money -= fee
		hp = 100.0
		armor = 0.0
		var sp: Vector3 = city_data["spawn"]
		player.position = Vector3(sp.x, sp.y + PLAYER_CAP * 0.5 + 0.05, sp.z)
		player.velocity = Vector3.ZERO
		player.visible = true
		player.hidden_in_car = false
		_show_msg("Больница: -$%d" % fee, 2.4)
	if _wasted_t <= 0.0:
		_wasted_t = 0.0
		player.frozen = false
		wasted_dim.visible = false
		wasted_label.visible = false
		wasted_dim.color.a = 0.0
		wasted_label.modulate.a = 0.0


# ------------------------------------------------------------------- меню
func _toggle_menu() -> void:
	if in_menu:
		return   # стартовое меню уже открыто — пауза не нужна
	if menu == null:
		_capture(not _captured)
		return
	if menu.visible:
		menu.resume()
	else:
		_firing = false
		menu.open()


func _menu_continue() -> void:
	_capture(true)


# ------------------------------------------------------------- главное меню
## Стартовое меню: мир за ним живёт (город — фон), игрок заморожен.
func _setup_main_menu() -> void:
	var m = MainMenuG.new()
	m.set_looks(LOOKS)
	m.on_play = Callable(self, "_menu_play")
	m.on_save = Callable(self, "_do_save")
	m.on_load = Callable(self, "_do_load")
	m.on_look = Callable(self, "_apply_look")
	add_child(m)
	main_menu = m
	# Флаги «мы в меню» ставим только когда меню уже построено и видно:
	# иначе любая ошибка выше оставила бы игру замёрзшей без меню,
	# без движения и без камеры (так и случилось в первом билде 1.2.0).
	in_menu = true
	player.frozen = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	m.open(_save_info())
	m.highlight_look(look_idx)
	# возврат курсора/фокуса в окно — перевзять мышь (Wayland её отпускает)
	var win := get_window()
	win.mouse_entered.connect(_on_window_return)
	win.focus_entered.connect(_on_window_return)


func _menu_play() -> void:
	in_menu = false
	main_menu.close()
	_capture(true)


func _on_window_return() -> void:
	if in_menu or (menu != null and menu.visible):
		return
	_capture(true)


## Куда сохраняемся: деньги, здоровье, броня, плотность, время суток,
## персонаж и позиция. Джипэг-просто: user://fga_save.json.
func _do_save() -> String:
	var pos: Vector3 = active_car.position if (mode == "drive" and active_car != null) else player.position
	var d := {
		"money": money,
		"hp": hp,
		"armor": armor,
		"density": density,
		"day": dayc.mode,
		"look": look_idx,
		"pos": [pos.x, pos.y, pos.z],
		"saved_at": Time.get_datetime_string_from_system().replace("T", " "),
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return "Не получилось сохранить (нет доступа)"
	f.store_string(JSON.stringify(d))
	f.close()
	return "Сохранено: $%d · %s" % [money, d["saved_at"]]


func _do_load() -> String:
	if not FileAccess.file_exists(SAVE_PATH):
		return "Сохранения нет"
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	if d == null or not d.has("money"):
		return "Сохранение повреждено"
	money = int(d["money"])
	hp = float(d["hp"])
	armor = float(d["armor"])
	density = clampi(int(d["density"]), 0, 2)
	traffic.set_density(density)
	peds.set_density(density)
	look_idx = clampi(int(d.get("look", 0)), 0, LOOKS.size() - 1)
	_apply_look(look_idx)
	# время суток: плавный переход через dayc.next()
	var day_target: int = clampi(int(d.get("day", dayc.mode)), 0, 2)
	for i in 3:
		if dayc.mode == day_target:
			break
		dayc.next()
	# чистое состояние розыска
	wanted = 0
	_update_stars()
	traffic.set_wanted(0, player.position)
	if mode == "drive":
		var car: Variant = active_car
		player.collision_layer = 2
		player.collision_mask = 1 | 4
		car.driven = false
		car.lights_on(false)
		active_car = null
		mode = "walk"
		player.visible = true
		player.hidden_in_car = false
	var pos: Array = d["pos"]
	var ground_fn: Callable = city_data["ground"]
	var gy := float(ground_fn.call(float(pos[0]), float(pos[2])))
	player.position = Vector3(float(pos[0]), maxf(float(pos[1]), gy + PLAYER_CAP * 0.5 + 0.05), float(pos[2]))
	player.velocity = Vector3.ZERO
	return "Загружено: $%d · HP %d · броня %d" % [money, int(hp), int(armor)]


func _save_info() -> String:
	if not FileAccess.file_exists(SAVE_PATH):
		return "Сохранение: нет"
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	if d == null or not d.has("money"):
		return "Сохранение: повреждено"
	return "Сохранение: $%s · %s" % [str(d["money"]), str(d.get("saved_at", ""))]


func _apply_look(i: int) -> void:
	look_idx = clampi(i, 0, LOOKS.size() - 1)
	var lk: Dictionary = LOOKS[look_idx]
	player.look_jacket = lk["jacket"]
	player.look_pants = lk["pants"]
	player.look_skin = lk["skin"]
	player.look_cap = lk["cap"]
	player.apply_look()
	if main_menu != null:
		main_menu.highlight_look(look_idx)


# ------------------------------------------------------------------- плотность
func _cycle_density() -> void:
	density = (density + 1) % 3
	traffic.set_density(density)
	peds.set_density(density)
	_show_msg("Плотность: %s — %d машин, %d пешеходов" % [
		DENSITY_NAMES[density], traffic.active_bots(), peds.active_count], 2.5)


# ------------------------------------------------------------------- ввод
func _unhandled_input(event: InputEvent) -> void:
	if _shot >= 0 or _fps_mode or in_menu:
		return
	# Важно: вращаем камеру по нашему состоянию (_captured), а не по
	# Input.mouse_mode — на Wayland (Hyprland) окно легко теряет фокус,
	# ОС отпускает захват, и старый guard навсегда игнорировал мышь пешком.
	if event is InputEventMouseMotion and _captured:
		cam_yaw = wrapf(cam_yaw - event.relative.x * CAM_SENS, -PI, PI)
		cam_pitch = clampf(cam_pitch - event.relative.y * CAM_SENS, -0.45, 1.05)
		if mode == "drive":
			_follow_pause = 1.4
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_firing = event.pressed and _captured and mode == "walk"
		elif event.pressed and not _captured:
			_capture(true)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F, KEY_E:
				if _busted_t <= 0.0 and _wasted_t <= 0.0:
					_toggle_car()
			KEY_T:
				_show_msg(dayc.next(), 1.8)
			KEY_P:
				_cycle_density()
			KEY_F2:
				env.glow_enabled = not env.glow_enabled
			KEY_F3:
				fps_label.visible = not fps_label.visible
			KEY_F11:
				var w := get_window()
				w.mode = Window.MODE_FULLSCREEN if w.mode != Window.MODE_FULLSCREEN else Window.MODE_WINDOWED
			KEY_ESCAPE:
				_toggle_menu()


func _capture(on: bool) -> void:
	_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE
	player.frozen = (not on) or mode == "drive"
	if active_car != null:
		active_car.driven = on and mode == "drive"
	_firing = false
	if hud and on:
		hud.text = HUD_TEXT
		hud_timer = 0.0
		hud.modulate.a = 1.0


func _setup_input() -> void:
	var map := {
		"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"sprint": KEY_SHIFT, "jump": KEY_SPACE, "fly": KEY_F,
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = map[action]
		InputMap.action_add_event(action, ev)


# ------------------------------------------------------------------- сцена
func _setup_environment() -> void:
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("moon_dir", -sun_dir)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.42, 0.55)
	env.ambient_light_energy = 0.7

	env.fog_enabled = true
	env.fog_light_color = Color(0.075, 0.095, 0.14)
	env.fog_density = 0.0065
	env.fog_aerial_perspective = 0.25
	env.fog_sky_affect = 0.4
	env.fog_height = 2.5
	env.fog_height_density = 0.08

	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_strength = 1.0
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.light_color = Color(0.62, 0.70, 0.95)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 0.6
	if "directional_shadow_mode" in sun:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	if "directional_shadow_max_distance" in sun:
		sun.directional_shadow_max_distance = 140.0
	add_child(sun)
	sun.global_position = -sun_dir * 40.0
	sun.look_at(sun.global_position + sun_dir)


func _setup_player() -> void:
	player = PlayerG.new()
	player.city_data = city_data
	var sp: Vector3 = city_data["spawn"]
	player.position = Vector3(sp.x, sp.y + PLAYER_CAP * 0.5 + 0.05, sp.z)
	add_child(player)


func _setup_cars() -> void:
	var spots: Array = city_data["car_spots"]
	var colors := [Color(0.25, 0.6, 0.9), Color(0.9, 0.55, 0.1), Color(0.75, 0.15, 0.2)]
	for i in spots.size():
		var car := CarG.new()
		car.city_data = city_data
		car.position = spots[i][0]
		car.heading = spots[i][1]
		car.paint_color = colors[i % colors.size()]
		car.body_kind = i % 3   # седан / фургон / компакт у тротуара
		add_child(car)
		cars.push_back(car)


func _setup_camera() -> void:
	cam = Camera3D.new()
	cam.fov = 72
	cam.near = 0.1
	cam.far = 520.0
	add_child(cam)
	cam_pos = player.position + Vector3(1.5, 1.6, 3.5)
	cam_look = player.position


func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	hud = Label.new()
	hud.text = HUD_TEXT
	hud.position = Vector2(18, 14)
	hud.add_theme_font_size_override("font_size", 16)
	hud.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(hud)

	fps_label = Label.new()
	fps_label.anchor_left = 1.0
	fps_label.anchor_right = 1.0
	fps_label.offset_left = -140
	fps_label.offset_right = -14
	fps_label.offset_top = 12
	fps_label.offset_bottom = 34
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fps_label.add_theme_font_size_override("font_size", 15)
	fps_label.add_theme_color_override("font_color", Color(0.7, 0.9, 1.0, 0.9))
	fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	fps_label.add_theme_constant_override("outline_size", 5)
	layer.add_child(fps_label)

	# звёзды розыска — верхний центр
	for i in 5:
		var s: Control = StarG.new()
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.anchor_left = 0.5
		s.anchor_right = 0.5
		s.offset_left = -92.0 + i * 38.0
		s.offset_right = -62.0 + i * 38.0
		s.offset_top = 8
		s.offset_bottom = 38
		layer.add_child(s)
		stars.push_back(s)
	_update_stars()

	# прицел (IGNORE: не должен глотать клики по центру экрана)
	crosshair = CrossG.new()
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.anchor_left = 0.5
	crosshair.anchor_right = 0.5
	crosshair.anchor_top = 0.5
	crosshair.anchor_bottom = 0.5
	crosshair.offset_left = -14
	crosshair.offset_right = 14
	crosshair.offset_top = -14
	crosshair.offset_bottom = 14
	crosshair.visible = false
	layer.add_child(crosshair)

	# «ПОЙМАН»
	busted_label = Label.new()
	busted_label.anchor_left = 0.5
	busted_label.anchor_right = 0.5
	busted_label.anchor_top = 0.35
	busted_label.anchor_bottom = 0.35
	busted_label.offset_left = -220
	busted_label.offset_right = 220
	busted_label.offset_top = -30
	busted_label.offset_bottom = 30
	busted_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	busted_label.text = "ПОЙМАН"
	busted_label.add_theme_font_size_override("font_size", 52)
	busted_label.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0, 0.95))
	busted_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	busted_label.add_theme_constant_override("outline_size", 10)
	busted_label.visible = false
	layer.add_child(busted_label)

	prompt = Label.new()
	prompt.anchor_left = 0.5
	prompt.anchor_right = 0.5
	prompt.anchor_top = 1.0
	prompt.anchor_bottom = 1.0
	prompt.offset_left = -180
	prompt.offset_right = 180
	prompt.offset_top = -52
	prompt.offset_bottom = -28
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.visible = false
	prompt.add_theme_font_size_override("font_size", 17)
	prompt.add_theme_color_override("font_color", Color(1, 0.95, 0.7, 0.95))
	prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	prompt.add_theme_constant_override("outline_size", 6)
	layer.add_child(prompt)

	# спидометр
	speed_root = Control.new()
	speed_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed_root.anchor_left = 1.0
	speed_root.anchor_right = 1.0
	speed_root.anchor_top = 1.0
	speed_root.anchor_bottom = 1.0
	speed_root.offset_left = -264
	speed_root.offset_right = -24
	speed_root.offset_top = -58
	speed_root.offset_bottom = -24
	speed_root.visible = false
	layer.add_child(speed_root)

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.5)
	bg.position = Vector2(0, 22)
	bg.size = Vector2(BAR_W, 10)
	speed_root.add_child(bg)

	speed_fill = ColorRect.new()
	speed_fill.color = Color(0.35, 0.9, 1.0, 0.9)
	speed_fill.position = Vector2(2, 24)
	speed_fill.size = Vector2(4, 6)
	speed_root.add_child(speed_fill)

	speed_label = Label.new()
	speed_label.position = Vector2(0, -4)
	speed_label.size = Vector2(BAR_W, 24)
	speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	speed_label.add_theme_font_size_override("font_size", 16)
	speed_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	speed_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	speed_label.add_theme_constant_override("outline_size", 5)
	speed_root.add_child(speed_label)

	# деньги — под строкой подсказок
	money_label = Label.new()
	money_label.position = Vector2(18, 60)
	money_label.add_theme_font_size_override("font_size", 22)
	money_label.add_theme_color_override("font_color", Color(0.45, 0.85, 0.5))
	money_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	money_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(money_label)

	# здоровье и броня — полоски
	var hp_bg := ColorRect.new()
	hp_bg.color = Color(0, 0, 0, 0.5)
	hp_bg.position = Vector2(18, 92)
	hp_bg.size = Vector2(HP_BAR_W, 8)
	layer.add_child(hp_bg)
	hp_fill = ColorRect.new()
	hp_fill.color = Color(0.3, 0.85, 0.35)
	hp_fill.position = Vector2(20, 94)
	hp_fill.size = Vector2(HP_BAR_W - 8, 4)
	layer.add_child(hp_fill)

	var ar_bg := ColorRect.new()
	ar_bg.color = Color(0, 0, 0, 0.5)
	ar_bg.position = Vector2(18, 104)
	ar_bg.size = Vector2(HP_BAR_W, 8)
	layer.add_child(ar_bg)
	armor_fill = ColorRect.new()
	armor_fill.color = Color(0.55, 0.75, 1.0)
	armor_fill.position = Vector2(20, 106)
	armor_fill.size = Vector2(HP_BAR_W - 8, 4)
	layer.add_child(armor_fill)

	# строка текущего задания — под звёздами розыска
	mission_label = Label.new()
	mission_label.anchor_left = 0.5
	mission_label.anchor_right = 0.5
	mission_label.offset_left = -330
	mission_label.offset_right = 330
	mission_label.offset_top = 44
	mission_label.offset_bottom = 68
	mission_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mission_label.add_theme_font_size_override("font_size", 15)
	mission_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55, 0.95))
	mission_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	mission_label.add_theme_constant_override("outline_size", 5)
	layer.add_child(mission_label)

	# затемнение и надпись «WASTED»
	wasted_dim = ColorRect.new()
	wasted_dim.color = Color(0, 0, 0, 0)
	wasted_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wasted_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	wasted_dim.visible = false
	layer.add_child(wasted_dim)

	wasted_label = Label.new()
	wasted_label.anchor_left = 0.5
	wasted_label.anchor_right = 0.5
	wasted_label.anchor_top = 0.42
	wasted_label.anchor_bottom = 0.42
	wasted_label.offset_left = -260
	wasted_label.offset_right = 260
	wasted_label.offset_top = -40
	wasted_label.offset_bottom = 40
	wasted_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wasted_label.text = "WASTED"
	wasted_label.add_theme_font_size_override("font_size", 62)
	wasted_label.add_theme_color_override("font_color", Color(0.85, 0.12, 0.1))
	wasted_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	wasted_label.add_theme_constant_override("outline_size", 10)
	wasted_label.modulate.a = 0.0
	wasted_label.visible = false
	layer.add_child(wasted_label)

	# красная вспышка при получении урона
	dmg_flash = ColorRect.new()
	dmg_flash.color = Color(0.7, 0.08, 0.06, 0)
	dmg_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dmg_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dmg_flash)

	# миникарта-радар — левый нижний угол
	minimap = MiniG.new()
	minimap.main = self
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap.anchor_left = 0.0
	minimap.anchor_right = 0.0
	minimap.anchor_top = 1.0
	minimap.anchor_bottom = 1.0
	minimap.offset_left = 24
	minimap.offset_right = 24 + 190
	minimap.offset_top = -24 - 190
	minimap.offset_bottom = -24
	layer.add_child(minimap)


# ------------------------------------------------------------------ тест-режимы
## Автопроверка: главное меню («Играть» размораживает и берёт мышь),
## земля, физика персонажа, езда, посадка/выход, пешеходы, трафик-бот
## (едет и тормозит перед игроком), стрельба, сброс розыска, плотность
## и сохранение/загрузка.
func _selftest() -> void:
	var ok := true
	var ground_fn: Callable = city_data["ground"]

	# 0) главное меню: открывается, «Играть» размораживает и захватывает мышь
	_setup_main_menu()
	if main_menu == null or not main_menu.visible:
		print("FAIL main menu visible")
		ok = false
	main_menu._play()
	if in_menu or not _captured or player.frozen:
		print("FAIL menu play: in_menu=", in_menu, " captured=", _captured, " frozen=", player.frozen)
		ok = false

	# 1) высота земли
	var checks := [
		[Vector2(0.0, 0.0), 0.0],
		[Vector2(4.0, 30.0), 0.0],
		[Vector2(8.2, 8.2), PLATFORM_H],
		[Vector2(23.0, 23.0), PLATFORM_H],
		[Vector2(500.0, 500.0), 0.0],
	]
	for c in checks:
		var got := float(ground_fn.call(c[0].x, c[0].y))
		if absf(got - float(c[1])) > 0.001:
			print("FAIL ground ", c[0], " got ", got)
			ok = false

	# 2) физика персонажа: падает и остаётся на тротуаре
	player.frozen = false
	var sp: Vector3 = city_data["spawn"]
	player.position = Vector3(sp.x, sp.y + 2.0, sp.z)
	player.velocity = Vector3.ZERO
	for i in 120:
		await get_tree().physics_frame
	var feet := player.position.y - PLAYER_CAP * 0.5
	var gh := float(ground_fn.call(player.position.x, player.position.z))
	if absf(feet - gh) > 0.05:
		print("FAIL player rest: feet=", feet, " ground=", gh)
		ok = false

	# 3) машина игрока едет по дороге
	var car: Variant = cars[0]
	car.position = Vector3(4.4, 0.0, 11.5)
	car.heading = 0.0
	car.speed = 0.0
	car.velocity = Vector3.ZERO
	car.use_override = true
	car.o_throttle = 1.0
	var z0 := float(car.position.z)
	for i in 150:
		await get_tree().physics_frame
	car.use_override = false
	car.o_throttle = 0.0
	if absf(float(car.position.z) - z0) < 6.0:
		print("FAIL car drive: проехала ", car.position.z - z0)
		ok = false

	# 4) посадка и выход
	player.position = car.position + Vector3(2.0, 1.0, 0.0)
	_toggle_car()
	if mode != "drive" or player.visible:
		print("FAIL enter: mode=", mode)
		ok = false
	else:
		_toggle_car()
		if mode != "walk" or player.position.distance_to(car.position) > 6.0:
			print("FAIL exit: mode=", mode)
			ok = false

	# 5) пешеходы: спавн и ходьба
	if peds.alive().size() < 4:
		print("FAIL peds alive: ", peds.alive().size())
		ok = false
	var ped0: Variant = peds.alive()[0] if peds.alive().size() > 0 else null
	if ped0 != null:
		var p0: Vector3 = ped0.position
		for i in 120:
			await get_tree().physics_frame
		if ped0.position.distance_to(p0) < 0.4:
			print("FAIL ped walk")
			ok = false

	# 6) бот едет по полосе и тормозит перед игроком (луч «заранее»)
	var bot0: Variant = traffic.bots[0]
	traffic.reset_bot(bot0, Vector3(-3.0, 0.0, 26.0), 2, 0)
	player.position = Vector3(-3.0, 1.1, 40.0)
	player.velocity = Vector3.ZERO
	var bz0 := float(bot0.position.z)
	for i in 150:
		await get_tree().physics_frame
	if float(bot0.position.z) - bz0 < 1.5:
		print("FAIL bot drive: ", bot0.position.z - bz0)
		ok = false
	if float(bot0.position.z) > 37.0 or absf(float(bot0.speed)) > 2.5:
		print("FAIL bot brake: z=", bot0.position.z, " speed=", bot0.speed)
		ok = false

	# 7) стрельба: пешеход точно на луче камеры — падает, розыск растёт
	cam_yaw = 0.0
	cam_pitch = 0.02
	for i in 40:
		await get_tree().physics_frame
	var cam_fwd := -cam.global_transform.basis.z
	var cpos := cam.global_position
	ped0.position = cpos + cam_fwd * 6.0
	ped0.velocity = Vector3.ZERO
	ped0.state = 0
	ped0.visible = true
	# даём физическому серверу кадр, чтобы увидеть перенос тела
	await get_tree().physics_frame
	var w0 := wanted
	_fire()
	if ped0.state != 2:
		print("FAIL ped shoot: state=", ped0.state)
		ok = false
	if wanted <= w0:
		print("FAIL wanted after shoot: ", wanted)
		ok = false

	# 8) розыск сбрасывается, когда полиция тебя не видит
	_wanted_hide = WANTED_HIDE_TIME + 0.2
	for i in 4:
		await get_tree().physics_frame
	if wanted != 0:
		print("FAIL wanted decay: ", wanted)
		ok = false

	# 9) задания: метка рядом — зачислится награда
	missions.active = true
	missions.kind = 0
	missions.target = player.position + Vector3(2.0, 0.0, 0.0)
	missions.time_left = 99.0
	var money0 := money
	missions.update(0.016, player.position, false)
	await get_tree().physics_frame
	if money <= money0:
		print("FAIL mission reward: ", money - money0)
		ok = false

	# 10) урон и «WASTED»: броня поглощает, смерть — респавн и штраф
	armor = 50.0
	hp = 100.0
	_damage(20.0)
	if hp >= 100.0 or armor >= 50.0:
		print("FAIL damage absorb: hp=", hp, " armor=", armor)
		ok = false
	hp = 10.0
	armor = 0.0
	var money1 := money
	_damage(20.0)
	if _wasted_t <= 0.0:
		print("FAIL wasted trigger")
		ok = false
	var guard := 0
	while _wasted_t > 0.0 and guard < 400:
		_update_wasted(0.02)
		guard += 1
	if hp != 100.0 or money >= money1:
		print("FAIL wasted respawn: hp=", hp, " money delta=", money - money1)
		ok = false

	# 11) плотность: пул машин/пешеходов переключается на лету, пробок нет
	traffic.set_density(2)
	peds.set_density(2)
	for i in 4:
		await get_tree().physics_frame
	if traffic.active_bots() != 30 or peds.active_count != 56:
		print("FAIL density high: ", traffic.active_bots(), "/", peds.active_count)
		ok = false
	for i in 420:
		await get_tree().physics_frame
	var moving := 0
	for j in 30:
		if absf(float(traffic.bots[j].speed)) > 4.0:
			moving += 1
	if moving < 12:
		print("FAIL traffic jam: едут ", moving, " из 30")
		ok = false
	traffic.set_density(0)
	peds.set_density(0)
	for i in 4:
		await get_tree().physics_frame
	if traffic.active_bots() != 8 or peds.active_count != 16:
		print("FAIL density low: ", traffic.active_bots(), "/", peds.active_count)
		ok = false

	# 12) сохранение/загрузка: полный круг через user://fga_save.json
	# (реальный сейв игрока бережём — восстанавливаем его после проверки)
	var save_backup: Variant = null
	if FileAccess.file_exists(SAVE_PATH):
		var bf := FileAccess.open(SAVE_PATH, FileAccess.READ)
		save_backup = bf.get_as_text()
		bf.close()
	money = 777
	hp = 66.0
	armor = 40.0
	var smsg: String = _do_save()
	if not smsg.begins_with("Сохранено"):
		print("FAIL save: ", smsg)
		ok = false
	money = 0
	hp = 100.0
	armor = 0.0
	var lmsg: String = _do_load()
	if not lmsg.begins_with("Загружено") or money != 777 or hp != 66.0 or armor != 40.0:
		print("FAIL load: ", lmsg, " money=", money, " hp=", hp, " armor=", armor)
		ok = false
	if save_backup != null:
		var rf := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		rf.store_string(save_backup)
		rf.close()
	else:
		var d := DirAccess.open("user://")
		if d != null and d.file_exists("fga_save.json"):
			d.remove("fga_save.json")

	print("SELFTEST ", "PASS" if ok else "FAIL")
	get_tree().quit()


func _setup_shot(n: int) -> void:
	player.frozen = true
	get_viewport().scaling_3d_scale = 1.0
	var pos: Vector3
	var look: Vector3
	match n:
		1:
			pos = city_data["spawn"] + Vector3(2.6, 2.2, 2.6)
			look = Vector3(-40.0, 6.0, -120.0)
		2:
			pos = Vector3(-180.0, 160.0, 240.0)
			look = Vector3(0.0, 0.0, 0.0)
		3:
			pos = Vector3(37.0, 2.6, 37.0)
			look = Vector3(23.0, 10.0, 23.0)
		4:
			pos = Vector3(-78.0, 2.4, 8.2)
			look = Vector3(0.0, 7.0, -140.0)
		5:
			pos = Vector3(23.0, 2.2, 4.0)
			look = Vector3(23.0, 16.0, -24.0)
		6:
			pos = Vector3(13.5, 1.9, 3.0)
			look = Vector3(5.5, 1.0, 10.5)
		7:
			pos = cars[0].position + Vector3(0.0, 2.7, 6.5)
			look = cars[0].position + Vector3(0.0, 1.0, -8.0)
		8:
			pos = Vector3(-150.0, 90.0, 190.0)
			look = Vector3(0.0, 8.0, 0.0)
		_:
			pos = city_data["spawn"] + Vector3(2.6, 2.2, 2.6)
			look = Vector3(-40.0, 6.0, -120.0)
	_shot_cam_pos = pos
	_shot_cam_look = look
	_shot = n
	if n == 8:
		# кадр главного меню: живой город за ним — фон
		_setup_main_menu()


func _save_shot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.open("res://").make_dir_recursive(".shots")
	img.save_png("res://.shots/shot_%d.png" % _shot)
	print("SHOT_SAVED=.shots/shot_%d.png" % _shot)
	get_tree().quit()


func _fps_tick() -> void:
	if _fps_warm < 120:
		_fps_warm += 1
		return
	var f := float(Engine.get_frames_per_second())
	_fps_n += 1
	_fps_sum += f
	_fps_min = minf(_fps_min, f)
	if _fps_n >= 600:
		print("FPS_AVG=%.1f" % (_fps_sum / _fps_n))
		print("FPS_MIN=%.1f" % _fps_min)
		print("DRAW_CALLS=%d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		print("WINDOW=%s" % str(DisplayServer.window_get_size()))
		_fps_phase = 1
		_fps_n = 0
		_fps_sum = 0.0
		_fps_warm = 0
		_adaptive = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		print("PHASE2_ADAPTIVE")


func _fps_phase2() -> void:
	if _fps_warm < 180:
		_fps_warm += 1
		return
	_fps_n += 1
	_fps_sum += Engine.get_frames_per_second()
	if _fps_n >= 1500:
		print("ADAPT_FPS_AVG=%.1f" % (_fps_sum / _fps_n))
		print("ADAPT_SCALE=%.2f" % _scale)
		get_tree().quit()


## Плавная подстройка внутреннего разрешения под частоту кадров.
func _adapt(delta: float) -> void:
	_adapt_t += delta
	_adapt_frames += 1
	if _adapt_t < 0.75:
		return
	var avg := float(_adapt_frames) / _adapt_t
	_adapt_t = 0.0
	_adapt_frames = 0
	if avg < 55.0 and _scale > SCALE_MIN:
		_scale = maxf(SCALE_MIN, _scale - 0.05)
		get_viewport().scaling_3d_scale = _scale
		_good_windows = 0
	elif avg > 58.5 and _scale < SCALE_MAX:
		_good_windows += 1
		if _good_windows >= 2:
			_scale = minf(SCALE_MAX, _scale + 0.05)
			get_viewport().scaling_3d_scale = _scale
			_good_windows = 0
	else:
		_good_windows = 0
