extends Node
## The SDK and transport are replaced here. This scene never signs in or opens an external connection.
const Menu = preload("res://scripts/cloud_duel_menu.gd")
var failures: Array[String] = []
var app: LocalAiApp


class FakePlugin extends RefCounted:
	signal auth_finished(id: String, uid: String, token: String, error: String)
	var signed_in := false
	var created := 0
	var refreshed := 0
	var user := "private-test-uid"

	func apiOrigin() -> String:
		return "https://api.invalid"

	func requestToken(id: String, create: bool, refresh: bool) -> void:
		if refresh: refreshed += 1
		if create:
			signed_in = true
			created += 1
		if signed_in: auth_finished.emit(id, user, "id-token", "")
		else: auth_finished.emit(id, "", "", "guest_required")


class FakeClient extends "res://scripts/network/cloud_duel_client.gd":
	var replies: Array[Dictionary] = []
	var sent: Array[Dictionary] = []

	func _send(route: String, payload: Dictionary, token: String) -> Dictionary:
		sent.append({"route": route, "payload": payload.duplicate(true)})
		if token != "id-token" or replies.is_empty(): return {"error": "test_error"}
		return replies.pop_front()


class FakeMatch extends LanMatchClient:
	var started := false

	func begin_cloud(url: String, code: String, host: bool, selection: LoadoutSelection, nickname: String, ticket: String) -> bool:
		started = url == "wss://game.invalid" and code == "ABCDEFGH" and host and selection.character_id == &"nabi" and selection.accessory_id == &"pebble-yoyo" and nickname == "테스트" and ticket == "admission"
		return started


func _check(success: bool, description: String) -> void:
	if not success: failures.append(description)


func _button_shown(text: String) -> bool:
	for control: Node in app.page.find_children("*", "Button", true, false):
		if control.text == text and control.is_visible_in_tree(): return true
	return false


func _ready() -> void:
	app = LocalAiApp.new()
	app.save_path = "user://qa/cloud-mobile-%d/profile.json" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(app.save_path.get_base_dir())
	app.db_session_path = app.save_path + ".session"
	app.demo_guest_session_path = app.save_path + ".guest"
	add_child(app)
	var original := app.store.data.duplicate(true)
	app._show_mode_select()
	_check(app.cloud_menu == null and not _button_shown("인터넷 1:1"), "ordinary build exposes test entry")
	var plugin := FakePlugin.new()
	var api := FakeClient.new()
	app.add_child(api)
	_check(api.configure(plugin, app.catalog), "SDK setup")
	var menu := Menu.new(app, api)
	app.cloud_menu = menu
	app._show_mode_select()
	_check(_button_shown("인터넷 1:1"), "test entry absent")
	await menu.login()
	_check(_button_shown("새 시험 게스트 만들기") and plugin.created == 0 and api.sent.is_empty(), "implicit sign-up")
	api.replies.append({"error": "tester_required"})
	await menu.login(true)
	_check(api.uid == plugin.user and _button_shown("사용자 ID 복사"), "approval screen")
	api.replies.append({"error": "nickname_required"})
	await menu.login()
	_check(_button_shown("닉네임 등록"), "nickname prompt")
	var saved := LocalPlayerStore.fresh_data()
	saved.merge({"nickname": "테스트", "characters": ["ja-hyun", "nabi"], "accessories": ["pebble-yoyo"], "selected_character": "ja-hyun", "first_granted": true}, true)
	api.replies.append({"error": "unauthorized"})
	api.replies.append({"profile": saved.duplicate(true), "revision": 1})
	await menu.login(false, "테스트")
	_check(_button_shown("방 만들기") and plugin.refreshed == 1 and plugin.created == 1, "refresh or lobby")
	_check(api.sent[-1].payload == {"nickname": "테스트"}, "registration body")
	var invalid := await api.room("join", "FA6|http://192.168.1.1")
	_check(invalid.get("error") == "invalid_room_code", "LAN accepted as cloud room")
	menu._choose("nabi", "pebble-yoyo")
	saved.selected_character = "nabi"
	saved.selected_accessory = "pebble-yoyo"
	api.replies.append({"error": "connection_failed"})
	api.replies.append({"profile": saved.duplicate(true), "revision": 2})
	await menu._submit("save")
	_check(api.revision == 2 and api.sent[-1] == api.sent[-2] and api.sent[-1].payload.expected_revision == 1, "idempotent save")
	var peer := FakeMatch.new()
	app.add_child(peer)
	app.lan_client = peer
	var room := {"websocket_url": "wss://game.invalid", "room_code": "ABCDEFGH", "match_ticket": "admission"}
	api.replies.append(room)
	await menu._submit("create")
	_check(peer.started and app.screen == "lan_connecting", "ticket or selection mismatch")
	app._on_lan_room_created("ABCDEFGH")
	_check(app.screen == "lan_waiting" and _button_shown("초대 코드 복사"), "room code view")
	api.replies.append({"websocket_url": "wss://game.invalid", "room_code": "ABCDEFGH", "match_ticket": "fresh"})
	_check(await peer.access_token_provider.call() == "fresh" and api.sent[-1].route == "rooms/resume", "resume token")
	api.replies.append({"status": "closed"})
	app._leave_lan_to_menu()
	_check(api.sent[-1].route == "rooms/cancel" and peer.access_token_provider == app._refresh_demo_lan_token, "cleanup and restore LAN")
	plugin.user = "different-user"
	_check(await api.session() == "authentication_failed" and plugin.created == 1, "identity switch")
	_check(app.store.data == original and not FileAccess.file_exists(app.save_path), "changed device profile")
	app.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.25).timeout
	if failures.is_empty(): print("CLOUD_MOBILE: PASS")
	else: push_error("CLOUD_MOBILE: " + str(failures))
	get_tree().quit(0 if failures.is_empty() else 1)
