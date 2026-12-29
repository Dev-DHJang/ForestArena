extends SceneTree
## FOREST-EDGE. Sample each technique during a real demo. Apply that snapshot
## to an isolated actor, then query real collision with three target positions.
const Reach := preload("res://scripts/attack_reach_trail.gd")
var lab
var cases: Array[Dictionary]=[]
var failures: Array[String]=[]
var checked := 0
func _initialize() -> void: call_deferred("run")

func run() -> void:
	var audio := root.get_node("ForestArenaAudio")
	audio.set_levels(0,0,true,false)
	lab = load("res://scenes/combat_lab.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	await physics_frame
	audio.shutdown()
	for who: int in 4:
		for routine: int in 5:
			lab.select_forest(who,routine,true)
			await physics_frame
			var previous := -1
			for t: int in 140:
				lab.advance()
				var actor: FighterController=lab.sim.partner
				if actor.activation_serial == previous: continue
				var edge := Reach.sample(actor)
				if edge.is_empty(): continue
				previous = actor.activation_serial
				var value: Dictionary=lab.sim.network_snapshot().fighters[1]
				cases.append({"who":who,"move":routine,"source":value,"edge":edge})
	for item: Dictionary in cases:
		for sign_x: int in [-1,1]:
			for distance: int in [-1,0,1]:
				lab.select_forest(item.who,item.move,true)
				await physics_frame
				test_boundary(item,sign_x,distance)
	lab.queue_free()
	await process_frame
	await process_frame
	print("FOREST-EDGE ",cases.size()," inputs, ",checked," checks, errors ",failures.size()," ",failures.slice(0,6))
	quit(0 if cases.size()==30 and failures.is_empty() else 1)

func test_boundary(item: Dictionary, side: int, distance: int) -> void:
	var actor: FighterController = lab.sim.partner
	var target: FighterController = lab.sim.puppet
	actor.apply_network_snapshot(item.source)
	var from_wire := Reach.sample(actor)
	if from_wire!=item.edge: failures.append(str(item.source.attack_id)+" wire")
	# Mirror a local pose around its origin. Preserve live timing and attack ID.
	actor.locked_facing = side
	actor.facing = side
	var front := -INF
	var center_y := 0.0
	for window: Dictionary in actor.attack_hit_windows():
		for area: Rect2 in window.boxes:
			var x: float=area.end.x if side==1 else -area.position.x
			if x>front:
				front=x
				center_y=area.get_center().y
	var target_half:=target.get_hurtbox_rect().size.x*0.5
	target.global_position=Vector2((front+target_half+distance)*side,center_y+34)
	lab.sim._resolve_hits()
	var hit: bool=lab.sim.total_damage>0
	if hit!=(distance<0):
		failures.append("%s side %d dx %d got %s" % [item.source.attack_id,side,distance,hit])
	checked+=1
