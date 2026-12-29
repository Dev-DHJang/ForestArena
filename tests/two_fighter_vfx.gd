extends SceneTree
## Presentation-only guarantees at real attack phase boundaries and interruption.
const Presentation := preload("res://scripts/local_fighter_presentation.gd")
var failures: Array[String] = []
func _initialize() -> void: call_deferred("run")
func check(value: bool, label: String) -> void:
	if not value: failures.append(label)
func run() -> void:
	var material_path: String = root.get_node("ForestArenaResources").resource_path(Presentation.AttackEffects.SCARF_TEXTURE_ID)
	check(FileAccess.get_sha256(material_path)=="a4dcff0f9fdeb592ee86a209603c5dc97ca059f2a461b7f61576b1acf3ce3311","scarf UVs stay bound to the actual approved worn scarf artwork")
	for cid: StringName in [&"ja-hyun",&"nabi"]:
		var fighter := FighterController.new()
		fighter.fighter_id = StringName("vfx-"+String(cid))
		fighter.character_data = load("res://assets/character/%s/character.tres" % cid)
		root.add_child(fighter)
		fighter.set_physics_process(false)
		var selection := LoadoutSelection.new()
		selection.character_id = cid
		check(fighter.configure_profile(LoadoutBuilder.build(selection,LocalPlayCatalog.new().combat).profile),"profile")
		var visual := Presentation.new()
		fighter.add_child(visual)
		visual.set_process(false)
		var effect := visual.get_node("AttackReachEffects")
		check(effect.sprite == visual.sprite,"cloth attachment uses the actual displayed sprite/pivot")
		if cid == &"ja-hyun":
			var center := Presentation.AttackEffects.cloth_center
			check(center.call(Vector2.ZERO,Vector2(80,0),Vector2(200,0),0.0,Vector2.DOWN,0.7,14.0).is_equal_approx(Vector2.ZERO),"fabric folds keep the grip fixed")
			check(center.call(Vector2.ZERO,Vector2(80,0),Vector2(200,0),1.0,Vector2.DOWN,0.7,14.0).is_equal_approx(Vector2(200,0)),"fabric folds keep the authored tip fixed")
			var folded: Vector2 = center.call(Vector2.ZERO,Vector2(80,0),Vector2(200,0),0.25,Vector2.DOWN,0.7,14.0)
			check(absf(folded.y)>5.0,"worn scarf has a visible travelling bend rather than a straight blade")
			var mirrored_fold: Vector2 = center.call(Vector2.ZERO,Vector2(-80,0),Vector2(-200,0),0.25,Vector2.DOWN,0.7,14.0)
			check(mirrored_fold.is_equal_approx(Vector2(-folded.x,folded.y)),"fabric folds mirror with the worn scarf")
			for attack: AttackData in fighter.runtime_profile.move_set.attacks():
				if attack.uses_overhead_sweep: fighter.active_attack = attack
			fighter.state = FighterController.State.ATTACK_ACTIVE
			fighter.facing = 1
			var previous: Array[Dictionary] = []
			for tick in fighter.active_attack.active_ticks:
				fighter.attack_phase_tick = tick
				visual.sync_visual(0)
				var traces: Array[Dictionary] = effect.scarf_afterimages()
				check(not traces.is_empty(),"cloth follows the hand throughout active swings")
				if traces.is_empty(): continue
				check(traces.size() == 1 + mini(tick, 2), "sweep history is measured in simulation ticks")
				for age in range(1, traces.size()):
					var prior: Dictionary = previous[tick - age]
					check(traces[age].frame == prior.frame and traces[age].start.is_equal_approx(prior.start) and traces[age].tip.is_equal_approx(prior.tip), "trail uses the previous pose, grip and cloth tip together")
				previous.append(traces[0])
				var body := fighter._stats().standing_body
				var tip: Vector2 = traces[0].tip - Vector2(0, fighter.ground_contact_offset_y())
				if tick == 2: check(is_equal_approx(tip.y,-1.5 * body.y),"overhead tip reaches half a height above crown")
				if tick == 5: check(is_equal_approx(tip.x,-2.4 * body.x),"left end is 2.4 widths from center")
				if tick == 11: check(is_equal_approx(tip.x,2.4 * body.x),"right end is 2.4 widths from center")
				var snapshot := fighter.snapshot()
				check(traces == effect.scarf_afterimages() and fighter.snapshot()==snapshot,"display is deterministic and read only")
			var dimensions := fighter._stats().standing_body
			_check_scarf_arcs(dimensions)
			fighter.state = FighterController.State.ATTACK_RECOVERY
			fighter.attack_phase_tick = 5
			visual.sync_visual(0)
			check(effect.scarf_afterimages().is_empty(), "spiral fades out after five recovery ticks")
			fighter.state = FighterController.State.HITSTUN
			check(effect.scarf_afterimages().is_empty(),"interruption clears arm and cloth traces")

		if cid == &"nabi":
			_check_nabi_trails(fighter, visual)
		for attack: AttackData in fighter.runtime_profile.move_set.attacks():
			fighter.active_attack=attack
			for facing: int in [-1,1]:
				fighter.facing=facing
				for state: int in [FighterController.State.ATTACK_STARTUP,FighterController.State.ATTACK_ACTIVE,FighterController.State.ATTACK_RECOVERY]:
					fighter.state=state
					for tick: int in [0,1,3,6,7,20]:
						fighter.attack_phase_tick=tick
						var before := fighter.snapshot()
						visual.sync_visual(0)
						var envelope: Vector2 = effect.effect_envelope()
						check(envelope.y>=0 and envelope.y<=1,"effect opacity stays bounded")
						if state == FighterController.State.ATTACK_RECOVERY and tick>=7: check(envelope.y==0,"recovery trail expires within seven ticks")
						check(before==fighter.snapshot(),"drawing never changes simulation or resources")
			fighter.state=FighterController.State.HITSTUN
			check(effect.effect_envelope()==Vector2.ZERO,"hit interruption clears the attack effect immediately")
			fighter.active_attack=null
			check(effect.effect_envelope()==Vector2.ZERO,"ended attack cannot leave a stale trail")
		fighter.free()
	for failure: String in failures: push_error(failure)
	print("TWO_FIGHTER_VFX: "+("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)

func _check_nabi_trails(fighter: FighterController, visual: Node2D) -> void:
	var effect: Node2D = visual.effects
	var sprite: AnimatedSprite2D = visual.sprite
	fighter.state = FighterController.State.ATTACK_ACTIVE
	fighter.attack_strike_ready = true
	for facing: int in [-1, 1]:
		fighter.facing = facing
		var visible := 0
		for attack: AttackData in fighter.runtime_profile.move_set.attacks():
			fighter.active_attack = attack
			for tick in attack.active_ticks:
				fighter.attack_phase_tick = tick
				visual.sync_visual(0)
				var traces: Array[Dictionary] = effect.claw_afterimages()
				if traces.is_empty(): continue
				var point: Array = effect.current_frame_anchors().claw_tip
				var tip := Vector2((float(point[0]) - 64) * facing, float(point[1]) - 64)
				check(effect.to_global(traces[1].tip).is_equal_approx(sprite.to_global(tip)), "central trace meets the mirrored claw in world space")
				visible += 1
		check(visible > 0, "Nabi emits real claw trails in both directions")
	fighter.attack_strike_ready = false
	fighter.active_attack = null

func _check_scarf_arcs(body: Vector2) -> void:
	var effects := Presentation.AttackEffects
	for tick in 12:
		var bright := 0
		var fading := 0
		for arc: Array in effects.SCARF_ARCS:
			var right: Dictionary = effects.scarf_arc(body, tick, 1, arc)
			var left: Dictionary = effects.scarf_arc(body, tick, -1, arc)
			var previous: Dictionary = effects.scarf_arc(body, tick - 1, 1, arc)
			if right.opacity >= 0.9: bright += 1
			if right.opacity > 0 and right.opacity < previous.opacity: fading += 1
			check(right.path.size() == effects.STREAK_POINTS, "each arc fits a single strip")
			for i in right.path.size():
				var point: Vector2 = right.path[i]
				check(point.is_equal_approx(left.path[i] * Vector2(-1, 1)), "each stroke mirrors with facing")
				check(absf(point.x) <= 124.801 and point.y >= -109.501 and point.y < 0.0, "arc stays inside the sweep extents")
		check(bright >= 3 and fading >= 2, "new sweeps overlap several fading trails throughout the cycle")
