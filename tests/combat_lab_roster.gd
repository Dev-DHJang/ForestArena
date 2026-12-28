extends SceneTree
## LAB-56. Exercise the live controllers without rendering the entire film library.
const Sheet := preload("res://scripts/combat_lab/roster.gd")
const D := CombatIntent.Direction
var lab
var failures: Array[String] = []
var contacts := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, why: String) -> void:
	if not ok and failures.size() < 25: failures.append(why)

func _run() -> void:
	var audio := root.get_node("ForestArenaAudio")
	audio.set_levels(0,0,true,false)
	lab = load("res://scenes/combat_lab.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	await physics_frame
	audio.shutdown()
	await _picker()
	await _manual()
	await _repeat_specials()
	await _replay()
	await _library()
	lab.queue_free()
	audio.shutdown()
	await process_frame
	await process_frame
	if failures.is_empty():
		print("LAB-56 PASS 56 fighters, 170 sheets, 1072 inputs, shortcuts, demo, replay and picker")
	else:
		for why: String in failures: push_error(why)
	quit(0 if failures.is_empty() else 1)

func _picker() -> void:
	lab.advance()
	lab.pause(true)
	lab.panel.buttons.roster.pressed.emit()
	var picker = lab.panel._picker
	check(picker.matches.size()==56 and lab.stopped,"open complete catalogue")
	picker.get_node("next").pressed.emit()
	check(picker.page==1,"page")
	picker._filter("루피")
	check(picker.matches==[54],"name search")
	picker._rows.get_node("person54").pressed.emit()
	picker._detail.get_node("size8").pressed.emit()
	picker._detail.get_node("move13").pressed.emit()
	check(picker.draft.moves[0].form.contains("기어") and picker.draft.chosen().no==34,"form and B")
	lab.back()
	check(lab.sheet==null and lab.stopped and lab.duration==1,"cancel kept pause and tape")
	lab.panel._open_roster()
	picker = lab.panel._picker
	picker._filter("56")
	picker._submit("56")
	picker._detail.get_node("watch").pressed.emit()
	check(lab.demo and lab.sheet.index==55 and lab.duration==0 and lab.tape.is_empty(),"apply demo")
	lab.panel._change("mode")
	check(not lab.demo and lab.sim.player==lab.sim.puppet and lab.sheet.index==55,"swap roles")
	lab.panel._open_picker()
	lab.panel._select(5)
	check(lab.sheet==null and lab.style==5 and lab.sim.fields.is_empty(),"restore representative kit")
	await process_frame

func _manual() -> void:
	for slot: int in 14:
		lab.select_input(4,7,13,false)
		await physics_frame
		for i: int in 5: lab.advance()
		var body: FighterController = lab.sim.puppet
		if slot >= 8:
			lab.panel.buttons["quick%d"%(slot-8)].pressed.emit()
		else:
			if slot>=6:
				lab._pending_actions.append(&"jump")
				for i: int in 5: lab.advance()
			var direction: int = [D.NEUTRAL,D.RIGHT,D.UP,D.NEUTRAL][floori(slot/2.0)]
			var action := &"attack_light" if slot%2==0 else &"attack_heavy"
			lab.sim.submit_intent(CombatIntent.new(lab.sim.tick+1,&"player",action,direction))
		lab.advance()
		check(body.active_attack == body.attacks[slot],"manual slot %d"%slot)
	for slot: int in [6,7,11,12,13]:
		lab.select_input(0,5,slot,false)
		await physics_frame
		lab.advance()
		lab._pending_actions.append(&"attack_special")
		for i: int in 9: lab.advance()
		check(lab.sim.player.active_attack == lab.sim.player.attacks[slot],"shortcut slot %d"%slot)

func _repeat_specials() -> void:
	# A demonstration must keep looping after two casts, even though real
	# fighters now need basic attacks to replenish their special gauges.
	for roster: bool in [false, true]:
		if roster:
			lab.select_input(0,5,13,true)
		else:
			lab.sheet = null
			lab.style = 0
			lab.routine = 0
			lab.demo = true
			lab.reset_session()
		await physics_frame
		for i: int in 694: lab.advance()
		check(lab.sim.puppet.activation_serial == 3, "third puppet special in demo, roster %s" % roster)
		check(lab.touch.special_uses_gauge and lab.sim.player.uses_special_gauge(), "human opponent retains match gauges")
	lab.select_input(0,5,13,false)
	await physics_frame
	lab.advance()
	lab._pending_actions.append(&"attack_special")
	for i: int in 3: lab.advance()
	check(not lab.touch.special_uses_gauge and lab.sim.player.runtime_state.special_cooldown_ticks > 290, "puppet uses five-second cooldown")
	check(lab.panel.buttons.quick4.disabled and lab.touch._is_action_unready(&"attack_special"), "puppet button and shortcut share cooldown")
	check(not lab.touch._charge_bars[&"attack_special"].visible, "no stock gauge for timed puppet")
	for i: int in 303: lab.advance()
	check(not lab.panel.buttons.quick4.disabled and not lab.touch._is_action_unready(&"attack_special"), "both controls ready together")

func _replay() -> void:
	for sample: Array in [[0,5,13],[32,5,13],[3,4,13],[8,4,13],[54,8,7]]:
		lab.select_input(sample[0],sample[1],sample[2],true)
		await physics_frame
		var frames: Array[Dictionary] = []
		for i: int in 108:
			lab.advance()
			frames.append(lab.sim.lab_state())
		lab.panel._tool("fx")
		lab.reset_session(true)
		await physics_frame
		for i: int in frames.size():
			lab.advance()
			check(lab.sim.lab_state()==frames[i],"replay %s tick %d"%[sample,i])
		check(lab.stopped,"replay stopped")

func _impact(ctx: HitContext,_point: Vector2,_result: HitResult,_power: int) -> void:
	if ctx.attacker == lab.sim.puppet: contacts += 1

func _library() -> void:
	var seen := {}
	var forms := 0
	var kinds := {}
	check(Sheet.BOOK.data.size()==56,"catalogue length")
	for who: int in Sheet.BOOK.data.size():
		var person: Dictionary = Sheet.BOOK.data[who]
		for cells: int in Sheet.sizes_for(person):
			var sheet := Sheet.new(who,cells,0)
			var profile := sheet.profile()
			check(profile.is_valid_definition() and profile.move_set.slots.size()==14,"valid sheet "+person.id)
			forms += 1
			for slot: int in sheet.moves.size():
				var m: Dictionary = sheet.moves[slot]
				var key := "%s/%02d"%[person.id,m.no]
				if seen.has(key): continue
				seen[key] = true
				kinds[m.kind] = true
				lab.select_input(who,cells,slot,true)
				contacts = 0
				lab.sim.impact.connect(_impact)
				await physics_frame
				for t: int in maxi(111,90+int(m.count*m.gap)):
					for cmd: CombatIntent in lab._commands(t+1): lab.sim.submit_intent(cmd)
					lab.sim.step_fixed_tick(false)
				check(lab.sim.puppet.activation_serial==1 and lab.sim.current==m,key+" demo cast")
				if m.count>0: check(contacts==m.count,key+" hit count "+str(contacts))
				match m.kind:
					"charge": check(lab.sim.charge>0,key+" charge")
					"heal": check(lab.sim.health_gain>0,key+" heal")
					"counter": check(lab.sim.countered,key+" counter")
					"leap": check(lab.sim.last_outcome=="높은 도약",key+" leap")
	check(forms==170 and seen.size()==1072 and kinds.size()==21,"catalogue coverage")
