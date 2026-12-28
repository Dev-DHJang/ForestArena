extends Node2D
## Read-only equipment drawing. Geometry and hit resolution belong to combat.
var fighter: FighterController
var hand_local := Vector2.ZERO
var has_hand_anchor := false
var _texture: Texture2D
var _texture_id: StringName
const SPIN_TICKS_PER_TURN := 12.0

func display_rotation() -> float:
	# The face-on round disc spins about its axle; its world path/hitbox stays
	# entirely under combat authority. Hold the caught disc still in the palm.
	if fighter.equipment_phase == "startup": return 0.0
	var ability := fighter.equipment_ability()
	if ability == null: return 0.0
	var flight_tick := float(fighter.equipment_tick - ability.startup_ticks)
	if fighter.equipment_phase == "recovery":
		# A wall can start return early. Freeze at the actual catch tick rather
		# than assuming every cast reached the full outbound duration.
		flight_tick -= fighter.equipment_phase_tick + 1
	flight_tick = clampf(flight_tick, 0.0, ability.extend_ticks + ability.return_ticks)
	return flight_tick * TAU / SPIN_TICKS_PER_TURN * fighter.equipment_facing

func _process(_delta: float) -> void:
	queue_redraw()

func string_root() -> Vector2:
	return hand_local if has_hand_anchor else to_local(fighter.equipment_origin())

func display_tip() -> Vector2:
	var root_point := string_root()
	if fighter.equipment_phase in ["startup", "recovery"]: return root_point
	var tip := to_local(fighter.equipment_position)
	if fighter.equipment_phase == "return":
		# The wrist pulls back on the first return pose. Take up the slack
		# immediately, then slow the disc as it arrives in the moving palm.
		var ability := fighter.equipment_ability()
		var progress := clampf(float(fighter.equipment_phase_tick + 1) / float(ability.return_ticks),0.0,1.0)
		tip += (root_point - to_local(fighter.equipment_origin())) * progress
		tip = tip.lerp(root_point, progress)
	return tip

func _draw() -> void:
	if fighter == null or fighter.equipment_phase == "idle" or fighter.ring_out_hidden: return
	var ability := fighter.equipment_ability()
	if ability == null: return
	if _texture_id != ability.texture_id:
		_texture_id = ability.texture_id
		var manager := get_node_or_null("/root/ForestArenaResources")
		if manager != null: _texture = manager.load_texture(String(_texture_id))
	var root_point := string_root()
	var tip := display_tip()
	if root_point.distance_to(tip) > 2.0:
		draw_line(root_point, tip, Color("215458"), 3.2, true)
		draw_line(root_point, tip, Color("fff0ca"), 1.6, true)
	if ability.round_hitbox:
		draw_circle(tip, ability.hitbox_size.x * 0.5, Color("173d42"), true, -1, true)
	if _texture != null:
		draw_set_transform(tip, display_rotation())
		draw_texture_rect(_texture, Rect2(-ability.hitbox_size * 0.5, ability.hitbox_size), false)
		draw_set_transform(Vector2.ZERO)
