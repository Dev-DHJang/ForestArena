extends SceneTree
## LAB-VISUAL-01. Run with the real renderer, with -- --wide for 20:9.
var lab
var output := "res://build/combat-lab/"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		quit(2)
		return
	var wide := "--wide" in OS.get_cmdline_user_args()
	if wide:
		root.size = Vector2i(1600,720)
		output += "wide/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	lab = load("res://scenes/combat_lab.tscn").instantiate()
	lab.settings = {"text_scale":1.3 if wide else 1.0}
	root.add_child(lab)
	lab.set_physics_process(false)
	await physics_frame
	await physics_frame
	if "--movie" in OS.get_cmdline_user_args():
		await _movie()
		await _finish()
		return
	lab.advance()
	await _capture("idle")
	lab.panel._open_picker()
	await _capture("picker")
	lab.panel.close_picker()
	lab.demo = true
	for i: int in 12:
		lab.style = i
		lab.alternate = i in [0,3,5,6,8,11]
		lab.partner_index = i%2
		lab.reset_session()
		await physics_frame
		for t: int in range(1,87):
			if i == 9 and t == 24: lab._pending_actions.append(&"attack_light")
			lab.advance()
			if t in [31,37,45,49,63,85]:
				await _capture("set%02d-%03d" % [i+1,t])
				await physics_frame
	await _finish()

func _finish() -> void:
	root.get_node("ForestArenaAudio").shutdown()
	lab.queue_free()
	await process_frame
	await process_frame
	quit()

func _capture(key: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png(output + key + ".png") != OK: quit(1)

## Capture the live simulation and mixed audio using Godot's Movie Maker.
## Every clip follows the same 60 Hz path as manual practice.
func _movie() -> void:
	root.get_node("ForestArenaAudio").set_levels(0.14,0.85,false,false)
	lab.demo = true
	for i: int in range(-1, 12):
		lab.style = maxi(0,i)
		lab.enhanced = i >= 0
		lab.alternate = i in [-1,0,3,5,6,7,8,11]
		lab.partner_index = maxi(0,i)%2
		lab.reset_session(i == 0)
		for t: int in range(1,121):
			await physics_frame
			if i == 9 and t == 24: lab._pending_actions.append(&"attack_light")
			lab.advance()
		print("LAB-FILM ",i+1," ",lab.sim.last_outcome," ",lab.sim.total_damage)
	# Include ground and aerial attacks, followed by an impact on the puppet.
	lab.alternate = false
	for routine: int in range(1,6):
		lab.demo = routine < 5
		lab.routine = routine if lab.demo else 0
		lab.style = [0,0,1,2,2,9][routine]
		lab.reset_session()
		for t: int in range(1,121):
			await physics_frame
			if routine == 5 and t == 14: lab.sim.submit_intent(CombatIntent.new(t,&"rival",&"attack_heavy"))
			lab.advance()
		print("LAB-FILM routine ",routine," ",lab.sim.last_outcome," ",lab.sim.total_damage)
