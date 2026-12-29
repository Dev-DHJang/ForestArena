class_name LanMatchClient
extends Node

signal status_changed(text: String)
signal room_created(invite_code: String)
signal room_waiting()
signal room_ready(loadouts: Dictionary, local_slot: int)
signal match_started(local_slot: int)
signal snapshot_received(snapshot: Dictionary)
signal presentation_event_received(event_id: StringName, payload: Dictionary)
signal peer_status_changed(slot: int, connected: bool)
signal match_finished(result: Dictionary)
signal result_sync_changed(match_id: String, state: String)
signal rematch_changed(ready_slots: Array, closed: bool)
signal failed(code: String)

const PROTOCOL_VERSION := 6
const CLOUD_VERSION := 1
const RECONNECT_GRACE_MSEC := 60_000
const ACTIONS: Array[StringName] = [&"jump", &"attack_light", &"attack_heavy", &"attack_special", &"use_equipment"]

var access_token_provider: Callable
var cloud := false
var _refreshing_auth := false
var _session_generation := 0

var websocket := WebSocketMultiplayerPeer.new()
var websocket_url := ""
var room_code := ""
var reconnect_token := ""
var local_slot := 0
var participant_names: Dictionary = {"1": "참가자 1", "2": "참가자 2"}
var _nickname := ""
var _access_token := ""
var _request_deadline_msec := 0
const REQUEST_TIMEOUT_MSEC := 8000
var qa_autoplay := false
var _qa_disconnect_until_msec := 0

var running := false
var active := false
var connecting := false
var _intent := ""
var _selection: Dictionary = {}
var _handshake_pending := false
var _reconnecting := false
var _reconnect_at_msec := 0
var _reconnect_deadline_msec := 0
var _seq := 0
var _last_direction := CombatIntent.Direction.NEUTRAL


func begin_host(host_code: String, selection: LoadoutSelection, nickname: String = "", access_token: String = "") -> bool:
	var parsed := LanInvite.parse_host_code(host_code)
	if parsed.has("error"):
		failed.emit(String(parsed.error))
		return false
	return _begin(String(parsed.websocket_url), "host", "", selection, nickname, access_token)


func begin_join(invite_code: String, selection: LoadoutSelection, nickname: String = "", access_token: String = "") -> bool:
	var parsed := LanInvite.parse_invite_code(invite_code)
	if parsed.has("error"):
		failed.emit(String(parsed.error))
		return false
	return _begin(String(parsed.websocket_url), "join", String(parsed.room_code), selection, nickname, access_token)


# The caller only uses the endpoint from the authenticated rooms API.
# An invite never supplies a hostname. A local test cannot target a remote URL.
static func valid_cloud_endpoint(url: String, is_websocket := true) -> bool:
	var scheme := "ws" if is_websocket else "http"
	var emulator := OS.is_debug_build() and OS.get_environment("FOREST_ARENA_CLOUD_EMULATOR") == "1"
	var prefix := scheme + ("://" if emulator else "s://")
	if not url.begins_with(prefix): return false
	var address := url.trim_prefix(prefix)
	var authority := address.get_slice("/", 0)
	var path := address.substr(authority.length())
	if not path.is_empty():
		if not is_websocket or RegEx.create_from_string("^/[a-zA-Z0-9_/-]*$").search(path) == null: return false
	var host := authority.get_slice(":", 0)
	if authority.contains(":"):
		var number := authority.get_slice(":", 1)
		if authority.count(":") != 1 or not number.is_valid_int() or str(int(number)) != number or int(number) < 1 or int(number) > 65535: return false
	if emulator: return host == "127.0.0.1" and authority.contains(":")
	return host.length() <= 253 and RegEx.create_from_string("^(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?[.])+[a-zA-Z]{2,63}$").search(host) != null


func begin_cloud(url: String, code: String, host: bool, selection: LoadoutSelection, nickname: String, ticket: String) -> bool:
	if not valid_cloud_endpoint(url) or not LanInvite.valid_room_code(code):
		failed.emit("invalid_cloud_room")
		return false
	return _begin(url, "host" if host else "join", code, selection, nickname, ticket, true)


func _begin(url: String, intent: String, code: String, selection: LoadoutSelection, nickname: String = "", access_token: String = "", is_cloud := false) -> bool:
	stop()
	cloud = is_cloud
	reconnect_token = ""
	local_slot = 0
	if selection == null or not LocalPlayCatalog.PLAYABLE_IDS.has(String(selection.character_id)) or not selection.job_id.is_empty() or (not selection.accessory_id.is_empty() and String(selection.accessory_id) not in LocalPlayCatalog.PLAYABLE_ACCESSORY_IDS):
		failed.emit("inactive_combat_selection")
		return false
	_access_token = access_token
	if access_token.is_empty():
		failed.emit("authentication_required")
		return false
	_nickname = nickname.strip_edges()
	if not nickname.is_empty() and _valid_nickname(nickname).is_empty():
		failed.emit("invalid_nickname")
		return false
	participant_names = {"1": "참가자 1", "2": "참가자 2"}
	websocket_url = url
	room_code = code
	_intent = intent
	_selection = {"schema_version": 1, "character_id": String(selection.character_id), "job_id": String(selection.job_id), "accessory_id": String(selection.accessory_id)}
	active = true
	connecting = true
	_handshake_pending = true
	_request_deadline_msec = Time.get_ticks_msec() + REQUEST_TIMEOUT_MSEC
	websocket = WebSocketMultiplayerPeer.new()
	var error := websocket.create_client(websocket_url)
	if error != OK:
		_fail("connect_start_failed")
		return false
	status_changed.emit("인터넷 대전 연결 중" if cloud else "LAN 서버 연결 중")
	return true


func _process(_delta: float) -> void:
	if not active: return
	if qa_interrupted(): return
	if _request_deadline_msec > 0 and Time.get_ticks_msec() >= _request_deadline_msec:
		if _reconnecting and Time.get_ticks_msec() < _reconnect_deadline_msec:
			websocket.close()
			_request_deadline_msec = 0
			_reconnect_at_msec = Time.get_ticks_msec() + 1000
		else:
			_fail("reconnect_timeout" if _reconnecting else "request_timeout")
			return
	websocket.poll()
	var state := websocket.get_connection_status()
	if state == MultiplayerPeer.CONNECTION_CONNECTED:
		if connecting and _handshake_pending:
			connecting = false
			_handshake_pending = false
			if cloud:
				var socket := websocket.get_peer(1)
				if socket != null: socket.heartbeat_interval = 5.0
			if _reconnecting:
				var resume := {"type": "resume", "reconnect_token": reconnect_token, "access_token": _access_token}
				if cloud: resume.room_code = room_code
				_send(resume)
			else:
				var request := {"type": "create_room" if _intent == "host" else "join_room", "room_code": room_code, "selection": _selection, "access_token": _access_token}
				if not _nickname.is_empty(): request.nickname = _nickname
				_send(request)
			if cloud: _access_token = "" # A consumed admission ticket cannot be reused.
		while websocket.get_available_packet_count() > 0:
			_handle_message(websocket.get_packet().get_string_from_utf8())
	elif state == MultiplayerPeer.CONNECTION_DISCONNECTED:
		if running and not reconnect_token.is_empty():
			if _reconnect_deadline_msec == 0: _reconnect_deadline_msec = Time.get_ticks_msec() + RECONNECT_GRACE_MSEC
			if Time.get_ticks_msec() < _reconnect_deadline_msec:
				if _reconnect_at_msec == 0: _reconnect_at_msec = Time.get_ticks_msec() + 1000
				if Time.get_ticks_msec() >= _reconnect_at_msec and not _refreshing_auth: _open_reconnect()
			else:
				_fail("reconnect_timeout")
		elif connecting or active:
			_fail("connection_lost")
	if running and not (OS.is_debug_build() and has_meta("qa_active") and qa_autoplay): _poll_input()


func _handle_message(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		_fail("invalid_server_message")
		return
	var message: Dictionary = parsed
	if message.get("protocol_version") != PROTOCOL_VERSION or (message.get("cloud_version") != CLOUD_VERSION if cloud else message.has("cloud_version")):
		_fail("unsupported_protocol")
		return
	match String(message.get("type", "")):
		"room_created":
			if cloud and (message.get("room_code") != room_code or message.get("invite_code") != room_code):
				_fail("invalid_cloud_room")
				return
			_request_deadline_msec = 0
			if message.has("names"): _apply_participant_names(message.names)
			local_slot = int(message.slot)
			reconnect_token = String(message.reconnect_token)
			room_created.emit(String(message.invite_code))
		"room_waiting":
			status_changed.emit("참가자를 기다리는 중")
			room_waiting.emit()
		"joined":
			_request_deadline_msec = 0
			if message.has("names"): _apply_participant_names(message.names)
			local_slot = int(message.slot)
			reconnect_token = String(message.reconnect_token)
			_reconnecting = false
			_reconnect_at_msec = 0
			_reconnect_deadline_msec = 0
			status_changed.emit("인터넷 대전 방에 연결됨" if cloud else "LAN 방에 연결됨")
		"room_ready":
			_apply_participant_names(message.get("names", {}))
			room_ready.emit(message.get("loadouts", {}), local_slot)
		"match_start":
			local_slot = int(message.slot)
			reconnect_token = String(message.reconnect_token)
			running = true
			_seq = 0
			_reconnect_deadline_msec = 0
			status_changed.emit("인터넷 대전 진행 중" if cloud else "LAN 대전 진행 중")
			match_started.emit(local_slot)
		"snapshot": snapshot_received.emit(message.get("state", {}))
		"presentation_event": presentation_event_received.emit(StringName(message.get("event_id", "")), message.get("payload", {}))
		"peer_status":
			peer_status_changed.emit(int(message.slot), bool(message.connected))
			status_changed.emit("상대 재접속 대기 중" if not bool(message.connected) else "상대가 복귀했습니다")
		"match_end":
			running = false
			_release_inputs()
			match_finished.emit(message)
		"result_sync": result_sync_changed.emit(String(message.get("match_id", "")), String(message.get("result_sync", "pending")))
		"rematch_state": rematch_changed.emit(message.get("ready_slots", []), bool(message.get("closed", false)))
		"error":
			var code := String(message.get("code", "server_error"))
			var retryable := code == "resume_pending" or (cloud and code in ["authentication_timeout", "authentication_unavailable"])
			if retryable and _reconnecting and running and Time.get_ticks_msec() < _reconnect_deadline_msec:
				# The old socket is still accounted for. Never take its slot or
				# extend the original grace while waiting for server disconnect.
				_release_inputs()
				websocket.close()
				_request_deadline_msec = 0
				connecting = false
				_handshake_pending = false
				_reconnect_at_msec = Time.get_ticks_msec() + 1000
				status_changed.emit("이전 연결 종료를 기다리는 중" if code == "resume_pending" else "게스트 연결 복구 대기 중")
			else:
				_fail("reconnect_timeout" if code == "resume_pending" and _reconnecting else code)
		"pong": pass


func request_rematch(ready: bool) -> void:
	if active: _send({"type": "rematch", "ready": ready})


func leave() -> void:
	_qa_disconnect_until_msec = 0
	qa_autoplay = false
	_session_generation += 1
	_refreshing_auth = false
	_release_inputs()
	running = false
	active = false
	connecting = false
	_handshake_pending = false
	_reconnecting = false
	_reconnect_at_msec = 0
	_reconnect_deadline_msec = 0
	_request_deadline_msec = 0
	_access_token = ""
	if websocket.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_send({"type": "leave"})
		_close_after_leave.call_deferred(websocket)
	else:
		websocket.close()


func _close_after_leave(leaving_socket: WebSocketMultiplayerPeer) -> void:
	# Give the WebSocket peer one frame to flush the explicit leave message so
	# the server can end the room immediately instead of waiting for reconnect.
	await get_tree().process_frame
	leaving_socket.poll()
	leaving_socket.close()


func stop(close_socket := true) -> void:
	_qa_disconnect_until_msec = 0
	qa_autoplay = false
	_session_generation += 1
	_refreshing_auth = false
	_release_inputs()
	running = false
	active = false
	connecting = false
	_handshake_pending = false
	_reconnecting = false
	_reconnect_at_msec = 0
	_reconnect_deadline_msec = 0
	_request_deadline_msec = 0
	_access_token = ""
	if close_socket: websocket.close()


func _open_reconnect() -> void:
	if qa_interrupted(): return
	_reconnect_at_msec = Time.get_ticks_msec() + 1000
	_request_deadline_msec = 0
	if access_token_provider.is_valid():
		_refreshing_auth = true
		var generation := _session_generation
		var refreshed: String = await access_token_provider.call()
		if not active or generation != _session_generation: return
		_refreshing_auth = false
		if refreshed.is_empty():
			# API/Wi-Fi may still be unavailable. Preserve the same identity and
			# retry within the original grace; never create another guest.
			_reconnect_at_msec = Time.get_ticks_msec() + 1000
			status_changed.emit("게스트 연결 복구 대기 중")
			return
		_access_token = refreshed
	websocket = WebSocketMultiplayerPeer.new()
	if websocket.create_client(websocket_url) != OK: return
	_reconnecting = true
	connecting = true
	_handshake_pending = true
	_request_deadline_msec = Time.get_ticks_msec() + REQUEST_TIMEOUT_MSEC
	status_changed.emit("인터넷 대전 재접속 중" if cloud else "LAN 서버에 재접속 중")


func _poll_input() -> void:
	var horizontal := Input.get_axis(&"move_left", &"move_right")
	var vertical := Input.get_axis(&"move_up", &"move_down")
	var direction := CombatIntent.Direction.NEUTRAL
	if absf(horizontal) >= absf(vertical) and not is_zero_approx(horizontal): direction = CombatIntent.Direction.RIGHT if horizontal > 0.0 else CombatIntent.Direction.LEFT
	elif not is_zero_approx(vertical): direction = CombatIntent.Direction.DOWN if vertical > 0.0 else CombatIntent.Direction.UP
	if direction != _last_direction:
		if _last_direction != CombatIntent.Direction.NEUTRAL: _send_input(&"move", _last_direction, CombatIntent.Edge.RELEASE)
		if direction != CombatIntent.Direction.NEUTRAL: _send_input(&"move", direction, CombatIntent.Edge.PRESS)
		_last_direction = direction
	elif direction != CombatIntent.Direction.NEUTRAL:
		_send_input(&"move", direction, CombatIntent.Edge.HOLD)
	for action: StringName in ACTIONS:
		var action_direction := direction
		if Input.is_action_just_pressed(action): _send_input(action, action_direction, CombatIntent.Edge.PRESS)


func _send_input(action: StringName, direction: CombatIntent.Direction, edge: CombatIntent.Edge) -> void:
	if action != &"move" and action not in ACTIONS: return
	if action == &"use_equipment" and edge != CombatIntent.Edge.PRESS: return
	_seq += 1
	_send({"type": "input", "seq": _seq, "action_id": String(action), "direction": direction, "edge": edge})


func _send(message: Dictionary) -> void:
	if websocket.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return
	message["protocol_version"] = PROTOCOL_VERSION
	if cloud: message["cloud_version"] = CLOUD_VERSION
	websocket.put_packet(JSON.stringify(message).to_utf8_buffer())


func _release_inputs() -> void:
	if running and _last_direction != CombatIntent.Direction.NEUTRAL: _send_input(&"move", _last_direction, CombatIntent.Edge.RELEASE)
	_last_direction = CombatIntent.Direction.NEUTRAL
	for action: StringName in ACTIONS: Input.action_release(action)
	for action: StringName in [&"move_left", &"move_right", &"move_up", &"move_down"]: Input.action_release(action)


func _fail(code: String) -> void:
	stop()
	status_changed.emit(("인터넷 대전 오류 · %s" if cloud else "LAN 오류 · %s") % code)
	failed.emit(code)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]: _release_inputs()


static func _valid_nickname(value: Variant) -> String:
	if not value is String: return ""
	var trimmed: String = value.strip_edges()
	if trimmed.length() < 1 or trimmed.length() > 12: return ""
	for index: int in value.length():
		var codepoint: int = value.unicode_at(index)
		if codepoint < 32 or (codepoint >= 127 and codepoint <= 159) or codepoint in [0x2028, 0x2029]: return ""
	return trimmed


func _apply_participant_names(value: Variant) -> void:
	var source: Dictionary = value if value is Dictionary else {}
	for slot: int in [1, 2]:
		var key := str(slot)
		var nickname := _valid_nickname(source.get(key, ""))
		participant_names[key] = nickname if not nickname.is_empty() else "참가자 %d" % slot

# Available only to an explicitly enabled QA session; normal transport stays unchanged.
func qa_interrupted() -> bool:
	return OS.is_debug_build() and bool(get_meta("qa_active", false)) and Time.get_ticks_msec() < _qa_disconnect_until_msec

func interrupt_qa_connection(seconds: int) -> void:
	if not OS.is_debug_build() or not bool(get_meta("qa_active", false)) or seconds not in [10, 65] or not running: return
	_release_inputs()
	websocket.close()
	_qa_disconnect_until_msec = Time.get_ticks_msec() + seconds * 1000
	_reconnect_deadline_msec = Time.get_ticks_msec() + RECONNECT_GRACE_MSEC

func submit_qa_intent(intent: CombatIntent) -> void:
	if not OS.is_debug_build() or not bool(get_meta("qa_active", false)) or not qa_autoplay or not running or qa_interrupted(): return
	_send_input(intent.action_id, intent.direction, intent.edge)
	if intent.action_id == &"move":
		_last_direction = CombatIntent.Direction.NEUTRAL if intent.edge == CombatIntent.Edge.RELEASE else intent.direction
