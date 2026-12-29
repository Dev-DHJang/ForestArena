extends Node
## Uses only the API origin from the optional Android plugin. A room code never supplies a URL.
const AUTH_TIMEOUT_MSEC := 12000
var _plugin: Object
var _validator: LocalPlayerStore
var _auth_requests: Dictionary = {}
var _origin := ""
var uid := ""
var profile: Dictionary = {}
var revision := 0


func configure(plugin: Object, catalog: LocalPlayCatalog) -> bool:
	_origin = plugin.apiOrigin()
	if not _origin.begins_with("https://"): return false
	_plugin = plugin
	_plugin.connect("auth_finished", _auth_finished)
	_validator = LocalPlayerStore.new(catalog)
	return true


func _auth_finished(id: String, user_id: String, token: String, error: String) -> void:
	if _auth_requests.has(id):
		_auth_requests[id] = {"uid": user_id, "token": token, "error": error}


func _token(create: bool, force: bool) -> Dictionary:
	var id := DbProfileClient._uuid()
	_auth_requests[id] = null
	var deadline := Time.get_ticks_msec() + AUTH_TIMEOUT_MSEC
	_plugin.requestToken(id, create, force)
	while _auth_requests[id] == null and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var response: Variant = _auth_requests[id]
	_auth_requests.erase(id)
	if response == null: return {"error": "authentication_timeout"}
	if not response.error.is_empty(): return {"error": response.error}
	if response.uid.is_empty() or response.token.is_empty() or (not uid.is_empty() and uid != response.uid):
		return {"error": "authentication_failed"}
	uid = response.uid
	return {"token": response.token}


func _send(route: String, payload: Dictionary, token: String) -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = 8.0
	request.max_redirects = 0
	request.body_size_limit = 65536
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + token])
	var started := request.request(_origin + "/cloud/v1/" + route, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
	if started != OK:
		request.queue_free()
		return {"error": "connection_failed"}
	var reply: Array = await request.request_completed
	request.queue_free()
	if reply[0] != HTTPRequest.RESULT_SUCCESS: return {"error": "connection_failed"}
	if reply[1] == 401: return {"error": "unauthorized"}
	var body: Variant = JSON.parse_string((reply[3] as PackedByteArray).get_string_from_utf8())
	if not body is Dictionary: return {"error": "invalid_response"}
	if reply[1] < 200 or reply[1] >= 300:
		return {"error": body.error if body.get("error") is String else "server_error"}
	return body


func _post(route: String, payload: Dictionary, create := false) -> Dictionary:
	var auth := await _token(create, false)
	if auth.has("error"): return auth
	var reply := await _send(route, payload, auth.token)
	if reply.get("error") == "unauthorized":
		auth = await _token(false, true)
		if auth.has("error"): return auth
		reply = await _send(route, payload, auth.token)
	return reply


func _apply(reply: Dictionary) -> String:
	if reply.has("error"): return reply.error
	if not reply.get("profile") is Dictionary or not _validator.valid(reply.profile):
		return "invalid_response"
	var version: Variant = reply.get("revision")
	if not (version is float or version is int) or int(version) != version or version < 1:
		return "invalid_response"
	if not _validator.catalog.is_playable_character(reply.profile.selected_character) or (
		reply.profile.selected_accessory != "" and not _validator.catalog.is_playable_accessory(reply.profile.selected_accessory)):
		return "invalid_response"
	profile = reply.profile
	revision = int(version)
	return ""


func session(create := false, nickname := "") -> String:
	var payload := {} if nickname.is_empty() else {"nickname": nickname}
	return _apply(await _post("session", payload, create))


func select(character: String, accessory: String) -> String:
	if profile.is_empty(): return "session_required"
	if profile.selected_character == character and profile.selected_accessory == accessory: return ""
	var payload := {"character": character, "accessory": accessory, "opponent": profile.opponent_character}
	var action := {"request_id": DbProfileClient._uuid(), "expected_revision": revision, "action": "select", "payload": payload}
	var reply := await _post("profile/actions", action)
	if reply.get("error") == "connection_failed":
		# The first request may have committed. Replay its receipt, not a new action.
		reply = await _post("profile/actions", action)
	return _apply(reply)


func room(intent: String, code: String) -> Dictionary:
	if intent not in ["create", "join", "resume", "cancel"]: return {"error": "invalid_request"}
	if intent != "create" and not LanInvite.valid_room_code(code): return {"error": "invalid_room_code"}
	var answer := await _post("rooms/" + intent, {} if intent == "create" else {"room_code": code})
	if answer.has("error") or intent == "cancel": return answer
	if not answer.get("room_code") is String or not LanInvite.valid_room_code(answer.room_code) or (
			intent != "create" and answer.room_code != code) or not answer.get("websocket_url") is String or (
			not answer.websocket_url.begins_with("wss://")) or not answer.get("match_ticket") is String or answer.match_ticket.is_empty():
		return {"error": "invalid_response"}
	return answer
