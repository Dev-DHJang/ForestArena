extends RefCounted
## Centres and tips are in world space. The actor can lean on impact without
## moving the outer edge. Local and remote views use the same geometry source.
const F := FighterController.State
const COLORS := {
	&"ja-hyun": Color("52caff"), &"nabi": Color("be83ff"),
	&"myo-ryung": Color("ff924b"), &"yu-ran": Color("59efbc"),
}

static func sample(fighter: FighterController) -> Dictionary:
	var attack := fighter.active_attack
	if attack == null or fighter.state != F.ATTACK_ACTIVE: return {}
	var id := fighter.runtime_profile.character_id
	if not COLORS.has(id): return {}
	var boxes: Array = fighter.get_debug_geometry().get("hitboxes",[])
	if boxes.is_empty(): return {}
	var bounds := Rect2()
	for box: Dictionary in boxes:
		if box.has("disc"): continue
		var rect := Rect2(box.x,box.y,box.w,box.h)
		bounds = bounds.merge(rect) if bounds.has_area() else rect
	if not bounds.has_area(): return {}
	var side := fighter.locked_facing
	var tip := Vector2(bounds.end.x if side > 0 else bounds.position.x,bounds.get_center().y)
	return {"bounds":bounds,"tip":tip,"side":side,"id":id,"sweep":attack.uses_overhead_sweep}

static func windup(canvas: Node2D, fighter: FighterController, clock: float) -> void:
	var tint: Color = COLORS.get(fighter.runtime_profile.character_id,Color.TRANSPARENT)
	if clock < 0.4 or tint.a == 0: return
	var side := fighter.locked_facing
	var anchor := canvas.to_local(fighter.global_position+Vector2(side*23,-37))
	var angle := 0.0 if side == 1 else PI
	var weight := smoothstep(0.4,1.0,clock)
	canvas.draw_arc(anchor,16-7*weight,angle-0.92,angle+0.92,12,Color(tint,0.76*weight),2.4,true)

static func draw(canvas: Node2D, info: Dictionary, attack: AttackData, tick: int, alpha: float) -> void:
	if info.is_empty() or alpha < 0.05: return
	var color: Color = COLORS[info.id]
	var box: Rect2 = info.bounds
	var edge: Vector2 = info.tip
	var side: int = info.side
	var light := attack.action_id == &"attack_light" and not attack.is_finisher
	var width := 4.0 if light else 6.5
	var span := maxi(attack.rehit_interval_ticks if attack.max_hits_per_target>1 else attack.active_ticks,2)
	var t := float(tick%span) / (span-1)
	var beat := floori(float(tick)/span)
	var up := attack.is_launcher or attack.hit_reaction == AttackData.HitReaction.LAUNCH
	var reverse := (attack.attack_id.ends_with("02") or beat%2 == 1) != up
	var slope := -1.0 if reverse else 1.0
	var air := attack.activation_context == AttackData.ActivationContext.AIR
	var rays := 3 if info.id == &"nabi" else (2 if info.id == &"yu-ran" else 1)
	if info.sweep:
		# The cloth itself already follows the authored fan. Accentuate only
		# its outer turns on a live pulse, never a rectangle around the fan.
		for sign_x: int in [-1,1]:
			var p := Vector2(box.get_center().x+sign_x*box.size.x*0.5,box.end.y)
			_stroke(canvas,p+Vector2(-sign_x*16,-30),p+Vector2(0,-21),p,color,width,alpha)
		return
	for i: int in rays:
		var height := box.size.y
		var base := edge - Vector2(side*minf(box.size.x*0.91,108.0),0)
		if air:
			base.x = edge.x - side*(box.size.x*0.5+attack.hitbox_offset.x-26)
			base.y = box.get_center().y - attack.hitbox_offset.y - 34
		var offset := (i-(rays-1)*0.5)*minf(height*0.16,10.0)
		var low := Vector2(0,height*(0.35 if light else 0.44)*slope)
		var a := base - low*0.8
		var b := edge - low
		var c := edge + low*(t*0.5+0.15)
		match info.id:
			&"ja-hyun":
				# Forward ribbon, or the downstroke of an airborne scarf.
				if attack.hit_reaction == AttackData.HitReaction.SLAM:
					a = Vector2(box.get_center().x,box.position.y)
					b = Vector2(edge.x,box.position.y+height*0.25)
					c = Vector2(edge.x,box.end.y)
				elif air:
					a = base
					b = base.lerp(edge,0.6) + Vector2(0,-18)
				else:
					a.y += low.y*0.7
					b.y += low.y*0.55
			&"nabi":
				if air: a = base
				a.y += offset
				b.y += offset
				c.y = clampf(c.y+offset,box.position.y,box.end.y)
				a.x += side*i*3
			&"myo-ryung":
				# A separate curved kick on each authored re-hit interval.
				a = base + low*0.70
				b += low*2.5
				c.y = edge.y-low.y*(0.6+0.4*t)
			&"yu-ran":
				a.y += low.y*1.65
				b.y -= low.y*0.9
				c.y = edge.y+low.y*(t*1.5-0.52)
				if i == 1:
					b.y += low.y*0.85
					c.x -= side*box.size.x*0.13
		var thickness := width/sqrt(float(rays))
		if info.id == &"yu-ran": thickness *= 1.55
		_stroke(canvas,a,b,c,color,thickness,alpha)

static func _stroke(canvas: Node2D, start: Vector2, control: Vector2, end: Vector2, tint: Color, width: float, opacity: float) -> void:
	var points := PackedVector2Array()
	for k: int in 13:
		var u := k/12.0
		points.append(canvas.to_local(start.lerp(control,u).lerp(control.lerp(end,u),u)))
	canvas.draw_polyline(points,Color(tint,opacity*0.24),width*2.0,true)
	canvas.draw_polyline(points,Color(tint,opacity*0.87),width,true)
	canvas.draw_polyline(points,Color("fffbea",opacity*0.92),width*0.36,true)
