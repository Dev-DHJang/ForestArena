extends RefCounted
## Fixed-tick held-cloth envelope in world units relative to the feet.
## Each six-tick swing sweeps a fan from shoulder height over the crown.
const PULSE_TICKS := 6
const BANDS := 12

static func tip(body: Vector2, tick: float) -> Vector2:
	var phase := fposmod(tick, 2.0 * PULSE_TICKS) / PULSE_TICKS
	var angle := PI * phase
	var shoulder_y := -body.y * 0.55
	return Vector2(2.0 * body.x * cos(angle), shoulder_y - (1.5 * body.y + shoulder_y) * absf(sin(angle)))

static func swept_boxes(body: Vector2, foot_y: float) -> Array[Rect2]:
	# Resolve the area the cloth traversed since the preceding pulse. Horizontal
	# slices follow the ellipse instead of hitting its empty upper corners.
	var boxes: Array[Rect2] = []
	var shoulder := -0.55 * body.y
	var half_width := 2.0 * body.x
	var rise := 1.5 * body.y + shoulder
	for band in BANDS:
		var fraction := float(band) / BANDS
		var width := half_width * sqrt(1.0 - fraction * fraction)
		var y := foot_y + shoulder - rise * float(band + 1) / BANDS
		boxes.append(Rect2(-width, y, width * 2.0, rise / BANDS))
	return boxes
