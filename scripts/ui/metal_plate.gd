extends StyleBox
## Resolution-independent, bevelled button. All positions are in UI canvas units.
## Draw only on control redraw, never on a per-frame timer.

const JADE := ["63aca0", "367e76", "20655e", "195650", "154e4a", "34766a"]
const PEARL := ["fffbea", "fbf5dc", "f2ebce", "e8dfc0", "d7cfb2", "efe4c3"]
const GOLD := ["fff5be", "ffe898", "ffd161", "ffbf4c", "ef9f32", "ffd472"]
const COPPER := ["d2896a", "a35345", "8d4038", "712c29", "7c3630", "b66550"]
const DIM := ["586b6d", "47555f", "404e56", "39474e", "39474e", "526069"]
const STOPS := [0.0, 0.1, 0.4, 0.53, 0.89, 1.0]

var family: String
var state: String
var selected: bool
var finish: GradientTexture2D

func _init(role := "secondary", interaction := "normal", active := false) -> void:
	family = role
	state = interaction
	selected = active
	var margin := 7 if role in ["tool", "utility"] else 12
	content_margin_left = 20 if role in ["nav", "battle", "primary"] else margin
	content_margin_right = margin
	content_margin_top = 43 if role == "utility" else 5
	content_margin_bottom = 3 if role == "utility" else 5
	if state == "focus" or (role in ["utility", "nav"] and state == "normal" and not selected): return
	var palette := JADE
	match family:
		"primary": palette = GOLD
		"battle", "switch": palette = PEARL
		"danger": palette = COPPER
	if selected: palette = GOLD
	if state == "disabled": palette = DIM
	var shades := PackedColorArray()
	for hex: String in palette:
		var color := Color(hex)
		if state == "pressed": color = color.darkened(0.10)
		elif state == "hover": color = color.lightened(0.075)
		shades.append(color)
	finish = GradientTexture2D.new()
	finish.width = 1
	finish.height = 128
	finish.fill_to = Vector2.DOWN
	finish.gradient = Gradient.new()
	finish.gradient.offsets = PackedFloat32Array(STOPS)
	finish.gradient.colors = shades

func _outline(r: Rect2, cut: float) -> PackedVector2Array:
	var a := r.position
	var b := r.end
	var d := minf(cut, minf(r.size.x, r.size.y) * 0.45)
	if family in ["secondary", "tool", "utility", "danger", "switch", "nav", "compact"]:
		var p := PackedVector2Array()
		for i in 4:
			var center := Vector2(b.x - d if i in [0, 1] else a.x + d, a.y + d if i in [0, 3] else b.y - d)
			for j in 5:
				p.append(center + Vector2.from_angle((i - 1 + j / 4.0) * PI / 2) * d)
		return p
	var top := 2.0 if family == "tab" else d
	return PackedVector2Array([Vector2(a.x + top,a.y), Vector2(b.x - top,a.y), Vector2(b.x,a.y + top),
		Vector2(b.x,b.y - d), Vector2(b.x - d,b.y), Vector2(a.x + d,b.y), Vector2(a.x,b.y - d), Vector2(a.x,a.y + top)])

func _bevel(canvas: RID, r: Rect2, cut: float, top: Color, bottom: Color) -> void:
	var points := _outline(r, cut)
	var colors := PackedColorArray()
	for point in points:
		colors.append(top.lerp(bottom, (point.y - r.position.y) / r.size.y))
	RenderingServer.canvas_item_add_polygon(canvas, points, colors)

func _draw(canvas: RID, rect: Rect2) -> void:
	if minf(rect.size.x, rect.size.y) < 16: return
	var cut := 12.0
	match family:
		"primary", "battle": cut = minf(18.0, rect.size.y * 0.21)
		"tool", "utility": cut = 13.0
		"tab": cut = 5.0
	var pressed := state == "pressed"
	var gold := (family == "primary" or selected) and state != "disabled"
	var thick := family in ["primary", "battle"]
	var active := state != "disabled" and (selected or state == "hover")
	var lit := Color("fff1ad") if gold or active else Color("e5c787")
	var dark := Color("985b1a") if gold else Color("785735")
	if state == "disabled": lit = Color("829098")
	if state == "focus":
		var points := _outline(rect.grow(-1.5), cut)
		points.append(points[0])
		RenderingServer.canvas_item_add_polyline(canvas, points, [Color("fff6ac")], 3.0, true)
		return
	if finish == null: return
	var r := rect.grow(-1)
	if family == "compact": r = r.grow_individual(-1, -8, -1, -8)
	var depth := 3.0 if thick else 2.0
	if pressed: r.position.y += depth
	r.size.y -= depth
	_bevel(canvas, r.grow(1.0), cut + 1, Color("112829"), Color("0b1c1f"))
	var base := r
	base.position.y += depth if not pressed else 0.0
	_bevel(canvas, base, cut, dark, dark.darkened(0.34))
	_bevel(canvas, r, cut, lit.lightened(0.3), lit.darkened(0.35 if not active else 0.05))
	var bevel := 2.5 if thick or active else 1.5
	_bevel(canvas, r.grow(-bevel), cut - 1, dark.darkened(0.48), dark.lightened(0.16))
	var face := r.grow(-bevel - 1.5)
	var points := _outline(face, maxf(2, cut - 2.5))
	var uvs := PackedVector2Array()
	for point in points:
		uvs.append((point - face.position) / face.size)
	RenderingServer.canvas_item_add_polygon(canvas, points, [Color.WHITE], uvs, finish.get_rid())
	var left := face.position.x + cut
	var right := face.end.x - cut
	var width := right - left
	var y := face.position.y + 1
	if width <= 0: return
	# One polished highlight on the upper rim. Keep the label area clear.
	RenderingServer.canvas_item_add_line(canvas, Vector2(left,y), Vector2(right,y), Color(lit,0.65), 1.4)
	if selected:
		var line := Rect2(face.get_center().x - width * 0.29, face.end.y - 5, width * 0.58, 2.5)
		RenderingServer.canvas_item_add_rect(canvas, line, Color("894818"))
