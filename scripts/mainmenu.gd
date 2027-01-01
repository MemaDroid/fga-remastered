extends CanvasLayer
## Главное меню при запуске: «Играть», «Сохранить», «Загрузить»,
## выбор персонажа и «Выход». Мир за меню не останавливается —
## живой город сам себе фон. Сохранение — user://fga_save.json.

var on_play := Callable()
var on_save := Callable()   # () -> String (сообщение о результате)
var on_load := Callable()   # () -> String
var on_look := Callable()   # (int) -> void
var looks: Array = []

var _save_label: Label
var _look_buttons: Array = []


## Список внешностей передаётся ДО add_child: в _ready() по нему
## строятся кнопки выбора персонажа.
func set_looks(arr: Array) -> void:
	looks = arr


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func open(save_text: String) -> void:
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_save_label.text = save_text


func close() -> void:
	visible = false


func highlight_look(idx: int) -> void:
	for i in _look_buttons.size():
		_look_buttons[i].modulate = Color(1.25, 1.2, 0.85) if i == idx else Color(1, 1, 1)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.05, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	center.add_child(box)

	var title := Label.new()
	title.text = "FGA CITY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 54)
	title.add_theme_color_override("font_color", Color(0.95, 0.83, 0.35))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	title.add_theme_constant_override("outline_size", 9)
	box.add_child(title)

	var sub := Label.new()
	sub.text = "ночной город · мини-GTA"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_color", Color(0.66, 0.7, 0.78))
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	sub.add_theme_constant_override("outline_size", 4)
	box.add_child(sub)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	box.add_child(gap)

	var play := _btn("Играть", 280, 22)
	play.pressed.connect(_play)
	box.add_child(play)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	var save := _btn("Сохранить", 135, 18)
	save.pressed.connect(_save)
	row.add_child(save)
	var load := _btn("Загрузить", 135, 18)
	load.pressed.connect(_load)
	row.add_child(load)

	_save_label = Label.new()
	_save_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_label.add_theme_font_size_override("font_size", 13)
	_save_label.add_theme_color_override("font_color", Color(0.55, 0.8, 0.6))
	_save_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_save_label.add_theme_constant_override("outline_size", 4)
	box.add_child(_save_label)

	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 10)
	box.add_child(gap2)

	var who := Label.new()
	who.text = "ПЕРСОНАЖ"
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	who.add_theme_font_size_override("font_size", 13)
	who.add_theme_color_override("font_color", Color(0.66, 0.7, 0.78))
	who.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	who.add_theme_constant_override("outline_size", 4)
	box.add_child(who)

	var looks_row := HBoxContainer.new()
	looks_row.add_theme_constant_override("separation", 10)
	looks_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(looks_row)
	for i in looks.size():
		var lk: Dictionary = looks[i]
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 6)
		looks_row.add_child(cell)
		var sw := ColorRect.new()
		sw.color = lk["jacket"]
		sw.custom_minimum_size = Vector2(16, 16)
		cell.add_child(sw)
		var b := _btn(str(lk["name"]), 108, 17)
		b.pressed.connect(_pick_look.bind(i))
		cell.add_child(b)
		_look_buttons.push_back(b)

	var gap3 := Control.new()
	gap3.custom_minimum_size = Vector2(0, 10)
	box.add_child(gap3)

	var quit := _btn("Выход", 280, 18)
	quit.pressed.connect(get_tree().quit)
	box.add_child(quit)

	var hints := Label.new()
	hints.text = "WASD — движение · Shift — бег · ЛКМ — огонь · F/E — машина · T — время суток · P — плотность · Esc — пауза"
	hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hints.add_theme_font_size_override("font_size", 12)
	hints.add_theme_color_override("font_color", Color(0.6, 0.63, 0.7))
	hints.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	hints.add_theme_constant_override("outline_size", 4)
	box.add_child(hints)


func _play() -> void:
	if on_play.is_valid():
		on_play.call()


func _save() -> void:
	if on_save.is_valid():
		_save_label.text = str(on_save.call())


func _load() -> void:
	if on_load.is_valid():
		_save_label.text = str(on_load.call())


func _pick_look(i: int) -> void:
	if on_look.is_valid():
		on_look.call(i)


func _btn(text: String, w: int, fs: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 44)
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", Color(0.9, 0.92, 0.95))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	b.add_theme_color_override("font_focus_color", Color(1, 1, 1))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.11, 0.92)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	var sb_h := StyleBoxFlat.new()
	sb_h.bg_color = Color(0.16, 0.18, 0.24, 0.95)
	sb_h.set_corner_radius_all(6)
	sb_h.set_content_margin_all(8)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb_h)
	b.add_theme_stylebox_override("pressed", sb_h)
	b.add_theme_stylebox_override("focus", sb_h)
	return b
