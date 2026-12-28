class_name HitResolver
extends RefCounted

const EffectControllerScript = preload("res://scripts/effect_controller.gd")
const EffectData = preload("res://scripts/data/combat_effect_data.gd")

static func resolve(context: HitContext, rules: CombatRules) -> HitResult:
	var result := HitResult.new()
	if context.attacker == null or context.defender == null or context.attack == null or context.attacker == context.defender or context.defender.state in [FighterController.State.FALLING_OUT, FighterController.State.RING_OUT, FighterController.State.DEAD, FighterController.State.MATCH_ENDED]:
		return result
	var attack := context.attack
	var defender := context.defender
	# Grounded down is a complete protected reaction, not a new combo target.
	# Airborne launch/tumble remains hittable until actual landing.
	if rules.simplified_combat and (defender.landing_down_ticks > 0 or (defender.state == FighterController.State.KNOCK_DOWN and defender.is_on_floor())):
		result.type = HitResult.Type.IMMUNE
		return result
	if defender.wakeup_protection_ticks > 0 and not attack.ignore_armor_and_immunity:
		result.type = HitResult.Type.IMMUNE
		return result
	var light := rules.simplified_combat and attack.action_id == &"attack_light" and attack.activation_context == AttackData.ActivationContext.GROUND and defender.is_on_floor()
	if light and defender.stagger_guard_requested and defender.input_direction == CombatIntent.Direction.DOWN:
		var continuation := defender.stagger_source == context.attacker.fighter_id and defender.stagger_serial == context.attacker.activation_serial and defender.stagger_next == attack.attack_id
		if not continuation and not attack.ignore_armor_and_immunity:
			defender.clear_stagger_link()
			defender.hitstun_ticks = 0
			defender.state = FighterController.State.GUARD
			defender.runtime_state.guarding = true
	if defender.runtime_state.guarding and not attack.ignore_armor_and_immunity:
		result.type = HitResult.Type.BLOCK
		result.guard_damage = attack.guard_damage if attack.guard_damage > 0.0 else attack.damage
		defender.runtime_state.guard_durability = maxf(0.0, defender.runtime_state.guard_durability - result.guard_damage)
		if defender.runtime_state.guard_durability <= 0.0:
			defender.runtime_state.guarding = false
			defender.hitstun_ticks = rules.guard_break_ticks
			defender.state = FighterController.State.HITSTUN
		EffectControllerScript.dispatch(EffectData.Trigger.ON_BLOCKED, context.attacker, defender, rules, attack.attack_id, 0, attack.tags)
		return result
	if (defender.invulnerability_ticks > 0 or defender.wakeup_protection_ticks > 0) and not attack.ignore_armor_and_immunity:
		result.type = HitResult.Type.IMMUNE
		return result
	if not attack.ignore_armor_and_immunity and _has_rule(defender.runtime_profile, CombatRuleData.Kind.IMMUNE_TAG, attack.tags):
		result.type = HitResult.Type.IMMUNE
		return result
	if not attack.ignore_armor_and_immunity and _has_rule(defender.runtime_profile, CombatRuleData.Kind.SUPER_ARMOR, attack.tags):
		if defender.state == FighterController.State.EQUIPMENT:
			defender._stop_equipment()
			defender.state = FighterController.State.IDLE if defender.is_on_floor() else FighterController.State.FALL
		result.type = HitResult.Type.ARMOR
		result.damage = attack.damage
		defender.current_hp = maxf(0.0, defender.current_hp - attack.damage)
		if defender.current_hp <= 0.0: defender.lose_stock(rules)
		return result
	var direction := _launch_direction(context)
	var speed := CombatMath.knockback_speed(attack, defender._stats().weight)
	# Preserve the middle strike's push inside the shared light range. At the
	# edge, limit its stopping distance so the next punch can still connect.
	if light and not attack.is_finisher and attack.hit_windows.is_empty() and is_zero_approx(direction.y):
		var reach := attack.hitbox_offset.x + attack.hitbox_size.x * 0.5 + defender.get_hurtbox_rect().size.x * 0.5
		var margin := reach - absf(context.target_position.x - context.source_position.x)
		speed = minf(speed, sqrt(2.0 * rules.ground_deceleration * maxf(0.0, margin - 1.0)))
	result.type = HitResult.Type.HIT
	result.damage = attack.damage
	result.knockback = Vector2.ZERO if _has_rule(defender.runtime_profile, CombatRuleData.Kind.IMMUNE_KNOCKBACK, attack.tags) else direction * speed
	if attack.schema_version == 4 and attack.landing_knockdown and attack.hit_reaction == AttackData.HitReaction.SLAM:
		result.knockback.y = minf(rules.max_fall_speed, maxf(result.knockback.y, attack.knockback))
	result.hitstun_ticks = 0 if _has_rule(defender.runtime_profile, CombatRuleData.Kind.IMMUNE_HITSTUN, attack.tags) else CombatMath.hitstun_ticks(attack, defender._stats().weight, rules)
	var reaction: int = attack.hit_reaction
	if _has_rule(defender.runtime_profile, CombatRuleData.Kind.IMMUNE_KNOCKDOWN, attack.tags) and reaction in [AttackData.HitReaction.KNOCK_DOWN, AttackData.HitReaction.SLAM, AttackData.HitReaction.CRUMPLE]:
		reaction = AttackData.HitReaction.NORMAL_HIT
	if rules.simplified_combat and reaction == AttackData.HitReaction.KNOCK_DOWN and defender.is_on_floor():
		result.hitstun_ticks = rules.landing_down_ticks
	result.reaction = AttackData.HitReaction.keys()[reaction]
	defender.apply_hit(attack, result.knockback, result.hitstun_ticks, rules, reaction)
	if light and not attack.is_finisher and defender.state == FighterController.State.HITSTUN:
		for link: ComboLinkData in context.attacker.runtime_profile.move_set.combo_links:
			if link.from_attack_id == attack.attack_id and link.input_action_id == &"attack_light":
				defender.stagger_source = context.attacker.fighter_id
				defender.stagger_next = link.next_attack_id
				defender.stagger_serial = context.attacker.activation_serial + 1
				break
	if defender.landing_down_ticks > 0: result.hitstun_ticks = defender.landing_down_ticks
	if attack.pull_ticks > 0 and defender.state not in [FighterController.State.RING_OUT, FighterController.State.DEAD]:
		defender.begin_pull(context.source_position, speed, attack.pull_ticks, attack.pull_stop_distance)
	# Gauge changes only after effective damage; blocked, immune and armored hits do not fill it.
	if not rules.simplified_combat: context.attacker.runtime_state.ultimate_gauge = minf(rules.ultimate_gauge_max, context.attacker.runtime_state.ultimate_gauge + result.damage * rules.ultimate_gauge_per_damage_dealt + attack.resource_gain)
	if not rules.simplified_combat: defender.runtime_state.ultimate_gauge = minf(rules.ultimate_gauge_max, defender.runtime_state.ultimate_gauge + result.damage * rules.ultimate_gauge_per_damage_taken)
	EffectControllerScript.dispatch(EffectData.Trigger.ON_HIT, context.attacker, defender, rules, attack.attack_id, 0, attack.tags)
	EffectControllerScript.dispatch(EffectData.Trigger.ON_INCOMING_HIT, defender, context.attacker, rules, attack.attack_id, 0, attack.tags)
	EffectControllerScript.dispatch(EffectData.Trigger.ON_DAMAGED, defender, context.attacker, rules, attack.attack_id, 0, attack.tags)
	if defender.state == FighterController.State.KNOCK_DOWN: EffectControllerScript.dispatch(EffectData.Trigger.ON_KNOCK_DOWN, defender, context.attacker, rules, attack.attack_id, 0, attack.tags)
	if defender.state == FighterController.State.DEAD: EffectControllerScript.dispatch(EffectData.Trigger.ON_KILL, context.attacker, defender, rules, attack.attack_id, 0, attack.tags)
	return result


static func _has_rule(profile: RuntimeCombatProfile, kind: CombatRuleData.Kind, tags: Array[StringName]) -> bool:
	if profile == null: return false
	for rule: CombatRuleData in profile.combat_rules:
		if rule.kind != kind: continue
		if kind != CombatRuleData.Kind.IMMUNE_TAG or rule.tags.any(func(tag: StringName) -> bool: return tags.has(tag)):
			return true
	return false


static func _launch_direction(context: HitContext) -> Vector2:
	var attack := context.attack
	if attack.launch_mode == AttackData.LaunchMode.TOWARD_SOURCE:
		var direction := context.source_position - context.target_position
		return Vector2(context.source_facing, 0) if direction.is_zero_approx() else direction.normalized()
	if attack.launch_mode == AttackData.LaunchMode.AWAY_FROM_SOURCE:
		var direction := context.target_position - context.source_position
		return Vector2(context.source_facing, 0) if direction.is_zero_approx() else direction.normalized()
	var result := attack.launch_vector
	if attack.input_direction == AttackData.InputDirection.OMNI:
		match context.source_direction:
			CombatIntent.Direction.UP: result = Vector2(0.2, -1.0)
			CombatIntent.Direction.DOWN: result = Vector2(0.2, 1.0)
	result.x *= context.source_facing
	return result.normalized()


static func resolve_equipment(attacker: FighterController, defender: FighterController, ability: AccessoryAbilityData) -> HitResult:
	var result := HitResult.new()
	if attacker == null or defender == null or attacker == defender or ability == null: return result
	if defender.state in [FighterController.State.SPAWNING, FighterController.State.FALLING_OUT, FighterController.State.RING_OUT, FighterController.State.DEAD, FighterController.State.MATCH_ENDED, FighterController.State.KNOCK_DOWN, FighterController.State.WAKE_UP] or defender.landing_down_ticks > 0: return result
	if defender.invulnerability_ticks > 0 or defender.wakeup_protection_ticks > 0 or _has_rule(defender.runtime_profile, CombatRuleData.Kind.IMMUNE_TAG, ability.tags):
		result.type = HitResult.Type.IMMUNE
		return result
	if defender.runtime_state.guarding:
		result.type = HitResult.Type.BLOCK
		return result
	if _has_rule(defender.runtime_profile, CombatRuleData.Kind.SUPER_ARMOR, ability.tags) or _has_rule(defender.runtime_profile, CombatRuleData.Kind.IMMUNE_HITSTUN, ability.tags):
		result.type = HitResult.Type.IMMUNE
		return result
	result.type = HitResult.Type.HIT
	result.reaction = &"LIGHT_STAGGER"
	defender.apply_equipment_stun(ability.stun_ticks)
	result.hitstun_ticks = defender.hitstun_ticks
	if ability.pull_ticks > 0 and not _has_rule(defender.runtime_profile, CombatRuleData.Kind.IMMUNE_KNOCKBACK, ability.tags):
		var offset := attacker.global_position - defender.global_position
		var distance := offset.length() - ability.pull_stop_distance
		if distance > 0.0:
			# A fixed anchor and ordinary body collisions prevent warping through a wall.
			var speed := distance * 60.0 / ability.pull_ticks
			result.knockback = offset.normalized() * speed
			defender.begin_pull(attacker.global_position, speed, ability.pull_ticks, ability.pull_stop_distance)
	return result
