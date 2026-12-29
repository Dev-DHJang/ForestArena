extends SceneTree
## FOREST-04. Run both sides through ordinary commands. The direct side never
## calls the demonstration generator. No character data or combat state is patched.
const Reach := preload("res://scripts/attack_reach_trail.gd")
const Practice := preload("res://scripts/combat_lab/forest_practice.gd")
const F := FighterController.State
var lab
var errors: Array[String] = []
var hits: Array[Dictionary] = []
var moves := {}
var compared := 0
var boxes := 0

func _initialize() -> void:
	call_deferred("_run")

func expect(ok: bool, name: String) -> void:
	if not ok and errors.size()<20: errors.append(name)

func _run() -> void:
	var audio := root.get_node("ForestArenaAudio")
	audio.set_levels(0,0,true,false)
	lab = load("res://scenes/combat_lab.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	await physics_frame
	audio.shutdown()
	await _navigation()
	for i: int in 4:
		for routine: int in 5:
			for watch: bool in [false,true]:
				await _verify(i,routine,watch)
	expect(moves.size() == 60,"30 moves per facing %s" % moves.size())
	await _repeat()
	await _conditions()
	await _feedback(audio)
	lab.queue_free()
	audio.shutdown()
	await process_frame
	await process_frame
	for line: String in errors: push_error(line)
	print("FOREST-04 ", "PASS" if errors.is_empty() else "FAIL"," moves × sides ",moves.size()," replay ticks ",compared," active boxes ",boxes)
	quit(0 if errors.is_empty() else 1)

func _navigation() -> void:
	var ui = lab.panel
	var catalog := LocalPlayCatalog.new()
	for who: int in 4:
		expect(catalog.is_playable_character(Practice.IDS[who]) == (who<2),"product restriction")
	lab.advance()
	var tick: int = lab.sim.tick
	ui.buttons.forest.pressed.emit()
	ui._picker.get_node("fighter2").pressed.emit()
	ui._picker.get_node("close").pressed.emit()
	expect(lab.forest == null and lab.sim.tick == tick and not lab.stopped,"cancel")
	ui.buttons.forest.pressed.emit()
	ui._picker.get_node("fighter3").pressed.emit()
	ui._picker.get_node("move2").pressed.emit()
	ui._picker.get_node("watch").pressed.emit()
	expect(lab.demo and lab.forest.index == 3 and lab.forest.move == 2,"choose")
	ui.buttons.mode.pressed.emit()
	expect(not lab.demo and lab.sim.player == lab.sim.partner,"role flip")
	ui.buttons.who.pressed.emit()
	expect(lab.forest.index == 0,"cycle")
	ui.buttons.roster.pressed.emit()
	ui._picker._detail.get_node("play").pressed.emit()
	expect(lab.forest == null and lab.sheet != null,"56 picker")
	ui.buttons.forest.pressed.emit()
	ui._picker.get_node("play").pressed.emit()
	ui.buttons.set.pressed.emit()
	ui._picker.get_node("set1").pressed.emit()
	expect(lab.forest == null and lab.sheet == null and lab.style == 1,"12 picker")
	await physics_frame

func _observe(event: StringName, payload: Dictionary) -> void:
	if event == &"hit_resolved": hits.append(payload)

func _input_for(t: int, i: int, routine: int) -> void:
	# Timings recorded independently with the current jump and gravity values.
	if t == 24:
		lab._pending_actions.append([&"attack_special",&"attack_light",&"attack_heavy",&"jump",&"jump"][routine])
	if routine == 1:
		var body: FighterController = lab.sim.player
		if body.state == F.ATTACK_RECOVERY and body.attack_phase_tick == 0 and not body.active_attack.is_finisher:
			lab._pending_actions.append(&"attack_light")
	if routine >= 3 and t == [[56,52],[59,55],[62,60],[58,56]][i][routine-3]:
		lab._pending_actions.append(&"attack_light" if routine == 3 else &"attack_heavy")

func _verify(i: int, routine: int, watch: bool) -> void:
	if not lab.enhanced: lab.panel._tool("fx")
	lab.select_forest(i,routine,watch)
	await physics_frame
	var body: FighterController = lab.sim.partner
	var label := "%d/%d/%s" % [i,routine,watch]
	expect(body.runtime_profile.character_id == Practice.IDS[i] and body.controlled_by_input != watch, label+" role")
	hits.clear()
	lab.sim.presentation_event.connect(_observe)
	var trace: Array[String] = []
	for t: int in range(1,151):
		if not watch: _input_for(t,i,routine)
		lab.advance()
		trace.append(lab.sim.snapshot_hash())
		if body.active_attack:
			moves["%s/%s" % [body.active_attack.attack_id,watch]] = true
			expect(lab.partner_visual.missing_motion == &"",label+" missing pose")
		var trail := Reach.sample(body)
		var geometry: Array = body.get_debug_geometry().hitboxes
		expect(trail.is_empty()==geometry.is_empty(),label+" active gate")
		if trail.is_empty(): continue
		var edge: float = -INF if body.locked_facing > 0 else INF
		for box: Dictionary in geometry:
			edge = maxf(edge,box.x+box.w) if body.locked_facing > 0 else minf(edge,box.x)
			boxes += 1
		expect(is_equal_approx(edge,trail.tip.x),label+" range")
	var count: int = [[10,1,3,1][i],[4,3,4,3][i],1,1,1][routine]
	expect(hits.size()==count,label+" hit count "+str(hits.size()))
	for n: int in hits.size():
		var hit := hits[n]
		expect(hit.result=="HIT" and hit.attacker_id==body.fighter_id,label+" contact")
		if routine == 0:
			expect(hit.power == (4 if n == hits.size()-1 else 2),label+" strength")
			if n>0: expect(hit.tick-hits[n-1].tick == (6 if i==0 else 3),label+" rhythm")
	lab.panel._tool("fx")
	lab.reset_session(true)
	await physics_frame
	for frame: String in trace:
		lab.advance()
		expect(frame==lab.sim.snapshot_hash(),label+" replay "+str(lab.sim.tick))
		compared += 1
	expect(lab.stopped and lab.get_node("Camera").offset.is_zero_approx(),label+" baseline")

func _repeat() -> void:
	lab.panel._tool("fx")
	lab.select_forest(2,0,true)
	for n: int in 3:
		await physics_frame
		for t: int in Practice.CYCLE: lab.advance()
		expect(lab.sim.chain==3 and lab.sim.tick==Practice.CYCLE,"repeat "+str(n))

func _feedback(audio: Node) -> void:
	expect(audio.resolve_event(&"hit_resolved",{"result":"BLOCK","power":4})=="","guard break has one sound")
	expect(audio.resolve_event(&"hit_resolved",{"result":"BLOCK","power":1})=="guard_hit","guard sound")
	expect(audio.resolve_event(&"hit_resolved",{"result":"HIT","power":2,"action_id":"attack_special"})=="hit_light","early beat")
	expect(audio.resolve_event(&"hit_resolved",{"result":"HIT","power":4,"action_id":"attack_special"})=="special_hit","closing beat")
	var expected := ""
	for reduced: bool in [false,true]:
		lab.settings["reduce_visual_effects"] = reduced
		lab.select_forest(2,0,true)
		await physics_frame
		for step: int in 39: lab.advance()
		expect(lab.partner_visual.effects.reduced == reduced,"accessibility")
		expect(lab.get_node("Camera").offset.is_zero_approx() == reduced,"impact shake")
		expect(lab.get_node("Effects").sparks.size()==3,"one flash per beat")
		if reduced: expect(lab.sim.snapshot_hash()==expected,"impact preference")
		expected = lab.sim.snapshot_hash()

func _conditions() -> void:
	for behavior: int in [0,1,2,3]:
		lab.behavior = behavior
		lab.select_forest(3,0,false)
		await physics_frame
		hits.clear()
		lab.sim.presentation_event.connect(_observe)
		for t: int in range(1,75):
			if t==24: lab._pending_actions.append(&"attack_special")
			lab.advance()
		if behavior == 1: expect(hits.size()==1 and hits[0].result=="BLOCK","dummy block")
	lab.behavior = 0
	for dx: float in [0.0,1.0,2.0]:
		lab.select_forest(3,0,false)
		await physics_frame
		# Yu-ran's front edge is 82. A 54-wide hurtbox just touches at gap 109.
		lab.sim.puppet.position.x = lab.sim.partner.position.x + 108 + dx
		for t: int in range(1,61):
			if t==24: lab._pending_actions.append(&"attack_special")
			lab.advance()
		expect((lab.sim.total_damage>0)==(dx==0),"boundary "+str(dx))
