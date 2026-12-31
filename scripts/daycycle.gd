extends RefCounted
## Время суток: День → Закат → Ночь (клавиша T в main.gd). Переход
## плавный (~2.6 с): интерполируем солнце, ambient, туман, небо,
## окна, фонари, неон и фары. Ни одного нового источника света и
## ни одной новой тени — тот же один DirectionalLight3D, что и раньше,
## так что FPS на встроенной графике не проседает.

const NAMES := ["День", "Закат", "Ночь"]
const BLEND := 2.6

# Параметры одного состояния: солнце/ambient/туман/небо/окна/фонари.
const PRESETS := [
	{ # день
		"sun_dir": Vector3(0.32, -0.85, 0.42), "sun_col": Color(1.0, 0.97, 0.9), "sun_energy": 1.35,
		"amb": Color(0.5, 0.56, 0.68), "amb_e": 0.85,
		"fog": Color(0.55, 0.6, 0.68), "fog_d": 0.0035, "fog_sky": 0.6,
		"zen": Color(0.22, 0.42, 0.78), "hor": Color(0.66, 0.74, 0.86), "belowc": Color(0.42, 0.45, 0.5),
		"glow": Color(0, 0, 0), "glow_dir": Vector3(0.8716, 0, -0.4902),
		"stars": 0.0, "moon": 0.0,
		"sun_toward": Vector3(-0.32, 0.85, -0.42), "sun_disc": Color(1.0, 0.98, 0.9), "sun_glow": 3.0,
		"window": 0.05, "lamp": 0.0, "cone": 0.0, "head": 0.0, "neon": 0.7, "lights": 0.0,
	},
	{ # закат
		"sun_dir": Vector3(0.82, -0.16, 0.3), "sun_col": Color(1.0, 0.5, 0.28), "sun_energy": 1.1,
		"amb": Color(0.42, 0.3, 0.26), "amb_e": 0.62,
		"fog": Color(0.34, 0.2, 0.16), "fog_d": 0.0052, "fog_sky": 0.55,
		"zen": Color(0.075, 0.075, 0.19), "hor": Color(0.62, 0.28, 0.16), "belowc": Color(0.16, 0.1, 0.1),
		"glow": Color(0.95, 0.38, 0.12), "glow_dir": Vector3(-0.82, 0, -0.3),
		"stars": 0.35, "moon": 0.25,
		"sun_toward": Vector3(-0.82, 0.16, -0.3), "sun_disc": Color(1.0, 0.55, 0.3), "sun_glow": 1.6,
		"window": 0.55, "lamp": 0.5, "cone": 0.08, "head": 2.5, "neon": 2.0, "lights": 1.0,
	},
	{ # ночь (исходный вид игры)
		"sun_dir": Vector3(0.42, -0.74, 0.53), "sun_col": Color(0.62, 0.7, 0.95), "sun_energy": 0.8,
		"amb": Color(0.36, 0.42, 0.55), "amb_e": 0.7,
		"fog": Color(0.075, 0.095, 0.14), "fog_d": 0.0065, "fog_sky": 0.4,
		"zen": Color(0.01, 0.016, 0.045), "hor": Color(0.075, 0.065, 0.11), "belowc": Color(0.03, 0.032, 0.05),
		"glow": Color(0.45, 0.16, 0.06), "glow_dir": Vector3(0.8716, 0, -0.4902),
		"stars": 1.0, "moon": 1.0,
		"sun_toward": Vector3(-0.42, 0.74, -0.53), "sun_disc": Color(0, 0, 0), "sun_glow": 0.0,
		"window": 1.0, "lamp": 1.0, "cone": 0.14, "head": 6.0, "neon": 3.2, "lights": 1.0,
	},
]

var sun: DirectionalLight3D
var env: Environment
var sky_mat: ShaderMaterial
var mats := {}
var traffic
var lights_cb := Callable()   # main: включить/выключить фары машины игрока

var mode := 2                 # стартуем с ночи — прежний вид города
var _from := {}
var _cur := {}
var _t := 1.0
var _lights := true


## Нужны ли фары машин сейчас (закат/ночь).
func night_lights() -> bool:
	return _lights


func setup(p_sun: DirectionalLight3D, p_env: Environment, p_sky: ShaderMaterial,
		p_mats: Dictionary, p_traffic) -> void:
	sun = p_sun
	env = p_env
	sky_mat = p_sky
	mats = p_mats
	traffic = p_traffic
	_cur = PRESETS[mode].duplicate()
	_from = _cur.duplicate()
	_apply(_cur)


## Следующее состояние; возвращает его название для подсказки.
func next() -> String:
	mode = (mode + 1) % 3
	_from = _cur.duplicate()
	_t = 0.0
	return NAMES[mode]


func update(delta: float, player_pos: Vector3) -> void:
	if _t < 1.0:
		_t = minf(1.0, _t + delta / BLEND)
		var e := _t * _t * (3.0 - 2.0 * _t)
		_cur = _lerp(_from, PRESETS[mode], e)
		_apply(_cur)
	# «луна»/солнце (и его теневая камера) ходит за игроком
	var dir: Vector3 = _cur["sun_dir"]
	sun.global_position = player_pos - dir * 40.0
	sun.look_at(sun.global_position + dir)


func _lerp(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for key in a:
		var va: Variant = a[key]
		var vb: Variant = b[key]
		if va is Color:
			out[key] = (va as Color).lerp(vb, t)
		elif va is Vector3:
			out[key] = (va as Vector3).lerp(vb, t).normalized()
		else:
			out[key] = lerpf(float(va), float(vb), t)
	return out


func _apply(p: Dictionary) -> void:
	sun.light_color = p["sun_col"]
	sun.light_energy = p["sun_energy"]
	env.ambient_light_color = p["amb"]
	env.ambient_light_energy = p["amb_e"]
	env.fog_light_color = p["fog"]
	env.fog_density = p["fog_d"]
	env.fog_sky_affect = p["fog_sky"]
	sky_mat.set_shader_parameter("zenith", p["zen"])
	sky_mat.set_shader_parameter("horizon", p["hor"])
	sky_mat.set_shader_parameter("below", p["belowc"])
	sky_mat.set_shader_parameter("glow_col", p["glow"])
	sky_mat.set_shader_parameter("glow_dir", p["glow_dir"])
	sky_mat.set_shader_parameter("stars", p["stars"])
	sky_mat.set_shader_parameter("moon", p["moon"])
	sky_mat.set_shader_parameter("sun_dir", p["sun_toward"])
	sky_mat.set_shader_parameter("sun_col", p["sun_disc"])
	sky_mat.set_shader_parameter("sun_glow", p["sun_glow"])
	mats["build"].set_shader_parameter("window_glow", p["window"])
	mats["ground"].set_shader_parameter("lamp_boost", p["lamp"])
	mats["side"].set_shader_parameter("lamp_boost", p["lamp"])
	mats["grass"].set_shader_parameter("lamp_boost", p["lamp"])
	mats["cone"].set_shader_parameter("cone_alpha", p["cone"])
	mats["neon"].set_shader_parameter("strength", p["neon"])
	mats["head"].emission_energy_multiplier = p["head"]
	# фары всех машин — только при смене состояния
	var want_lights := float(p["lights"]) > 0.5
	if want_lights != _lights:
		_lights = want_lights
		traffic.set_lights(want_lights)
		if lights_cb.is_valid():
			lights_cb.call(want_lights)
