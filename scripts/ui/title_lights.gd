extends Control

var elapsed := 0.0

func _process(delta: float) -> void:
	elapsed += delta
	queue_redraw()

func _draw() -> void:
	for i in 28:
		var pos := size * Vector2(fposmod(i * 0.618, 1.0), fposmod(i * 0.371 - elapsed * 0.024, 0.84))
		pos.x += sin(i + elapsed * 0.55) * 14.0
		var sparkle := maxf(0.0, sin(i * 3.6 + elapsed * 1.3))
		draw_circle(pos, 5.5, Color(1.0, 0.93, 0.42, 0.18 * sparkle), true, -1, true)
		draw_circle(pos, 2.0, Color(1.0, 0.99, 0.83, 0.94 * sparkle), true, -1, true)
