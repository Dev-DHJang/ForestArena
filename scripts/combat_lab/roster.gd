extends RefCounted
## A sheet contains only the fourteen inputs available at a single deck size.
## The catalogue is immutable. Match state and AttackData are rebuilt on reset.
const Moves := preload("res://scripts/combat_lab/lab_moves.gd")
const BOOK := preload("res://scripts/combat_lab/lab_roster.json")
const SPECIAL_A := 12
const SPECIAL_B := 13
const DETACHED := ["shot","seek","root","counter"]
var index: int
var size: int
var focus: int
var person: Dictionary
var moves: Array[Dictionary] = []

static func sizes_for(row: Dictionary) -> Array[int]:
	var result: Array[int] = []
	for m: Dictionary in row.moves:
		if m.label.ends_with("필살기 A"): result.append(int(m.form.left(1)))
	return result

func _init(who: int, cells: int, slot: int) -> void:
	index = who
	person = BOOK.data[index]
	size = cells
	focus = slot
	for m: Dictionary in person.moves:
		var form: String = m.form
		if form != "공통":
			var span := form.get_slice(" ",form.get_slice_count(" ") - 1).trim_suffix("칸").split("–")
			if size < int(span[0]) or size > int(span[-1]): continue
		moves.append(m)
	assert(moves.size() == 14)

func chosen() -> Dictionary:
	return moves[focus]

func practice_gap() -> float:
	var m := chosen()
	if focus in [6,7] or m.hint.contains("근접"): return 66
	match m.kind:
		"rush": return 162
		"reach","grasp","seek","bolt","time": return 178
		"beam","shot": return 196
		"root": return 98
		"wave": return 114
	return 70

func profile() -> RuntimeCombatProfile:
	var result := RuntimeCombatProfile.new()
	result.character_id = &"lab-dummy"
	result.stats = CharacterStats.new()
	var book := MoveSetData.new()
	result.move_set = book
	book.move_set_id = StringName("study-%s-%d" % [person.id, size])
	for i: int in moves.size():
		var slot := MoveSlotData.new()
		slot.slot_id = StringName("input-%02d" % i)
		slot.attack = _attack(i)
		slot.attack.attack_id = StringName("%s-%02d" % [book.move_set_id, moves[i].no])
		book.slots.append(slot)
		book.opening_attack_ids.append(slot.attack.attack_id)
	return result

func _attack(i: int) -> AttackData:
	var m := moves[i]
	var kind: String = m.kind
	var air := i in [6,7]
	var power := i >= SPECIAL_A
	var action := &"attack_special" if power else (&"attack_heavy" if m.heavy else &"attack_light")
	var pose := &"special"
	var alt: bool = m.down or kind in ["boost","charge","grasp"] or (kind == "wave" and m.count > 1)
	if kind == "punch": pose = &"heavy" if m.heavy or m.count > 1 else &"jab"
	elif kind == "smash": alt = not m.down
	elif kind in ["grasp","reach"]: alt = not pulls(m)
	elif kind == "rush": alt = crosses(m)
	elif kind == "shot": alt = i == SPECIAL_B
	if pose == &"special" and alt: pose = &"alternate"
	if air and kind in ["rise","smash","punch"]: pose = &"air_heavy" if m.heavy else &"air_light"
	if m.kick and kind in ["rise","punch","smash","rush"]: pose = &"finish"
	# Film anticipation and pulse spacing are relative cues, not measured frame data.
	var startup := maxi(5, roundi(m.impact * 0.62))
	var gap := int(m.gap)
	var n := int(m.count)
	var duration := maxi(6, (n - 1) * gap + 1)
	if kind == "counter": duration = (28 if i == SPECIAL_A else 20) + (n-1)*gap
	if kind in ["evade","boost","heal","charge","vanish","leap"]: duration = maxi(18,duration)
	if kind == "rush": duration = maxi(12,duration)
	var reach := 100 if m.heavy else 84
	match kind:
		"reach","grasp": reach = 246
		"beam","time": reach = 500
		"bolt": reach = 230
		"bind": reach = 105 if m.hint.contains("근접") else 180
		"wave": reach = 156
	var damage := 14.0 if power else (9.0 if m.heavy else 5.0)
	if n == 0 or m.hint.contains("무피해"): damage = 0
	var push := 480 if power else (320 if m.heavy else 112)
	var attack := Moves._move(pose,action,Vector3i(startup,duration,21 if power else 13),damage,push,reach)
	attack.set_meta("study", m)
	attack.ground_only = not air
	if air: attack.activation_context = AttackData.ActivationContext.AIR
	if power: attack.tags = [&"SPECIAL"]
	if kind in ["seek","shot","root","beam","bolt"]: attack.tags.append(&"PROJECTILE")
	if m.guard: attack.guard_damage = 100
	if m.down: Moves._slam(attack)
	elif m.lift or m.up: Moves._launch(attack)
	elif m.hint.contains("다운") or m.hint.contains("넘어"): attack.hit_reaction = AttackData.HitReaction.KNOCK_DOWN
	if pulls(m):
		attack.pull_ticks = 18
		attack.knockback = 620
		attack.launch_mode = AttackData.LaunchMode.TOWARD_SOURCE
	if m.air or air:
		attack.hitbox_size.y = 206
		attack.hitbox_offset.y = 0
	if kind == "wave":
		attack.launch_mode = AttackData.LaunchMode.AWAY_FROM_SOURCE
		attack.hitbox_size = Vector2(312,245 if m.air else 164)
		attack.hitbox_offset = Vector2(0,0 if m.air else -54)
	if kind == "bolt":
		attack.hitbox_size = Vector2(92,280)
		attack.hitbox_offset = Vector2(178,-65)
	if kind in ["bind","time"] or n == 0:
		attack.knockback = 0
		attack.fixed_hitstun_ticks = 32 if kind == "time" else 14
	if n > 1 and kind not in DETACHED:
		var box := Rect2(attack.hitbox_offset - attack.hitbox_size/2, attack.hitbox_size)
		for beat: int in n:
			var window := {"tick": beat * gap + 1, "boxes":[box]}
			if beat < n - 1:
				window.merge({"damage": minf(2, damage / n), "knockback":0.0,"pull_ticks":0,
					"hit_reaction": AttackData.HitReaction.LIGHT_STAGGER})
			attack.hit_windows.append(window)
	return attack

static func pulls(m: Dictionary) -> bool:
	return m.kind == "grasp" or m.hint.contains("당기") or m.hint.contains("당김") or m.hint.contains("끌어")

static func crosses(m: Dictionary) -> bool:
	return m.hint.contains("돌파") or m.hint.contains("통과") or m.hint.contains("관통")
