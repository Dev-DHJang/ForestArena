extends FighterController
## Detached effects, counters and healing never generate a local contact box.
var detached_special := false

func attack_hit_windows() -> Array[Dictionary]:
	if detached_special and active_attack != null and active_attack.action_id == &"attack_special":
		return []
	var windows := super.attack_hit_windows()
	for window: Dictionary in windows:
		# Only the final pulse inherits the launch and landing flags.
		if window.index >= 0 and window.attack.hit_reaction == AttackData.HitReaction.LIGHT_STAGGER:
			window.attack.is_launcher = false
			window.attack.landing_knockdown = false
			window.attack.launch_vector = Vector2.RIGHT
	return windows
