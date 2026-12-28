extends SceneTree

const Moves := preload("res://scripts/combat_lab/lab_moves.gd")
const S := Moves.Style
var failures: Array[String] = []
var lab
var launched := false
var replay_steps := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, reason: String) -> void:
	if not ok and reason not in failures: failures.append(reason)

func _run() -> void:
	root.get_node("ForestArenaAudio").set_levels(0,0,true,false)
	lab = load("res://scenes/combat_lab.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	await physics_frame
	await physics_frame
	var catalog := LocalPlayCatalog.new()
	check(not catalog.is_playable_character(&"lab-dummy"), "no product selection")
	var old_stats := catalog.combat.character_by_id(&"ja-hyun").base_stats
	var ground_speed := old_stats.ground_speed
	for style: int in Moves.SETS.size():
		for alt: bool in [false,true]:
			check(Moves.profile(style,alt).is_valid_definition(),"invalid kit %d" % style)
			lab.style = style
			lab.alternate = alt
			lab.demo = true
			lab.partner_index = int(alt)
			lab.enhanced = true
			lab.reset_session()
			await physics_frame
			_test_special(style,alt)
			await process_frame
	check(is_equal_approx(ground_speed, old_stats.ground_speed), "slow leaked to catalogue")
	await _behaviors()
	await _boundaries()
	await _touch_and_sound()
	lab.queue_free()
	await process_frame
	await _menu()
	if failures.is_empty():
		print("LAB-01 PASS 24 special variations, both roles, %d replay ticks, debug gate and menu" % replay_steps)
	else:
		for reason in failures: push_error(reason)
	root.get_node("ForestArenaAudio").shutdown()
	# Returning to the lobby switches both streams. Allow the audio thread
	# to release them even when headless frames run faster than the mixer.
	await create_timer(0.15).timeout
	quit(0 if failures.is_empty() else 1)

func _test_special(style: int, alt: bool) -> void:
	var states: Array[Dictionary] = []
	var sim: MatchController = lab.sim
	var old_hp: float = sim.puppet.current_hp
	var ordinary_speed: float = sim.partner.runtime_profile.stats.ground_speed
	var seen_field := false
	var contacts: Array[int] = []
	sim.impact.connect(func(_ctx, _point, _result, _emphasis): contacts.append(sim.tick))
	for t: int in range(1,107):
		if style == S.COUNTER and t == 24: lab._pending_actions.append(&"attack_light")
		if style == S.MEND and alt and t == 80: lab._pending_actions.append(&"attack_light")
		lab.advance()
		if not sim.fields.is_empty(): seen_field = true
		if style == S.FLURRY and alt and contacts.size() in [1,2,3,4]:
			check(sim.partner.landing_down_ticks == 0 and not sim.partner.landing_knockdown_pending, "early knockdown")
		if style == S.ROOT and alt and t == 104:
			check(lab.get_node("Camera").zoom.x < 1.5, "camera leaves room for high launch")
		if style == S.COUNTER and t == 31:
			var fx: Array = lab.get_node("Effects").sparks
			check(not fx.is_empty() and sim.partner.get_hurtbox_rect().has_point(fx[0].p),"return strike point")
		states.append(sim.lab_state())
	var name := "%d/%s" % [style+1,alt]
	print("kit ",name," hits ",sim.chain," total ",sim.total_damage," state ",sim.last_outcome)
	if style == S.MEND:
		if alt: check(sim.boost_left > 0, "buff duration")
		else: check(sim.puppet.current_hp == old_hp+24, "heal amount")
	else: check(sim.total_damage > 0, "no contact " + name)
	if style in [S.SEED,S.SEEKER,S.ROOT]: check(seen_field, "field missing "+name)
	if style == S.FLURRY: check(sim.chain == (5 if alt else 4), "flurry count "+name)
	if style == S.SEED:
		check(contacts.size() == (2 if alt else 1) and sim.total_damage == (14 if alt else 12), "outbound/return "+name)
		if contacts.size() == 2: check(contacts[0] < 64 and contacts[1] >= 64, "return timing")
	if style == S.COUNTER: check(sim.countered and sim.puppet.current_hp == old_hp,"counter "+name)
	if style == S.BIND:
		if alt: check(sim.seal_left > 0,"seal")
		else: check(is_equal_approx(sim.partner.runtime_profile.stats.ground_speed, ordinary_speed/2),"slow")
	lab.enhanced = false
	lab.reset_session(true)
	for t: int in states.size():
		lab.advance()
		if lab.sim.lab_state() != states[t]:
			check(false,"replay differs "+name+" tick "+str(t+1))
			break
		replay_steps += 1
	check(lab.stopped,"replay did not finish "+name)

func _behaviors() -> void:
	lab.demo = false
	lab.style = S.WEIGHT
	lab.alternate = true
	lab.enhanced = true
	for mode: int in 4:
		lab.behavior = mode
		lab.reset_session()
		await physics_frame
		for t: int in 38:
			if t == 4: lab._pending_actions.append(&"attack_special")
			lab.advance()
			if t == 9 and mode == 2: check(not lab.sim.partner.is_on_floor(),"jump behavior")
		if mode == 1:
			check(lab.sim.last_outcome == "가드 붕괴" and lab.sim.total_damage == 0,"guard break")
		if mode == 3: check(not lab.tape.is_empty() and lab.tape.size() > 1,"bot commands")
	lab.behavior = 0
	lab.demo = true
	lab.style = S.FLURRY
	for routine: int in range(1,5):
		lab.routine = routine
		lab.reset_session()
		await physics_frame
		var motions := {}
		for t: int in 112:
			lab.advance()
			if lab.sim.puppet.active_attack: motions[lab.sim.puppet.active_attack.visual_state_id] = true
		check(motions.has(["","finish","heavy","air_light","air_heavy"][routine]),"routine "+str(routine))
		check(lab.sim.total_damage > 0, "routine missed "+str(routine))
	lab.routine = 0

func _boundaries() -> void:
	lab.demo = false
	lab.style = S.MEND
	lab.alternate = true
	lab.reset_session()
	await physics_frame
	for t: int in 96:
		if t == 4: lab._pending_actions.append(&"attack_special")
		if t == 65: lab._pending_actions.append(&"attack_light")
		lab.advance()
	check(lab.sim.total_damage == 6, "boost must increase actual damage")
	lab.style = S.COUNTER
	lab.reset_session()
	await physics_frame
	for t: int in 48:
		if t == 2: lab._pending_actions.append(&"attack_special")
		lab.advance()
	check(not lab.sim.countered and lab.sim.total_damage == 0,"counter whiff")
	lab.style = S.BIND
	for alt: bool in [false,true]:
		lab.alternate = alt
		lab.reset_session()
		await physics_frame
		var base: float = lab.sim.partner.runtime_profile.stats.ground_speed
		for t: int in 153:
			if t == 3: lab._pending_actions.append(&"attack_special")
			if t == 70 and alt:
				lab.sim.submit_intent(CombatIntent.new(t+1,&"rival",&"attack_special"))
			lab.advance()
			if t == 71 and alt: check(lab.sim.partner.active_attack == null,"seal rejected input")
		check(lab.sim.seal_left + lab.sim.slow_left == 0 and lab.sim.partner.runtime_profile.stats.ground_speed == base,"expiry")
	lab.style = S.SEED
	lab.reset_session()
	await physics_frame
	for t: int in 19:
		if t == 4: lab._pending_actions.append(&"attack_special")
		lab.advance()
	check(not lab.sim.fields.is_empty(),"expected live projectile")
	lab.panel._select(0)
	await physics_frame
	check(lab.sim.fields.is_empty() and lab.tape.is_empty() and lab.sim.tick == 0,"switch clears all")
	lab.advance()
	lab.advance()
	Input.action_press("move_down")
	lab.advance()
	check(lab.sim.player.runtime_state.guarding,"held guard")
	lab.pause(true)
	Input.action_release("move_down")
	lab.pause(false)
	lab.advance()
	check(not lab.sim.player.runtime_state.guarding,"released guard after pause")
	lab.step_once()
	lab._physics_process(1.0/60.0)
	var stopped_at: int = lab.sim.tick
	lab._physics_process(1.0/60.0)
	check(stopped_at == 5 and lab.sim.tick == stopped_at,"manual step")
	lab.pause(false)
	lab.slow = true
	for i: int in 8: lab._physics_process(1.0/60.0)
	check(lab.sim.tick == stopped_at+2,"quarter speed")
	lab.sim.player.current_hp = 20
	lab.restore_health()
	lab.advance()
	check(lab.sim.player.current_hp == 100,"health button")
	lab.settings = {"reduce_visual_effects":true}
	lab.reset_session()
	await physics_frame
	for t: int in 18:
		if t == 2: lab._pending_actions.append(&"attack_heavy")
		lab.advance()
	check(lab.sim.total_damage > 0 and lab.get_node("Camera").offset == Vector2.ZERO,"reduced visuals")

func _touch_and_sound() -> void:
	lab.settings = {}
	lab.style = S.FLURRY
	lab.alternate = true
	lab.slow = false
	lab.reset_session()
	await physics_frame
	lab.advance()
	var regions: Dictionary = lab.touch.diagnostic_regions()
	check(not regions.has(&"use_equipment"), "unavailable equipment control")
	var audio := root.get_node("ForestArenaAudio")
	audio.set_levels(0,0.5,false,false)
	var count: int = audio.played_count
	var press := InputEventScreenTouch.new()
	press.position = regions[&"attack_special"].get_center()
	press.index = 7
	press.pressed = true
	lab._input(press)
	await physics_frame
	lab._physics_process(1.0/60.0)
	press.pressed = false
	lab._input(press)
	for t: int in 36: lab.advance()
	print("LAB-TOUCH ",lab.sim.tick," ",lab.tape.keys()," ",lab.sim.chain," ",audio.played_count-count)
	check(lab.sim.chain == 5 and not Input.is_action_pressed(&"attack_special"),"touch special and release")
	check(audio.played_count == count+6, "one swing and one sound per hit")
	lab.pause(true)
	var tick: int = lab.sim.tick
	var point: Vector2 = lab.get_node("Camera").offset
	check(not point.is_zero_approx(),"finisher shake")
	lab.panel._tool("fx")
	lab.panel._tool("boxes")
	check(not lab.enhanced and lab.get_node("Ranges").visible and lab.get_node("Camera").offset == Vector2.ZERO,"paused fx switch")
	lab.panel._open_picker()
	lab._physics_process(1.0/60.0)
	lab.back()
	check(lab.stopped and lab.sim.tick == tick and not lab.panel.choosing, "picker keeps pause")
	lab.reset_session(true)
	for t: int in tick: lab.advance()
	check(lab.sim.chain == 5 and lab.get_node("Camera").offset == Vector2.ZERO,"baseline replay")
	check(lab.get_node("Arena")._event_flash_ticks > 0, "baseline flash at contact")
	await process_frame
	await process_frame
	check(lab.get_node("Arena")._event_flash_ticks > 0, "paused flash duration")
	audio.set_levels(0,0,true,false)

func _menu() -> void:
	var app = load("res://scenes/local_ai_app.tscn").instantiate()
	var path := "user://lab-test-%d/profile.json" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	app.save_path = path
	app.db_session_path = path+".db"
	root.add_child(app)
	await create_timer(0.28).timeout
	for b: Node in app.find_children("*","Button",true,false):
		if b.text == "나비":
			b.pressed.emit()
			break
	await create_timer(0.28).timeout
	var before := JSON.stringify(app.store.data)
	app.menu_router.open("settings",{"category":"debug"})
	await create_timer(0.28).timeout
	var entry: Button
	for b: Node in app.page.find_children("*","Button",true,false):
		if b.text == "전투 실험장": entry = b
	check(entry != null,"debug button")
	if entry:
		entry.pressed.emit()
		await physics_frame
		check(app.screen == "combat_lab" and not app.layer.visible, "enter lab")
		app.handle_back_request(1000)
		await process_frame
		check(app.screen == "accessibility" and app.layer.visible and app.combat_lab == null, "back from lab")
		check(JSON.stringify(app.store.data) == before, "no store changes")
		app.demo_mode = true
		app.open_combat_lab()
		check(app.combat_lab == null,"demo protection")
	app.queue_free()
	await process_frame
