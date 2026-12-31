extends Control
## Прицел: четыре штриха и точка, рисуется в _draw — без текстур.


func _draw() -> void:
	var c := size * 0.5
	var col := Color(1, 1, 1, 0.85)
	draw_line(c - Vector2(8, 0), c - Vector2(2.5, 0), col, 1.5)
	draw_line(c + Vector2(8, 0), c + Vector2(2.5, 0), col, 1.5)
	draw_line(c - Vector2(0, 8), c - Vector2(0, 2.5), col, 1.5)
	draw_line(c + Vector2(0, 8), c + Vector2(0, 2.5), col, 1.5)
	draw_circle(c, 1.1, col)
