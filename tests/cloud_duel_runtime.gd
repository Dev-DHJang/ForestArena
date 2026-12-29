extends SceneTree

## Runs two real clients against a loopback-only game server and the emulator
## backend. Tokens are passed by the runner via environment, never printed.
var api := OS.get_environment("FOREST_ARENA_API_BASE_URL")
var host_token := OS.get_environment("FOREST_ARENA_CLOUD_HOST_TOKEN")
var guest_token := OS.get_environment("FOREST_ARENA_CLOUD_GUEST_TOKEN")
var host := LanMatchClient.new()
var guest := LanMatchClient.new()
var code := ""
var failures: Array[String] = []
var host_result: Dictionary = {}
var guest_result: Dictionary = {}
var host_ticks: Array[int] = []
var synced := false
var closed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.add_child(host)
	root.add_child(guest)
	if OS.get_environment("FOREST_ARENA_CLOUD_EMULATOR") != "1" or not LanMatchClient.valid_cloud_endpoint(api, false) \
			or host_token.is_empty() or guest_token.is_empty():
		_fail("missing loopback emulator configuration")
		return
	for client: LanMatchClient in [host, guest]:
		client.failed.connect(func(reason: String) -> void: failures.append(reason))
	host.room_created.connect(func(value: String) -> void: code = value)
	host.snapshot_received.connect(func(value: Dictionary) -> void:
		if value.fighters[0].accessory_id != "pebble-yoyo": failures.append("equipment not restored")
		host_ticks.append(int(value.tick)))
	host.match_finished.connect(func(value: Dictionary) -> void: host_result = value)
	guest.match_finished.connect(func(value: Dictionary) -> void: guest_result = value)
	host.result_sync_changed.connect(func(id: String, state: String) -> void:
		if state == "stored" and id == host_result.get("match_id"): synced = true
		if state in ["failed", "save_failed"]: failures.append(state))
	host.rematch_changed.connect(func(_ready: Array, done: bool) -> void: closed = done)
	host.access_token_provider = _resume

	var created := await _ticket("create", host_token)
	if not _connect_player(host, created) or not await _wait(func() -> bool: return not code.is_empty()):
		_fail("host admission")
		return
	var joined := await _ticket("join", guest_token)
	if not _connect_player(guest, joined) or not await _wait(func() -> bool: return host_ticks.size() >= 4 and guest.running):
		_fail("guest admission")
		return
	if code != created.room_code or host.local_slot != 1 or guest.local_slot != 2 or host.participant_names != guest.participant_names:
		_fail("room identity")
		return
	for i: int in range(1, 4):
		if host_ticks[i] - host_ticks[i - 1] != 3:
			_fail("expected one state per three ticks")
			return

	# The server must consume each admission ticket exactly once.
	var replay := LanMatchClient.new()
	root.add_child(replay)
	var rejected: Array[String] = []
	replay.failed.connect(func(reason: String) -> void: rejected.append(reason))
	if not _connect_player(replay, joined) or not await _wait(func() -> bool: return not rejected.is_empty()) \
			or rejected != ["authentication_failed"]:
		_fail("replayed ticket")
		return
	replay.queue_free()

	var old_token := host.reconnect_token
	var last_tick := host_ticks.back() as int
	host.websocket.close()
	if not await _wait(func() -> bool: return host.reconnect_token != old_token and host_ticks.back() > last_tick):
		_fail("resume and restore")
		return
	var match_ids: Array[String] = []
	for round_index: int in range(2):
		if round_index == 1:
			host_result = {}
			guest_result = {}
			synced = false
			host_ticks.clear()
			host.request_rematch(true)
			guest.request_rematch(true)
			if not await _wait(func() -> bool: return host_ticks.size() >= 4 and guest.running):
				_fail("rematch")
				return
		if round_index == 1 and OS.get_environment("FOREST_ARENA_VERIFY_RECOVERY") == "1":
			var dropped_at := Time.get_ticks_msec()
			guest.stop()
			print("FOREST_ARENA_CLOUD_GUEST_DROPPED")
			if not await _wait(func() -> bool: return not host_result.is_empty(), 75_000) \
					or Time.get_ticks_msec() - dropped_at < 60_000:
				_fail("disconnect grace period")
				return
			if not await _wait(func() -> bool: return synced):
				_fail("result after API restart")
				return
		else:
			# Keep the socket open long enough to compare both match_end messages.
			guest.call("_send", {"type": "leave"})
			if not await _wait(func() -> bool: return synced and not guest_result.is_empty()) or host_result != guest_result:
				_fail("stored result")
				return
		if host_result.get("winner_slot") != 1 or host_result.get("reason") != "disconnect":
			_fail("mismatched results")
			return
		if host_result.match_id in match_ids:
			_fail("rematch reused previous ID")
			return
		match_ids.append(host_result.match_id)
	host.request_rematch(false)
	if not await _wait(func() -> bool: return closed):
		_fail("close")
		return
	host.stop()
	guest.stop()
	await create_timer(0.25).timeout
	print("FOREST_ARENA_CLOUD_RUNTIME_PASS match_id=%s first_id=%s" % [match_ids[1], match_ids[0]])
	quit(0)


func _connect_player(client: LanMatchClient, entry: Dictionary) -> bool:
	if entry.is_empty(): return false
	var selection := LoadoutSelection.new()
	selection.character_id = &"nabi" if client == host else &"ja-hyun"
	selection.accessory_id = &"pebble-yoyo" if client == host else &""
	return client.begin_cloud(entry.websocket_url, entry.room_code, client == host, selection, "", entry.match_ticket)


func _resume() -> String:
	var entry := await _ticket("resume", host_token)
	return entry.get("match_ticket", "")


func _ticket(action: String, token: String) -> Dictionary:
	var request := HTTPRequest.new()
	root.add_child(request)
	request.timeout = 8.0
	request.max_redirects = 0
	var payload := {} if action == "create" else {"room_code": code}
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + token])
	if request.request(api + "/cloud/v1/rooms/" + action, headers, HTTPClient.METHOD_POST, JSON.stringify(payload)) != OK:
		request.queue_free()
		return {}
	var response: Array = await request.request_completed
	request.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		failures.append(action + " HTTP " + str(response[1]))
		return {}
	var result: Variant = JSON.parse_string((response[3] as PackedByteArray).get_string_from_utf8())
	return result if result is Dictionary else {}


func _wait(predicate: Callable, timeout_msec := 15_000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_msec
	while failures.is_empty() and Time.get_ticks_msec() < deadline:
		if predicate.call(): return true
		await process_frame
	return false


func _fail(stage: String) -> void:
	host.stop()
	guest.stop()
	push_error("cloud_duel_runtime " + stage + " " + str(failures))
	quit(1)
