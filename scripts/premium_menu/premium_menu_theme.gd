class_name PremiumMenuTheme
extends RefCounted

const METAL = preload("res://scripts/ui/metal_ui.gd")

const BG := Color("132f32")
const PANEL := Color("214245")
const TEXT := Color("ffedc6")
const MUTED := Color("c0e4d9")
const GOLD := Color("ffd477")
const MINT := Color("92e8ca")
const LINE := Color("829484")
const DANGER := Color("ffb597")

# Menu portraits can change independently of the registered fighter references.
static func character_art_id(id: String) -> String:
	match id:
		"nabi": return "fa.ui.character.nabi.butterfly"
		"ja-hyun": return "fa.ui.character.ja-hyun.pose"
		"myo-ryung": return "fa.ui.character.myo-ryung.skip"
		"yu-ran": return "fa.ui.character.yu-ran.folded"
		_: return "fa.ui.menu.v07.character." + id

static func surface(selected := false, filled := false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = GOLD if filled else Color(PANEL, 0.94)
	box.border_color = GOLD if selected else LINE
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	return box

static func make(text_scale := 1.0) -> Theme:
	var result := Theme.new()
	result.default_font_size = roundi(20 * text_scale)
	for type: String in ["Label", "Button", "CheckButton", "OptionButton", "LineEdit", "RichTextLabel"]:
		result.set_color("font_color", type, TEXT)
	METAL.install(result)
	result.set_constant("outline_size", "Label", 3)
	result.set_color("font_outline_color", "Label", Color("091f21bf"))
	result.set_stylebox("panel", "PanelContainer", surface())
	result.set_stylebox("normal", "LineEdit", surface())
	result.set_stylebox("focus", "LineEdit", surface(true))
	result.set_color("caret_color", "LineEdit", GOLD)
	result.set_constant("separation", "VBoxContainer", 12)
	result.set_constant("separation", "HBoxContainer", 12)
	result.set_constant("h_separation", "GridContainer", 12)
	result.set_constant("v_separation", "GridContainer", 12)
	return result
