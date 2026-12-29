extends ColorRect
## The selection is a draft until a role button is pressed.
const Practice := preload("res://scripts/combat_lab/forest_practice.gd")
const Faces := preload("res://scripts/battle_minimap.gd")
const ROLES := ["목도리 · 거리 조절", "발톱 · 돌진", "발차기 · 공중 추격", "꼬리 · 넓은 쓸기"]
var host
var draft: Practice
var _fighters: Array[Button] = []
var _actions: Array[Button] = []
var _help: Label

func setup(panel) -> void:
	host = panel
	var live: Practice = host.lab.forest
	draft = Practice.new(live.index,live.move) if live else Practice.new(host.lab.partner_index,0)
	color = Color("071a21ed")
	host._plate(self,Rect2(76,34,1128,652),host.INK,24)
	host._label(self,"숲의 4인   /   기술 연습",Rect2(108,56,360,46),25,host.MINT).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	host._button(self,"close","닫기",Rect2(1050,54,120,50),host.close_picker)
	for i: int in Practice.IDS.size():
		var b: Button = host._button(self,"fighter%d"%i,"",Rect2(108,128+111*i,342,99),_choose.bind(i))
		_fighters.append(b)
		var face := TextureRect.new()
		face.texture = get_node("/root/ForestArenaResources").load_texture(Faces.FACE_IDS[Practice.IDS[i]])
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.mouse_filter = MOUSE_FILTER_IGNORE
		b.add_child(face)
		host._place(face,Rect2(15,10,79,79))
		_text(b,Practice.NAMES[i],Rect2(110,11,208,42),23)
		_text(b,ROLES[i],Rect2(110,51,216,34),16)
	for j: int in 5:
		var b: Button = host._button(self,"move%d"%j,"",Rect2(478,128+78*j,692,68),_focus.bind(j))
		_actions.append(b)
		_text(b,"",Rect2(24,0,337,68),20)
		_text(b,Practice.INPUTS[j],Rect2(370,0,298,68),17).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_help = host._label(self,"",Rect2(478,514,692,48),17,host.HONEY)
	host._button(self,"play","직접 조작   ·   캐릭터 조작",Rect2(108,588,521,68),_start.bind(false))
	host._button(self,"watch","상대 시범   ·   인형 조작",Rect2(649,588,521,68),_start.bind(true))
	host._selected(get_node("play"),not host.lab.demo)
	host._selected(get_node("watch"),host.lab.demo)
	_refresh()

func _text(parent: Button, title: String, rect: Rect2, size_pt: int) -> Label:
	var l: Label = host._label(parent,title,rect,size_pt,Color.WHITE)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	host.fit_text(l,rect.size.x,size_pt)
	return l

func _mark(button: Button, selected: bool) -> void:
	host._selected(button,selected)
	for node: Node in button.get_children():
		if node is Label:
			var tint := Color.WHITE if node.get_index() == button.get_child_count()-2 else Color("b8d5d4")
			node.add_theme_color_override("font_color",host.INK if selected else tint)

func _refresh() -> void:
	for i: int in _fighters.size(): _mark(_fighters[i],i == draft.index)
	for j: int in _actions.size():
		var b := _actions[j]
		b.get_child(0).text = Practice.new(draft.index,j).description()
		_mark(b,j == draft.move)
	_help.text = "%s   ·   시작 간격 %d px   ·   [  ] 이전 / 다음 기술" % [Practice.NAMES[draft.index],draft.gap()]
	host.fit_text(_help,674,17)

func _choose(index: int) -> void:
	draft.index = index
	_refresh()

func _focus(move: int) -> void:
	draft.move = move
	_refresh()

func _start(demo: bool) -> void:
	host.close_picker()
	host.lab.select_forest(draft.index,draft.move,demo)
