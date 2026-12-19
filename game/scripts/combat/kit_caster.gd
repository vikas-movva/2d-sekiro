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
## D44 completes the primitive set the foundation refused:
## - Anchors (INV-78): target_at_cast_start locks the target's plane at
##   cast start; target_tracked re-anchors at every eruption of a
##   repeat; fixed_point seats the cast at the encounter's point, given
##   through start_cast's point argument - the scheduler never fires a
##   fixed_point move on its own. The telegraph seats at the same
##   anchor the resolver tests.
## - The charge (INV-73): a contact cast's fill completing starts the
##   travel, not a resolution: the caster runs its locked line at
##   Cfg.KIT_CHARGE_SPEED and the first tick the target stands inside
##   the swept rectangle (the record's width, reaching
##   Cfg.KIT_CHARGE_REACH past the travelled front, the D42 rectangle
##   precedent) the catch resolves through take_strike. Any resolution
##   ends the charge - a deflect stops the caster dead where it stands -
##   and a target in dash i-frames is passed through untested, so the
##   charge can still catch them if their i-frames end inside the
##   rectangle. Travel ends at the record's length or the arena wall.
## - Repeats (INV-74): a repeat move is a sequence of snapshot
##   eruptions. The first casts at the record's cast_time (the
##   full-price opening the design asks for), each later eruption
##   re-anchors per the anchor rule and casts at repeat_interval, and
##   cast_resolved fires per eruption; the cooldown runs from the
##   sequence's start and the scheduler gap from its final eruption.
## - Lingering (INV-75): a lingering move's resolved shape leaves a
##   puddle at its origin for Cfg.KIT_PUDDLE_SECONDS. Stepping into a
##   puddle catches once per entry at the move's prices; standing in it
##   from its formation does not re-catch. Puddles die with their owner.
## - The hybrid class (INV-76): the catch resolves through take_strike,
##   and on a hit or a block the record's knockback_tiles replaces the
##   strike's standard shove wholesale (the velocity is reset, then the
##   record's shove is applied from the caster). A deflect negates the
##   damage and the shove together, as the design rules.
## - Presence (INV-77): a pillar's fill DRAINS (the drawn disc is the
##   full shape times the fraction of the drain remaining). At the
##   drain's end a target inside the radius has held the pillar and it
##   discharges harmlessly; a target outside restores the record's
##   posture_restore to the caster - flat, unscaled (a recovery is not
##   a posture charge), clamped at zero, set directly so the decay
##   pause is untouched.

signal cast_started(spec: MoveSpec)
signal cast_resolved(spec: MoveSpec, target: Combatant, outcome: String)

const SUPPORTED_ANCHORS := ["caster", "caster_facing", "target_at_cast_start", "target_tracked", "fixed_point"]
const SUPPORTED_PARRY := ["unparryable", "parryable", "hybrid"]

var move_owner: Combatant = null
var kit_ids: Array[String] = []
var telegraph: GroundTelegraph = null
## Encounters and the suite may hold the scheduler still and drive
## casts through start_cast() alone.
var auto_cycle := true
## The scheduler gap this caster observes after a cast resolves
## (D55): a per-caster field defaulting to the global
## Cfg.KIT_CYCLE_GAP, so every owner behaves bit-identically unless
## its setup opts in (Mahish's does, at 3.0). _finish_cast is the
## only writer of the gap clock and reads this field.
var gap_seconds := Cfg.KIT_CYCLE_GAP

var _cooldowns: Dictionary = {}  # move id -> seconds left
var _cycle_pos := -1             # kit index of the last started cast
var _gap_left := 0.0             # scheduler gap since the last resolution
var active_spec: MoveSpec = null
var _cast_elapsed := 0.0
var _cast_facing := 0.0
var _target: Combatant = null
var _anchor_plane := Vector2.ZERO  # the live cast's anchor, for anchors that do not ride the owner
var _anchor_follows := true        # caster / caster_facing: the shape rides the owner
var _stage_cast := 0.0             # the current stage's cast time (a repeat's per-eruption time)
var _repeat_left := 0              # eruptions remaining after the current one
var _charging := false
var _charge_dir := Vector2.ZERO
var _charge_start := Vector2.ZERO
var _charge_traveled := 0.0
var _puddles: Array = []          # {spec, origin, facing, left, tg, inside}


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


func is_charging() -> bool:
	return _charging


func cast_progress() -> float:
	if active_spec == null or _stage_cast <= 0.0:
		return 0.0
	return clampf(_cast_elapsed / _stage_cast, 0.0, 1.0)


func cast_time_left() -> float:
	if active_spec == null:
		return 0.0
	return maxf(_stage_cast - _cast_elapsed, 0.0)


func cooldown_left(id: String) -> float:
	return float(_cooldowns.get(id, 0.0))


func gap_left() -> float:
	return _gap_left


func puddle_count() -> int:
	return _puddles.size()


static func _supported(spec: MoveSpec) -> bool:
	if not SUPPORTED_ANCHORS.has(spec.anchor) or not SUPPORTED_PARRY.has(spec.parry_class):
		return false
	match spec.resolve_mode:
		"snapshot":
			return ["static", "repeat", "lingering"].has(spec.motion)
		"contact":
			return spec.motion == "caster_charges"
		"presence":
			return spec.motion == "static"
	return false


## The scheduler's gate: a fixed_point move is placed by the encounter,
## never fired on the cycle (INV-77).
static func _schedulable(spec: MoveSpec) -> bool:
	return _supported(spec) and spec.anchor != "fixed_point"


## The forced starter (see the header): fires a cast now, or returns
## false without firing. `point` seats a fixed_point record and is
## required for one; it is ignored by every other anchor.
func start_cast(id: String, target: Combatant, point: Variant = null) -> bool:
	if move_owner == null or move_owner.dead or active_spec != null:
		return false
	var spec := MoveKit.get_spec(id)
	if spec == null or cooldown_left(id) > 0.0:
		return false
	if not _supported(spec):
		push_error("KitCaster: %s uses a primitive the caster does not implement (anchor %s, motion %s, resolve %s, parry %s)" % [
			spec.id, spec.anchor, spec.motion, spec.resolve_mode, spec.parry_class])
		return false
	if target == null or target.dead:
		return false
	var seat := Vector2.ZERO
	if spec.anchor == "fixed_point":
		if point == null:
			push_error("KitCaster: %s is anchored to a fixed point; start_cast needs the encounter's point" % spec.id)
			return false
		seat = point as Vector2
	var idx := kit_ids.find(id)
	if idx >= 0:
		_cycle_pos = idx
	_begin(spec, target, seat)
	return true


func cancel_cast() -> void:
	if active_spec == null:
		return
	active_spec = null
	_target = null
	_charging = false
	telegraph.hide_shape()


func tick(delta: float, target: Combatant) -> void:
	for id in _cooldowns.keys():
		_cooldowns[id] = maxf(0.0, float(_cooldowns[id]) - delta)
	if _gap_left > 0.0:
		_gap_left = maxf(0.0, _gap_left - delta)
	if move_owner == null or move_owner.dead:
		cancel_cast()  # INV-65: a cast dies with its owner
		_clear_puddles()  # INV-75: and its puddles with it
		return
	_tick_puddles(delta, target)
	if active_spec != null:
		if _target == null or _target.dead:
			cancel_cast()
			return
		if _charging:
			_tick_charge(delta)
			return
		_cast_elapsed += delta
		var f := clampf(_cast_elapsed / _stage_cast, 0.0, 1.0) if _stage_cast > 0.0 else 1.0
		if active_spec.resolve_mode == "presence":
			telegraph.set_fill(1.0 - f)  # the pillar's fill drains (INV-77)
		else:
			telegraph.set_fill(f)
		if f >= 1.0:
			_complete_stage()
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
		if spec == null or not _schedulable(spec):
			continue
		var dist := move_owner.distance_to(target)
		if dist < spec.min_range or dist > spec.max_range:
			continue
		_cycle_pos = idx
		_begin(spec, target, Vector2.ZERO)
		return


func _begin(spec: MoveSpec, target: Combatant, seat: Vector2) -> void:
	active_spec = spec
	_target = target
	_cast_elapsed = 0.0
	_stage_cast = spec.cast_time
	_repeat_left = maxi(spec.repeat_count - 1, 0) if spec.motion == "repeat" else 0
	_charging = false
	if spec.resolve_mode == "contact":
		# The charge's line locks onto the target's position at cast
		# start (the design's anchor wording), not the caster's facing.
		_cast_facing = move_owner.angle_to(target)
	else:
		_cast_facing = move_owner.facing_angle  # a cone's facing locks at cast start
	match spec.anchor:
		"caster", "caster_facing":
			_anchor_follows = true
		"target_at_cast_start", "target_tracked":
			_anchor_follows = false
			_anchor_plane = target.plane
		"fixed_point":
			_anchor_follows = false
			_anchor_plane = seat
	_cooldowns[spec.id] = spec.cooldown  # cooldowns run from cast start (D33 idiom)
	_seat_telegraph()
	telegraph.show_shape(spec, _cast_facing)
	if spec.resolve_mode == "presence":
		telegraph.set_fill(1.0)  # the drain starts full
	cast_started.emit(spec)


## Where the live cast's shape sits: the owner's plane for the riding
## anchors, the recorded anchor for the placed ones.
func _cast_origin() -> Vector2:
	return move_owner.plane if _anchor_follows else _anchor_plane


## The telegraph seats at the tested anchor (INV-63, extended by
## INV-78): as the owner's child its local seat is the anchor's offset
## from the owner, zero for the riding anchors.
func _seat_telegraph() -> void:
	telegraph.position = Iso.to_screen(_cast_origin() - move_owner.plane)


func _complete_stage() -> void:
	var spec := active_spec
	match spec.resolve_mode:
		"contact":
			# The fill completing starts the travel; the resolution is
			# the contact (or the travel's end) in _tick_charge.
			_charging = true
			_charge_start = move_owner.plane
			_charge_dir = Vector2.from_angle(_cast_facing)
			_charge_traveled = 0.0
			telegraph.hide_shape()
		"presence":
			_resolve_presence()
			_finish_cast()
		_:  # snapshot
			_resolve_catch(spec, _cast_origin(), _target)
			if spec.motion == "repeat" and _repeat_left > 0:
				_repeat_left -= 1
				_next_eruption()
			else:
				_finish_cast()


func _next_eruption() -> void:
	_cast_elapsed = 0.0
	_stage_cast = active_spec.repeat_interval
	if active_spec.anchor == "target_tracked":
		_anchor_plane = _target.plane  # the chase re-anchors (INV-74)
		_seat_telegraph()
	telegraph.show_shape(active_spec, _cast_facing)


## The snapshot catch at `origin`, shared by snapshot casts, repeat
## eruptions and puddle entries: routed by parry class, with the
## hybrid's shove rule applied on a hit or a block. Emits
## cast_resolved and leaves any lingering puddle; returns the outcome.
func _resolve_catch(spec: MoveSpec, origin: Vector2, target: Combatant) -> String:
	var outcome := ""
	if target != null and not target.dead and spec.contains(target.plane, origin, _cast_facing):
		outcome = _apply_catch(spec, target)
	if spec.lingering:
		_spawn_puddle(spec, origin)
	cast_resolved.emit(spec, target, outcome)
	return outcome


## One catch's prices against `target`, by parry class. The hybrid's
## shove replaces the strike's standard shove wholesale: the velocity
## take_strike just dealt is reset, then the record's shove is applied
## from the caster, so a caught or blocking defender travels exactly
## the record's knockback_tiles (INV-76).
func _apply_catch(spec: MoveSpec, target: Combatant) -> String:
	match spec.parry_class:
		"unparryable":
			return target.take_kit_hit(spec.hp_damage, spec.posture_on_caught, move_owner, spec.is_heavy())
		"parryable":
			return target.take_strike(spec.hp_damage, spec.posture_on_caught, move_owner, spec.is_heavy(), "slash")
		"hybrid":
			var outcome := target.take_strike(spec.hp_damage, spec.posture_on_caught, move_owner, spec.is_heavy(), "slash")
			if (outcome == "hit" or outcome == "block") and spec.knockback_tiles > 0.0:
				target.knock_velocity = Vector2.ZERO
				target.apply_knockback(spec.knockback_tiles, move_owner.plane)
			return outcome
	return ""


func _resolve_presence() -> void:
	var spec := active_spec
	var target := _target
	var outcome := "missed"
	if target != null and not target.dead and spec.contains(target.plane, _anchor_plane, _cast_facing):
		outcome = "held"  # stood in the pillar: it discharges harmlessly
	elif spec.posture_restore > 0.0:
		# The caster recovers posture: flat and unscaled, set directly
		# so the recovery does not touch the decay pause (INV-77).
		move_owner.posture = maxf(0.0, move_owner.posture - spec.posture_restore)
		move_owner.posture_changed.emit(move_owner.posture, move_owner.max_posture, move_owner.broken)
	cast_resolved.emit(spec, target, outcome)


func _tick_charge(delta: float) -> void:
	var spec := active_spec
	var target := _target
	var step_len := Cfg.KIT_CHARGE_SPEED * delta
	_charge_traveled += step_len
	var before := move_owner.plane
	var dest := (_charge_start + _charge_dir * _charge_traveled).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	move_owner.plane = dest
	var outcome := ""
	if target != null and not target.dead and not target.invulnerable:
		# The swept rectangle (INV-73): from the charge's start, along
		# the locked line, reaching KIT_CHARGE_REACH past the travelled
		# front, the record's width to either side. A target in dash
		# i-frames is not tested at all - no repeated miss resolutions -
		# and the rectangle can still catch them when the i-frames end.
		var rel := target.plane - _charge_start
		var along := rel.dot(_charge_dir)
		var across := rel.dot(Vector2(_charge_dir.y, -_charge_dir.x))
		if along >= 0.0 and along <= _charge_traveled + Cfg.KIT_CHARGE_REACH and absf(across) <= spec.width * 0.5:
			outcome = target.take_strike(spec.hp_damage, spec.posture_on_caught, move_owner, spec.is_heavy(), "slash")
			if outcome == "miss":
				outcome = ""  # a dash answer the pre-check could not see: the charge runs on
	if outcome != "":
		cast_resolved.emit(spec, target, outcome)
		_finish_cast()
	elif _charge_traveled >= spec.length or dest.distance_to(before) < step_len * 0.5:
		cast_resolved.emit(spec, target, "")
		_finish_cast()


func _finish_cast() -> void:
	_gap_left = gap_seconds
	active_spec = null
	_target = null
	_charging = false
	telegraph.hide_shape()


func _spawn_puddle(spec: MoveSpec, origin: Vector2) -> void:
	var tg := GroundTelegraph.new()
	tg.name = "KitPuddle"
	move_owner.add_child(tg)
	tg.position = Iso.to_screen(origin - move_owner.plane)
	tg.show_puddle(spec, _cast_facing)
	var inside := false
	if _target != null and not _target.dead:
		inside = spec.contains(_target.plane, origin, _cast_facing)
	_puddles.append({"spec": spec, "origin": origin, "facing": _cast_facing,
		"left": Cfg.KIT_PUDDLE_SECONDS, "tg": tg, "inside": inside})


func _tick_puddles(delta: float, target: Combatant) -> void:
	if _puddles.is_empty():
		return
	for i in range(_puddles.size() - 1, -1, -1):
		var p: Dictionary = _puddles[i]
		var spec: MoveSpec = p["spec"]
		var origin: Vector2 = p["origin"]
		p["left"] = float(p["left"]) - delta
		var inside_now := false
		if target != null and not target.dead:
			inside_now = spec.contains(target.plane, origin, float(p["facing"]))
		if inside_now and not bool(p["inside"]) and float(p["left"]) > 0.0:
			_apply_catch(spec, target)  # one catch per entry (INV-75)
		p["inside"] = inside_now
		if float(p["left"]) <= 0.0:
			(p["tg"] as Node).queue_free()
			_puddles.remove_at(i)


func _clear_puddles() -> void:
	for p in _puddles:
		(p["tg"] as Node).queue_free()
	_puddles.clear()
