extends Node2D
## Read-only attack paths. Hit detection remains in FighterController.
const Reach := preload("res://scripts/attack_reach_trail.gd")
const ClawPaths := preload("res://scripts/claw_attack_paths.gd")
const Sweep := preload("res://scripts/scarf_sweep_geometry.gd")
const ScarfPaths := preload("res://scripts/scarf_attack_paths.gd")
const SCARF_TEXTURE_ID := "fa.ui.menu.v07.character.ja-hyun"
# The fallback coordinates below were inspected only on these exact drawings.
const LEGACY_ANCHOR_HASHES := {
	&"attack_air_heavy": "7099bc4b8d712d55fe3f02aa32fa45a968ded610d2e38941676d76d0548053f7",
	&"special_scarf_sweep": "60154607d07cfc1c948af936f5783541c722e5fec410c2224b4986a007912928",
	&"special_neutral": "681d4d2d977da5a8741696d81de7d85b076457b0bebc2086232a1d27ef280b3a",
	&"attack_air_light": "6ef21a90fdad3abf51c719870dcb04bf18bc0499309ddd1bbb9a50d443149bca",
}
# Cross-sections of the ACTUAL worn left scarf in the approved concept (1086×1448).
# UVs sample the blue cloth, white print and charcoal tip; no new scarf artwork.
const SCARF_LEFT := [Vector2(270,535), Vector2(220,543), Vector2(153,565), Vector2(95,603), Vector2(53,658), Vector2(80,704)]
const SCARF_RIGHT := [Vector2(278,548), Vector2(221,550), Vector2(175,582), Vector2(148,625), Vector2(125,682), Vector2(113,742)]
# Pixel anchors belong to the displayed 128px cells, not combat coordinates.
const AIR_HAND := [Vector2(61,29),Vector2(62,32),Vector2(69,22),Vector2(71,23),Vector2(69,79),Vector2(68,78),Vector2(69,85),Vector2(74,87),Vector2(69,94),Vector2(69,93),Vector2(53,45),Vector2(47,47),Vector2(58,38),Vector2(60,41),Vector2(50,55),Vector2(51,58)]
const SWEEP_COLLAR := [Vector2(58,84),Vector2(58,84),Vector2(58,84),Vector2(61,85),Vector2(53,84),Vector2(59,84),Vector2(60,87),Vector2(66,88),Vector2(61,86),Vector2(59,85),Vector2(57,84),Vector2(59,86),Vector2(59,85),Vector2(58,85),Vector2(58,85),Vector2(58,85)]
const SWEEP_TIPS := [[Vector2(38,95),Vector2(68,94)],[Vector2(38,97),Vector2(80,99)],[Vector2(45,102),Vector2(37,71)],[Vector2(35,73),Vector2(95,70)],[Vector2(10,94),Vector2(112,84)],[Vector2(43,85),Vector2(90,106)],[Vector2(27,94),Vector2(90,109)],[Vector2(37,87),Vector2(39,106)],[Vector2(36,67),Vector2(94,69)],[Vector2(25,70),Vector2(94,73)],[Vector2(13,81),Vector2(107,88)],[Vector2(33,80),Vector2(91,95)],[Vector2(27,65),Vector2(104,65)],[Vector2(43,95),Vector2(81,95)],[Vector2(38,95),Vector2(70,94)],[Vector2(38,95),Vector2(70,94)]]
var fighter: FighterController
var reduced := false
var _last_edge := {}
var _cast := -1
var sprite: AnimatedSprite2D
# Supplied by the read-only presentation for the exact hashed artwork entry.
var frame_anchors: Array = []
var phase_frame_ranges: Array = []
var sweep_history: Array[int] = []
var artwork_sha256 := ""
# Optional client display clock; never written back into the fighter.
var presentation_phase_tick := -1
var _scarf: Texture2D
# Canvas commands hold RIDs: retain mesh resources until the next redraw.
var _meshes: Array[ArrayMesh] = []
var _streak_indices := PackedInt32Array()
var _indexed_vertices := 0
var _cloth_clock_ticks := -1.0

func _ready() -> void:
	# Draw range accents after the authored weapon. Geometry inspection and
	# animation sampling alone never issue commands to the renderer.
	draw.connect(_draw_reach)

func _process(_delta: float) -> void:
	queue_redraw()

func _attack_tick() -> int:
	return presentation_phase_tick if presentation_phase_tick >= 0 else fighter.attack_phase_tick

func effect_envelope() -> Vector2:
	# x: normalised sweep time; y: opacity. Recovery has a brief diminishing tail.
	if fighter == null or fighter.active_attack == null: return Vector2.ZERO
	var attack := fighter.active_attack
	match fighter.state:
		FighterController.State.ATTACK_STARTUP:
			return Vector2(float(_attack_tick()) / maxi(attack.startup_ticks, 1), 0.65)
		FighterController.State.ATTACK_ACTIVE:
			return Vector2(float(_attack_tick()) / maxi(attack.active_ticks - 1, 1), 1.0)
		FighterController.State.ATTACK_RECOVERY:
			return Vector2(1.0, maxf(0.0, 1.0 - float(_attack_tick()) / 7.0))
	return Vector2.ZERO

func _anchor(pixel: Vector2) -> Vector2:
	if sprite == null: return Vector2(-10 * fighter.facing, -44)
	var point := pixel - Vector2(64,64)
	if sprite.flip_h: point.x = -point.x
	return sprite.position + point * sprite.scale

func current_frame_anchors() -> Dictionary:
	if sprite == null or sprite.sprite_frames == null: return {}
	var count := sprite.sprite_frames.get_frame_count(sprite.animation)
	if frame_anchors.size() == count and sprite.frame < frame_anchors.size():
		var row: Variant = frame_anchors[sprite.frame]
		if row is Dictionary:
			for key: String in ["scarf_root", "scarf_hand", "claw_hand", "claw_tip"]:
				if row.has(key) and not _valid_pixel_point(row[key]): return {}
			if row.has("scarf_tips"):
				var tips: Variant = row.scarf_tips
				if not tips is Array or tips.size() != 2: return {}
				var visible_tips := 0
				for tip: Variant in tips:
					if tip == null: continue
					if not _valid_pixel_point(tip): return {}
					visible_tips += 1
				if visible_tips == 0: return {}
			return row
	# These coordinates were inspected on the old 16-frame sheets only. Never
	# clamp a 24/32-frame drawing to frame 15 of a different pose sequence.
	if count != 16 or not frame_anchors.is_empty() or artwork_sha256.is_empty() or LEGACY_ANCHOR_HASHES.get(sprite.animation) != artwork_sha256: return {}
	var frame := sprite.frame
	if sprite.animation == &"attack_air_heavy":
		return {"scarf_hand": [AIR_HAND[frame].x, AIR_HAND[frame].y]}
	if sprite.animation == &"special_scarf_sweep":
		return {"scarf_root": [SWEEP_COLLAR[frame].x, SWEEP_COLLAR[frame].y], "scarf_tips": [[SWEEP_TIPS[frame][0].x,SWEEP_TIPS[frame][0].y], [SWEEP_TIPS[frame][1].x,SWEEP_TIPS[frame][1].y]]}
	return {"scarf_root": [54,88]}

static func _pixel_point(value: Variant) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))

static func _valid_pixel_point(value: Variant) -> bool:
	if not value is Array or value.size() != 2: return false
	for coordinate: Variant in value:
		if not (coordinate is float or coordinate is int) or not is_finite(float(coordinate)): return false
		if float(coordinate) < 0.0 or float(coordinate) > 128.0: return false
	return true

func scarf_afterimages() -> Array[Dictionary]:
	var traces: Array[Dictionary] = []
	if fighter == null or fighter.active_attack == null or sprite == null or phase_frame_ranges.size() != 3: return traces
	if fighter.state not in [FighterController.State.ATTACK_ACTIVE, FighterController.State.ATTACK_RECOVERY]: return traces
	var first := int(phase_frame_ranges[1][0])
	var recovering := fighter.state == FighterController.State.ATTACK_RECOVERY
	var fade := maxf(0, 1.0 - _attack_tick() / 5.0) if recovering else 1.0
	if sprite.frame < first or sprite.frame >= frame_anchors.size() or fade <= 0: return traces
	var body := fighter._stats().standing_body
	var tick := fighter.active_attack.active_ticks if recovering else _attack_tick() + 1
	var foot := Vector2(0, fighter.ground_contact_offset_y())
	var direction := Vector2(-1 if sprite.flip_h else 1, 1)
	for age in range(sweep_history.size() + 1):
		var frame: int = sprite.frame if age == 0 else sweep_history[age - 1]
		if frame >= frame_anchors.size(): continue
		var row: Dictionary = frame_anchors[frame]
		if not _valid_pixel_point(row.get("scarf_hand")): continue
		var hand := _pixel_point(row.scarf_hand)
		var grip := _anchor(hand)
		if _valid_pixel_point(row.get("body_root")):
			grip = foot + (hand - _pixel_point(row.body_root)) * sprite.scale * direction
		var sample_tick := tick - age
		var tip := grip.lerp(foot + Sweep.tip(body, sample_tick) * direction, fade)
		# Lead the free end with the middle of the cloth. The centred
		# difference goes to zero at each reversal and mirrors with the pose.
		var travel := Sweep.tip(body, sample_tick + 1) - Sweep.tip(body, sample_tick - 1)
		var bend := (travel * direction * 0.58).limit_length(grip.distance_to(tip) * 0.78)
		var control := grip.lerp(tip, 0.45) + bend
		traces.append({"start":grip,"control":control,"tip":tip,"width":9.0 - age * 2.0,
			"opacity":[0.65,0.32,0.16][age] * fade,"frame":frame})
	return traces


func _draw_arm_echo(trace: Dictionary) -> void:
	# Sample the real preceding glove and forearm. Crop tightly towards the
	# collar so eyes and face never become a second character silhouette.
	var index := int(trace.frame)
	var row: Dictionary = frame_anchors[index]
	if not _valid_pixel_point(row.get("scarf_root")): return
	var hand := _pixel_point(row.scarf_hand)
	var inward := (_pixel_point(row.scarf_root) - hand).limit_length(10)
	var patch := Rect2(hand, Vector2.ZERO).expand(hand + inward).grow(4).intersection(Rect2(0,0,128,128))
	var texture := sprite.sprite_frames.get_frame_texture(sprite.animation, index)
	if texture == null or not patch.has_area(): return
	var scale_xy := sprite.scale * Vector2(-1 if sprite.flip_h else 1, 1)
	var origin := sprite.position
	if _valid_pixel_point(row.get("body_root")):
		origin = Vector2(0, fighter.ground_contact_offset_y()) - (_pixel_point(row.body_root) - Vector2(64,64)) * scale_xy
	draw_set_transform(origin, 0.0, scale_xy)
	draw_texture_rect_region(texture, Rect2(patch.position - Vector2(64,64), patch.size), patch, Color(0.80,0.89,1.0,trace.opacity))
	draw_set_transform(Vector2.ZERO)


# A translucent cross-section gives each streak a soft blue wake and a thin
# icy highlight. Both edges fade to transparent without a cloth texture.
const TRAIL_OFFSETS := [-1.0, -0.60, -0.28, -0.08, 0.08, 0.32, 0.52, 0.62, 1.0]
const TRAIL_COLORS := [
	Color(0.16, 0.26, 0.96, 0), Color(0.10, 0.24, 1.0, 0.18),
	Color(0.04, 0.20, 0.96, 0.72), Color(0.08, 0.34, 1.0, 0.92),
	Color(0.35, 0.75, 1.0, 0.93), Color(0.15, 0.40, 1.0, 0.63),
	Color(0.10, 0.24, 0.98, 0.28), Color(0.25, 0.56, 1.0, 0.18),
	Color(0.24, 0.45, 1.0, 0)
]


const STREAK_POINTS := 25
# Each stroke has a start, outside turn, end, tick offset and width scale.
# Coordinates are fractions of horizontal reach and standing height.
const SCARF_ARCS := [
	[Vector2(0.08, 1.24), Vector2(0.80, 1.39), Vector2(0.56, 1.16), 2, 0.78],
	[Vector2(-0.10, 1.23), Vector2(-0.60, 1.32), Vector2(-0.01, 1.05), 8, 0.74],
	[Vector2(-0.22, 1.05), Vector2(-0.79, 1.22), Vector2(-0.26, 0.79), 5, 0.88],
	[Vector2(-0.34, 0.95), Vector2(0.91, 1.09), Vector2(-0.16, 0.79), 0, 1.0],
	[Vector2(-0.10, 0.78), Vector2(-0.88, 0.79), Vector2(-0.54, 0.60), 10, 0.80],
	[Vector2(0.33, 0.73), Vector2(0.91, 0.75), Vector2(0.73, 0.64), 7, 0.55],
	[Vector2(-0.03, 0.69), Vector2(-0.83, 0.52), Vector2(-0.12, 0.43), 3, 0.94],
	[Vector2(0.10, 0.55), Vector2(0.83, 0.63), Vector2(0.18, 0.32), 9, 0.98],
	[Vector2(-0.51, 0.36), Vector2(-1.0, 0.46), Vector2(-0.32, 0.26), 6, 0.72],
	[Vector2(0.39, 0.44), Vector2(1.00, 0.39), Vector2(0.71, 0.25), 1, 0.83],
	[Vector2(-0.39, 0.31), Vector2(-0.87, 0.20), Vector2(-0.04, 0.17), 11, 0.68],
	[Vector2(-0.12, 0.19), Vector2(0.39, 0.32), Vector2(0.12, 0.23), 4, 0.57],
]


static func scarf_arc(body: Vector2, tick: int, facing: int, arc: Array) -> Dictionary:
	var period := 2 * Sweep.PULSE_TICKS
	var age := float(posmod(tick - int(arc[3]), period)) / period
	var scale_xy := Vector2(facing * body.x * Sweep.HALF_WIDTH_IN_BODIES, -body.y)
	var start: Vector2 = arc[0] * scale_xy
	var turn: Vector2 = arc[1] * scale_xy
	var end: Vector2 = arc[2] * scale_xy
	# A stroke expands away from the hand, then drifts upward as it fades.
	var drift := age - 0.4
	var curl := Vector2(0, signf(end.y - start.y) * body.y * 0.14)
	var incoming := start.lerp(turn, 0.38) - curl * 0.72
	var outgoing := turn.lerp(end, 0.63) + curl * 0.56
	var begin := smoothstep(0.46, 1.0, age) * 0.86
	var finish := lerpf(0.08, 1.0, smoothstep(0.0, 0.43, age))
	var path := PackedVector2Array()
	for i in STREAK_POINTS:
		var t := lerpf(begin, finish, float(i) / (STREAK_POINTS - 1))
		var point: Vector2
		if t < 0.55:
			point = start.bezier_interpolate(incoming, turn - curl, turn, t / 0.55)
		else:
			point = turn.bezier_interpolate(turn + curl, outgoing, end, (t - 0.55) / 0.45)
		point.x *= 1.0 - 0.80 * drift * drift
		point.y -= body.y * 0.15 * drift
		point.y += 0.08 * drift * (point.x - turn.x) * facing
		path.append(point)
	var opacity := smoothstep(0.0, 0.25, age) * (1.0 - smoothstep(0.52, 1.0, age))
	return {"path": path, "opacity": opacity, "width": 7.0 * float(arc[4])}


func _draw_scarf_vortex() -> void:
	var traces := scarf_afterimages()
	if traces.is_empty(): return
	var recovering := fighter.state == FighterController.State.ATTACK_RECOVERY
	var tick := _attack_tick() + 1
	var fade := minf(1.0, tick / 4.0)
	if recovering:
		tick = fighter.active_attack.active_ticks + _attack_tick()
		fade = 1.0 - _attack_tick() / 5.0
	var foot := Vector2(0, fighter.ground_contact_offset_y())
	var facing := -1 if sprite.flip_h else 1
	var body := fighter._stats().standing_body
	# Batch the lingering arcs and the hand trails into one draw.
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	for arc: Array in SCARF_ARCS:
		var echo := scarf_arc(body, tick, facing, arc)
		if echo.opacity <= 0.0: continue
		_append_streak(vertices, colors, echo.path, echo.width, echo.opacity * fade, foot)
	var drawn_frame := sprite.frame
	for trace: Dictionary in traces:
		if trace.frame != drawn_frame:
			_draw_arm_echo(trace)
			drawn_frame = trace.frame
		var path := PackedVector2Array()
		var control2: Vector2 = trace.control.lerp(trace.tip, 0.65)
		for index in STREAK_POINTS:
			var progress := float(index) / (STREAK_POINTS - 1)
			path.append(trace.start.bezier_interpolate(trace.control, control2, trace.tip, progress))
		_append_streak(vertices, colors, path, trace.width, trace.opacity * 0.58, Vector2.ZERO)
	_draw_streaks(vertices, colors)


func _streak_triangles(count: int) -> PackedInt32Array:
	# Extend the cached index buffer only when a longer batch first appears.
	var stride := TRAIL_OFFSETS.size()
	var strip_size := STREAK_POINTS * stride
	var indices_per_strip := (STREAK_POINTS - 1) * (stride - 1) * 6
	for base in range(_indexed_vertices, count, strip_size):
		for row in range(1, STREAK_POINTS):
			for column in range(1, stride):
				var v := base + row * stride + column
				_streak_indices.append_array(PackedInt32Array([v - stride - 1, v - stride, v, v - stride - 1, v, v - 1]))
	_indexed_vertices = maxi(count, _indexed_vertices)
	if count == _indexed_vertices: return _streak_indices
	return _streak_indices.slice(0, roundi(float(count) / strip_size) * indices_per_strip)


static func _append_streak(vertices: PackedVector2Array, colors: PackedColorArray, path: PackedVector2Array, width: float, opacity: float, origin: Vector2) -> void:
	var last := path.size() - 1
	for index in path.size():
		var t := float(index) / last
		var tangent := path[mini(index + 1, last)] - path[maxi(index - 1, 0)]
		var normal := tangent.normalized().orthogonal()
		var taper := sqrt(maxf(0.0, sin(t * PI)))
		for column in TRAIL_OFFSETS.size():
			var offset: float = TRAIL_OFFSETS[column] * width * taper
			vertices.append(origin + path[index] + normal * offset)
			var color: Color = TRAIL_COLORS[column]
			color.a *= opacity * taper
			colors.append(color)


func _draw_streaks(vertices: PackedVector2Array, colors: PackedColorArray) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = _streak_triangles(vertices.size())
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_meshes.append(mesh)
	draw_mesh(mesh, null)


func has_authored_claws() -> bool:
	for row: Variant in frame_anchors:
		if row is Dictionary and (row.has("claw_hand") or row.has("claw_tip")): return true
	return false

func claw_afterimages() -> Array[Dictionary]:
	var traces: Array[Dictionary] = []
	if fighter == null or fighter.runtime_profile == null or sprite == null or fighter.active_attack == null: return traces
	var attack := fighter.active_attack
	if String(fighter.runtime_profile.character_id) != "nabi" or attack.schema_version<4: return traces
	if sprite.animation != attack.visual_state_id: return traces
	if fighter.state not in [FighterController.State.ATTACK_ACTIVE,FighterController.State.ATTACK_RECOVERY]: return traces
	if attack.action_id == &"attack_special":
		if not fighter.attack_strike_ready: return traces
	elif attack.action_id != &"attack_heavy" and not (attack.action_id == &"attack_light" and attack.activation_context == AttackData.ActivationContext.AIR):
		return traces
	if not sprite.position.is_finite() or not is_equal_approx(sprite.scale.x,sprite.scale.y): return traces
	var opacity := effect_envelope().y
	if opacity<=0.0: return traces
	var anchors := current_frame_anchors()
	if not _valid_pixel_point(anchors.get("claw_hand")) or not _valid_pixel_point(anchors.get("claw_tip")): return traces
	var previous := {}
	var previous_index := sprite.frame-3
	if previous_index>=0 and previous_index<frame_anchors.size() and frame_anchors[previous_index] is Dictionary:
		previous=frame_anchors[previous_index]
	traces=ClawPaths.trails(anchors,previous,sprite.flip_h,sprite.scale.x)
	for trace: Dictionary in traces:
		for key: String in ["start","control","control2","tip","central_tip"]:
			trace[key]+=sprite.position
		trace.opacity*=opacity
	return traces

func _claw_afterimage(trace: Dictionary) -> void:
	for halo: int in 3:
		var mesh := claw_mesh(trace,halo)
		_meshes.append(mesh)
		draw_mesh(mesh,null)

static func claw_mesh(trace: Dictionary, halo: int) -> ArrayMesh:
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for index: int in 25:
		var u := float(index)/24.0
		var t := lerpf(float(trace.from),float(trace.to),u)
		var center: Vector2=trace.start.bezier_interpolate(trace.control,trace.control2,trace.tip,t)
		var before: Vector2=trace.start.bezier_interpolate(trace.control,trace.control2,trace.tip,maxf(t-0.005,0.0))
		var after: Vector2=trace.start.bezier_interpolate(trace.control,trace.control2,trace.tip,minf(t+0.005,1.0))
		var normal := (after-before).normalized().orthogonal()
		var taper := pow(maxf(0.0,sin(u*PI)),0.8)
		var width: float=float(trace.width)*[1.7,0.75,0.20][halo]*taper
		vertices.append(center+normal*width)
		vertices.append(center-normal*width)
		var color := Color(0.57,0.30,0.90) if halo<2 else Color(0.94,0.90,1.0)
		color.a=float(trace.opacity)*[0.28,0.85,0.92][halo]*taper
		colors.append(color)
		colors.append(color)
		if index>0:
			var v := index*2
			indices.append_array(PackedInt32Array([v-2,v,v+1,v-2,v+1,v-1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

func _draw_reach() -> void:
	if reduced or fighter == null or fighter.active_attack == null or fighter.runtime_profile == null: return
	var attack := fighter.active_attack
	if sprite == null or not sprite.visible or sprite.animation != attack.visual_state_id: return
	if has_authored_claws() and not current_frame_anchors().has("claw_tip"): return
	if _cast != fighter.activation_serial:
		_last_edge.clear()
		_cast = fighter.activation_serial
	match fighter.state:
		FighterController.State.ATTACK_STARTUP:
			_last_edge.clear()
			Reach.windup(self,fighter,effect_envelope().x)
		FighterController.State.ATTACK_ACTIVE:
			_last_edge = Reach.sample(fighter)
			Reach.draw(self,_last_edge,attack,_attack_tick(),1.0)
		FighterController.State.ATTACK_RECOVERY:
			# Fade in place. Never read a later fighter position as new reach.
			Reach.draw(self,_last_edge,attack,attack.active_ticks-1,0.6-0.15*_attack_tick())

func _draw() -> void:
	_meshes.clear()
	_cloth_clock_ticks = -1.0
	if fighter == null or fighter.active_attack == null or fighter.runtime_profile == null: return
	var attack := fighter.active_attack
	if attack.schema_version < 4: return
	# A pending/missing pose must not attach cloth to the fallback idle artwork.
	if sprite != null and sprite.animation != attack.visual_state_id: return
	var envelope := effect_envelope()
	if envelope.y <= 0.0: return
	var preparing := fighter.state == FighterController.State.ATTACK_STARTUP
	var recovering := fighter.state == FighterController.State.ATTACK_RECOVERY
	var sign_x := float(fighter.facing)
	var id := String(fighter.runtime_profile.character_id)
	var progress := envelope.x
	if id == "ja-hyun":
		if attack.uses_overhead_sweep:
			if not reduced: _draw_scarf_vortex()
			return
		if _scarf == null: _scarf = get_node("/root/ForestArenaResources").load_texture(SCARF_TEXTURE_ID)
		var anchors := current_frame_anchors()
		if anchors.is_empty(): return
		var root_point := _anchor(_pixel_point(anchors.get("scarf_root", [54,88])))
		if attack.visual_state_id in [&"special_neutral", &"attack_air_light", &"attack_air_heavy"]:
			var path := continuous_scarf_path(anchors)
			if path.is_empty() or float(path.opacity) <= 0.0: return
			_cloth_clock_ticks = float(path.clock_ticks)
			_cloth(path.start, path.control, path.tip, path.opacity, path.width, path.wave_strength, true)
			return
		if attack.action_id == &"attack_heavy" and attack.activation_context == AttackData.ActivationContext.AIR:
			if preparing or not anchors.has("scarf_hand"): return
			# The one tail held by the attacking hand continues the drawn downward
			# sweep. Its other worn tail remains the original character artwork.
			root_point = _anchor(_pixel_point(anchors.scarf_hand))
			var sweep := progress
			var tip := root_point + Vector2(lerpf(145,76,sweep)*sign_x,lerpf(-42,120,sweep))
			var control := root_point + Vector2(100*sign_x,lerpf(-96,18,sweep))
			_cloth(root_point,control,tip,envelope.y,0.90)
		elif attack.action_id == &"attack_heavy" or (attack.action_id == &"attack_light" and attack.activation_context == AttackData.ActivationContext.AIR):
			if not anchors.has("scarf_root"): return
			var reach := attack.hitbox_offset.x + attack.hitbox_size.x * 0.40
			var tip := Vector2(reach * sign_x, -36)
			var extension := 0.3 + progress * 0.7 if preparing else 1.0
			_cloth(root_point, root_point + Vector2(80*sign_x,-45), root_point.lerp(tip,extension), envelope.y, 0.85)
	elif id == "nabi" and not reduced:
		if has_authored_claws():
			for trace: Dictionary in claw_afterimages(): _claw_afterimage(trace)
			return
		if attack.action_id == &"attack_heavy":
			# Anticipation is in the hand pose. The crescent starts with the actual swing.
			if not preparing: _uppercut(progress, envelope.y)
		elif not preparing and (attack.activation_context == AttackData.ActivationContext.AIR or (attack.action_id == &"attack_special" and fighter.attack_strike_ready)):
			var strike_progress := progress
			if attack.action_id == &"attack_special":
				strike_progress = clampf(float(_attack_tick() - (attack.active_ticks - 4)) / 3.0,0.0,1.0) if not recovering else 1.0
			_slash(Vector2(38*sign_x,-48), strike_progress, envelope.y)

static func cloth_center(start: Vector2, control: Vector2, tip: Vector2, t: float, wave_axis: Vector2, phase: float, wave_strength: float) -> Vector2:
	var center := start.bezier_interpolate(control, control.lerp(tip,0.65), tip,t)
	# Fixed endpoints keep the real grip and the authored direction attached.
	# Travelling folds distinguish flexible worn fabric from a rigid blade.
	return center + wave_axis * sin(t * TAU * 1.25 - phase) * sin(t * PI) * wave_strength


func continuous_scarf_path(anchors: Dictionary) -> Dictionary:
	if fighter == null or fighter.active_attack == null or sprite == null: return {}
	var attack := fighter.active_attack
	var phase := [FighterController.State.ATTACK_STARTUP, FighterController.State.ATTACK_ACTIVE, FighterController.State.ATTACK_RECOVERY].find(fighter.state)
	var key := "scarf_hand" if attack.visual_state_id == &"attack_air_heavy" else "scarf_root"
	if not _valid_pixel_point(anchors.get(key)): return {}
	var relative := ScarfPaths.sample(attack.visual_state_id, phase, float(_attack_tick()),
		Vector3(attack.startup_ticks, attack.active_ticks, attack.recovery_ticks),
		attack.hitbox_offset.x + attack.hitbox_size.x * 0.40, sprite.flip_h)
	if relative.is_empty(): return {}
	var start := _anchor(_pixel_point(anchors[key]))
	relative["start"] = start
	relative.control += start
	relative.tip += start
	return relative

func _cloth(start: Vector2, control: Vector2, tip: Vector2, opacity: float, width_scale: float, wave_strength := 0.0, flat_end := false) -> void:
	if _scarf == null: return
	var texture_size := _scarf.get_size()
	var wave_axis := (tip-start).normalized().orthogonal() * float(fighter.facing)
	var cloth_tick := _cloth_clock_ticks if _cloth_clock_ticks >= 0.0 else float(_attack_tick())
	var wave_phase := cloth_tick * 0.45
	var vertices := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var left_edge := PackedVector2Array()
	var right_edge := PackedVector2Array()
	for index: int in 33:
		var t := float(index) / 32.0
		var center := cloth_center(start,control,tip,t,wave_axis,wave_phase,wave_strength)
		var next_t := minf(1.0,t+0.01)
		var previous_t := maxf(0.0,t-0.01)
		var tangent := cloth_center(start,control,tip,next_t,wave_axis,wave_phase,wave_strength) - cloth_center(start,control,tip,previous_t,wave_axis,wave_phase,wave_strength)
		var normal := tangent.normalized().orthogonal()
		# Flat fabric with broad belly, twisting folds and a sharply cut cloth end.
		var width := (4.0 + 7.5 * sin(t*PI*0.88)) * width_scale
		width *= 0.62 + 0.38 * absf(cos(t*PI*1.6 + cloth_tick*0.10))
		if not flat_end and t > 0.92: width *= (1.0-t)/0.08
		var l := center + normal * width
		var r := center - normal * width
		var section := minf(t*5,4.9999)
		var k := int(section)
		var uv_l: Vector2 = SCARF_LEFT[k].lerp(SCARF_LEFT[k+1],section-k) / texture_size
		var uv_r: Vector2 = SCARF_RIGHT[k].lerp(SCARF_RIGHT[k+1],section-k) / texture_size
		vertices.append(l); vertices.append(r)
		uvs.append(uv_l); uvs.append(uv_r)
		var shade := 0.84 + 0.16 * sin(t*PI*3.0)
		colors.append(Color(shade,shade,shade,opacity)); colors.append(Color(shade,shade,shade,opacity))
		left_edge.append(l); right_edge.append(r)
		if index > 0:
			var v := index*2
			indices.append_array(PackedInt32Array([v-2,v,v+1,v-2,v+1,v-1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices; arrays[Mesh.ARRAY_TEX_UV]=uvs
	arrays[Mesh.ARRAY_COLOR]=colors; arrays[Mesh.ARRAY_INDEX]=indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_meshes.append(mesh)
	draw_mesh(mesh,_scarf)
	draw_polyline(left_edge,Color(0.38,0.56,1.0,opacity*0.7),0.7,true)
	draw_polyline(right_edge,Color(0.025,0.035,0.12,opacity*0.85),1.0,true)

func _uppercut(progress: float, opacity: float) -> void:
	# Three tapered crescents grow from the attacking side, sweep up, then dissipate.
	var sign_x := float(fighter.facing)
	var center := Vector2(7*sign_x,-48)
	for finger: int in 3:
		var radius := 66.0 + finger*12.0
		var head := lerpf(0.70,-1.45, minf(1.0, progress*1.35))
		var tail := head + lerpf(0.45,1.70,minf(1.0,progress*2.5))
		_crescent(center,radius,head,tail,sign_x,opacity,5.0-finger*0.65)

func _slash(center: Vector2, progress: float, opacity: float) -> void:
	for finger: int in 3:
		_crescent(center,42.0+finger*10,lerpf(-0.9,0.3,progress),1.65,float(fighter.facing),opacity,3.5)

func _crescent(center: Vector2, radius: float, head: float, tail: float, facing: float, opacity: float, thickness: float) -> void:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	var highlight := PackedVector2Array()
	for index: int in 25:
		var t := float(index)/24.0
		var angle := lerpf(tail,head,t)
		var direction := Vector2(cos(angle)*facing,sin(angle))
		var width := pow(sin(t*PI),0.75)*thickness
		outer.append(center+direction*(radius+width))
		inner.append(center+direction*(radius-width))
		highlight.append(center+direction*(radius+width*0.38))
	inner.reverse();outer.append_array(inner)
	draw_colored_polygon(outer,Color(0.60,0.30,0.92,opacity*0.75))
	draw_polyline(highlight,Color(0.92,0.79,1.0,opacity*0.95),1.3,true)
