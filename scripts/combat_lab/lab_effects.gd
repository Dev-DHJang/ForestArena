extends Node2D
## Local effects run on the lab clock, including during single-step replay.
const Moves := preload("res://scripts/combat_lab/lab_moves.gd")
const S := Moves.Style
const Controller := preload("res://scripts/combat_lab/lab_match.gd")
const F := FighterController.State
const GOLD := Color("ffb32b")
const MINT := Color("64ffe4")
const TEAL := Color("005955")
var sim: Controller
var puppet: Node2D
var enhanced := true
var reduced := false
var sparks: Array[Dictionary] = []
var _shake := Vector2.ZERO
var _trail: Array[Vector2] = []

func setup(controller: Controller, visual: Node2D, mode: bool, reduce: bool) -> void:
	sim = controller
	puppet = visual
	enhanced = mode
	reduced = reduce
	sparks.clear()
	_trail.clear()
	_shake = Vector2.ZERO
	queue_redraw()

func on_impact(ctx: HitContext, point: Vector2, result: HitResult, power: int) -> void:
	if not enhanced: return
	var dir := result.knockback.normalized()
	if dir.is_zero_approx(): dir = Vector2(ctx.source_facing,0)
	var guard := result.type == HitResult.Type.BLOCK
	var receiving := ctx.defender == sim.puppet
	if receiving or not ctx.attack.tags.has(&"PROJECTILE"):
		puppet.impact(power, dir, receiving)
	if not guard:
		ForestArenaAudio.play_event(&"special_hit" if power == 4 else (&"hit_heavy" if power == 3 else &"hit_light"))
	elif power != 4: ForestArenaAudio.play_event(&"guard_hit")
	sparks.append({"p":point, "dir":dir, "guard":guard, "power":power, "age":0, "dust":false})
	if power >= 3: _shake = dir * (4.0 if power == 4 else 2.7)
	_trail.clear()

func landing(point: Vector2) -> void:
	sparks.append({"p":point+Vector2(0,12), "dir":Vector2.UP, "guard":false, "power":3, "age":0, "dust":true})

func shake() -> Vector2:
	return _shake if enhanced and not reduced else Vector2.ZERO

func advance() -> void:
	_shake *= -0.6
	if _shake.length_squared() < 0.04: _shake = Vector2.ZERO
	for i: int in range(sparks.size()-1,-1,-1):
		sparks[i].age += 1
		if sparks[i].age >= 8 + sparks[i].power: sparks.remove_at(i)
	if enhanced and not reduced:
		var target: FighterController = sim.player if sim.player.state in [F.LAUNCH,F.KNOCK_DOWN] else sim.training_dummy
		if target.state in [F.LAUNCH,F.KNOCK_DOWN] and target.velocity.length() > 280:
			_trail.append(target.position + Vector2(0,-30))
		elif not _trail.is_empty(): _trail.pop_front()
		if _trail.size() > 6: _trail.pop_front()
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(sim): return
	for fighter: FighterController in [sim.player, sim.training_dummy]:
		if fighter.is_on_floor() and fighter.state not in [F.DEAD,F.RING_OUT]:
			draw_set_transform(fighter.position + Vector2(0,14),0,Vector2(1,0.15))
			draw_circle(Vector2.ZERO,32,Color(0.08,0.12,0.08,0.36))
			draw_set_transform(Vector2.ZERO)
	for item: Dictionary in sim.fields: _field(item)
	var dummy: FighterController = sim.puppet
	if dummy.active_attack and dummy.state == F.ATTACK_ACTIVE:
		_attack(dummy)
	if sim.slow_left > 0 or sim.seal_left > 0:
		var p: Vector2 = sim.partner.position + Vector2(0,-107)
		draw_circle(p,12,Color("273344"))
		if sim.slow_left > 0:
			for x: int in [-4,3]: draw_line(p+Vector2(x,-5),p+Vector2(x,5),MINT,3)
		else:
			draw_circle(p,8,GOLD,false,2,true)
			draw_line(p+Vector2(-5,-5),p+Vector2(5,5),GOLD,2)
	if sim.boost_left > 0: draw_arc(dummy.position-Vector2(0,40),50,0,TAU,36,GOLD,2,true)
	if not enhanced: return
	if not reduced:
		for i: int in range(1,_trail.size()):
			draw_line(_trail[i-1],_trail[i],Color(1,0.83,0.34,i*0.08),2+i*1.1,true)
	for e: Dictionary in sparks: _spark(e)

func _field(item: Dictionary) -> void:
	if item.kind == "seed" and item.age <= item.delay: return
	var p: Vector2 = item.p
	match item.kind:
		"root":
			var base := p + Vector2(0,52)
			draw_line(base-Vector2(37,0),base+Vector2(37,0),TEAL,7)
			draw_line(base-Vector2(36,0),base+Vector2(36,0),GOLD,3)
			if item.age <= item.delay:
				draw_arc(base-Vector2(0,17),10,-PI/2,TAU*item.age/item.delay-PI/2,24,GOLD,3,true)
			else:
				for x: int in [-22,0,22]:
					var foot := base + Vector2(x,0)
					draw_colored_polygon(PackedVector2Array([foot-Vector2(11,0),foot+Vector2(8,-104+abs(x)),foot+Vector2(10,0)]),TEAL)
					draw_line(foot,foot+Vector2(6,-94+abs(x)),MINT,3,true)
		"ring":
			draw_circle(p,15,TEAL,false,7,true)
			draw_arc(p,15,item.age*0.4,item.age*0.4+4,25,GOLD,4,true)
		_:
			draw_circle(p,13,TEAL)
			draw_circle(p,10,MINT if item.kind == "leaf" else GOLD)
			draw_circle(p-Vector2(3,3),4,Color.WHITE)
			draw_line(p+Vector2(3,-6),p+Vector2(13,-16),TEAL,5,true)
	if get_node("../Ranges").visible and item.box.has_area() and not item.spent:
		draw_rect(item.box,Color("ff5364"),false,2)

func _attack(f: FighterController) -> void:
	var pivot := f.position + Vector2(0,-43)
	var side := f.locked_facing
	var a := f.active_attack
	var phase := (f.attack_phase_tick + 1.0) / a.active_ticks
	var study: Dictionary = a.get_meta("study",{})
	if not study.is_empty() and _study_fx(f,study,pivot,phase): return
	if a.action_id == &"attack_special" or not study.is_empty():
		match sim.style:
			S.REACH:
				var tip := pivot + Vector2(side*235,0)
				draw_line(pivot,tip,TEAL,8,true)
				draw_line(pivot,tip,MINT,3,true)
				draw_circle(tip,10,GOLD,false,4,true)
				return
			S.WAVE:
				draw_circle(pivot,156,Color(0.2,1,0.88,0.16))
				draw_circle(pivot,155,MINT,false,3,true)
				return
			S.COUNTER:
				if not sim.countered:
					var start := -PI / 2 if side > 0 else PI / 2
					draw_arc(pivot,53,start,start+PI,24,MINT,4,true)
				return
			S.MEND:
				draw_line(pivot-Vector2(10,0),pivot+Vector2(10,0),MINT,5)
				draw_line(pivot-Vector2(0,10),pivot+Vector2(0,10),MINT,5)
				return
	if not enhanced or reduced or (study.is_empty() and f.get("detached_special") and a.action_id == &"attack_special"): return
	var angle := (phase-0.5)*1.35
	if not study.is_empty() and a.hit_windows.size() > 1:
		angle = cos(f.attack_phase_tick * PI / study.gap) * 0.68
		if a.is_launcher: angle -= 1.0 * smoothstep(0.8,1.0,phase)
	elif sim.style == S.FLURRY and a.hit_windows.size() > 1:
		# Each six-tick beat sweeps the other way. The last uppercut rises.
		angle = sin((f.attack_phase_tick + 3) * PI / 6.0) * 0.54
		if a.is_launcher: angle -= 1.16 * smoothstep(0.8, 1.0, phase)
	elif a.visual_state_id in [&"cross",&"air_heavy"] or a.is_launcher: angle *= -1
	if side < 0: angle = PI-angle
	var radius := minf(78,a.hitbox_offset.x+a.hitbox_size.x*0.5)
	draw_arc(pivot,radius,angle-0.64,angle+0.55,15,Color(1,0.79,0.23,0.78),4,true)
	draw_arc(pivot,radius-5,angle-0.34,angle+0.44,14,Color(1,1,0.88,0.94),2,true)

func _spark(e: Dictionary) -> void:
	var p: Vector2 = e.p
	var t: float = e.age / (8.0 + e.power)
	var color := MINT if e.guard else GOLD
	color.a = 1.0 - t
	if reduced:
		draw_arc(p,11,0,TAU if not e.guard else PI,18,color,2,true)
		return
	if e.dust:
		for i: int in range(-3,4):
			draw_circle(p+Vector2(i*(8+t*12),-t*(25-abs(i)*5)),10*(1-t),Color(1,0.92,0.7,0.75*(1-t)))
		return
	var strength: float = 14+e.power*6
	draw_arc(p,strength*(0.5+t),0,TAU,32,color,3*(1-t),true)
	if e.guard and e.power < 4:
		draw_line(p-Vector2(0,22),p+Vector2(0,22),color,4)
		return
	for i: int in 9:
		var ray: Vector2 = e.dir.rotated(i*TAU/9+e.age*0.022)
		var root: Vector2 = p+ray*strength*t
		var edge := ray.orthogonal()*3.8*(1-t)
		var point := root+ray*strength*(1-t)*(1.8 if i == 0 else (1.15 if i%2 else 0.68))
		draw_colored_polygon(PackedVector2Array([root+edge,point,root-edge]),color)
	if t < 0.48: draw_circle(p,strength*(0.48-t),Color("fffed3"))


func _study_fx(f: FighterController, m: Dictionary, pivot: Vector2, phase: float) -> bool:
	var axis := Vector2(f.locked_facing,0)
	var a := f.active_attack
	var end := pivot + axis * (a.hitbox_offset.x + a.hitbox_size.x*0.5)
	var accent := Color("86ecff")
	match m.kind:
		"beam","bolt","time","bind":
			var start := pivot + axis*36
			if m.kind == "bolt":
				end = f.position + axis * a.hitbox_offset.x
				start = end - Vector2(0,230)
			elif m.kind in ["time","bind"]:
				accent = Color("ff9bca")
			draw_line(start,end,TEAL,9,true)
			draw_line(start,end,accent,6,true)
			draw_line(start,end,Color.WHITE,2,true)
			if enhanced and not reduced:
				for i: int in 5:
					var p := start.lerp(end,fmod(i*0.2+phase,1.0))
					draw_circle(p,7+sin(phase*PI)*5,accent,false,2,true)
		"heal","boost","charge","vanish","evade","leap":
			var center := f.position-Vector2(0,116)
			if m.kind == "heal":
				draw_circle(center,14,TEAL)
				draw_line(center-Vector2(8,0),center+Vector2(8,0),MINT,5)
				draw_line(center-Vector2(0,8),center+Vector2(0,8),MINT,5)
			elif m.kind == "charge":
				draw_arc(center,14,-PI/2,TAU*phase-PI/2,24,GOLD,4,true)
			elif m.kind == "boost":
				draw_polyline(PackedVector2Array([center+Vector2(-10,8),center-Vector2(0,4),center+Vector2(10,8)]),GOLD,4,true)
			if enhanced and not reduced:
				draw_arc(pivot,49,phase*TAU,phase*TAU+PI*1.55,36,MINT,3,true)
		"shot","seek","root":
			pass # Separate field markers remain visible even in reduced mode.
		"rush":
			if enhanced and not reduced:
				for i: int in 5:
					var origin := pivot + Vector2(0,9*i-18) - axis*31
					draw_line(origin,origin-axis*(30+12*(i%3)),Color(GOLD,1-phase),2,true)
			return false
		_: return false
	return true
