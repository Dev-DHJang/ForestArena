extends FighterController
## Detached effects, counters and healing never generate a local contact box.
const Sheet := preload("res://scripts/combat_lab/roster.gd")
var detached_special := false
var sheet: Sheet
var _jump_delay := 0
var _shortcut := -1

# The training puppet repeats demonstrations, including its charge skill.
func uses_special_gauge() -> bool:
	return false

func consume_intent(intent: CombatIntent, rules: CombatRules) -> void:
	if sheet != null and String(intent.action_id).begins_with("study_"):
		_shortcut = int(String(intent.action_id).trim_prefix("study_"))
		if _shortcut >= 8 and _shortcut < sheet.moves.size():
			super.consume_intent(CombatIntent.new(intent.tick,fighter_id,&"attack_special",intent.direction),rules)
		_shortcut = -1
		return
	if sheet == null or intent.edge != CombatIntent.Edge.PRESS or intent.action_id != &"attack_special":
		super.consume_intent(intent,rules)
		return
	# The highlighted input is a shortcut. Actual air moves still require leaving the floor.
	if sheet.focus in [6,7] and is_on_floor() and active_attack == null and state in [State.IDLE,State.RUN]:
		super.consume_intent(CombatIntent.new(intent.tick, fighter_id, &"jump"), rules)
		if state == State.JUMP:
			_jump_delay = 5
		return
	super.consume_intent(intent,rules)

func step_tick(rules: CombatRules) -> void:
	if _jump_delay > 0:
		_jump_delay -= 1
		if _jump_delay == 0 and state in [State.JUMP,State.FALL] and not is_on_floor():
			super.consume_intent(CombatIntent.new(0, fighter_id, &"attack_special"),rules)
	super.step_tick(rules)

func _select_attack(intent: CombatIntent) -> AttackData:
	if sheet == null: return super._select_attack(intent)
	var slot := _shortcut if _shortcut >= 0 else sheet.focus
	if intent.action_id != &"attack_special":
		var pair := 0
		if not is_on_floor(): pair = 6
		elif intent.direction == CombatIntent.Direction.UP: pair = 4
		elif intent.direction in [CombatIntent.Direction.LEFT,CombatIntent.Direction.RIGHT]: pair = 2
		slot = pair + int(intent.action_id == &"attack_heavy")
	if is_on_floor() == (slot in [6,7]): return null
	if (slot == 6 and air_light_used) or (slot == 7 and air_heavy_used): return null
	return attacks[slot]

func attack_hit_windows() -> Array[Dictionary]:
	if sheet != null and active_attack != null:
		var move: Dictionary = active_attack.get_meta("study")
		if move.kind in Sheet.DETACHED or (move.count == 0 and move.kind not in ["bind","time"]): return []
	elif detached_special and active_attack != null and active_attack.action_id == &"attack_special":
		return []
	var windows := super.attack_hit_windows()
	for window: Dictionary in windows:
		# Only the final pulse inherits the launch and landing flags.
		if window.index >= 0 and window.attack.hit_reaction == AttackData.HitReaction.LIGHT_STAGGER:
			window.attack.is_launcher = false
			window.attack.landing_knockdown = false
			window.attack.launch_vector = Vector2.RIGHT
	return windows
