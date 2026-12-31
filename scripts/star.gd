extends Control
## Звезда розыска для HUD: рисуется полигоном — без шрифтов и текстур.
## filled=false — тусклый контур, filled=true — жёлтая звезда.

var filled := false
var color := Color(1.0, 0.83, 0.25)


func _draw() -> void:
	var c := size * 0.5
	var r_out := minf(size.x, size.y) * 0.46
	var r_in := r_out * 0.42
	var pts := PackedVector2Array()
	for i in 10:
		var ang := -PI * 0.5 + i * PI * 0.2
		var r := r_out if i % 2 == 0 else r_in
		pts.push_back(c + Vector2(cos(ang), sin(ang)) * r)
	if filled:
		draw_polygon(pts, PackedColorArray([color]))
	else:
		var loop := pts.duplicate()
		loop.push_back(pts[0])
		draw_polyline(loop, Color(1, 1, 1, 0.16), 1.5)
