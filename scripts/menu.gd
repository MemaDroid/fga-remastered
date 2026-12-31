extends CanvasLayer
## Пауза-меню (Esc): «Продолжить», «Рестарт», «Выход» и подсказки
## по управлению. Свой CanvasLayer (layer 10) и PROCESS_MODE_ALWAYS —
## работает, пока дерево на паузе; весь мир честно замирает.
## Клавиатура: стрелки/Tab — выбор, Enter — активация, Esc — продолжить.

var on_continue := Callable()

var _first: Button


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func open() -> void:
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_first.grab_focus()


func resume() -> void:
	visible = false
	get_tree().paused = false
	if on_continue.is_valid():
		on_continue.call()


func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func quit() -> void:
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_ESCAPE:
		resume()
		get_viewport().set_input_as_handled()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

	var title := Label.new()
	title.text = "FGA CITY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", Color(0.95, 0.83, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	title.add_theme_constant_override("outline_size", 8)
	box.add_child(title)

	var sub := Label.new()
	sub.text = "ПАУЗА"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_color", Color(0.65, 0.68, 0.75))
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	sub.add_theme_constant_override("outline_size", 4)
	box.add_child(sub)

	_first = _btn("Продолжить", resume)
	box.add_child(_first)
	box.add_child(_btn("Рестарт", restart))
	box.add_child(_btn("Выход", quit))

	var hints := Label.new()
	hints.text = "\nУПРАВЛЕНИЕ\nПешком: WASD — движение · Shift — бег · Space — прыжок · ЛКМ — стрельба · F/E — сесть в машину\nВ машине: W/S — газ и тормоз · A/D — руль · Space — ручник (дрифт)\nT — время суток · P — плотность города (низкая/средняя/высокая)\nEsc — пауза · F11 — весь экран · F2 — свечение · F3 — FPS"
	hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hints.add_theme_font_size_override("font_size", 14)
	hints.add_theme_color_override("font_color", Color(0.72, 0.76, 0.84))
	hints.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	hints.add_theme_constant_override("outline_size", 4)
	box.add_child(hints)


func _btn(text: String, handler: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(260, 46)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_color_override("font_color", Color(0.9, 0.92, 0.95))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	b.add_theme_color_override("font_focus_color", Color(1, 1, 1))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.11, 0.92)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	var sb_h := StyleBoxFlat.new()
	sb_h.bg_color = Color(0.16, 0.18, 0.24, 0.95)
	sb_h.set_corner_radius_all(6)
	sb_h.set_content_margin_all(10)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb_h)
	b.add_theme_stylebox_override("pressed", sb_h)
	b.add_theme_stylebox_override("focus", sb_h)
	b.pressed.connect(handler)
	return b
