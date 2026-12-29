extends "res://server/game/lan_game_server.gd"

## One room behind a TLS proxy on this host. No LAN code or player-provided
## address can change the backend or the loopback-only listener.
const WAIT_MSEC := 300_000
const HEARTBEAT_MSEC := 30_000
const ADMISSION_MSEC := 10_000
const MAX_CONNECTIONS := 10
const MAX_PACKETS_PER_SECOND := 180

var _waiting_until := 0
var _limits: Dictionary = {}


func _ready() -> void:
	_cloud = true
	allowed_cidr = "127.0.0.1/32"
	auth_api_url = OS.get_environment("FOREST_ARENA_API_BASE_URL").trim_suffix("/")
	service_token = OS.get_environment("FOREST_ARENA_SERVICE_TOKEN")
	var outbox := OS.get_environment("FOREST_ARENA_CLOUD_OUTBOX_PATH")
	var port_text := OS.get_environment("FOREST_ARENA_CLOUD_PORT")
	var port := 7777 if port_text.is_empty() else int(port_text)
	if not LanMatchClient.valid_cloud_endpoint(auth_api_url, false) or service_token.length() < 32 \
			or not outbox.is_absolute_path() or port < 1 or port > 65535 \
			or (not port_text.is_empty() and str(port) != port_text):
		push_error("Cloud server needs HTTPS API, service credential, absolute queue path and valid port")
		get_tree().quit(2)
		return
	_start_listener(port, "127.0.0.1", outbox)


func _on_peer_connected(peer_id: int) -> void:
	if _limits.size() >= MAX_CONNECTIONS:
		peer.disconnect_peer(peer_id)
		return
	super(peer_id)
	if not known_peers.has(peer_id): return
	var now := Time.get_ticks_msec()
	_limits[peer_id] = {"deadline": now + ADMISSION_MSEC, "window": now, "count": 0}
	peer.get_peer(peer_id).heartbeat_interval = 5.0


func _on_peer_disconnected(peer_id: int) -> void:
	_limits.erase(peer_id)
	super(peer_id)


func _handle_packet(peer_id: int, raw: String) -> void:
	if not _limits.has(peer_id) or pending_disconnects.has(peer_id): return
	var limit: Dictionary = _limits[peer_id]
	var now := Time.get_ticks_msec()
	if now - limit.window >= 1000:
		limit.window = now
		limit.count = 0
	limit.count += 1
	if limit.count > MAX_PACKETS_PER_SECOND:
		_reject(peer_id, "rate_limited")
		return
	super(peer_id, raw)


func _authenticate(peer_id: int, message: Dictionary) -> void:
	if pending_auth.has(peer_id) or peer_to_slot.has(peer_id):
		_reject(peer_id, "already_joined")
		return
	var ticket: Variant = message.get("access_token")
	var code: Variant = message.get("room_code")
	if not ticket is String or ticket.is_empty() or not code is String or not LanInvite.valid_room_code(code):
		_reject(peer_id, "authentication_required")
		return
	if message.type == "create_room":
		if not room_code.is_empty():
			_reject(peer_id, "server_busy")
			return
	elif code != room_code:
		_reject(peer_id, "room_not_found")
		return
	var payload := {"access_token": ticket, "room_code": code, "intent": message.type}
	if message.type == "resume":
		if not running or not message.get("reconnect_token") is String:
			_reject(peer_id, "resume_rejected")
			return
	else:
		var selection := _selection_from(message.get("selection"))
		if selection == null:
			_reject(peer_id, "invalid_loadout")
			return
		payload.selection = _selection_dict(selection)
	_request_auth(peer_id, message, "/internal/cloud/v1/consume", payload)


func _resume(peer_id: int, token: String, player_id: String) -> void:
	# The match can end between consuming the ticket and receiving its reply.
	if not running:
		_reject(peer_id, "resume_rejected")
		return
	super(peer_id, token, player_id)


func _register_room(state: String) -> void:
	if state == "waiting":
		last_room_heartbeat_msec = Time.get_ticks_msec()
		_waiting_until = last_room_heartbeat_msec + WAIT_MSEC
	else:
		_waiting_until = 0
		result_outbox.enqueue("/internal/cloud/v1/close", {"room_code": room_code})


func _check_deadlines() -> void:
	super()
	var now := Time.get_ticks_msec()
	for id: int in _limits.keys():
		if not peer_to_slot.has(id) and not pending_disconnects.has(id) and now >= _limits[id].deadline:
			_reject(id, "authentication_timeout")
	if room_code.is_empty(): return
	if not running and not ended:
		if now >= _waiting_until:
			_broadcast({"type": "error", "code": "room_expired"})
			_reset_room()
			return
	if now - last_room_heartbeat_msec >= HEARTBEAT_MSEC:
		last_room_heartbeat_msec = now
		_send_heartbeat()


func _send_heartbeat() -> void:
	# Never replay heartbeats after an outage. Only durable events use the queue.
	var request := HTTPRequest.new()
	request.timeout = 8.0
	request.max_redirects = 0
	add_child(request)
	var state := "playing" if running or ended else "waiting"
	request.request_completed.connect(_heartbeat_done.bind(request, room_code, state), CONNECT_ONE_SHOT)
	var headers := PackedStringArray(["Content-Type: application/json", "x-forest-arena-service-token: " + service_token])
	var code := request.request(auth_api_url + "/internal/cloud/v1/heartbeat", headers, HTTPClient.METHOD_POST, JSON.stringify({"room_code": room_code, "state": state}))
	if code != OK: _heartbeat_done(HTTPRequest.RESULT_CANT_CONNECT, 0, [], PackedByteArray(), request, room_code, state)


func _heartbeat_done(result: int, status: int, _headers: PackedStringArray, _body: PackedByteArray, request: HTTPRequest, code: String, state: String) -> void:
	request.queue_free()
	# A successful join can race a waiting heartbeat. Never expire another
	# room or abort combat on a delayed response or a temporary API outage.
	if code != room_code: return
	if state == "waiting" and not running and not ended and pending_auth.is_empty() \
			and result == HTTPRequest.RESULT_SUCCESS and status in [404, 409]:
		_broadcast({"type": "error", "code": "room_expired"})
		_reset_room()
		return
	if result != HTTPRequest.RESULT_SUCCESS or status < 200 or status >= 300:
		print("FOREST_ARENA_CLOUD_HEARTBEAT_FAILED status=%d" % status)
