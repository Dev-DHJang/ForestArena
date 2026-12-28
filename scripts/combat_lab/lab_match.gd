extends MatchController
## This controller is instantiated only by the local debug scene. Timing and
## ordinary hits go through the product controller, including all guard rules.
const Moves := preload("res://scripts/combat_lab/lab_moves.gd")
const S := Moves.Style
const F := FighterController.State
const GONE := [F.FALLING_OUT, F.RING_OUT, F.DEAD, F.MATCH_ENDED]
signal impact(context: HitContext, point: Vector2, result: HitResult, emphasis: int)
var puppet: FighterController
var partner: FighterController
var style := 0
var alternate := false
var fields: Array[Dictionary] = []
var boost_left := 0
var slow_left := 0
var seal_left := 0
var countered := false
var health_gain := 0.0
var total_damage := 0.0
var chain := 0
var last_hit := -100
var last_source: StringName
var last_outcome := ""
var _normal_speed: Vector2
var _rush_stopped := false

func configure_lab(dummy: FighterController, other: FighterController, index: int, alt: bool) -> void:
	puppet = dummy
	partner = other
	style = index
	alternate = alt
	var stats := partner.runtime_profile.stats
	_normal_speed = Vector2(stats.ground_speed, stats.air_speed)
	puppet.set("detached_special", style in [S.SEED, S.ROOT, S.SEEKER, S.COUNTER, S.MEND])
	reset_match()
	if style == S.MEND and not alt: puppet.current_hp -= 36.0

func _process_intents() -> void:
	if seal_left > 0:
		for i: int in range(_queued_intents.size() - 1, -1, -1):
			var cmd := _queued_intents[i]
			if cmd.fighter_id == partner.fighter_id and cmd.action_id == &"attack_special" and cmd.tick <= tick:
				_queued_intents.remove_at(i)
	super._process_intents()

func _special_active() -> bool:
	return puppet.state == F.ATTACK_ACTIVE and puppet.active_attack != null and puppet.active_attack.action_id == &"attack_special"

func _resolve_hits() -> void:
	boost_left = maxi(0, boost_left - 1)
	seal_left = maxi(0, seal_left - 1)
	slow_left = maxi(0, slow_left - 1)
	if puppet.state in GONE:
		fields.clear()
		boost_left = 0
	if partner.state in GONE:
		slow_left = 0
		seal_left = 0
	if slow_left == 0:
		partner.runtime_profile.stats.ground_speed = _normal_speed.x
		partner.runtime_profile.stats.air_speed = _normal_speed.y
	_drive_move()
	super._resolve_hits()
	for item: Dictionary in fields.duplicate():
		_advance_field(item)

func _drive_move() -> void:
	if _special_active():
		if puppet.attack_phase_tick == 0:
			countered = false
			_rush_stopped = false
			_activate()
		if style == S.RUSH and not alternate and not _rush_stopped:
			var step := Vector2(16 * puppet.locked_facing, 0)
			var gap := (partner.position.x - puppet.position.x) * puppet.locked_facing - 54
			if absf(partner.position.y - puppet.position.y) < 76:
				step.x = puppet.locked_facing * clampf(gap, 0, 16)
			puppet.move_and_collide(step)

func _activate() -> void:
	match style:
		S.SEED: _add_field("ring" if alternate else "seed", Vector2(30, -42))
		S.ROOT:
			for i: int in (3 if alternate else 1):
				_add_field("root", Vector2(82 + 68 * i, -38), 25 + i * 9)
		S.SEEKER:
			_add_field("leaf", Vector2(0, -120), 9)
			if alternate: _add_field("leaf", Vector2(-16, -16), 17)
		S.MEND:
			if alternate:
				boost_left = 180
				last_outcome = "공격 강화"
			else:
				var before := puppet.current_hp
				puppet.current_hp = minf(puppet.runtime_profile.stats.max_hp, before + 24)
				health_gain = puppet.current_hp - before
				last_outcome = "회복 +%d" % roundi(health_gain)

func _add_field(kind: String, offset: Vector2, delay := 0) -> void:
	offset.x *= puppet.locked_facing
	fields.append({"kind": kind, "p": puppet.position + offset, "age": 0, "delay": delay,
		"dir": puppet.locked_facing, "spent": false, "box": Rect2(), "attack": puppet.active_attack})

func _advance_field(item: Dictionary) -> void:
	item.age += 1
	var pos: Vector2 = item.p
	var phase: int = item.age - item.delay
	if phase <= 0: return
	var size := Vector2(34,34)
	var life := 55
	match item.kind:
		"seed": pos.x += item.dir * 10
		"ring":
			if phase == 28:
				item.dir *= -1
				item.spent = false
			pos.x += item.dir * 10
		"root":
			size = Vector2(74,104)
			life = 8
		"leaf":
			pos = pos.move_toward(partner.get_hurtbox_rect().get_center(), 6)
			life = 88
	item.p = pos
	item.box = Rect2(pos - size * 0.5, size)
	if not item.spent and partner.state not in GONE:
		var overlap: Rect2 = item.box.intersection(partner.get_hurtbox_rect())
		if overlap.has_area():
			var ctx := HitContext.new(tick, puppet, partner, item.attack)
			ctx.source_position = pos
			ctx.target_position = partner.position
			ctx.source_facing = item.dir
			_resolve_contact(ctx, overlap)
			item.spent = true
	if phase >= life or (item.spent and item.kind not in ["ring", "root"]):
		fields.erase(item)

func _return_strike(attack: AttackData) -> void:
	var reply := HitContext.new(tick, puppet, partner, attack)
	reply.source_facing = 1 if partner.position.x >= puppet.position.x else -1
	reply.source_position = puppet.position
	reply.target_position = partner.position
	_resolve_contact(reply, partner.get_hurtbox_rect())

func _resolve_contact(ctx: HitContext, overlap: Rect2) -> HitResult:
	if ctx.defender == puppet and style == S.COUNTER and _special_active() and not countered:
		countered = true
		_return_strike(puppet.active_attack)
		last_outcome = "반격 성공"
		var avoided := HitResult.new()
		avoided.type = HitResult.Type.IMMUNE
		return avoided
	if ctx.attacker == puppet and boost_left > 0:
		ctx.attack = ctx.attack.duplicate(true)
		ctx.attack.damage *= 1.5
	var was_guarding := ctx.defender.runtime_state.guarding
	var result := super._resolve_contact(ctx, overlap)
	if not result.landed(): return result
	var attack := ctx.attack
	var emphasis := 1
	if attack.action_id != &"attack_light": emphasis = 3
	if attack.is_finisher or attack.hit_reaction in [AttackData.HitReaction.SLAM, AttackData.HitReaction.KNOCK_DOWN]:
		emphasis = 4
	if attack.hit_reaction == AttackData.HitReaction.LIGHT_STAGGER: emphasis = 1
	elif not attack.hit_windows.is_empty(): emphasis = 4
	if result.type == HitResult.Type.BLOCK:
		var broken := was_guarding and not ctx.defender.runtime_state.guarding
		last_outcome = "가드 붕괴" if broken else "방어"
		emphasis = 4 if broken else 1
		chain = 0
	else:
		total_damage += result.damage
		chain = chain + 1 if tick - last_hit <= 42 and ctx.attacker.fighter_id == last_source else 1
		last_source = ctx.attacker.fighter_id
		last_hit = tick
		last_outcome = "적중 %.0f" % result.damage
		if ctx.attacker == puppet and attack.action_id == &"attack_special":
			if style == S.RUSH and not attack.has_meta("study"): _rush_stopped = true
			if style == S.BIND and not attack.has_meta("study"):
				if alternate: seal_left = 120
				else:
					slow_left = 120
					partner.runtime_profile.stats.ground_speed = _normal_speed.x / 2
					partner.runtime_profile.stats.air_speed = _normal_speed.y / 2
	if ctx.attacker == puppet and style == S.COUNTER and attack.action_id == &"attack_special": puppet.register_landed_hit(attack)
	impact.emit(ctx, overlap.get_center(), result, emphasis)
	return result

func lab_state() -> Dictionary:
	var copy := snapshot()
	var items: Array[Dictionary] = []
	for item: Dictionary in fields:
		var data := item.duplicate()
		data.erase("attack")
		items.append(data)
	copy.merge({"fields":items, "boost":boost_left, "slow":slow_left, "seal":seal_left,
		"countered":countered, "rush_stopped":_rush_stopped, "damage":total_damage, "chain":chain})
	return copy
