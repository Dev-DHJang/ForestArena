extends Node2D
## No physics or playback clock. The laboratory advances this drawing once per simulation step.
const Rig = preload("res://scripts/combat_lab/puppet_pose.gd")
const S = FighterController.State
const INK := Color("162634")
const SHADE := Color("8b4827")
const HONEY := Color("dc8e45")
const MAPLE := Color("ffd28a")
const LIGHT := Color("fff4c6")
const DARK := Color("103e49")
const TEAL := Color("06767b")
const EDGE := Color("47ccb5")
const EMBER := Color("f26227")
const BRASS := Color("ffae38")
const BANDS := [
	Color("ff8937"), Color("ff5346"), Color("64deff"), Color("f9ec5b"),
	Color("90eb49"), Color("689aff"), Color("f77afe"), Color("acd375"),
	Color("c898ff"), Color("fff8df"), Color("63ffbd"), Color("fb6d98"),
]

var set_index := 0
var enhanced := true
var _fighter: FighterController
var _pose: Rig.Pose
var _tick := 0
var _stride := 0.0
var _state := -1
var _age := 0
var _hit_age := 100
var _hold := 0
var _recoil := Vector2.LEFT


func _ready() -> void:
	_fighter = get_parent() as FighterController
	_fighter.presentation_reset.connect(_reset)
	_reset()


func _reset() -> void:
	_tick = 0
	_stride = 0
	_state = -1
	_hold = 0
	_hit_age = 100
	_recoil = Vector2.LEFT
	position.y = _fighter.ground_contact_offset_y()
	_sample()


func impact(ticks: int, direction: Vector2, receiving: bool) -> void:
	if receiving:
		_recoil = direction.normalized()
		_hit_age = 0
	# Snapshot the contact pose locally. The fighter's root keeps moving throughout.
	_sample()
	_hold = ticks if enhanced else 0


func release_pose() -> void:
	_hold = 0
	_sample()


func advance_visual() -> void:
	_tick += 1
	_hit_age += 1
	_age = _age + 1 if _state == _fighter.state else 0
	_state = _fighter.state
	if _state == S.RUN:
		_stride = fmod(_stride + absf(_fighter.velocity.x) * TAU / (60.0 * 102.0), TAU)
	if _hold > 0 and enhanced and not _fighter.ring_out_hidden and _state not in [S.RING_OUT, S.DEAD]:
		_hold -= 1
		return
	_hold = 0
	_sample()


func _sample() -> void:
	visible = not _fighter.ring_out_hidden and _fighter.state != S.RING_OUT
	_pose = Rig.sample(_fighter, set_index, _tick, _stride, _age, _recoil, _hit_age)
	scale = Vector2(_fighter.facing, 1)
	queue_redraw()


func _draw() -> void:
	var p := _pose
	if p == null:
		return
	var shoulders := p.hips + Vector2(0, -23).rotated(p.lean)
	var neck := p.hips + Vector2(0, -53).rotated(p.lean)
	var far := shoulders + Vector2(11, 0).rotated(p.lean)
	var near := shoulders + Vector2(-11, 0).rotated(p.lean)
	var lead := shoulders + p.front
	var rear := shoulders + p.rear
	if _fighter.is_on_floor():
		draw_set_transform(Vector2(0, -1), 0, Vector2(1, 0.13))
		draw_circle(Vector2.ZERO, 32, Color(0.03, 0.07, 0.12, 0.35), true, -1, true)
	_leg(p.hips + Vector2(6, 0), p.lead_ankle)
	_leg(p.hips - Vector2(6, 0), p.back_ankle)
	var far_elbow := _arm(far, lead)
	_chest(p.hips, p.lean, p.turned)
	_head(neck, p)
	_glove(lead, far_elbow)
	var near_elbow := _arm(near, rear)
	_glove(rear, near_elbow)


# Solve the midpoint of two equal links in the drawing plane. For folded arms,
# allow foreshortening so the elbow remains behind the wrist as it turns inward.
func _hinge(a: Vector2, b: Vector2, length: float, leg: bool) -> Vector2:
	var axis := b - a
	var offset := sqrt(maxf(0, length * length - axis.length_squared() * 0.25))
	var normal := axis.orthogonal().normalized()
	var center := (a + b) * 0.5
	if leg:
		var knee := center + normal * offset
		knee.y = minf(-8.0, knee.y)
		return knee
	var raised := smoothstep(4, 24, -axis.y)
	var tucked := Vector2(-0.74, 0.67).lerp(Vector2(-0.9, -0.1), raised)
	var bend := tucked.lerp(-normal, smoothstep(0, 18, axis.x))
	return center + bend * offset


func _limb(a: Vector2, b: Vector2, radius: float) -> void:
	draw_set_transform(a, (b - a).angle())
	var end := Vector2(a.distance_to(b), 0)
	_stroke(Vector2.ZERO, end, INK, radius * 2 + 3)
	_stroke(Vector2.ZERO, end, HONEY, radius * 2)
	_stroke(Vector2(0, -1), end - Vector2(0, 1), MAPLE, radius * 0.95)


func _joint(center: Vector2) -> void:
	draw_set_transform(center)
	_dot(0, 0, 6.4, INK)
	_dot(0, 0, 4.8, SHADE)
	_dot(0, -0.8, 3.7, HONEY)
	_dot(0, 0, 1.9, INK)


func _leg(hip: Vector2, ankle: Vector2) -> void:
	var knee := _hinge(hip, ankle, 17, true)
	_limb(hip, knee, 5)
	_limb(knee, ankle, 5.4)
	_joint(knee)
	var tilt := clampf((knee.x - ankle.x) * 0.030, -0.65, 0.65) if ankle.y < -8 else 0.0
	if ankle.x - hip.x > 27 and ankle.y < hip.y:
		tilt = -1.2
	draw_set_transform(ankle, tilt)
	_capsule(Vector2(-3, -1), Vector2(7, 0), 7, INK)
	_capsule(Vector2(-3, -1), Vector2(7, 0), 5.5, TEAL)
	_capsule(Vector2(-3, -3), Vector2(5, -3), 2, EDGE)
	_stroke(Vector2(-7, 3), Vector2(11, 3), DARK, 4.0)
	_stroke(Vector2(-7, 4), Vector2(11, 4), BRASS, 1.8)


func _arm(shoulder: Vector2, glove: Vector2) -> Vector2:
	var elbow := _hinge(shoulder, glove, 18, false)
	_limb(shoulder, elbow, 5.5)
	_limb(elbow, glove, 5.0)
	_joint(elbow)
	draw_set_transform(shoulder)
	_dot(0, 0, 8, INK)
	_dot(0, 0, 6, TEAL)
	_dot(-1, -1, 4, EDGE)
	_dot(0, 0, 2, DARK)
	return elbow


func _glove(center: Vector2, elbow: Vector2) -> void:
	draw_set_transform(center, (center - elbow).angle())
	_capsule(Vector2(-10, -5), Vector2(-10, 5), 5, INK)
	_capsule(Vector2(-10, -5), Vector2(-10, 5), 3.2, BANDS[set_index])
	_stroke(Vector2(-10, -6), Vector2(-10, -3), LIGHT, 2)
	_capsule(Vector2(0, -3), Vector2(1, 3), 9.8, INK)
	_capsule(Vector2(0, -3), Vector2(1, 3), 8, DARK)
	_capsule(Vector2(0, -4), Vector2(2, 2), 7, TEAL)
	# Folded thumb and raised striking surface.
	_dot(-3, 6, 5.6, INK)
	_dot(-3, 6, 4, TEAL)
	_dot(-4, 5, 2, EDGE)
	_capsule(Vector2(3, -5), Vector2(6, 2), 4, EMBER)
	_capsule(Vector2(3, -6), Vector2(6, 1), 3, BRASS)
	_stroke(Vector2(1, -7), Vector2(4, -6), LIGHT, 2)
	_stroke(Vector2(-5, -6), Vector2(-1, -9), EDGE, 2)


func _chest(hip: Vector2, lean: float, turned: bool) -> void:
	draw_set_transform(hip, lean)
	_capsule(Vector2(-5, -1), Vector2(6, -1), 9, INK)
	_capsule(Vector2(-5, -1), Vector2(6, -1), 7, SHADE)
	_capsule(Vector2(-5, -3), Vector2(6, -3), 5, HONEY)
	_capsule(Vector2(0, -12), Vector2(0, -22), 15.2, INK)
	_capsule(Vector2(0, -12), Vector2(0, -22), 13.2, DARK)
	_dot(0, -21, 13.2, TEAL)
	_stroke(Vector2(-9, -12), Vector2(8, -10), EDGE, 2.5)
	if turned:
		_dot(0, -18, 9, SHADE)
		_dot(0, -18, 7, BRASS)
		_dot(0, -20, 3.2, INK)
		_stroke(Vector2(0, -19), Vector2(0, -13), INK, 3)
	else:
		_dot(3, -16, 12.5, INK)
		_dot(3, -16, 11, EMBER)
		_dot(3, -16, 8, LIGHT)
		_dot(3, -16, 4, EMBER)
		_dot(2, -17, 1.5, BRASS)


func _head(center: Vector2, p: Rig.Pose) -> void:
	draw_set_transform(center, p.lean * 0.85)
	_capsule(Vector2(-4, 0), Vector2(4, 0), 21.4, INK)
	_capsule(Vector2(-4, 0), Vector2(4, 0), 19.4, SHADE)
	_capsule(Vector2(-4, -1), Vector2(4, -1), 18.3, HONEY)
	_capsule(Vector2(-1, -2), Vector2(5, -2), 16.5, MAPLE)
	# Curved grain on the end of the carved block.
	draw_arc(Vector2(-2, 7), 22, -2.27, -1.09, 14, LIGHT, 2.2, true)
	draw_arc(Vector2(-4, 17), 28, -2.07, -1.48, 10, HONEY, 1.3, true)
	draw_arc(Vector2(-3, -14), 24, 1.98, 2.33, 8, SHADE, 1.2, true)
	draw_arc(Vector2(-3, -14), 28, 1.82, 2.18, 8, SHADE, 1.2, true)
	if p.turned:
		return
	var blink := not p.focused and _tick % 153 > 147
	for side: int in [-1, 1]:
		var x := 4.5 + side * 8.8
		if blink:
			_stroke(Vector2(x - 2, 2), Vector2(x + 2, 2), INK, 2)
		elif p.startled:
			_dot(x, 1, 5, INK)
			_dot(x, 0.5, 3.3, LIGHT)
			_dot(x, 0.5, 1.8, INK)
		else:
			_capsule(Vector2(x, -1.5), Vector2(x, 3), 2.8, INK)
			_dot(x + 0.7, -1.4, 1.1, Color.WHITE)
		if p.focused and not p.startled:
			_stroke(Vector2(x - 3 * side, -5), Vector2(x + 3 * side, -8), INK, 2.3)
		_stroke(Vector2(x + side, 7), Vector2(x + 4 * side, 7), EMBER, 1.6)
	if p.startled:
		_dot(5, 9, 3, INK)
	else:
		draw_arc(Vector2(5, 5), 4.3, 0.67, 2.47, 8, INK, 1.8, true)


func _dot(x: float, y: float, radius: float, color: Color) -> void:
	draw_circle(Vector2(x, y), radius, color, true, -1, true)


func _stroke(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	draw_line(a, b, color, width, true)


func _capsule(a: Vector2, b: Vector2, radius: float, color: Color) -> void:
	_stroke(a, b, color, 2 * radius)
	_dot(a.x, a.y, radius, color)
	_dot(b.x, b.y, radius, color)
