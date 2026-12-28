extends "res://scripts/combat_lab/lab_match.gd"
## Only the practice scene constructs this controller. Each detached effect retains
## the casting move, including when a different input starts before it arrives.
const Sheet := preload("res://scripts/combat_lab/roster.gd")
var current: Dictionary = {}
var hidden_left := 0
var shield_left := 0
var charge := 0
var _cast := -1
var _counter_tick := -1
var _replies := 0

func configure_lab(dummy: FighterController, other: FighterController, index: int, alt: bool) -> void:
	super.configure_lab(dummy, other, index, alt)
	var sheet: Sheet = puppet.get("sheet")
	puppet.current_hp = puppet.runtime_profile.stats.max_hp
	if sheet.chosen().kind == "heal": puppet.current_hp -= 36
	if sheet.chosen().kind == "charge": puppet.runtime_state.special_cooldown_ticks = 180

func _special_active() -> bool:
	return puppet.active_attack != null and puppet.state == F.ATTACK_ACTIVE and current.kind == "counter"

func _drive_move() -> void:
	hidden_left = maxi(0,hidden_left-1)
	shield_left = maxi(0,shield_left-1)
	if puppet.state in GONE:
		hidden_left = 0
		shield_left = 0
		charge = 0
	if puppet.active_attack == null: return
	var a := puppet.active_attack
	if _cast != puppet.activation_serial:
		_cast = puppet.activation_serial
		current = a.get_meta("study")
		style = int(current.set)-1
		alternate = a.visual_state_id == &"alternate"
		countered = false
		_replies = 0
		_rush_stopped = false
		if current.air and puppet.is_on_floor() and current.kind != "leap":
			puppet.velocity.y = -328
		if a.action_id == &"attack_special" and charge > 0:
			puppet.runtime_state.special_cooldown_ticks = maxi(0,puppet.runtime_state.special_cooldown_ticks-charge)
			charge = 0
	if puppet.state == F.ATTACK_STARTUP and current.kind == "rush" and puppet.attack_phase_tick >= a.startup_ticks-6:
		_rush_step(false)
	if puppet.state != F.ATTACK_ACTIVE: return
	var t := puppet.attack_phase_tick
	if t == 0: _cast_effect(current)
	if current.kind == "rush" and not _rush_stopped and t < 13:
		_rush_step(Sheet.crosses(current) and t >= (current.count-1)*current.gap)
	if current.kind == "counter" and countered and _replies < current.count and tick == _counter_tick:
		_return_strike(a)
	if current.kind == "evade" and t < 8:
		puppet.move_and_collide(Vector2(-9*puppet.locked_facing,0))
	if current.kind == "counter" and not countered and t+1 == a.active_ticks and current.hint.contains("회복"):
		_heal(12)

func _rush_step(cross: bool) -> void:
	var facing := puppet.locked_facing
	var distance := clampf((partner.position.x-puppet.position.x)*facing-51,0,16)
	if cross: distance = 16
	puppet.move_and_collide(Vector2(distance*facing,0))

func _return_strike(attack: AttackData) -> void:
	_replies += 1
	_counter_tick = tick + int(current.gap)
	super._return_strike(_pulse(attack,_replies >= current.count))

func _pulse(attack: AttackData, final: bool) -> AttackData:
	if final: return attack
	var response: AttackData = attack.duplicate(true)
	response.damage = minf(attack.damage / attack.get_meta("study").count,2)
	response.knockback = 0
	response.hit_reaction = AttackData.HitReaction.LIGHT_STAGGER
	response.is_launcher = false
	response.landing_knockdown = false
	return response

func _heal(amount: float) -> void:
	var hp := puppet.current_hp
	puppet.current_hp = minf(hp + amount,puppet.runtime_profile.stats.max_hp)
	health_gain = puppet.current_hp - hp
	last_outcome = "회복 +%d" % roundi(health_gain)

func _cast_effect(m: Dictionary) -> void:
	match m.kind:
		"shot","seek","root":
			var kind := "seed" if m.kind == "shot" else ("leaf" if m.kind == "seek" else "root")
			# Independent salvos, delayed traps and seekers use live collision checks.
			for i: int in maxi(1,int(m.count)):
				var offset := Vector2(32,-43)
				var delay := i * int(m.gap)
				if kind == "root":
					offset = Vector2(98, -38)
					delay += 22
				elif kind == "leaf":
					offset = Vector2(9,-113 if i%2 == 0 else -12)
					delay += 6
				_add_field(kind,offset,delay)
				var field: Dictionary = fields.back()
				field["beat"] = i
				if m.air and kind == "seed": field.p.y = puppet.position.y+20
		"heal":
			_heal(12 if m.hint.contains("소량") else 24)
			if m.hint.contains("무적"): puppet.invulnerability_ticks = 90
		"boost":
			if m.hint.contains("무적"):
				puppet.invulnerability_ticks = 72
				last_outcome = "무적"
			elif m.hint.contains("방어") or m.hint.contains("피해 감소"):
				shield_left = 180
				last_outcome = "피해 감소"
			else:
				boost_left = 180
				last_outcome = "공격 강화"
		"charge":
			if m.hint.contains("체력을"): puppet.current_hp = maxf(1,puppet.current_hp-6)
			charge = mini(240,charge+90)
			puppet.runtime_state.special_cooldown_ticks = maxi(0,puppet.runtime_state.special_cooldown_ticks-90)
			last_outcome = "필살 충전"
		"vanish":
			hidden_left = 108
			last_outcome = "투명화"
		"evade":
			if not m.hint.contains("가능한"): puppet.invulnerability_ticks = 22
			last_outcome = "회피"
		"leap":
			puppet.velocity.y = -675
			puppet.air_jumps_remaining = 1
			last_outcome = "높은 도약"

func _advance_field(item: Dictionary) -> void:
	var m: Dictionary = item.attack.get_meta("study")
	if item.age < item.delay and item.kind == "seed":
		item.age += 1
		return
	if item.age == item.delay: item.attack = _pulse(item.attack,item.beat+1 >= m.count)
	super._advance_field(item)

func _resolve_contact(ctx: HitContext, overlap: Rect2) -> HitResult:
	if ctx.defender == puppet and shield_left > 0:
		ctx.attack = ctx.attack.duplicate(true)
		ctx.attack.damage *= 0.5
	var result := super._resolve_contact(ctx,overlap)
	if ctx.attacker != puppet or result.type != HitResult.Type.HIT: return result
	var m: Dictionary = ctx.attack.get_meta("study")
	if m.kind == "rush" and not Sheet.crosses(m): _rush_stopped = true
	if m.kind in ["bind","time"] or m.hint.contains("봉쇄") or m.hint.contains("빙결"):
		if m.hint.contains("봉쇄") or m.hint.contains("자원"):
			seal_left = 120
		else:
			slow_left = 120
			partner.runtime_profile.stats.ground_speed = _normal_speed.x/2
			partner.runtime_profile.stats.air_speed = _normal_speed.y/2
	if m.kind == "counter" and m.hint.contains("무적"): puppet.invulnerability_ticks = 60
	return result

func lab_state() -> Dictionary:
	var state := super.lab_state()
	state.merge({"charge":charge, "hidden":hidden_left,"shield":shield_left,"cast":_cast,"replies":_replies,"reply_tick":_counter_tick})
	return state
