extends RefCounted
## The selected routine describes real inputs, never a replacement move set.
const IDS := [&"ja-hyun", &"nabi", &"myo-ryung", &"yu-ran"]
const NAMES := ["자현","나비","묘령","유란"]
const SPECIAL := ["목도리 회전","통과 후 발톱 베기","연속 발차기","꼬리 쓸기"]
const LIGHTS := [4,3,4,3]
const INPUTS := ["특수  L", "약  J  반복", "강  K", "점프 후 약  Space + J", "점프 후 강  Space + K"]
const CYCLE := 210
const ACTIONS := [&"attack_special",&"attack_light",&"attack_heavy",&"attack_light",&"attack_heavy"]
var index: int
var move: int

func _init(who: int, choice: int) -> void:
	index = who
	move = choice

func gap() -> float:
	if move == 0: return [108.0,240.0,58.0,90.0][index]
	if move == 2 and index == 0: return 156.0
	if move == 3 and index < 2: return 132.0
	return 58.0 if move == 1 else 73.0

func description() -> String:
	return [SPECIAL[index],"약공격 %d단 연계" % LIGHTS[index],"지상 강공격","공중 약공격","공중 강공격"][move]

func demo(commands: Array[CombatIntent], t: int, actor: FighterController, target: FighterController) -> void:
	var dir := CombatIntent.Direction.RIGHT if actor.position.x < target.position.x else CombatIntent.Direction.LEFT
	var action: StringName
	if t == 24:
		action = &"jump" if move >= 3 else ACTIONS[move]
	elif move == 1 and actor.active_attack and actor.active_attack.action_id == &"attack_light":
		# Buffer the next press in recovery using each authored combo link.
		if not actor.active_attack.is_finisher and actor.state == FighterController.State.ATTACK_RECOVERY and actor.attack_phase_tick == 0:
			action = &"attack_light"
	elif move >= 3 and t == 24 + air_delay(actor):
		action = ACTIONS[move]
	if action:
		commands.append(CombatIntent.new(t,actor.fighter_id,action,dir))

func air_delay(actor: FighterController) -> int:
	# Hit during descent. Keep the jump, gravity and startup from the real profile.
	var stats := actor.runtime_profile.stats
	var flight := roundi(120.0 * stats.jump_velocity / stats.gravity)
	for a: AttackData in actor.attacks:
		if a.activation_context == AttackData.ActivationContext.AIR and a.action_id == ACTIONS[move]:
			return maxi(2,flight - a.startup_ticks - 5)
	return 2
