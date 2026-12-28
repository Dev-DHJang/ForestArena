extends Node2D
## Pure presentation. Positions arrive from the simulation, never from interpolated sprites.
const GOLD := Color("ffb32b")
const MINT := Color("64ffe4")
const IVORY := Color("ffffde")
var sparks: Array[Dictionary] = []
var camera: Camera2D
var reduced := false
var _epoch := -1
var _sequence := -1
var _shake := Vector2.ZERO
var _shake_age := 0.0

func reset() -> void:
	sparks.clear()
	_shake = Vector2.ZERO
	if is_instance_valid(camera): camera.offset = Vector2.ZERO
	queue_redraw()

func play_combat_event(id: StringName, payload: Dictionary) -> void:
	var epoch := int(payload.get("epoch", -1))
	var sequence := int(payload.get("event_seq", -1))
	if epoch < _epoch or (epoch == _epoch and sequence <= _sequence): return
	if epoch != _epoch: reset()
	_epoch = epoch
	_sequence = sequence
	var dust: bool = id == &"land" and payload.get("hard", false) == true
	if not dust and (id != &"hit_resolved" or payload.get("result") not in ["HIT", "ARMOR", "BLOCK", "PERFECT_GUARD"]): return
	var point: Dictionary = payload.get("point", {})
	if not point.has("x") or not point.has("y"): return
	var p := Vector2(point.x, point.y)
	var axis: Dictionary = payload.get("direction", {})
	var dir := Vector2(axis.get("x", 0.0), axis.get("y", -1.0)).normalized()
	if not p.is_finite() or not dir.is_finite(): return
	var power := clampi(int(payload.get("power", 1)), 1, 4)
	var guard: bool = payload.get("result") in ["BLOCK", "PERFECT_GUARD"]
	sparks.append({"p":p, "dir":dir, "power":power, "guard":guard, "age":0.0, "dust":dust})
	if sparks.size() > 32: sparks.pop_front()
	if not reduced and power >= 3:
		_shake = dir * (4.0 if power == 4 else 2.7)
		_shake_age = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	if reduced: _shake = Vector2.ZERO
	if not _shake.is_zero_approx():
		_shake_age += delta * 60.0
		if _shake_age >= 8.0: _shake = Vector2.ZERO
	if is_instance_valid(camera):
		camera.offset = _shake * (cos(_shake_age * 2.55) * exp(-0.49 * _shake_age))
	if sparks.is_empty(): return
	for i: int in range(sparks.size()-1, -1, -1):
		sparks[i].age += delta * 60.0
		if sparks[i].age >= 8.0 + sparks[i].power: sparks.remove_at(i)
	queue_redraw()

func _draw() -> void:
	for spark: Dictionary in sparks: draw_spark(self, spark, reduced)


## The lab advances the same artwork one tick at a time for A/B playback.
static func draw_spark(canvas: CanvasItem, e: Dictionary, reduce: bool) -> void:
	var p: Vector2 = e.p
	var t: float = clampf(e.age / (8.0 + e.power), 0.0, 1.0)
	var fade := 1.0 - t
	# A subpixel triangle can collapse to a line at world coordinates.
	if fade < 0.04: return
	var tint := MINT if e.guard else GOLD
	if e.dust:
		if reduce: return
		for i: int in range(-3, 4):
			var puff := p + Vector2(i * (6 + 15*t), -t * (27 - abs(i)*5))
			canvas.draw_circle(puff, (8 + abs(i))*fade, Color("ffe6b9", 0.64*fade))
		return
	if reduce:
		canvas.draw_arc(p, 11, 0, PI if e.guard else TAU, 18, Color(tint, fade), 2, true)
		return
	var power: int = e.power
	var axis: Vector2 = e.dir
	var radius := 11.0 + power * 5.5
	var wave := radius * (0.42 + 1.25 * (1.0 - fade*fade))
	if e.guard:
		var angle := axis.angle() + PI
		canvas.draw_arc(p, wave, angle-1.32, angle+1.32, 24, Color("064757", fade), 7*fade, true)
		canvas.draw_arc(p, wave, angle-1.32, angle+1.32, 24, Color(MINT, fade), 4*fade, true)
		canvas.draw_arc(p, wave*0.77, angle-0.95, angle+0.95, 18, Color(IVORY, fade), 2*fade, true)
		if power < 4: return
	canvas.draw_arc(p, wave, 0, TAU, 36, Color(tint, 0.75*fade), 2.5*fade, true)
	# Longer forward ray reads as direction even on a still frame.
	for i: int in 10:
		var ray := axis.rotated(i*TAU/10 + sin(i*7.1)*0.14)
		var span := 2.0 if i == 0 else (1.27 if i%2 else 0.73)
		var base := p + ray * (radius * t * span)
		var tip := base + ray * (radius * span * fade)
		var side := ray.orthogonal() * (1.8 + power*0.85) * fade
		canvas.draw_primitive(PackedVector2Array([base+side, tip, base-side]), PackedColorArray([Color(tint, fade)]), PackedVector2Array())
		canvas.draw_line(base, tip.lerp(base, 0.26), Color(IVORY, fade), 1.8*fade, true)
		if i%2 and power >= 3:
			canvas.draw_circle(tip + ray * t*19, 2.5*fade, Color(IVORY, fade))
	if t < 0.48: canvas.draw_circle(p, radius * (0.48-t), IVORY)
