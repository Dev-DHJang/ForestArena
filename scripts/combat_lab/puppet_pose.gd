extends RefCounted
## 시험용 인형의 자세. 골반과 발은 바닥 중앙 기준, 장갑은 어깨 중심 기준이다.
## 각도는 상체가 앞쪽으로 기울수록 양수다. 그림은 전투 상태를 읽기만 한다.

const S = FighterController.State
const Style = preload("res://scripts/combat_lab/lab_moves.gd").Style

class Pose:
	var hips: Vector2
	var lean: float
	var rear: Vector2
	var front: Vector2
	var back_ankle: Vector2
	var lead_ankle: Vector2
	var turned := false
	var startled := false
	var focused := true

	func _init(x: float, y: float, tilt: float, a: Vector2, b: Vector2,
			left := Vector2(-18, -7), right := Vector2(17, -7)) -> void:
		hips = Vector2(x, y)
		lean = tilt
		rear = a
		front = b
		back_ankle = left
		lead_ankle = right

	func blend(to: Pose, weight: float) -> Pose:
		hips = hips.lerp(to.hips, weight)
		lean = lerpf(lean, to.lean, weight)
		rear = rear.lerp(to.rear, weight)
		front = front.lerp(to.front, weight)
		back_ankle = back_ankle.lerp(to.back_ankle, weight)
		lead_ankle = lead_ankle.lerp(to.lead_ankle, weight)
		if weight >= 0.5:
			turned = to.turned
			focused = to.focused
			startled = to.startled
		return self


static func sample(fighter: FighterController, kit: int, tick: int, stride: float, age: int,
		recoil: Vector2, hit_age: int) -> Pose:
	var breath := sin(tick * TAU / 94.0)
	var idle := Pose.new(0, -34 + breath, 0.07, Vector2(-18, 5 - breath), Vector2(28, -2 + breath))
	idle.focused = false
	match fighter.state:
		S.RUN, S.DASH:
			var swing := sin(stride)
			var step := cos(stride)
			return Pose.new(-3, -33 + 3 * absf(swing), 0.28,
				Vector2(-9 + swing * 24, 14 - 11 * swing),
				Vector2(11 - swing * 24, 14 + 10 * swing),
				Vector2(-6 - swing * 22, -7 + 15 * minf(0, step)),
				Vector2(1 + swing * 22, -7 - 15 * maxf(0, step)))
		S.JUMP, S.FALL, S.FALLING_OUT:
			var rise := smoothstep(-400, 400, fighter.velocity.y)
			return Pose.new(0, -34, 0.16, Vector2(-25, 12), Vector2(30, -22),
					Vector2(-20, -18), Vector2(18, -29)).blend(
				Pose.new(0, -34, -0.08, Vector2(-33, -6), Vector2(33, 4),
					Vector2(-13, -7), Vector2(19, -13)), rise)
		S.GUARD:
			return Pose.new(-4, -25, 0.16, Vector2(10, -10), Vector2(30, -18))
		S.ATTACK_STARTUP, S.ATTACK_ACTIVE, S.ATTACK_RECOVERY:
			if fighter.active_attack != null:
				return _attack(fighter, kit, idle)
		S.HITSTUN, S.LAUNCH, S.KNOCK_DOWN:
			var grounded := fighter.is_on_floor() and fighter.velocity.y >= 0
			var weight := (1.0 - smoothstep(1, 10, hit_age)) * 0.45 + 0.55
			var bend := recoil.x * fighter.facing * weight
			var hit := Pose.new(4 * bend, -34 + recoil.y * 6, 0.46 * bend - 0.12,
				Vector2(-26 - 7 * bend, 9 + 16 * bend), Vector2(32 - 7 * bend, 12 - 16 * bend))
			hit.startled = true
			if not grounded:
				hit.back_ankle = Vector2(-14 - 10 * bend, -18)
				hit.lead_ankle = Vector2(20 - 12 * bend, -24)
				hit.lean += 0.28 * bend
			elif fighter.state == S.KNOCK_DOWN:
				return hit.blend(_down(), smoothstep(0, 6, age))
			return hit.blend(idle, 1 - smoothstep(0, 7, fighter.hitstun_ticks))
		S.WAKE_UP:
			return _down()
		S.DEAD:
			return _down()
		S.IDLE:
			if fighter.wakeup_protection_ticks > 0:
				return _down().blend(idle, 1 - smoothstep(0, 12, fighter.wakeup_protection_ticks))
	return idle


static func _down() -> Pose:
	var p := Pose.new(3, -11, -1.40, Vector2(-4, 0), Vector2(15, -13),
		Vector2(24, -7), Vector2(34, -7))
	p.startled = true
	return p


static func _flurry(t: float, count: int, rising: bool) -> Pose:
	# Mirror the evenly-spaced contact windows; each pulse fully extends a different arm.
	var beat := cos(t * PI * (count - 1))
	var finish := smoothstep(0.86, 1, t) if rising else 0.0
	return Pose.new(5, -31 - finish * 6, 0.25 + 0.08 * beat - finish * 0.3,
		Vector2(11 - beat * 27, -7 if rising else 6),
		Vector2(24 + beat * 23 - finish * 15, 13 - finish * 44 if rising else -2))


static func _attack(fighter: FighterController, kit: int, idle: Pose) -> Pose:
	var attack := fighter.active_attack
	var elapsed := fighter.attack_phase_tick
	var phase := fighter.state
	# Hold the last follow-through at the recovery boundary even when the move has pulses.
	var active_tick := attack.active_ticks - 1 if phase == S.ATTACK_RECOVERY else elapsed
	var t := 0.0 if phase == S.ATTACK_STARTUP else float(active_tick) / maxi(1, attack.active_ticks - 1)
	var ready := Pose.new(-6, -29, -0.12, Vector2(-30, 11), Vector2(24, -6))
	var hit := Pose.new(5, -32, 0.25, Vector2(-14, 12), Vector2(48, 0))
	match attack.visual_state_id:
		&"jab":
			ready = Pose.new(-2, -33, 0, Vector2(-15, 3), Vector2(14, -3))
		&"cross":
			hit = Pose.new(6, -31, 0.29, Vector2(39, -5), Vector2(14, 19))
		&"finish":
			ready = Pose.new(-8, -34, 0.12, Vector2(-18, -3), Vector2(24, -9),
				Vector2(-15, -7), Vector2(9, -31))
			hit = Pose.new(-1, -36, -0.31, Vector2(-26, 3), Vector2(16, 8),
				Vector2(-14, -7), Vector2(40, -46))
		&"air_light", &"air_heavy":
			idle = Pose.new(0, -34, 0.1, Vector2(-25, 12), Vector2(22, -8),
				Vector2(-14, -18), Vector2(17, -12))
			ready = Pose.new(0, -32, -0.22, Vector2(-24, -24), Vector2(19, -29),
				Vector2(-12, -20), Vector2(11, -30))
			hit = Pose.new(1, -34, 0.27, Vector2(-28, 8), Vector2(42, 12),
				Vector2(-22, -14), Vector2(9, -19))
			if attack.visual_state_id == &"air_heavy":
				var slam := attack.launch_vector.y > 0.65
				hit = Pose.new(0, -32, 0.56 if slam else 0.27,
					Vector2(8, 33) if slam else Vector2(30, 16),
					Vector2(31, 30) if slam else Vector2(46, -3),
					Vector2(-24, -21), Vector2(5, -9))
			elif attack.launch_vector.y < -0.65:
				hit.front = Vector2(32, -28)
		&"heavy":
			if attack.hit_windows.size() > 1:
				hit = _flurry(t, attack.hit_windows.size(), false)
			elif attack.launch_vector.y < -0.65:
				ready = Pose.new(-5, -24, 0.24, Vector2(-25, 6), Vector2(15, 29))
				hit = Pose.new(4, -38, 0.02, Vector2(-23, 14), Vector2(31, -32))
			else:
				hit = Pose.new(6, -29, 0.38, Vector2(34, 16), Vector2(47, -3))
		&"special", &"alternate":
			var alt := attack.visual_state_id == &"alternate"
			match kit:
				Style.FLURRY:
					hit = _flurry(t, attack.hit_windows.size(), alt)
				Style.WEIGHT, Style.AIR: # 내려찍기와 밀치기 / 올려치기와 수직 강타
					if (kit == Style.WEIGHT and not alt) or (kit == Style.AIR and alt):
						ready = Pose.new(-4, -37, -0.2, Vector2(-22, -30), Vector2(20, -33))
						hit = Pose.new(6, -22, 0.62, Vector2(8, 30), Vector2(31, 30))
					elif kit == Style.AIR:
						ready = Pose.new(-5, -24, 0.24, Vector2(-25, 6), Vector2(12, 29))
						hit = Pose.new(4, -38, -0.09, Vector2(-25, 15), Vector2(31, -34))
					else:
						hit = Pose.new(5, -29, 0.35, Vector2(32, 15), Vector2(45, -4))
				Style.RUSH: # 낮게 파고드는 돌격
					hit = Pose.new(-2, -24, 0.62, Vector2(28, -12) if alt else Vector2(-43, 9),
						Vector2(45, 6), Vector2(-29, -7), Vector2(14, -7))
				Style.REACH: # 끌어당길 때는 팔꿈치를 접고 뒤로 체중 이동
					if not alt:
						hit = hit.blend(Pose.new(-6, -29, -0.24, Vector2(-26, 12), Vector2(13, 5)), t)
				Style.SEED: # 휘둘러 던지기 / 직선 발사
					ready = Pose.new(-6, -30, -0.16, Vector2(-22, 13), Vector2(-11, -28) if alt else Vector2(19, 9))
					hit = Pose.new(4, -31, 0.29, Vector2(-30, 16), Vector2(41, 13 if alt else -5))
				Style.WAVE: # 회전의 뒷면에서만 태엽 홈이 노출된다.
					var turn := t * TAU * attack.hit_windows.size() if alt else 0.0
					var sweep := sin(turn)
					var reach := 17 + 24 * absf(cos(turn))
					hit = Pose.new(0, -36, sweep * 0.17, Vector2(-reach, -8 + 12 * sweep), Vector2(reach, -8 - 12 * sweep))
					hit.turned = cos(turn) < 0
				Style.ROOT: # 발밑에 덫을 심는다.
					hit = Pose.new(0, -19, 0.67, Vector2(-31, 1), Vector2(24, 26))
					if alt:
						hit = hit.blend(Pose.new(3, -34, -0.07, Vector2(-28, 9), Vector2(35, -18)), t)
				Style.SEEKER:
					hit = Pose.new(0, -36, 0.05, Vector2(-27, -24 if alt else 13), Vector2(32, -22))
				Style.COUNTER:
					if fighter.attack_landed:
						hit = Pose.new(5, -30, 0.3, Vector2(30, 14) if alt else Vector2(-14, 8), Vector2(47, -4))
					else:
						hit = Pose.new(-4, -27, 0.09, Vector2(6, -8), Vector2(29, -13 if alt else 3))
				Style.MEND:
					hit = Pose.new(0, -35, -0.03, Vector2(-22, -24) if alt else Vector2(-9, 11),
						Vector2(25, -24) if alt else Vector2(12, 11))
				Style.BIND:
					hit = Pose.new(-3, -32, 0.14, Vector2(15, 2) if alt else Vector2(-25, -7), Vector2(39, 6))
	if attack.has_meta("study"):
		var m: Dictionary = attack.get_meta("study")
		if m.kind in ["shot","beam","time","bind","bolt"]:
			ready = Pose.new(-9,-30,-0.2,Vector2(-29,7),Vector2(-9,-5))
			hit = Pose.new(3,-32,0.12,Vector2(35,11),Vector2(48,0))
			if m.kind == "bolt":
				hit.front = Vector2(25,-30)
				hit.rear = Vector2(-29,-26)
		elif m.kind == "evade":
			hit = Pose.new(-7,-29,-0.42,Vector2(-27,12),Vector2(27,-13))
		elif m.kind == "leap":
			hit = Pose.new(0,-34,0.1,Vector2(-27,10),Vector2(25,-27),Vector2(-22,-19),Vector2(14,-29))
		elif m.kind in ["heal","charge","boost"] and (m.hint.contains("낮") or m.hint.contains("잠든") or m.hint.contains("엎드")):
			hit = Pose.new(2,-17,0.85,Vector2(8,23),Vector2(35,21),Vector2(-24,-7),Vector2(20,-7))
		if m.kick:
			hit.lead_ankle = Vector2(43,-61 if m.up else (-11 if m.down else -42))
		elif m.count > 1 and m.kind in ["punch","rush","rise","smash"] and t < 1:
			var beat := cos(active_tick*PI/m.gap)
			hit.front = Vector2(23+beat*25,5-beat*9)
			hit.rear = Vector2(11-beat*28,-10+beat*7)
		if m.air and not m.kick and not fighter.is_on_floor():
			hit.back_ankle = Vector2(-22,-16)
			hit.lead_ankle = Vector2(18,-23)
	match phase:
		S.ATTACK_STARTUP:
			var prep := idle.blend(ready, smoothstep(0, attack.startup_ticks * 0.7, elapsed))
			# Accelerate through the final two anticipation drawings into contact.
			var into_strike := smoothstep(attack.startup_ticks - 3, attack.startup_ticks, elapsed)
			return prep.blend(hit, into_strike * 0.65)
		S.ATTACK_RECOVERY:
			return hit.blend(idle, smoothstep(0, attack.recovery_ticks, elapsed + 1))
	return hit
