extends "res://_workspace/motion-naturalness-v1/render-pilot.gd"
## Render the actual match to the viewport; process-local candidate injection only.
func run() -> void:
	var args := OS.get_cmdline_user_args()
	var pending := "--candidate" in args
	flipped = "--left" in args
	small = flipped
	output = args[args.find("--output") + 1]
	catalog_path = "res://_workspace/combat-gear-refresh/motions/catalog.json"
	if pending: load_candidates()
	root.size = Vector2i(960,540)
	root.content_scale_size = Vector2i(960,540)
	var clips: Array = []
	for cid: String in ["ja-hyun","nabi"]:
		for motion: String in ["special_scarf_sweep","equipment_yoyo_ground","equipment_yoyo_air"]:
			if cid == "nabi" and motion.begins_with("special"): continue
			clips.append(await capture_action(cid,motion))
	var sources := source_hashes()
	for path: String in ["scripts/equipment_visual.gd","scripts/data/loadout_builder.gd","scripts/data/character_stats.gd","scripts/scarf_sweep_geometry.gd","assets/loadouts/pebble_yoyo_accessory.tres","_workspace/combat-gear-refresh/motions/capture.gd"]:
		sources[path] = FileAccess.get_sha256("res://"+path)
	var report := {"clips":clips,"candidate":pending,"desktop":true,"mirror":flipped,"sources":sources,"errors":errors}
	var file := FileAccess.open(output.path_join("report.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	print("GEAR_CAPTURE cases=",clips.size()," errors=",errors)
	quit(int(not errors.is_empty()))

func capture_action(cid: String, motion: String) -> Dictionary:
	var scene := load("res://scenes/main.tscn").instantiate() as Node2D
	scene.set_script(null)
	var ctrl: MatchController = scene.get_node("MatchController")
	var catalog := LocalPlayCatalog.new().combat
	ctrl.rules = load("res://assets/combat/two_fighter_combat_rules.tres").duplicate(true)
	ctrl.loadout_catalog = catalog
	ctrl.player = scene.get_node("World/Player")
	ctrl.training_dummy = scene.get_node("World/TrainingDummy")
	var dir := -1 if flipped else 1
	ctrl.stage_data = ctrl.stage_data.duplicate(true)
	ctrl.stage_data.spawn_points[0] = Vector2(600,572)
	ctrl.stage_data.spawn_points[1] = Vector2(600+dir*(66 if motion.begins_with("special") else 200),572)
	for i: int in 2:
		var s := LoadoutSelection.new()
		s.character_id = StringName(cid) if i == 0 else (&"nabi" if cid == "ja-hyun" else &"ja-hyun")
		if i == 0: s.accessory_id = &"pebble-yoyo"
		if i == 0: ctrl.player_selection = s
		else: ctrl.training_dummy_selection = s
		var f := ctrl.player if i == 0 else ctrl.training_dummy
		f.character_data = catalog.character_by_id(s.character_id)
		f.fighter_id = &"motion-caster" if i == 0 else &"motion-target"
		f.show_debug_body = false
		f.add_child(Presentation.new())
	scene.get_node("Interface").visible = false
	root.add_child(scene)
	ctrl.set_physics_process(false)
	ctrl.bot_source = null
	ctrl.bot_sources.clear()
	scene.get_node("ArenaVisual").set_process(false)
	var camera := scene.get_node("Camera2D") as Camera2D
	camera.set_process(false)
	camera.position_smoothing_enabled = false
	camera.zoom = Vector2.ONE*(1.25 if small else 2.0)
	var player := ctrl.player
	player.facing = dir
	ctrl.training_dummy.facing = -dir
	for f: FighterController in [player,ctrl.training_dummy]:
		f.set_physics_process(false)
		install_candidates(f.get_node("Presentation"),String(f.runtime_profile.character_id))
	var visual := player.get_node("Presentation")
	if candidate_entries.get(cid,{}).has(motion) and motion.begins_with("equipment"):
		var point: Array = candidate_entries[cid][motion].candidate_cast_hand_from_feet
		var hand_offset := Vector2(point[0],point[1])
		var release: Array = candidate_entries[cid][motion].candidate_release_hand_from_feet
		var release_offset := Vector2(release[0],release[1])
		if motion.ends_with("_air"):
			player.runtime_profile.stats.air_cast_hand = hand_offset
			player.runtime_profile.stats.air_release_hand = release_offset
		else:
			player.runtime_profile.stats.ground_cast_hand = hand_offset
			player.runtime_profile.stats.ground_release_hand = release_offset
	var frames: Array = []
	var ticks := 116 if motion.begins_with("special") else 86
	var folder := output.path_join(cid+"__"+motion)
	DirAccess.make_dir_recursive_absolute(folder)
	var seen := {}
	for tick: int in ticks:
		await physics_frame
		if motion.ends_with("_air") and tick == 7:
			ctrl.submit_intent(CombatIntent.new(ctrl.tick+1,player.fighter_id,&"jump"))
		var cast_at := 14 if motion.ends_with("_air") else 9
		if tick == cast_at:
			var action := &"attack_special" if motion.begins_with("special") else &"use_equipment"
			ctrl.submit_intent(CombatIntent.new(ctrl.tick+1,player.fighter_id,action))
		ctrl.step_fixed_tick(false)
		for f: FighterController in [player,ctrl.training_dummy]:
			f.get_node("Presentation").sync_visual(1.0/60.0)
		camera.global_position = player.global_position + Vector2(dir * 85,-40)
		camera.force_update_scroll()
		scene.get_node("ArenaVisual").call("_process",1.0/60.0)
		var shown: String = String(visual.sprite.animation)
		var frame: int = visual.sprite.frame
		if shown == motion: seen[frame] = true
		var hand: Vector2 = visual.equipment_effects.hand_local
		var tip: Vector2 = visual.equipment_effects.display_tip()
		if candidate_entries.get(cid,{}).has(motion) and player.equipment_phase == "extend" and player.equipment_phase_tick == 17:
			var reach: float = player.runtime_profile.stats.standing_body.y*3.0
			check(absf(hand.distance_to(tip)-reach)<1.0,cid+" "+motion+" peak drawn reach within 1 px of 3H")
		frames.append({"tick":tick,"motion":shown,"frame":frame,"equipment_phase":player.equipment_phase,"phase_tick":player.equipment_phase_tick,"hand":[hand.x,hand.y],"tip":[tip.x,tip.y],"length":hand.distance_to(tip),"ground":player.is_on_floor()})
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_jpg(folder.path_join("%03d.jpg"%tick),0.88)==OK,"capture write")
	check(not seen.is_empty(),cid+" "+motion+" was activated")
	scene.queue_free()
	await process_frame
	return {"character":cid,"motion":motion,"frame_count":ticks,"seen":seen.keys(),"frames":frames}
