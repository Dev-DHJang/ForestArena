extends "res://tests/premium_menu_runtime.gd"

# Record the actual menu on a disposable local profile, without starting a match.
func run() -> void:
	OUTPUT = "res://build/roster-preset-art/after"
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	DirAccess.make_dir_recursive_absolute(qa_dir)
	check(capture and DisplayServer.get_name() != "headless", "use a graphical Godot viewport")
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_size(root.size)
	app = load("res://scenes/local_ai_app.tscn").instantiate()
	app.save_path = qa_dir + "/profile.json"
	app.db_session_path = qa_dir + "/db-session.json"
	app.demo_guest_session_path = qa_dir + "/demo-session.json"
	root.add_child(app)
	root.get_node("ForestArenaAudio").settings_path = qa_dir + "/audio.cfg"
	await settle()
	check(app.store.grant_first("ja-hyun"), "first character")
	app._show_home()
	await settle()
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUTPUT + "/lobby.png") == OK, "lobby capture")
	await open_menu("preset")
	await frame("preset-ja-hyun")
	await press("menu/preset/edit/character")
	await frame("picker")
	# Historical slots can still be viewed. Do not grant access or apply the slots.
	var owner: String = app._menu_owner_key()
	var slots := ["ja-hyun", "myo-ryung", "yu-ran", "nabi"]
	for i in range(1, slots.size()):
		app.menu_store._owners[owner].slots[i] = {"character": slots[i], "accessory": ""}
	check(app.menu_store._commit_presets(app.menu_store._owners.duplicate(true)), "fixture slots")
	app.menu_router.reset()
	await open_menu("preset")
	for i in range(1, slots.size()):
		await press("menu/preset/slot/%d" % i)
		check_menu_portrait(slots[i])
		await frame("preset-" + slots[i])
	check(app.store.data.selected_character == "ja-hyun", "preview leaves current fighter alone")
	app.menu_router.reset()
	await open_menu("character_collection", {"selected_id":"ja-hyun"})
	for id in ["ja-hyun", "myo-ryung", "yu-ran", "nabi"]:
		var group := "character" if app.catalog.is_playable_character(StringName(id)) else "preview"
		await press("menu/character_collection/" + group + "/" + id)
		check(app.menu_router.state.selected_id == id, "opened " + id)
		await frame(id)
	app.menu_router.reset()
	await open_menu("collection", {"category":"character"})
	await frame("collection")
	app.queue_free()
	root.get_node("ForestArenaAudio").shutdown()
	await process_frame
	await process_frame
	await create_timer(0.15).timeout
	_cleanup(qa_dir)
	print("PORTRAIT CAPTURE ", checks.size(), " checks. Failures ", failures)
	quit(0 if failures.is_empty() else 1)
