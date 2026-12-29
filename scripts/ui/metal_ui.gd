extends RefCounted
## Shared native Button, CheckButton and OptionButton skin. No extra input nodes.
const PLATE := preload("res://scripts/ui/metal_plate.gd")
const MAIN_LOGO := "fa.branding.logo.forest.arena"
const STATES := ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]
const HEADING := "fa.font.woodland.jua"
const BODY := "fa.font.woodland.gowun"
const SYMBOLS := "fa.font.menu.v07.noto_sans_kr"
const SHEET := "fa.ui.woodland.icons"
const ICONS := ["shop", "armor", "gem", "quest", "cup", "people", "bell", "mail",
	"gear", "book", "duel", "crown", "network", "shield", "profile", "cpu"]
const GLYPHS := {
	"down": "M5 9L12 16L19 9",
	"back": "M11 4L3 12L11 20 M3 12H22",
}
static var _plates := {}
static var _icons := {}

static func plate(role: String, state := "normal", selected := false) -> StyleBox:
	var key := role + "/" + state + str(selected)
	if not _plates.has(key):
		_plates[key] = PLATE.new(role, "pressed" if state == "hover_pressed" else state, selected)
	return _plates[key]

static var _fonts := {}

static func font(id: String) -> Font:
	if not _fonts.has(id):
		var face := FontVariation.new()
		face.base_font = load(ForestArenaResources.resource_path(id)) as Font
		# Keep less common Hangul, player names, symbols and check marks available.
		face.fallbacks = [load(ForestArenaResources.resource_path(SYMBOLS)) as Font]
		if id == BODY: face.variation_embolden = 0.38
		_fonts[id] = face
	return _fonts[id]

static func _colors(role: String) -> Dictionary:
	var ink := Color("fff0c8")
	if role == "primary": ink = Color("502806")
	if role in ["battle", "switch"]: ink = Color("153d3a")
	if role == "nav": ink = Color("ffe1a0")
	return {"font_color": ink, "font_hover_color": ink, "font_pressed_color": ink, "font_hover_pressed_color": ink,
		"font_focus_color": ink, "font_disabled_color": Color("c2cdcb")}

static func apply(button: Button, role := "secondary", selected := false) -> void:
	for state: String in STATES:
		button.add_theme_stylebox_override(state, plate(role, state, selected))
	var colors := _colors("primary" if selected else role)
	for key: String in colors:
		button.add_theme_color_override(key, colors[key])
	button.add_theme_font_override("font", font(HEADING))
	button.add_theme_color_override("font_outline_color", Color("0e282a"))
	button.add_theme_constant_override("outline_size", 0 if selected or role in ["primary", "battle", "switch"] else 2)

static func install(theme: Theme) -> void:
	theme.default_font = font(BODY)
	for kind: String in ["Button", "OptionButton", "CheckButton"]:
		var role := "secondary" if kind == "Button" else "switch"
		theme.set_font("font", kind, font(HEADING))
		for state: String in STATES:
			theme.set_stylebox(state, kind, plate(role, state))
		var colors := _colors(role)
		for key: String in colors:
			theme.set_color(key, kind, colors[key])
		theme.set_color("font_outline_color", kind, Color("0e282a"))
		theme.set_constant("outline_size", kind, 0 if role == "switch" else 2)
	theme.set_icon("arrow", "OptionButton", glyph("down", 24))
	for key: String in ["checked", "unchecked", "checked_disabled", "unchecked_disabled"]:
		theme.set_icon(key, "CheckButton", _switch(key))

static func _vector(key: String, svg: String) -> Texture2D:
	if not _icons.has(key):
		var img := Image.new()
		if img.load_svg_from_string(svg) != OK: return null
		_icons[key] = ImageTexture.create_from_image(img)
	return _icons[key]

static func _switch(key: String) -> Texture2D:
	var on := key.begins_with("checked")
	var fill := "#1da590" if on else "#1a3244"
	if key.ends_with("_disabled"): fill = "#48555c"
	return _vector(key, '<svg xmlns="http://www.w3.org/2000/svg" width="58" height="30"><rect x="1" y="1" width="56" height="28" rx="14" stroke="#c2e3ec" stroke-width="2" fill="%s"/><circle cx="%d" cy="15" r="10" fill="#fdf6dc" stroke="#8ea7aa" stroke-width="2"/></svg>' % [fill, 43 if on else 15])

static func glyph(id: String, size: int) -> Texture2D:
	return _vector(id + str(size), '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 24 24"><g stroke-linecap="round" stroke-linejoin="round" fill="none"><path transform="translate(0,1)" stroke="#162e42" stroke-width="2.6" d="%s"/><path stroke="%s" stroke-width="1.8" d="%s"/></g></svg>' % [size, size, GLYPHS[id], "#295658" if id == "down" else "#ffe6ae", GLYPHS[id]])

static func illustration(id: String) -> Texture2D:
	if not _icons.has(id):
		var index := ICONS.find(id)
		assert(index >= 0, "Unknown menu illustration " + id)
		var art := AtlasTexture.new()
		art.atlas = ForestArenaResources.load_texture(SHEET)
		# The painted sheet has uneven gutters. Sample the centers, excluding adjacent tiles.
		var x := [21, 324, 626, 937]
		var y := [22, 326, 626, 930]
		art.region = Rect2(x[index % 4], y[index >> 2], 300, 300)
		art.filter_clip = true
		_icons[id] = art
	return _icons[id]

static func icon(button: Button, id: String, size := 44, above := false) -> void:
	button.icon = illustration(id)
	button.expand_icon = true
	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	button.add_theme_constant_override("icon_max_width", size)
	button.add_theme_constant_override("h_separation", 10)
	if above:
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP

static func compact_logo() -> TextureRect:
	var logo := TextureRect.new()
	logo.name = "CompactLogo"
	var atlas := AtlasTexture.new()
	atlas.atlas = ForestArenaResources.load_texture(MAIN_LOGO + ".small")
	# Crop transparent margins only. Keep the original image intact.
	atlas.region = Rect2(20, 178, 2136, 380)
	logo.texture = atlas
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return logo

static func progress(bar: ProgressBar) -> void:
	var rail := StyleBoxFlat.new()
	rail.bg_color = Color("102b3b")
	rail.border_color = Color("edd096")
	rail.set_border_width_all(2)
	rail.set_corner_radius_all(9)
	rail.shadow_color = Color("06171dbf")
	rail.shadow_size = 4
	bar.add_theme_stylebox_override("background", rail)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("67f3d8")
	fill.border_color = Color("cefcec")
	fill.border_width_top = 2
	fill.set_corner_radius_all(6)
	fill.set_expand_margin_all(-3)
	bar.add_theme_stylebox_override("fill", fill)

static var _touch_materials := {}

static func touch_material(gold := false, pressed := false, disabled := false, caption := true) -> ShaderMaterial:
	var key := int(gold) + 2 * int(pressed) + 4 * int(disabled) + 8 * int(caption)
	if not _touch_materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = preload("res://scripts/ui/touch_metal.gdshader")
		material.set_shader_parameter("gold", gold)
		material.set_shader_parameter("caption", caption)
		material.set_shader_parameter("pressed", pressed)
		material.set_shader_parameter("disabled", disabled)
		_touch_materials[key] = material
	return _touch_materials[key]
