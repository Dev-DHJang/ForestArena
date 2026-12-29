extends SceneTree
## Use --write-movie with --fixed-fps 60 and -- <index 0..3>.
var lab
var who: int
func _initialize() -> void: call_deferred("record")

func record() -> void:
	who = int(OS.get_cmdline_user_args()[0])
	var audio := root.get_node("ForestArenaAudio")
	audio.set_levels(0.0,0.85,false,false)
	lab = load("res://scenes/combat_lab.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.select_forest(who,0,true)
	lab.panel._open_forest()
	for n: int in 72: await physics_frame
	lab.panel._picker.get_node("watch").pressed.emit()
	lab.panel._tool("fx")
	await show(120)
	lab.panel._tool("fx")
	lab.reset_session(true)
	await show(120)
	for move: int in [1,2,3,4]:
		lab.select_forest(who,move,true)
		await show([0,150,90,108,108][move])
	lab.select_forest(who,0,true)
	lab.panel._tool("slow")
	await show(120,4)
	lab.pause(true)
	audio.shutdown()
	for i: int in 14: await physics_frame
	lab.queue_free()
	await process_frame
	quit()

func show(ticks: int, stretch := 1) -> void:
	for n: int in ticks:
		for substep: int in stretch:
			await physics_frame
			if substep==0: lab.advance()
	print("TAKE ",who," ",lab.forest.description()," ",ticks," ",stretch," ",lab.sim.total_damage)
