extends RefCounted
## Private test builds share battle presentation and controls with LAN, never its credentials or save.
const Client = preload("res://scripts/network/cloud_duel_client.gd")
var app: Node
var api: Client
var code := ""
var _character := ""
var _accessory := ""
var _invite := ""
var _generation := 0


func _init(owner: Node, client: Client) -> void:
	app = owner
	api = client


func _page(title: String, subtitle: String) -> Menu09MatchView:
	app.screen = "cloud_lobby"
	app._new_page(title, false)
	var ui := Menu09MatchView.new(app, "SCR_10_PartyLobby")
	app.menu09_match_view = ui
	ui.heading(title, subtitle, back)
	app.body = ui.form_column()
	return ui


func back() -> void:
	if not code.is_empty():
		app._leave_lan_to_menu()
		return
	_generation += 1
	app._show_mode_select()


func login(create := false, nickname := "") -> void:
	var run := _busy("인터넷 대전 · 게스트 확인 중")
	var error := await api.session(create, nickname)
	if run != _generation: return
	if error.is_empty():
		_character = api.profile.selected_character
		_accessory = api.profile.selected_accessory
		_lobby()
		return
	var ui := _page("인터넷 1:1 · 비공개 시험", "기기 저장과 별도로 관리되는 시험용 게스트입니다.")
	match error:
		"guest_required":
			app._label("이 기기에 로그인한 시험용 게스트가 없습니다. 새 게스트를 만들면 운영자의 참가 승인이 필요합니다.")
			app._label("앱을 삭제하거나 기기를 변경하면 익명 계정을 복원할 수 없습니다.", 18)
			ui.button("새 시험 게스트 만들기", login.bind(true), Rect2(728, 612, 488, 72), true)
		"tester_required":
			app._label("아래 사용자 ID를 운영자에게 전달한 뒤 승인이 끝나면 다시 접속하세요.")
			app._label(api.uid, 24)
			ui.button("사용자 ID 복사", func() -> void: DisplayServer.clipboard_set(api.uid), Rect2(64, 612, 424, 72))
			ui.button("승인 확인", login, Rect2(784, 612, 432, 72), true)
		"nickname_required", "nickname_taken", "invalid_nickname":
			app._label("한글·영문·숫자·밑줄을 사용해 닉네임을 2~12자로 입력하세요.")
			var input: LineEdit = app._line_input("시험용 닉네임", nickname, func(_value: String) -> void: pass)
			input.max_length = 12
			input.custom_minimum_size = Vector2(0, 72)
			if error == "nickname_taken": app._label("이미 사용 중인 닉네임입니다.")
			ui.button("닉네임 등록", func() -> void: login(false, input.text.strip_edges()), Rect2(784, 612, 432, 72), true)
		_:
			app._label(_error_text(error))
			ui.button("다시 접속", login, Rect2(784, 612, 432, 72), true)


func _busy(title: String) -> int:
	_generation += 1
	var ui := _page(title, "연결 상태를 확인하고 있습니다.")
	ui.button("취소", back, Rect2(64, 612, 300, 72))
	return _generation


func _lobby(notice := "") -> void:
	var ui := _page("인터넷 1:1 · " + String(api.profile.nickname), "인터넷 대전에서 사용할 캐릭터와 신기를 선택하세요.")
	var row := HBoxContainer.new()
	app.body.add_child(row)
	for id: String in LocalPlayCatalog.PLAYABLE_IDS:
		var name := String(app.catalog.product(id).name)
		app._button(name + (" ✓" if _character == id else ""), _choose.bind(id, _accessory), row)
	var gear := HBoxContainer.new()
	app.body.add_child(gear)
	for id: String in ["", "pebble-yoyo"]:
		var name := "미장착" if id.is_empty() else String(app.catalog.product(id).name)
		app._button(name + (" ✓" if _accessory == id else ""), _choose.bind(_character, id), gear)
	app._label("참가할 때만 방장이 전달한 8자리 초대 코드를 입력하세요.", 19)
	var input: LineEdit = app._line_input("초대 코드", _invite, func(value: String) -> void: _invite = value.strip_edges().to_upper())
	input.max_length = LanInvite.ROOM_CODE_LENGTH
	input.custom_minimum_size = Vector2(0, 72)
	if not notice.is_empty(): app._label(notice, 18)
	ui.button("선택 저장", _submit.bind("save"), Rect2(64, 612, 280, 72))
	ui.button("방 만들기", _submit.bind("create"), Rect2(368, 612, 412, 72), true)
	ui.button("초대 코드로 참가", _submit.bind("join"), Rect2(804, 612, 412, 72), true)


func _choose(character: String, accessory: String) -> void:
	_character = character
	_accessory = accessory
	_lobby()


func _submit(intent: String) -> void:
	if intent == "join" and not LanInvite.valid_room_code(_invite):
		_lobby(_error_text("invalid_room_code"))
		return
	var run := _busy("인터넷 대전 · 준비 중")
	var error := await api.select(_character, _accessory)
	if run != _generation: return
	if not error.is_empty():
		var ui := _page("저장 확인 필요", "서버의 최신 선택을 확인한 뒤 다시 시도하세요.")
		app._label(_error_text(error))
		ui.button("다시 불러오기", login, Rect2(784, 612, 432, 72), true)
		return
	if intent == "save":
		_lobby("선택한 캐릭터와 신기를 저장했습니다.")
		return
	var room := await api.room(intent, _invite)
	if run != _generation:
		if room.has("room_code"): api.room("cancel", room.room_code)
		return
	if room.has("error"):
		_lobby(_error_text(room.error))
		return
	code = room.room_code
	var selection := LoadoutSelection.new()
	selection.character_id = StringName(api.profile.selected_character)
	selection.accessory_id = StringName(api.profile.selected_accessory)
	app.lan_client.access_token_provider = _resume_ticket
	if app.lan_client.begin_cloud(room.websocket_url, code, intent == "create", selection, api.profile.nickname, room.match_ticket):
		app.screen = "lan_connecting"
		app._new_page("인터넷 대전 연결 중")
		app.lan_status_label = app._label("방에 입장하고 있습니다.")
		app._button("취소", app._leave_lan_to_menu)


func _resume_ticket() -> String:
	if code.is_empty(): return ""
	var room := await api.room("resume", code)
	return room.get("match_ticket", "") if room.get("room_code") == code else ""


func waiting() -> void:
	var ui := _page("인터넷 대전방", "5분 안에 참가할 상대에게 8자리 코드를 전달하세요.")
	app.screen = "lan_waiting"
	app._label("초대 코드", 20)
	app._label(code, 36)
	app.lan_status_label = app._label("참가자를 기다리는 중", 18)
	ui.button("초대 코드 복사", func() -> void:
		DisplayServer.clipboard_set(code)
		app.lan_status_label.text = "코드를 복사했습니다.", Rect2(64, 612, 420, 72), true)
	ui.button("방 닫기", app._leave_lan_to_menu, Rect2(800, 612, 416, 72))


func finish(notice := "", home := false) -> void:
	_generation += 1
	if app.screen in ["lan_connecting", "lan_waiting"]: api.room("cancel", code)
	code = ""
	app.lan_client.access_token_provider = app._refresh_demo_lan_token
	if not home: _lobby(notice)


func _error_text(error: String) -> String:
	match error:
		"invalid_room_code": return "영문과 숫자로 된 8자리 초대 코드를 확인하세요."
		"revision_conflict": return "선택 내용이 다른 곳에서 변경되었습니다."
		"tester_required", "session_required": return "참가 승인을 확인한 뒤 다시 로그인하세요."
		"unauthorized", "authentication_failed", "guest_required": return "시험 게스트를 확인하지 못했습니다. 다시 로그인하세요."
		"room_not_found", "room_full", "duplicate_guest", "server_busy", "invalid_loadout": return app._lan_reason_text(error)
		_: return "서버에 연결하지 못했습니다. 네트워크와 시험 서버 상태를 확인하세요."
