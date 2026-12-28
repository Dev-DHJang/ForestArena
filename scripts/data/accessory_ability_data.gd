class_name AccessoryAbilityData
extends Resource

## Data-owned active equipment. Presentation never supplies collision or timing.
@export var ability_id: StringName
@export var texture_id: StringName
@export_range(1, 8) var charges_per_stock := 2
@export_range(1, 100) var attacks_per_charge := 10
@export var startup_ticks := 6
@export var extend_ticks := 18
@export var return_ticks := 18
@export var recovery_ticks := 6
@export var reach_in_body_heights := 0.0
@export var diameter_in_body_heights := 0.0
@export var reach := 180.0
@export var hitbox_size := Vector2(28, 28)
@export var round_hitbox := false
@export var pull_ticks := 0
@export var pull_stop_distance := 64.0
@export var use_cast_hand := false
@export var origin_offset := Vector2(24, -32)
@export var stun_ticks := 30
@export var tags: Array[StringName] = [&"PROJECTILE"]
@export var ground_motion_id: StringName
@export var air_motion_id: StringName


func is_valid_definition() -> bool:
	if round_hitbox and not is_equal_approx(hitbox_size.x, hitbox_size.y): return false
	if pull_ticks < 0 or pull_ticks > stun_ticks or not is_finite(pull_stop_distance) or pull_stop_distance < 0: return false
	if not is_finite(reach_in_body_heights) or reach_in_body_heights < 0 or not is_finite(diameter_in_body_heights) or diameter_in_body_heights < 0: return false
	return not ability_id.is_empty() and not texture_id.is_empty() and charges_per_stock > 0 and attacks_per_charge > 0 and startup_ticks > 0 and extend_ticks > 0 and return_ticks > 0 and recovery_ticks > 0 and is_finite(reach) and reach > 0.0 and hitbox_size.is_finite() and hitbox_size.x > 0.0 and hitbox_size.y > 0.0 and origin_offset.is_finite() and stun_ticks > 0 and not ground_motion_id.is_empty() and not air_motion_id.is_empty() and not tags.is_empty() and tags.all(func(tag: StringName) -> bool: return AttackData.VALID_TAGS.has(tag))


func gauge_capacity() -> int:
	return charges_per_stock * attacks_per_charge


func total_ticks() -> int:
	return startup_ticks + extend_ticks + return_ticks + recovery_ticks
