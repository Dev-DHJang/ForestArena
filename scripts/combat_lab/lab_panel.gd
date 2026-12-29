extends Control
## Navigation lives above the touch controls. The picker pauses both fighters.
const Moves := preload("res://scripts/combat_lab/lab_moves.gd")
const ForestPicker := preload("res://scripts/combat_lab/forest_picker.gd")
const Picker := preload("res://scripts/combat_lab/roster_picker.gd")
const Style := preload("res://scripts/premium_menu/premium_menu_theme.gd")
const INK := Color("102b30")
const MINT := Color("7ce8c8")
const HONEY := Color("ffce85")
var lab: Node
var buttons := {}
var choosing := false
var _picker: Control
var _paused_before := false
var _left: Label
var _right: Label
var _stats: Label
var _hint: Label
var _scale := 1.0
var _bars: Array[ProgressBar] = []

func setup(owner_lab: Node) -> void:
	lab = owner_lab
	_scale = lab.settings.get("text_scale",1.0)
	theme = Style.make(_scale)
	size = Vector2(1280,720)
	get_viewport().size_changed.connect(_fit)
	_fit()
	_plate(self, Rect2(12,10,1256,112), Color("102629f9"), 15)
	_button(self,"forest","숲의 4인",Rect2(22,18,127,44),_open_forest)
	_button(self,"roster","캐릭터 56명",Rect2(157,18,147,44),_open_roster)
	_button(self,"set","",Rect2(312,18,175,44),_open_picker)
	_button(self,"alt","",Rect2(495,18,195,44),_change.bind("alt"))
	_button(self,"mode","",Rect2(698,18,134,44),_change.bind("mode"))
	_button(self,"who","",Rect2(840,18,104,44),_change.bind("who"))
	_button(self,"behavior","",Rect2(952,18,186,44),_change.bind("behavior"))
	_button(self,"exit","나가기",Rect2(1146,18,112,44),lab.back)
	var names := ["fx","replay","pause","step","slow","heal","boxes","reset"]
	var titles := ["","같은 입력 재생","","한 단계","","체력 복구","판정 보기","초기화"]
	var lengths := [153,184,145,126,116,150,155,155]
	var x := 22
	for i: int in names.size():
		_button(self,names[i],titles[i],Rect2(x,69,lengths[i],44),_tool.bind(names[i]))
		x += lengths[i] + 8
	_plate(self, Rect2(24,131,310,58), Color("102629e9"), 10)
	_plate(self, Rect2(946,131,310,58), Color("102629e9"), 10)
	_left = _label(self,"",Rect2(32,132,294,35),17,MINT)
	_right = _label(self,"",Rect2(954,132,294,35),17,HONEY)
	for i: int in 2:
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.add_theme_stylebox_override("fill",_box(MINT if i == 0 else HONEY,4))
		bar.add_theme_stylebox_override("background",_box(Color("071718"),4))
		bar.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(bar)
		_place(bar, Rect2(44+922*i,170,270,8))
		_bars.append(bar)
	_plate(self, Rect2(350,131,580,46), Color("102629e9"), 10)
	_stats = _label(self,"",Rect2(354,131,572,46),17,Color.WHITE)
	_plate(self, Rect2(390,646,500,54), Color("102629ec"), 14)
	_hint = _label(self,"",Rect2(397,646,486,54),17,HONEY)

	for i: int in 6:
		var title: String = ["교체","붕괴","터치","행동","필살A","필살B"][i]
		_button(self,"quick%d"%i,title,Rect2(394+83*i,586,77,48),lab.shortcut.bind(i)).hide()
		fit_text(buttons["quick%d"%i],54,16)

func over_shortcut(point: Vector2) -> bool:
	for i: int in 6:
		var b: Button = buttons["quick%d"%i]
		if b.visible and b.get_global_rect().has_point(point): return true
	return false

func fit_text(label: Control, width: float, pt: int) -> void:
	var font := label.get_theme_font("font")
	var size_pt := roundi(pt*_scale)
	var w := font.get_string_size(label.get("text"),HORIZONTAL_ALIGNMENT_LEFT,-1,size_pt).x
	if w > width: size_pt = maxi(12,floori(size_pt*width/w))
	if label.get_theme_font_size("font_size") != size_pt: label.add_theme_font_size_override("font_size",size_pt)

func _fit() -> void:
	var safe := CombatUiGeometry.safe_rect(get_viewport())
	scale = Vector2.ONE * minf(safe.size.x/size.x, safe.size.y/size.y)
	position = safe.get_center() - size * scale / 2

func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size

func _box(color: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	return box

func _plate(parent: Control, rect: Rect2, color: Color, radius: int) -> void:
	var plate := Panel.new()
	plate.add_theme_stylebox_override("panel",_box(color,radius))
	plate.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(plate)
	_place(plate,rect)

func _label(parent: Control, title: String, rect: Rect2, pt: int, color: Color) -> Label:
	var label := Label.new()
	label.text = title
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",roundi(pt * _scale))
	label.add_theme_color_override("font_color",color)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(label)
	_place(label,rect)
	return label

func _button(parent: Control, key: String, title: String, rect: Rect2, callback: Callable) -> Button:
	var b := Button.new()
	b.name = key
	b.text = title
	b.clip_text = true
	b.focus_mode = FOCUS_NONE
	b.add_theme_font_size_override("font_size",roundi(17 * _scale))
	b.add_theme_stylebox_override("normal",_box(Color("233f43"),8))
	b.add_theme_stylebox_override("hover",_box(Color("355657"),8))
	b.add_theme_stylebox_override("pressed",_box(HONEY,8))
	b.add_theme_stylebox_override("disabled",_box(Color("182e31"),8))
	b.add_theme_color_override("font_disabled_color",Color("98afac"))
	b.add_theme_color_override("font_pressed_color",INK)
	b.add_theme_color_override("font_hover_color",Color.WHITE)
	b.pressed.connect(callback)
	parent.add_child(b)
	_place(b,rect)
	if parent == self: buttons[key] = b
	return b

func _selected(b: Button, selected: bool) -> void:
	var color := MINT if selected else Color("233f43")
	if b.get_theme_stylebox("normal").bg_color == color and b.has_theme_color_override("font_color"): return
	b.get_theme_stylebox("normal").bg_color = color
	b.add_theme_color_override("font_color",INK if selected else Style.TEXT)

func _change(key: String) -> void:
	if lab.forest != null:
		if key == "alt" or (key == "behavior" and lab.demo):
			_open_forest()
			return
		if key == "who":
			lab.select_forest((lab.forest.index+1)%4,lab.forest.move,lab.demo)
			return
	if lab.sheet != null and (key == "alt" or (key == "behavior" and lab.demo)):
		_open_roster()
		return
	match key:
		"alt": lab.alternate = not lab.alternate
		"mode": lab.demo = not lab.demo
		"who": lab.partner_index = 1 - lab.partner_index
		"behavior":
			if lab.demo: lab.routine = (lab.routine + 1) % lab.ROUTINES.size()
			else: lab.behavior = (lab.behavior + 1) % lab.BEHAVIOR.size()
	lab.reset_session()

func _tool(key: String) -> void:
	match key:
		"fx":
			lab.enhanced = not lab.enhanced
			lab.puppet_visual.enhanced = lab.enhanced
			lab.sync_effects()
			lab.partner_visual.sync_visual(0.0)
			lab.get_node("Effects").enhanced = lab.enhanced
			if not lab.enhanced: lab.puppet_visual.release_pose()
			lab.get_node("Camera").offset = lab.get_node("Effects").shake()
			if lab.enhanced: lab.get_node("Arena").play_combat_event(&"reset", {})
		"replay": lab.reset_session(true)
		"pause": lab.pause(not lab.stopped)
		"step": lab.step_once()
		"slow": lab.slow = not lab.slow
		"heal": lab.restore_health()
		"boxes": lab.get_node("Ranges").set_enabled(not lab.get_node("Ranges").visible)
		"reset": lab.reset_session()
	if key in ["fx", "boxes"]: lab.get_node("Effects").queue_redraw()
	refresh()

func _open_roster() -> void:
	_show_selector(Picker)

func _open_forest() -> void:
	_show_selector(ForestPicker)

func _show_selector(selector: Script) -> void:
	if choosing: return
	choosing = true
	_paused_before = lab.stopped
	lab.pause(true)
	_picker = selector.new()
	add_child(_picker)
	_place(_picker, Rect2(0,0,1280,720))
	_picker.setup(self)

func _open_picker() -> void:
	if choosing: return
	choosing = true
	_paused_before = lab.stopped
	lab.pause(true)
	_picker = ColorRect.new()
	_picker.color = Color("071a21cf")
	add_child(_picker)
	_place(_picker, Rect2(0,0,1280,720))
	_plate(_picker,Rect2(172,100,936,520),INK,22)
	_label(_picker,"기술 세트 선택",Rect2(205,120,344,60),26,HONEY)
	_label(_picker,"선택하면 처음부터 연습합니다",Rect2(550,122,370,60),17,Style.MUTED)
	_button(_picker,"cancel","닫기",Rect2(936,130,130,48),close_picker)
	for i: int in Moves.SETS.size():
		var item: Array = Moves.SETS[i]
		var title := "%02d   %s\n%s" % [i + 1,item[0],item[1]]
		var b := _button(_picker,"set%d" % i,title,Rect2(208+(i%3)*292,201+floori(i/3.0)*97,280,85),_select.bind(i))
		_selected(b, lab.sheet == null and lab.forest == null and lab.style == i)

func close_picker() -> void:
	if not choosing: return
	choosing = false
	_picker.queue_free()
	lab.pause(_paused_before)

func _select(index: int) -> void:
	close_picker()
	lab.sheet = null
	lab.forest = null
	lab.routine = 0
	lab.style = index
	lab.alternate = false
	lab.reset_session()

func refresh() -> void:
	var sim: MatchController = lab.sim
	var item: Array = Moves.SETS[lab.style]
	buttons.set.text = "%02d  %s  ▾" % [lab.style+1, item[0]]
	buttons.alt.text = "%s   %s" % ["B" if lab.alternate else "A", item[2 if lab.alternate else 1]]
	buttons.mode.text = "상대 시범" if lab.demo else "직접 조작"
	buttons.who.text = ["자현","나비"][lab.partner_index]
	buttons.behavior.text = "시범 · " + lab.ROUTINES[lab.routine] if lab.demo else "상대 · " + lab.BEHAVIOR[lab.behavior]
	buttons.fx.text = "개선 연출" if lab.enhanced else "기본 연출"
	buttons.pause.text = "계속" if lab.stopped else "일시정지"
	buttons.slow.text = "¼ 속도" if lab.slow else "1× 속도"
	buttons.heal.disabled = lab.replay
	buttons.replay.disabled = lab.duration == 0
	var roster: bool = lab.sheet != null
	var forest: bool = lab.forest != null
	_selected(buttons.set,not roster and not forest)
	_selected(buttons.forest,forest)
	_selected(buttons.roster,roster)
	buttons.roster.text = "캐릭터 56명" if not roster else "캐릭터 변경"
	for i: int in 6:
		var b: Button = buttons["quick%d"%i]
		b.visible = roster and not lab.demo
		b.disabled = lab.replay or (i >= 4 and sim.player.runtime_state.special_cooldown_ticks > 0)
	if roster:
		buttons.set.text = "12세트로 전환"
		buttons.alt.text = "%s  %d칸  ▾" % [lab.sheet.person.name,lab.sheet.size]
		if lab.demo: buttons.behavior.text = "시범 기술 변경"
		if not lab.demo and lab.sheet.focus < 12 and sim.player.runtime_state.special_cooldown_ticks > 0:
			var seconds := "%.1f초" % (sim.player.runtime_state.special_cooldown_ticks / 60.0)
			buttons.quick4.text = seconds
			buttons.quick5.text = seconds
		else:
			buttons.quick4.text = "필살A"
			buttons.quick5.text = "필살B"
	if forest:
		buttons.set.text = "12세트로 전환"
		buttons.who.text = lab.Forest.NAMES[lab.forest.index]
		buttons.alt.text = lab.forest.description() + "  ▾"
		if lab.demo: buttons.behavior.text = "시범 기술 변경"
	for button: Button in [buttons.forest,buttons.roster,buttons.set,buttons.alt,buttons.mode,buttons.behavior]:
		fit_text(button,button.size.x-25,17)
	_selected(buttons.mode,lab.demo)
	_selected(buttons.fx,lab.enhanced)
	_selected(buttons.replay,lab.replay)
	_selected(buttons.boxes,lab.get_node("Ranges").visible)
	_selected(buttons.slow,lab.slow)
	for i: int in 2:
		var f: FighterController = sim.player if i == 0 else sim.training_dummy
		var who: String = "목제 인형" if f == lab.sim.puppet else buttons.who.text
		var label := _left if i == 0 else _right
		var max_hp := f.runtime_profile.stats.max_hp
		label.text = "%s   %s    %.0f / %.0f" % ["나" if i == 0 else "상대", who, f.current_hp, max_hp]
		_bars[i].value = f.current_hp / max_hp * 100
	var mark := "재생" if lab.replay else "기록"
	_stats.text = "%s %d    ·    %d연타    ·    총 피해 %.0f    %s" % [mark,sim.tick,lab.sim.chain,lab.sim.total_damage,lab.sim.last_outcome]
	_hint.text = Moves.HINTS[lab.style][int(lab.alternate)]
	if forest:
		var guide: String = "시범 반복" if lab.demo else lab.Forest.INPUTS[lab.forest.move]
		_hint.text = "%s   ·   %s   /   %s" % [buttons.who.text,lab.forest.description(),guide]
	if roster:
		var m: Dictionary = lab.sheet.chosen()
		var prefix := "반복" if lab.demo else "특수"
		if sim.puppet.active_attack != null:
			m = sim.puppet.active_attack.get_meta("study")
			prefix = "사용"
		_hint.text = "%s  ·  %s   /   %s" % [prefix,m.label,m.hint]
		_hint.clip_text = true
		if lab.sim.shield_left > 0: _hint.text = "피해 감소  %.1f초" % (lab.sim.shield_left / 60.0)
		if lab.sim.hidden_left > 0: _hint.text = "투명화  %.1f초" % (lab.sim.hidden_left / 60.0)
	if lab.sim.slow_left > 0: _hint.text = "이동 둔화  %.1f초" % (lab.sim.slow_left / 60.0)
	if lab.sim.seal_left > 0: _hint.text = "특수 봉쇄  %.1f초" % (lab.sim.seal_left / 60.0)
	if lab.sim.boost_left > 0: _hint.text = "공격 강화  %.1f초" % (lab.sim.boost_left / 60.0)
	if lab.replay and sim.tick == lab.duration: _hint.text = "재생 완료 · 연출 전환 후 같은 입력 재생"
	elif sim.tick == lab.MAX_TICKS or sim.is_draw or not sim.winner_id.is_empty(): _hint.text = "연습 종료 · 초기화로 다시 시작"
	fit_text(_hint,478,17)
