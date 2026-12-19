class_name KitCaster
extends Node
## D38: the kit's cast engine and cycle scheduler, a component any
## Combatant can own (the kit-lab owner is the foundation's). The owner
## calls tick() from its own physics tick, after its hitstop check, so
## cast timers, cooldowns and the scheduler gap all freeze under
## hitstop like every combat timer (INV-59).
##
## A cast: the telegraph appears at cast start, its fill is the cast's
## elapsed fraction, and on the first tick the fill reaches 1 the move
## resolves by the snapshot rule and the telegraph hides (INV-59,
## INV-60). Unparryable catches resolve through Combatant.take_kit_hit
## (the guard is never consulted, INV-61); parryable catches through
## Combatant.take_strike as a strike of the record's tier (INV-62).
##
## The scheduler (INV-64): with auto_cycle on, casts start only in
## kit-list cyclic order - the scan takes the first eligible move after
## the last started move's position, wrapping - only with no cast
## active, the move's cooldown ready (cooldowns run from cast start,
## the D33 idiom), the target inside the record's range band, and at
## least Cfg.KIT_CYCLE_GAP since the previous cast's resolution.
## start_cast() is the forced starter, the encounter's and the suite's
## override on the dummy's forced-starter idiom: it bypasses the cycle,
## the gap and the band, but never the cooldown, an active cast, a dead
## owner or target, or an unsupported record, and it advances the
## cycle position to the move it fired.
##
## The foundation's supported primitives: anchors caster and
## caster_facing, the static motion, the snapshot resolve, and the
## unparryable / parryable classes. Records using anything else (the
## other anchors, repeat or lingering motions, contact or presence
## resolves, the hybrid class) are schema-legal but refused here with
## the reason logged: the seam is built, those primitives are the
## later moves' work.

signal cast_started(spec: MoveSpec)
signal cast_resolved(spec: MoveSpec, target: Combatant, outcome: String)

const SUPPORTED_ANCHORS := ["caster", "caster_facing"]
const SUPPORTED_PARRY := ["unparryable", "parryable"]

var move_owner: Combatant = null
var kit_ids: Array[String] = []
var telegraph: GroundTelegraph = null
## Encounters and the suite may hold the scheduler still and drive
## casts through start_cast() alone.
var auto_cycle := true

var _cooldowns: Dictionary = {}  # move id -> seconds left
var _cycle_pos := -1             # kit index of the last started cast
var _gap_left := 0.0             # scheduler gap since the last resolution
var active_spec: MoveSpec = null
var _cast_elapsed := 0.0
var _cast_facing := 0.0
var _target: Combatant = null


func setup(p_owner: Combatant, p_kit_ids: Array) -> void:
	move_owner = p_owner
	kit_ids.clear()
	for id in p_kit_ids:
		kit_ids.append(String(id))
	telegraph = GroundTelegraph.new()
	telegraph.name = "GroundTelegraph"
	move_owner.add_child(telegraph)
	move_owner.move_child(telegraph, 0)  # beneath the owner's body, like the dummy's telegraphs


func is_casting() -> bool:
	return active_spec != null


func cast_progress() -> float:
	if active_spec == null:
		return 0.0
	return clampf(_cast_elapsed / active_spec.cast_time, 0.0, 1.0)


func cast_time_left() -> float:
	if active_spec == null:
		return 0.0
	return maxf(active_spec.cast_time - _cast_elapsed, 0.0)


func cooldown_left(id: String) -> float:
	return float(_cooldowns.get(id, 0.0))


func gap_left() -> float:
	return _gap_left


static func _supported(spec: MoveSpec) -> bool:
	return SUPPORTED_ANCHORS.has(spec.anchor) and spec.motion == "static" \
		and spec.resolve_mode == "snapshot" and SUPPORTED_PARRY.has(spec.parry_class)


## The forced starter (see the header): fires a cast now, or returns
## false without firing.
func start_cast(id: String, target: Combatant) -> bool:
	if move_owner == null or move_owner.dead or active_spec != null:
		return false
	var spec := MoveKit.get_spec(id)
	if spec == null or cooldown_left(id) > 0.0:
		return false
	if not _supported(spec):
		push_error("KitCaster: %s uses a primitive the foundation does not implement (anchor %s, motion %s, resolve %s, parry %s)" % [
			spec.id, spec.anchor, spec.motion, spec.resolve_mode, spec.parry_class])
		return false
	if target == null or target.dead:
		return false
	var idx := kit_ids.find(id)
	if idx >= 0:
		_cycle_pos = idx
	_begin(spec, target)
	return true


func cancel_cast() -> void:
	if active_spec == null:
		return
	active_spec = null
	_target = null
	telegraph.hide_shape()


func tick(delta: float, target: Combatant) -> void:
	for id in _cooldowns.keys():
		_cooldowns[id] = maxf(0.0, float(_cooldowns[id]) - delta)
	if _gap_left > 0.0:
		_gap_left = maxf(0.0, _gap_left - delta)
	if move_owner == null or move_owner.dead:
		cancel_cast()  # INV-65: a cast dies with its owner
		return
	if active_spec != null:
		if _target == null or _target.dead:
			cancel_cast()
			return
		_cast_elapsed += delta
		var f := cast_progress()
		telegraph.set_fill(f)
		if f >= 1.0:
			_resolve()
		return
	if not auto_cycle or target == null or target.dead or _gap_left > 0.0:
		return
	var n := kit_ids.size()
	for step_i in range(1, n + 1):
		var idx := (_cycle_pos + step_i) % n
		var id := kit_ids[idx]
		if cooldown_left(id) > 0.0:
			continue
		var spec := MoveKit.get_spec(id)
		if spec == null or not _supported(spec):
			continue
		var dist := move_owner.distance_to(target)
		if dist < spec.min_range or dist > spec.max_range:
			continue
		_cycle_pos = idx
		_begin(spec, target)
		return


func _begin(spec: MoveSpec, target: Combatant) -> void:
	active_spec = spec
	_target = target
	_cast_elapsed = 0.0
	_cast_facing = move_owner.facing_angle  # a cone's facing locks at cast start
	_cooldowns[spec.id] = spec.cooldown  # cooldowns run from cast start (D33 idiom)
	telegraph.show_shape(spec, _cast_facing)
	cast_started.emit(spec)


func _resolve() -> void:
	var spec := active_spec
	var target := _target
	active_spec = null
	_target = null
	telegraph.hide_shape()
	_gap_left = Cfg.KIT_CYCLE_GAP
	var outcome := ""
	if target != null and not target.dead:
		if spec.contains(target.plane, move_owner.plane, _cast_facing):
			if spec.parry_class == "unparryable":
				outcome = target.take_kit_hit(spec.hp_damage, spec.posture_on_caught, move_owner, spec.is_heavy())
			else:
				outcome = target.take_strike(spec.hp_damage, spec.posture_on_caught, move_owner, spec.is_heavy(), "slash")
	cast_resolved.emit(spec, target, outcome)
