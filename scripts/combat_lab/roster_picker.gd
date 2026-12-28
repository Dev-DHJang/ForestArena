extends ColorRect
## Editing a draft never changes a live match or its input tape.
const Sheet := preload("res://scripts/combat_lab/roster.gd")
const Moves := preload("res://scripts/combat_lab/lab_moves.gd")
const PAGE := 8
var panel
var draft: Sheet
var page := 0
var matches: Array[int] = []
var _rows: Control
var _detail: Control
var _search: LineEdit
var _page_count: Label

func setup(host) -> void:
	panel = host
	var current: Sheet = host.lab.sheet
	draft = Sheet.new(current.index,current.size,current.focus) if current != null else Sheet.new(0,4,12)
	color = Color("061c20ff")
	panel._plate(self,Rect2(22,20,337,680),panel.INK,18)
	panel._label(self,"캐릭터 56명",Rect2(34,34,185,46),22,panel.MINT)
	panel._button(self,"close","닫기",Rect2(244,34,98,46),panel.close_picker)
	_search = LineEdit.new()
	_search.placeholder_text = "번호 또는 이름 검색"
	_search.clear_button_enabled = true
	_search.add_theme_font_size_override("font_size",18)
	add_child(_search)
	panel._place(_search,Rect2(38,94,304,48))
	_search.text_changed.connect(_filter)
	_search.text_submitted.connect(_submit)
	_page_count = panel._label(self,"",Rect2(132,633,118,50),18,panel.MINT)
	panel._button(self,"prev","이전",Rect2(38,633,93,50),_turn.bind(-1))
	panel._button(self,"next","다음",Rect2(250,633,92,50),_turn.bind(1))
	_filter("")
	page = floori(draft.index/float(PAGE))
	_list()
	_draw_detail()

func _filter(text: String) -> void:
	var term := text.replace(" ","").to_lower()
	matches.clear()
	for i: int in Sheet.BOOK.data.size():
		var row: Dictionary = Sheet.BOOK.data[i]
		if term.is_empty() or (row.id + row.name).replace(" ","").to_lower().contains(term): matches.append(i)
	page = 0
	_list()

func _submit(_text: String) -> void:
	if not matches.is_empty(): _person(matches[page*PAGE])

func _turn(by: int) -> void:
	if matches.is_empty(): return
	page = posmod(page + by,ceili(matches.size()/float(PAGE)))
	_list()

func _list() -> void:
	if _rows != null:
		remove_child(_rows)
		_rows.queue_free()
	_rows = Control.new()
	add_child(_rows)
	_page_count.text = "%d / %d" % [page+1,ceili(matches.size()/float(PAGE))]
	if matches.is_empty():
		_page_count.text = "0명"
		panel._label(_rows,"검색 결과가 없습니다",Rect2(38,250,304,50),18,Color.WHITE)
	for j: int in mini(PAGE,matches.size()-page*PAGE):
		var i := matches[page*PAGE+j]
		var row: Dictionary = Sheet.BOOK.data[i]
		var b: Button = panel._button(_rows,"person%d"%i,"   "+row.id+"    "+row.name,
			Rect2(38,157+58*j,304,52),_person.bind(i))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		panel._selected(b,draft.index == i)

func _person(i: int) -> void:
	_search.release_focus()
	var sizes := Sheet.sizes_for(Sheet.BOOK.data[i])
	_select(i,draft.size if draft.size in sizes else sizes[0],draft.focus)

func _select(i: int,cells: int,slot: int) -> void:
	var changed := i != draft.index
	draft = Sheet.new(i,cells,slot)
	if changed: _list()
	_draw_detail()

func _start(demo: bool) -> void:
	panel.close_picker()
	panel.lab.select_input(draft.index,draft.size,draft.focus,demo)

func _line(title: String, rect: Rect2, pt: int, tint: Color) -> Label:
	var result: Label = panel._label(_detail,title,rect,pt,tint)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	result.clip_text = true
	panel.fit_text(result,rect.size.x-4,pt)
	return result

func _draw_detail() -> void:
	if _detail != null:
		remove_child(_detail)
		_detail.queue_free()
	_detail = Control.new()
	add_child(_detail)
	var who := draft.person
	_line(who.name,Rect2(386,25,360,50),29,Color.WHITE)
	var sizes := Sheet.sizes_for(who)
	for i: int in sizes.size():
		var b: Button = panel._button(_detail,"size%d"%sizes[i],"%d칸"%sizes[i],
			Rect2(1255-86*(sizes.size()-i),26,78,48),_select.bind(draft.index,sizes[i],draft.focus))
		panel._selected(b,sizes[i]==draft.size)
	var form: String = draft.moves[0].form
	if form == "공통": form = who.shared if who.shared else "공통 기본기"
	_line(form + "    /    " + Moves.SETS[int(who.kit)-1][0] + "    ·    선택한 기술은 특수 버튼으로 발동",
		Rect2(388,77,851,38),16,panel.MINT)
	for i: int in 14:
		var m := draft.moves[i]
		var x := 386 + (i%2)*440
		var y := 123 + floori(i/2.0)*60
		var b: Button = panel._button(_detail,"move%d"%i,"",Rect2(x,y,428,54),
			_select.bind(draft.index,draft.size,i))
		var active := draft.focus == i
		panel._selected(b,active)
		var tint: Color = panel.INK if active else (panel.HONEY if i >= 12 else Color.WHITE)
		_line(m.label,Rect2(x+14,y,132,54),17,tint)
		_line(m.hint,Rect2(x+152,y,260,54),15,panel.INK if active else Color("bfd4d2"))
	var m := draft.chosen()
	var count: String = "자료 미확인" if m.hits == "?" else ("자료 "+m.hits+("타" if m.hits != "가변" else ""))
	if m.hits == "": count = "특수행동"
	var detail := "%02d  %s    /    %s    ·    %s" % [int(m.set),Moves.SETS[int(m.set)-1][0],m.label,count]
	if m.count > 0: detail += "    ·    시범 %d타" % int(m.count)
	_line(detail,Rect2(388,548,856,33),17,panel.HONEY)
	_line(m.hint,Rect2(388,582,856,36),19,Color.WHITE)
	panel._button(_detail,"play","직접 조작",Rect2(386,634,428,58),_start.bind(false))
	panel._button(_detail,"watch","상대 시범",Rect2(826,634,428,58),_start.bind(true))
	panel._selected(_detail.get_node("play"),not panel.lab.demo)
	panel._selected(_detail.get_node("watch"),panel.lab.demo)
