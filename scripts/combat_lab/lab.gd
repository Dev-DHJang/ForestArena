extends Node2D
## Practice and replay share exactly one fixed-step route. Nothing is persisted.
signal closed
const Moves := preload("res://scripts/combat_lab/lab_moves.gd")
const Controller := preload("res://scripts/combat_lab/lab_match.gd")
const DummyBody := preload("res://scripts/combat_lab/lab_fighter.gd")
const FighterScene := preload("res://scenes/fighters/ja_hyun_fighter.tscn")
const Presentation := preload("res://scripts/local_fighter_presentation.gd")
const PuppetVisual := preload("res://scripts/combat_lab/wooden_dummy.gd")
const RULES := preload("res://assets/combat/two_fighter_combat_rules.tres")
const Forest := preload("res://scripts/combat_lab/forest_practice.gd")
const Roster := preload("res://scripts/combat_lab/roster.gd")
const StudyMatch := preload("res://scripts/combat_lab/roster_match.gd")
const SHORTCUTS := [KEY_U,KEY_I,KEY_O,KEY_H,KEY_N,KEY_M]
const ACTIONS := [&"jump", &"attack_light", &"attack_heavy", &"attack_special"]
const PARTNERS := [&"ja-hyun", &"nabi"]
const BEHAVIOR := ["정지", "방어", "점프", "AI"]
const ROUTINES := ["특수", "약 연계", "강", "공중 약", "공중 강"]
const MAX_TICKS := 60 * 180
var forest: Forest
var sheet: Roster
var settings := {}
var controls := {}
var embedded := false
var style := 0
var alternate := false
var demo := false
var partner_index := 0
var behavior := 0
var routine := 0
var enhanced := true
var stopped := false
var slow := false
var replay := false
var duration := 0
var tape := {}
var sim: Controller
var puppet_visual: Node2D
var partner_visual: Node2D
var _arena: Node2D
var _catalog: LocalPlayCatalog
var _bot: LocalAICommandSource
var _step := false
var _subframe := 0
var _pending_actions: Array[StringName] = []
var _heal := false
var _last_direction := CombatIntent.Direction.NEUTRAL
@onready var panel := $HUD/Panel
@onready var touch := $HUD/Touch

func _ready() -> void:
	if not OS.is_debug_build() or OS.has_feature("demo") or "--demo" in OS.get_cmdline_user_args():
		set_physics_process(false)
		queue_free()
		return
	_catalog = LocalPlayCatalog.new()
	# Neither participant equips an item in this scene.
	touch.ACTIONS.erase(&"use_equipment")
	touch.get_node("UseEquipmentVisual").hide()
	touch.get_node("EquipmentReadiness").hide()
	touch.apply_accessibility(settings)
	touch.apply_menu_controls(controls)
	panel.setup(self)
	$Arena.apply_accessibility(settings)
	$Arena.set_process(false)
	reset_session()
	ForestArenaAudio.set_context("match")

func select_forest(who: int, move: int, opponent: bool) -> void:
	sheet = null
	forest = Forest.new(who, move)
	demo = opponent
	style = Moves.Style.FLURRY
	alternate = false
	routine = 0
	reset_session()

func select_input(who: int, cells: int, slot: int, opponent: bool) -> void:
	forest = null
	sheet = Roster.new(who,cells,slot)
	demo = opponent
	style = int(sheet.chosen().set)-1
	alternate = slot == Roster.SPECIAL_B
	routine = 0
	reset_session()

func shortcut(offset: int) -> void:
	if sheet != null and not demo and not replay and not panel.choosing:
		_pending_actions.append(StringName("study_%d" % (8+offset)))

func _practice_gap() -> float:
	if forest != null: return forest.gap()
	if sheet != null: return sheet.practice_gap()
	if demo and routine != 0: return 80
	match style:
		Moves.Style.RUSH, Moves.Style.REACH: return 186
		Moves.Style.SEED: return 205
		Moves.Style.SEEKER: return 158
		_: return 80

func _fighter(profile: RuntimeCombatProfile, local: bool, data: CharacterData) -> FighterController:
	var body := FighterScene.instantiate() as FighterController
	if profile.character_id == &"lab-dummy": body.set_script(DummyBody)
	body.character_data = data
	body.fighter_id = &"player" if local else &"rival"
	body.position = Vector2(640 + _practice_gap() * (-0.5 if local else 0.5), 572)
	body.facing = 1 if local else -1
	body.controlled_by_input = local
	body.show_debug_body = false
	body.get_node("Hitbox/CollisionShape2D").shape = body.get_node("Hitbox/CollisionShape2D").shape.duplicate()
	_arena.add_child(body)
	if not body.configure_profile(profile): push_error("Invalid lab profile")
	return body

func reset_session(playback := false) -> void:
	_release_controls()
	_last_direction = CombatIntent.Direction.NEUTRAL
	_subframe = 0
	_step = false
	stopped = false
	replay = playback and duration > 0
	if not replay:
		tape.clear()
		duration = 0
	if is_instance_valid(_arena):
		remove_child(_arena)
		_arena.queue_free()
	_arena = Node2D.new()
	add_child(_arena)
	var training := sheet.profile() if sheet != null else Moves.profile(style, alternate)
	var data := CharacterData.new()
	data.character_id = training.character_id
	data.base_stats = training.stats
	data.base_move_set = training.move_set
	var human_plays_puppet := demo if forest != null else not demo
	var puppet := _fighter(training, human_plays_puppet, data)
	puppet.set("sheet",sheet)
	var selection := LoadoutSelection.new()
	selection.character_id = Forest.IDS[forest.index] if forest != null else PARTNERS[partner_index]
	var profile := LoadoutBuilder.build(selection, _catalog.combat).profile
	var partner := _fighter(profile, not human_plays_puppet, _catalog.combat.character_by_id(selection.character_id))
	puppet_visual = PuppetVisual.new()
	puppet_visual.set_index = style
	puppet_visual.enhanced = enhanced
	puppet.add_child(puppet_visual)
	partner_visual = Presentation.new()
	partner.add_child(partner_visual)
	partner_visual.set_process(false)
	sim = StudyMatch.new() if sheet != null else Controller.new()
	sim.player = puppet if human_plays_puppet else partner
	sim.training_dummy = partner if human_plays_puppet else puppet
	sim.rules = RULES.duplicate(true)
	sim.rules.special_cooldown_ticks = 300
	sim.stage_data = $Stage.stage_data
	sim.configure_profiles_on_ready = false
	_arena.add_child(sim)
	sim.set_physics_process(false)
	sim.configure_lab(puppet, partner, style, alternate)
	touch.special_uses_gauge = sim.player.uses_special_gauge()
	_bot = LocalAICommandSource.new(sim.training_dummy.fighter_id, 7301, {"simplified_combat":true})
	$Arena.baseline_flash = true
	$Arena.play_combat_event(&"reset", {})
	$Ranges.controller = sim
	$Effects.setup(sim, puppet_visual, enhanced, settings.get("reduce_visual_effects",false))
	sync_effects()
	sim.presentation_event.connect(_event)
	if forest == null: sim.impact.connect($Effects.on_impact)
	$Camera.zoom = Vector2.ONE * 1.5
	$Camera.position = Vector2(640, 490)
	$Camera.offset = Vector2.ZERO
	ForestArenaAudio.stop_effects("Combat")
	ForestArenaAudio.set_match_paused(false)
	_refresh()

func sync_effects() -> void:
	partner_visual.reduce_impacts = not enhanced or $Effects.reduced

func _event(event: StringName, payload: Dictionary) -> void:
	partner_visual.play_combat_event(event, payload)
	if not enhanced and event == &"hit_resolved" and payload.result not in ["IMMUNE","MISS"]:
		$Arena.play_combat_event(event, payload)
	if event == &"land" and enhanced:
		var fighter := sim.player if payload.fighter_id == sim.player.fighter_id else sim.training_dummy
		if fighter.landing_down_ticks > 0:
			$Effects.landing(fighter.position)
			ForestArenaAudio.play_event(&"hit_heavy")
			return
	if enhanced and event == &"hit_resolved":
		if forest == null: return
		$Effects.forest_contact(payload)
	if event == &"attack_started" and payload.character_id == &"lab-dummy" and payload.action_id == &"attack_special":
		ForestArenaAudio.play_event(&"swing_heavy")
		return
	# Local-only, single signal subscription. Do not change the shared LAN sequence.
	var sound := ForestArenaAudio.resolve_event(event, payload)
	if not sound.is_empty(): ForestArenaAudio.play_event(StringName(sound))

func _release_controls() -> void:
	if is_instance_valid(touch): touch.release_all_touches()
	_pending_actions.clear()
	_heal = false

func _input(event: InputEvent) -> void:
	if not is_instance_valid(sim): return
	if panel.choosing:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE: back()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if forest != null and event.keycode in [KEY_BRACKETLEFT,KEY_BRACKETRIGHT]:
			var direction := 1 if event.keycode == KEY_BRACKETRIGHT else -1
			select_forest(forest.index,posmod(forest.move+direction,ROUTINES.size()),demo)
		if sheet != null:
			if event.keycode in SHORTCUTS: shortcut(SHORTCUTS.find(event.keycode))
			if event.keycode in [KEY_BRACKETLEFT,KEY_BRACKETRIGHT]:
				var delta := 1 if event.keycode == KEY_BRACKETRIGHT else -1
				select_input(sheet.index,sheet.size,posmod(sheet.focus+delta,14),demo)
		match event.keycode:
			KEY_ESCAPE: back()
			KEY_R: reset_session()
			KEY_P: pause(not stopped)
			KEY_PERIOD: step_once()
	if not replay:
		if event is InputEventScreenTouch and event.pressed and panel.over_shortcut(event.position): return
		touch.handle_pointer_event(event)

func _notification(what: int) -> void:
	if not is_instance_valid(sim): return
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		pause(true)
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not embedded: back()

func back() -> void:
	if panel.choosing:
		panel.close_picker()
		return
	_release_controls()
	set_physics_process(false)
	ForestArenaAudio.stop_effects("Combat")
	ForestArenaAudio.set_match_paused(false)
	ForestArenaAudio.set_context("home")
	if embedded:
		closed.emit()
		queue_free()
	else: get_tree().quit()

func pause(value: bool) -> void:
	stopped = value
	_step = false
	if value: _release_controls()
	ForestArenaAudio.set_match_paused(value)
	_refresh()

func step_once() -> void:
	if not stopped: pause(true)
	_step = true

func restore_health() -> void:
	if not replay: _heal = true

func _physics_process(_delta: float) -> void:
	if panel.choosing: return
	if not replay:
		for action: StringName in ACTIONS:
			if Input.is_action_just_pressed(action) and not _pending_actions.has(action):
				_pending_actions.append(action)
	if stopped and not _step: return
	_subframe = (_subframe + 1) % 4
	if slow and _subframe != 0 and not _step: return
	_step = false
	advance()

func _commands(t: int) -> Array[CombatIntent]:
	var commands: Array[CombatIntent] = []
	var direction := sim._current_direction()
	if direction != CombatIntent.Direction.NEUTRAL or direction != _last_direction:
		var edge := CombatIntent.Edge.HOLD if direction == _last_direction else CombatIntent.Edge.PRESS
		if direction == CombatIntent.Direction.NEUTRAL: edge = CombatIntent.Edge.RELEASE
		commands.append(CombatIntent.new(t, &"player", &"move", direction, edge))
	_last_direction = direction
	for action: StringName in _pending_actions:
		commands.append(CombatIntent.new(t, &"player", action, direction, CombatIntent.Edge.PRESS, sim._context_for(sim.player)))
	_pending_actions.clear()
	if demo: _demo_commands(commands, t)
	elif behavior == 1:
		commands.append(CombatIntent.new(t, &"rival", &"move", CombatIntent.Direction.DOWN, CombatIntent.Edge.HOLD))
	elif behavior == 2 and t % 75 == 6:
		commands.append(CombatIntent.new(t, &"rival", &"jump"))
	elif behavior == 3: commands.append_array(_bot.commands_for_tick(t, sim.snapshot()))
	return commands

func _demo_commands(commands: Array[CombatIntent], t: int) -> void:
	if forest != null:
		forest.demo(commands,t,sim.partner,sim.puppet)
		return
	var puppet := sim.puppet
	var dx := sim.partner.position.x - puppet.position.x
	var dir := CombatIntent.Direction.RIGHT if dx > 0 else CombatIntent.Direction.LEFT
	if sheet != null:
		# A facing direction on the shortcut never substitutes a side attack.
		var m := sheet.chosen()
		var cycle := 330 if sheet.focus >= 12 else maxi(140,80 + int(m.count*m.gap))
		var beat := (t-1) % cycle
		var step := dir if absf(dx) > sheet.practice_gap()+6 else CombatIntent.Direction.NEUTRAL
		if puppet.active_attack == null:
			commands.append(CombatIntent.new(t,&"rival",&"move",step))
		if beat == 23:
			commands.append(CombatIntent.new(t,&"rival",&"attack_special",dir))
		# Supply a test jab only for an idle viewer. Manual movement still lets a parry miss.
		if m.kind == "counter" and beat == 24 + puppet.attacks[sheet.focus].startup_ticks:
			if commands.all(func(c: CombatIntent) -> bool: return c.fighter_id != &"player") and sim.partner.state == FighterController.State.IDLE:
				commands.append(CombatIntent.new(t,&"player",&"attack_light",CombatIntent.Direction.LEFT if dx > 0 else CombatIntent.Direction.RIGHT))
		return
	var phase := (t - 1) % (330 if routine == 0 else 132)
	var step_dir := dir if absf(dx) > _practice_gap() - 2 else CombatIntent.Direction.NEUTRAL
	commands.append(CombatIntent.new(t, &"rival", &"move", step_dir))
	var action: StringName
	if phase == 24:
		action = [&"attack_special", &"attack_light", &"attack_heavy", &"jump", &"jump"][routine]
	if routine == 1 and phase in [42,65]: action = &"attack_light"
	if routine >= 3 and phase == (56 if routine == 3 else 52): action = &"attack_light" if routine == 3 else &"attack_heavy"
	if not action.is_empty():
		commands.append(CombatIntent.new(t, &"rival", action, dir, CombatIntent.Edge.PRESS, sim._context_for(puppet)))

func advance() -> void:
	# Each show is a complete, independently replayable take. No free meter in a match.
	if forest != null and demo and not replay and sim.tick >= Forest.CYCLE and sim.partner.active_attack == null:
		var was_stopped := stopped
		reset_session()
		if was_stopped: pause(true)
	if (replay and sim.tick >= duration) or not sim.winner_id.is_empty() or sim.is_draw or sim.tick >= MAX_TICKS:
		pause(true)
		return
	var t := sim.tick + 1
	if not replay:
		var commands := _commands(t)
		if not commands.is_empty() or _heal: tape[t] = {"input": commands, "heal": _heal}
		_heal = false
		duration = t
	if tape.has(t):
		if tape[t].heal:
			for f: FighterController in [sim.player, sim.training_dummy]:
				if f.current_hp > 0: f.current_hp = f.runtime_profile.stats.max_hp
		for intent: CombatIntent in tape[t].input: sim.submit_intent(intent)
	$Arena._process(1.0 / 60.0)
	$Effects.advance()
	sim.step_fixed_tick(false)
	if sheet != null:
		puppet_visual.set_index = sim.style
		puppet_visual.modulate.a = 0.30 if sim.hidden_left > 0 else 1.0
	puppet_visual.advance_visual()
	partner_visual.sync_visual(1.0 / 60.0)
	_frame_fighters()
	$Camera.offset = $Effects.shake()
	if replay and sim.tick == duration: pause(true)
	_refresh()

func _frame_fighters() -> void:
	# Keep both silhouettes between the upper status strip and the lower hint.
	var mid := (sim.player.position + sim.training_dummy.position) * 0.5
	var gap := (sim.player.position - sim.training_dummy.position).abs()
	var width := get_viewport_rect().size.x
	var fit := minf(420.0 / (gap.y + 132), width / (gap.x + 180))
	var zoom := clampf(fit, 0.8, 1.5)
	var half := width / (2 * zoom) - 72
	$Camera.zoom = Vector2.ONE * zoom
	$Camera.position = Vector2(clampf(mid.x, sim.player.position.x - half, sim.player.position.x + half), minf(490, mid.y - 40 - 50 / zoom))

func _refresh() -> void:
	var display := sim.snapshot()
	if sheet != null and not demo and sheet.focus < Roster.SPECIAL_A:
		# The highlighted shortcut is a normal move. Only the two finishers share cooldown.
		for fighter: Dictionary in display.fighters:
			if fighter.id == "player":
				fighter.special_cooldown_ticks = 0
				if sheet.focus in [6,7]: fighter.on_floor = true
	touch.update_snapshot(display)
	panel.refresh()
