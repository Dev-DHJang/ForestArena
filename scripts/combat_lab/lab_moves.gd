extends RefCounted
## Each call builds an isolated, disposable v4 move set. No catalogue mutation.
enum Style { FLURRY, WEIGHT, AIR, RUSH, REACH, SEED, WAVE, ROOT, SEEKER, COUNTER, MEND, BIND }
const SETS := [
	["근접 연타", "도토리 난타", "엇갈린 연타"],
	["중량 강타", "통나무 내리찍기", "바위 밀치기"],
	["공중 추격", "새순 올려치기", "수직 강타"],
	["돌진", "어깨 돌파", "교차 타격"],
	["거리 조절", "덩굴 당기기", "가지 밀기"],
	["투사체", "씨앗탄", "돌아오는 고리"],
	["광역", "나이테 충격파", "회오리 돌기"],
	["설치", "뿌리 덫", "연속 솟기"],
	["독립 추적", "나무조각 추적", "쌍잎 추적"],
	["방어 반격", "받아치기", "찰나 반격"],
	["회복 강화", "나무결 재생", "단단한 주먹"],
	["상태 제어", "진흙 둔화", "특수 봉쇄"],
]
const HINTS := [
	["마지막 주먹으로 밀어내요", "빠른 다섯 타로 띄워요"],
	["두 손으로 내려쳐 넘어뜨려요", "방어 내구도를 한 번에 깎아요"],
	["머리 위까지 올려쳐요", "뜬 상대를 지면으로 내려쳐요"],
	["앞으로 파고들어 밀어내요", "상대 뒤로 건너가 쳐요"],
	["멀리 있는 상대를 끌어와요", "먼 거리에서 밀쳐내요"],
	["정면으로 한 발 쏴요", "나갈 때와 돌아올 때 한 번씩 맞아요"],
	["양쪽에 충격파를 보내요", "세 번 회전해 바깥으로 밀어요"],
	["표식이 솟으면 상대가 떠올라요", "앞쪽 세 곳에서 차례로 솟아요"],
	["조각이 잠시 상대를 따라가요", "두 조각이 위아래로 갈라져 추적해요"],
	["자세를 잡은 동안 맞으면 반격해요", "짧은 순간에 받아내면 크게 밀어요"],
	["체력을 최대 24 회복해요", "3초 동안 타격 피해가 1.5배가 돼요"],
	["2초 동안 이동 속도를 절반으로 낮춰요", "2초 동안 특수기를 잠가요"],
]

static func _move(pose: StringName, action: StringName, timing: Vector3i, damage: float, push: float, reach: float) -> AttackData:
	var a := AttackData.new()
	a.schema_version = 4
	a.action_id = action
	a.visual_state_id = pose
	a.startup_ticks = timing.x
	a.active_ticks = timing.y
	a.recovery_ticks = timing.z
	a.damage = damage
	a.knockback = push
	a.hitbox_size = Vector2(reach - 10, 64)
	a.hitbox_offset = Vector2((reach + 10) / 2, -36)
	return a

static func _launch(a: AttackData) -> void:
	a.hit_reaction = AttackData.HitReaction.LAUNCH
	a.launch_vector = Vector2(0.22, -1)
	a.is_launcher = true
	a.landing_knockdown = true
	a.knockback = 660
	a.hitbox_size.y = 146
	a.hitbox_offset.y = -65

static func _slam(a: AttackData) -> void:
	a.hit_reaction = AttackData.HitReaction.SLAM
	a.launch_vector = Vector2(0.12, 1)
	a.knockback = 930
	a.landing_knockdown = true
	a.hitbox_size.y = 152

static func _pulses(a: AttackData, count: int, area: Rect2, radial: bool) -> void:
	a.active_ticks = 1 + (count - 1) * 6
	for i: int in count:
		var last := i == count - 1
		a.hit_windows.append({"tick": i * 6 + 1, "boxes": [area],
			"damage": 6.0 if last else 2.0, "knockback": a.knockback if last else 18.0,
			"launch_mode": AttackData.LaunchMode.AWAY_FROM_SOURCE if radial else AttackData.LaunchMode.VECTOR,
			"hit_reaction": a.hit_reaction if last else AttackData.HitReaction.LIGHT_STAGGER})

static func _special(style: int, alt: bool) -> AttackData:
	var a := _move(&"alternate" if alt else &"special", &"attack_special", Vector3i(12, 6, 22), 12, 480, 106)
	a.tags = [&"SPECIAL"]
	a.ground_only = true
	match style:
		Style.FLURRY:
			if alt: _launch(a)
			_pulses(a, 5 if alt else 4, Rect2(8,-80,100,86), false)
		Style.WEIGHT:
			a.startup_ticks = 20
			a.hit_reaction = AttackData.HitReaction.KNOCKBACK if alt else AttackData.HitReaction.KNOCK_DOWN
			a.guard_damage = 100 if alt else 44
			a.damage = 18
			a.knockback = 690 if alt else 380
		Style.AIR:
			if alt: _slam(a)
			else: _launch(a)
		Style.RUSH:
			if alt:
				a.attack_movement = 1
				a.travel_distance = 280
				a.travel_speed = 1080
				a.hit_target_only = true
				a.active_ticks = 24
			else:
				a.active_ticks = 14
				a.hitbox_size.x = 70
				a.hitbox_offset.x = 36
		Style.REACH:
			a.hitbox_size.x = 234
			a.hitbox_offset.x = 125
			a.knockback = 670
			if not alt:
				a.pull_ticks = 18
				a.launch_mode = AttackData.LaunchMode.TOWARD_SOURCE
		Style.WAVE:
			_pulses(a, 3 if alt else 1, Rect2(-158,-135,316,149), true)
			if not alt: a.hit_windows[0].damage = 15.0
		Style.SEED, Style.ROOT, Style.SEEKER:
			a.tags = [&"SPECIAL", &"PROJECTILE"]
			a.damage = 7 if alt else 12
			a.knockback = 160 if alt else 320
			if style == Style.ROOT: _launch(a)
		Style.COUNTER:
			a.startup_ticks = 4
			a.active_ticks = 9 if alt else 28
			a.damage = 22 if alt else 13
			a.knockback = 760 if alt else 410
		Style.MEND:
			a.startup_ticks = 22
			a.damage = 0
		Style.BIND:
			a.hitbox_size.x = 152
			a.hitbox_offset.x = 80
			a.damage = 5
			a.knockback = 125
	return a

static func profile(style: int, alt: bool) -> RuntimeCombatProfile:
	var result := RuntimeCombatProfile.new()
	result.character_id = &"lab-dummy"
	result.stats = CharacterStats.new()
	var moves := MoveSetData.new()
	moves.move_set_id = StringName("lab-%02d-%s" % [style + 1, "b" if alt else "a"])
	result.move_set = moves
	var reach := 110 if style == Style.REACH else 78
	var jab := _move(&"jab", &"attack_light", Vector3i(8,4,18), 4, 72, reach)
	var cross := _move(&"cross", &"attack_light", Vector3i(8,4,18), 4, 80, reach + 9)
	var finish := _move(&"finish", &"attack_light", Vector3i(10,4,22), 7, 330, reach + 16)
	finish.is_finisher = true
	finish.hit_reaction = AttackData.HitReaction.KNOCK_DOWN
	var heavy := _move(&"heavy", &"attack_heavy", Vector3i(12,5,20), 10, 360, reach + 24)
	var air_light := _move(&"air_light", &"attack_light", Vector3i(8,4,18), 5, 150, reach + 32)
	var air_heavy := _move(&"air_heavy", &"attack_heavy", Vector3i(12,5,22), 9, 420, reach + 15)
	air_light.activation_context = AttackData.ActivationContext.AIR
	air_light.air_lock = 1
	air_heavy.activation_context = AttackData.ActivationContext.AIR
	if style == Style.AIR:
		_launch(heavy)
		_launch(air_light)
		air_light.knockback = 330
	if style in [Style.WEIGHT, Style.AIR, Style.ROOT]: _slam(air_heavy)
	if style == Style.WEIGHT:
		heavy.guard_damage = 56
		heavy.hit_reaction = AttackData.HitReaction.KNOCK_DOWN
	if style == Style.FLURRY: _pulses(heavy, 3, Rect2(8,-70,92,78), false)
	for a: AttackData in [jab,cross,finish,heavy,air_light,air_heavy,_special(style,alt)]:
		var slot := MoveSlotData.new()
		slot.slot_id = a.visual_state_id
		a.attack_id = StringName("%s-%s" % [moves.move_set_id, slot.slot_id])
		slot.attack = a
		moves.slots.append(slot)
	moves.opening_attack_ids = [jab.attack_id]
	moves.combo_count = 3
	for first: AttackData in [jab,cross]:
		var link := ComboLinkData.new()
		link.from_attack_id = first.attack_id
		link.next_attack_id = cross.attack_id if first == jab else finish.attack_id
		link.input_action_id = &"attack_light"
		link.window_start_tick = -12
		link.window_end_tick = 17
		moves.combo_links.append(link)
	return result
