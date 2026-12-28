extends "res://tests/two_fighter_combat_v2.gd"
## Run with -- --capture and a renderer to keep real gameplay frames for visual review.
const Visual := preload("res://scripts/local_fighter_presentation.gd")
var impacts
var source_visual
var target_visual

func run() -> void:
	scene = load("res://scenes/main.tscn").instantiate()
	scene.app_shell_mode = true
	root.add_child(scene)
	controller = scene.get_node("MatchController")
	controller.set_physics_process(false)
	controller.bot_source = null
	controller.rules = RULES.duplicate(true)
	catalog = LocalPlayCatalog.new().combat
	controller.presentation_event.connect(func(id: StringName, payload: Dictionary) -> void:
		if id == &"hit_resolved": events.append(payload.duplicate(true)))
	impacts = scene.impacts
	impacts.set_process(false)
	for actor: FighterController in [controller.player, controller.training_dummy]:
		actor.show_debug_body = false
		var visual := Visual.new()
		actor.add_child(visual)
		visual.set_process(false)
	source_visual = controller.player.get_node("Presentation")
	target_visual = controller.training_dummy.get_node("Presentation")
	var capture := "--capture" in OS.get_cmdline_user_args()
	root.get_node("ForestArenaAudio").set_levels(0.0, 0.75, not capture, false)
	await physics_frame
	if capture:
		await _capture()
	else:
		_guard_and_links()
		_contact_and_timing()
		_network_order()
	scene.queue_free()
	root.get_node("ForestArenaAudio").shutdown()
	await process_frame
	for message: String in failures: push_error(message)
	print("COMBAT_IMPACT: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _down(actor: FighterController) -> void:
	controller.submit_intent(intent(actor, &"move", CombatIntent.Direction.DOWN, CombatIntent.Edge.HOLD))


func _guard_and_links() -> void:
	for attacker: StringName in [&"ja-hyun", &"nabi"]:
		for defender: StringName in [&"ja-hyun", &"nabi"]:
			for gap: int in [55,100]:
				setup(attacker, defender)
				var a := controller.player
				var d := controller.training_dummy
				d.global_position.x = a.global_position.x + gap
				press(a, &"attack_light")
				for tick: int in 116:
					if not events.is_empty(): _down(d)
					if a.active_attack and not a.active_attack.is_finisher and a.buffered_intent == null:
						press(a, &"attack_light")
					steps(1)
					if d.landing_down_ticks > 0: break
				var label := "%s vs %s gap %d" % [attacker,defender,gap]
				check(events.size() == a.runtime_profile.move_set.combo_count and events.all(func(e): return e.result == "HIT"), "held guard cannot split one buffered chain " + label)
				check(d.landing_down_ticks == 36 and d.hitstun_ticks == 36, "exact down " + label)
				var hp := d.current_hp
				var result := HitResolver.resolve(HitContext.new(controller.tick,a,d,a.attacks[0]),controller.rules)
				check(result.type == HitResult.Type.IMMUNE and hp == d.current_hp, "down protected " + label)
				steps(36)
				check(d.wakeup_protection_ticks == 12, "wakeup protected " + label)
				for ignored: int in 13:
					_down(d)
					steps(1)
				check(d.runtime_state.guarding, "guard available after recovery " + label)
	for defender: StringName in [&"ja-hyun", &"nabi"]:
		for switch_source: bool in [false,true]:
			setup(&"ja-hyun", defender)
			var attacker := controller.player
			var victim := controller.training_dummy
			victim.global_position.x = 675
			press(attacker, &"attack_light")
			steps(30)
			var other: FighterController
			if switch_source:
				other = load("res://scenes/fighters/ja_hyun_fighter.tscn").instantiate()
				other.fighter_id = &"third"
				scene.get_node("World").add_child(other)
				other.configure_profile(profile(&"ja-hyun"))
				other.reset_for_match(controller.rules)
				other.global_position = Vector2(750,572)
				other.velocity = Vector2.DOWN
				other.move_and_slide()
				other.facing = -1
				controller.additional_fighters.append(other)
			press(other if switch_source else attacker, &"attack_light")
			for ignored: int in 10:
				_down(victim)
				steps(1)
			check(events.size() == 2 and events[1].result == "BLOCK", "new opener vs %s blocked, third fighter %s" % [defender, switch_source])
			if switch_source:
				controller.additional_fighters.clear()
				other.free()
	setup()
	var a := controller.player
	var d := controller.training_dummy
	d.global_position.x = 675
	_down(d)
	press(a, &"attack_light")
	steps(9)
	check(events.size() == 1 and events[0].result == "BLOCK" and impacts.sparks.size() == 1 and impacts.sparks[0].guard, "teal guard on first hit")
	setup()
	d.global_position.x = 675
	d.invulnerability_ticks = 30
	press(a, &"attack_light")
	steps(9)
	check(impacts.sparks.is_empty(), "immune has no spark")


func _pose() -> void:
	source_visual.sync_visual(1.0/60)
	target_visual.sync_visual(1.0/60)
	impacts._process(1.0/60)


func _contact_and_timing() -> void:
	for side: int in [-1,1]:
		var baseline := ""
		for reduced: bool in [false,true]:
			setup(&"nabi", &"ja-hyun")
			scene.apply_accessibility({"reduce_visual_effects":reduced})
			var a := controller.player
			var d := controller.training_dummy
			a.facing = side
			d.global_position.x = a.global_position.x + side*300
			var began := controller.tick
			press(a, &"attack_special")
			for frame: int in 28:
				steps(1)
				_pose()
				if frame == 6: check((source_visual.scale.y < 1.0) == (not reduced), "windup follows effect setting")
				if frame == 19: check(source_visual._echoes.is_empty() == reduced, "rush afterimages in both directions")
				if frame < 27: check(events.is_empty(), "crossing the body cannot strike early")
			check(events.size() == 1 and a.facing == -side and a.global_position.x == d.global_position.x + side*64, "turn 64px behind first target")
			if events.size() != 1: continue
			var e := events[0]
			check(e.tick - began == 28 and e.direction.x*side < 0 and e.power == 4, "unchanged 300px crossing timing and reversed strike")
			var overlap := a.attack_hit_windows()[0].boxes[0] as Rect2
			check(overlap.intersection(d.get_hurtbox_rect()).get_center().is_equal_approx(Vector2(e.point.x,e.point.y)), "contact at overlap centre")
			impacts.play_combat_event(&"hit_resolved", e)
			check(impacts.sparks.size() == 1 and impacts.camera.offset.is_zero_approx() == reduced, "no duplicate spark, shake respects settings")
			check((target_visual.position.x*side < 0) == (not reduced), "victim yields in strike direction")
			if reduced: check(controller.snapshot_hash() == baseline, "presentation never changes simulation")
			else: baseline = controller.snapshot_hash()
			steps(30)
			check(events.size() == 1 and a.active_attack == null, "one hit then normal recovery")
	setup(&"nabi")
	controller.training_dummy.global_position.x = 960
	press(controller.player, &"attack_special")
	steps(46)
	check(events.is_empty() and controller.player.active_attack == null and impacts.sparks.is_empty(), "empty rush recovers without a strike")


func _network_order() -> void:
	var state: Dictionary = JSON.parse_string(JSON.stringify(controller.network_snapshot()))
	check(controller.accept_remote_message(state, true), "restore event cursor")
	check(not controller.accept_remote_message(state, false), "skip historic event after resume")
	var next := {"epoch":state.epoch, "event_seq":state.event_seq+1, "tick":state.tick+1}
	check(controller.accept_remote_message(next, false), "fresh event accepted")
	check(not controller.accept_remote_message(next, false), "drop duplicate")
	check(not controller.accept_remote_message(state, true), "old snapshot cannot roll back")
	next.epoch += 1
	next.event_seq = 1
	next.tick = 1
	check(controller.accept_remote_message(next, false), "rematch resets stream")
	check(not controller.accept_remote_message(state, false), "ignore prior match")
	var restored := state.fighters[1] as Dictionary
	restored.state = "IDLE"
	restored.on_floor = true
	restored.wakeup_protection_ticks = 9
	controller.training_dummy.apply_network_snapshot(restored)
	target_visual.sync_visual(0.0)
	check(target_visual.requested_motion == &"wake_up", "20Hz client can skip WAKE_UP and still show protected wakeup")
	restored.state = "HITSTUN"
	restored.wakeup_protection_ticks = 0
	restored.hitstun_ticks = 2
	controller.training_dummy.apply_network_snapshot(restored)
	target_visual.sync_visual(0.0)
	target_visual.play_combat_event(&"hit_resolved", {"epoch":999, "event_seq":1, "tick":42,
		"result":"HIT", "defender_id":restored.id, "stun_ticks":30})
	target_visual.sync_visual(0.0)
	restored.hitstun_ticks = 29
	controller.training_dummy.apply_network_snapshot(restored)
	target_visual.sync_visual(0.0)
	var first: int = target_visual.sprite.frame
	restored.hitstun_ticks = 15
	controller.training_dummy.apply_network_snapshot(restored)
	target_visual.sync_visual(0.0)
	check(target_visual.sprite.frame > first and target_visual._reaction_duration_ticks == 30, "20Hz re-hit advances through the new reaction")


func _capture() -> void:
	root.size = Vector2i(1280,720)
	scene.get_node("Interface").hide()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/combat-impact"))
	for action: StringName in [&"attack_light",&"attack_special",&"use_equipment"]:
		setup(&"nabi", &"ja-hyun")
		var a := controller.player
		var d := controller.training_dummy
		var selection := LoadoutSelection.new()
		selection.character_id = &"nabi"
		selection.accessory_id = &"pebble-yoyo"
		a.configure_profile(LoadoutBuilder.build(selection, catalog).profile)
		controller.reset_match()
		a.global_position = Vector2(500,572)
		a.facing = 1
		d.facing = -1
		d.global_position = a.global_position + Vector2({&"attack_light":82,&"attack_special":300,&"use_equipment":206}[action],0)
		steps(3)
		for frame: int in (149 if action == &"attack_light" else 100):
			if frame == 15: press(a,action)
			if action == &"attack_light" and a.active_attack and not a.active_attack.is_finisher and a.buffered_intent == null:
				press(a, action)
			steps(1)
			_pose()
			await process_frame
			if frame in [23,33,38,43,51,65,85]:
				await RenderingServer.frame_post_draw
				var path := "res://build/combat-impact/%s-%d.png" % [action,frame]
				check(root.get_texture().get_image().save_png(path) == OK, "saved frame")
