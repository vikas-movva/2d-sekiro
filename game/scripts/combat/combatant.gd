class_name Combatant
extends Node2D
## Shared combat entity. `plane` is the authoritative position in tile units;
## `position` is only its top-down projection (D9). Subclasses override the virtuals
## at the bottom (guard resolution, posture break reaction, decay rates).

signal hp_changed(hp: float, max_hp: float)
signal posture_changed(posture: float, max_posture: float, broken: bool)
signal posture_broken
## Fired by subclasses when a posture break ends (posture reset to 40%).
@warning_ignore("unused_signal")
signal unbroken
signal died

## kind is one of "deflect", "block", "hit", "miss", plus moveset v1's "mikiri"
## (the defender stomped a thrust) and "sweep" (an unblockable sweep landing).
## Emitted on the defender.
signal strike_resolved(kind: String, attacker, defender)

var plane := Vector2.ZERO
var facing_angle := 0.0
var hp := 0.0
var max_hp := 0.0
var posture := 0.0
var max_posture := 0.0
var posture_pause := 0.0
var broken := false
var dead := false
## Feel pass v7 (D17): the strike kind that killed this combatant ("slash",
## "stab", "sweep", "thrust"), recorded at the death so the death beat can
## name the missed answer. Empty while alive.
var death_kind := ""
var invulnerable := false
## Knockback slide in tiles per s (feel pass v1). Set through apply_knockback()
## and integrated in _physics_process; linear decay stops it exactly where the
## requested displacement has been covered.
var knock_velocity := Vector2.ZERO
## Solid body (D10): circle radius in plane tiles (0 = no body, the default) and
## the share of an overlap this combatant absorbs when BodyCollision separates
## it from another body.
var body_radius := 0.0
var body_share := 0.5


func _ready() -> void:
	add_to_group("combatants")  # D10: BodyCollision separates every living member
	position = Iso.to_screen(plane)
	# Feel pass v1: contact sounds ride the existing signals instead of call sites.
	strike_resolved.connect(_on_strike_sfx)
	strike_resolved.connect(_on_strike_fx)
	posture_broken.connect(_on_posture_broken_sfx)
	posture_broken.connect(_on_posture_broken_fx)
	# Feel pass v2: the posture break shakes the camera (its own tier).
	posture_broken.connect(_on_posture_broken_shake)


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return  # hitstop freezes knockback too: freeze on contact, THEN shove
	_integrate_knockback(delta)
	position = Iso.to_screen(plane)
	posture_pause -= delta
	if posture_pause <= 0.0 and not broken and not is_guarding():
		var decayed := maxf(0.0, posture - _posture_decay_rate() * delta)
		if not is_equal_approx(decayed, posture):
			posture = decayed
			posture_changed.emit(posture, max_posture, broken)


func take_strike(damage: float, posture_damage: float, attacker: Combatant, is_heavy: bool, kind: String = "slash") -> String:
	# posture_damage: the guard cost the defender pays on a "block" (0 = the
	# generic Cfg.BLOCK_POSTURE cost, e.g. enemy strikes). Open hits never fill
	# posture.
	# kind (moveset v1): "slash" | "stab" | "sweep" | "thrust". The sweep is
	# unblockable and undeflectable: whatever _resolve_guard answers, it resolves
	# "none". The thrust (D25): guard never answers it either; the only counter
	# is the dash answer (_resolve_dash), consulted before the i-frame miss
	# because a qualifying dash is inside its i-frames at the resolve.
	var attacker_bearing := angle_to(attacker)
	var outcome := _resolve_dash(attacker, kind)
	if outcome == "":
		if invulnerable:
			strike_resolved.emit("miss", attacker, self)
			return "miss"
		outcome = _resolve_guard(attacker_bearing, attacker, kind)
	if kind == "sweep":
		outcome = "none"
	match outcome:
		"deflect":
			attacker.apply_posture((Cfg.DEFLECT_POSTURE_HEAVY if is_heavy else Cfg.DEFLECT_POSTURE) * attacker.posture_scale())
			# The shove is the one thing that moves a guarding enemy, even mid-swing.
			attacker.apply_knockback(Cfg.DEFLECT_SHOVE, plane)
			Hitstop.trigger(Cfg.HITSTOP_DEFLECT)
			# Feel pass v2: each branch is the ONE place its event resolves, so
			# the camera shake fires its tier exactly once per resolution here.
			# Feel pass v3: the deflect tier kicks along attacker -> defender.
			CameraShake.shake(get_tree(), "deflect", plane - attacker.plane)
			strike_resolved.emit("deflect", attacker, self)
			# D37: the deflect pays the defender a Prana charge, here in the
			# resolution itself so fixtures and free play agree (INV-57).
			_on_defense_reward("deflect")
			# Feel pass v8 (D18): the deflected attacker answers for the
			# overcommit (the _on_mikiri pattern, mirrored). Fired after the
			# emit so signal readers still see the state the swing resolved in.
			attacker._on_deflected()
			return "deflect"
		"mikiri":
			# The stomp: no damage or posture here, the attacker pays instead and
			# commits to its extended recover (_on_mikiri).
			attacker.apply_posture(Cfg.MIKIRI_POSTURE * attacker.posture_scale())
			attacker.apply_knockback(Cfg.MIKIRI_SHOVE, plane)
			attacker._on_mikiri()
			Hitstop.trigger(Cfg.HITSTOP_MIKIRI)
			CameraShake.shake(get_tree(), "mikiri")
			strike_resolved.emit("mikiri", attacker, self)
			return "mikiri"
		"block":
			apply_posture((posture_damage if posture_damage > 0.0 else (Cfg.BLOCK_POSTURE_HEAVY if is_heavy else Cfg.BLOCK_POSTURE)) * posture_scale() * _blocked_charge_factor())
			apply_knockback(Cfg.BLOCK_PUSH, attacker.plane)
			# Feel pass v3 (D13): a block is an impact now - 2-frame hitstop, its
			# own 2 px shake tier kicked along the contact direction. The spark
			# and the floating-bar flash ride the defender's strike_resolved
			# handler and the dummy's posture bars, keeping this the one place
			# the block resolution happens.
			Hitstop.trigger(Cfg.HITSTOP_BLOCK)
			CameraShake.shake(get_tree(), "block", plane - attacker.plane)
			strike_resolved.emit("block", attacker, self)
			return "block"
		_:
			var new_hp := maxf(hp - damage, 0.0)  # never report a negative HP
			var just_died := new_hp <= 0.0 and not dead
			if just_died:
				dead = true
				death_kind = kind  # feel pass v7 (D17): the death beat reads this
			if not is_equal_approx(new_hp, hp):  # hp_changed fires exactly once per change
				hp = new_hp
				hp_changed.emit(hp, max_hp)
			if just_died:
				died.emit()
			_on_hit(damage)
			# Only the open branch reaches here, so guarding (hyper-armor) states
			# never take hit knockback; apply_knockback ignores a corpse.
			apply_knockback(Cfg.KNOCKBACK_HIT_HEAVY if is_heavy else Cfg.KNOCKBACK_HIT, attacker.plane)
			Hitstop.trigger(Cfg.HITSTOP_HIT)
			# D24: no floor decal spawns here. The D12 decals fired on every
			# open hit and persisted by cadence, reading as horizontal lines
			# spawning and fading at the victim's feet; the anchored body
			# flash (HIT_FLASH_TIME) carries the landing read instead.
			CameraShake.shake(get_tree(), "heavy" if (is_heavy or kind == "sweep") else "light")
			# A sweep that lands keeps its own kind so Sfx / HUD can ride it.
			var resolved := "sweep" if kind == "sweep" else "hit"
			strike_resolved.emit(resolved, attacker, self)
			return resolved


## D38: the caught resolution of an unparryable kit shape (spec Section
## 4.12). The guard is NEVER consulted: the design's ruling is that
## guarding inside an unparryable shape does literally nothing, so a
## raised guard, in or out of its window, changes nothing here. The
## defender pays the record's posture charge and takes the HP damage as
## an open hit, both prices computed from the state at the snapshot:
## the posture lands first (so a breaking catch still leaves the
## fighter staggered under the hit, and a killing catch has already
## paid it - the payment lands while the defender lives), then the hit
## branch's own economics (the hit reaction, the tier's knockback and
## shake, the hit hitstop). Dash i-frames answer "miss", exactly as
## they answer a strike, and a corpse resolves nothing. The emitted and
## returned kind is "hit" (or "miss").
func take_kit_hit(damage: float, posture_charge: float, attacker: Combatant, is_heavy: bool) -> String:
	if dead:
		return "miss"
	if invulnerable:
		strike_resolved.emit("miss", attacker, self)
		return "miss"
	if posture_charge > 0.0:
		apply_posture(posture_charge * posture_scale())
	var new_hp := maxf(hp - damage, 0.0)  # never report a negative HP
	var just_died := new_hp <= 0.0 and not dead
	if just_died:
		dead = true
		death_kind = "ground"  # D38: the death beat names the floor, not a deflect
	if not is_equal_approx(new_hp, hp):  # hp_changed fires exactly once per change
		hp = new_hp
		hp_changed.emit(hp, max_hp)
	if just_died:
		died.emit()
	_on_hit(damage)
	apply_knockback(Cfg.KNOCKBACK_HIT_HEAVY if is_heavy else Cfg.KNOCKBACK_HIT, attacker.plane)
	Hitstop.trigger(Cfg.HITSTOP_HIT)
	CameraShake.shake(get_tree(), "heavy" if is_heavy else "light")
	strike_resolved.emit("hit", attacker, self)
	return "hit"


## Shoves this combatant `dist` tiles away from `from_position` (plane space).
## v0 = sqrt(2 * KNOCK_DECAY * dist) so the linear decay covers exactly `dist`.
func apply_knockback(dist: float, from_position: Vector2) -> void:
	if dead or dist <= 0.0:
		return
	var dir := plane - from_position
	dir = dir.normalized() if dir.length() > 0.001 else Vector2.ZERO
	knock_velocity += dir * sqrt(2.0 * Cfg.KNOCK_DECAY * dist)


func _integrate_knockback(delta: float) -> void:
	if knock_velocity == Vector2.ZERO:
		return
	var next := knock_velocity.move_toward(Vector2.ZERO, Cfg.KNOCK_DECAY * delta)
	# Trapezoidal step (average of the frame's start/end speed): the realized
	# displacement equals the requested distance instead of overshooting by
	# half a frame at the initial speed.
	var started_inside := plane == plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	plane += (knock_velocity + next) * (0.5 * delta)
	# D31 (GAP-2 closed): a slide that starts inside the arena clamps to
	# the bounds, so it can stop at the wall but never cross it. Knockback
	# integrates in states whose own tick does not clamp (HITSTUN,
	# STAGGERED, RECOVER), and a heavy slide into a wall used to leave the
	# fighter outside the 1..15 plane until a moving state resumed (the
	# designer critic measured 0.45 tiles out, the full heavy slide).
	# BodyCollision already clamps its separations; this was the one mover
	# that did not. The starts-inside condition keeps a position placed
	# outside the arena by fiat (a spawn point, a test fixture) from being
	# dragged in mid-slide; in play a fighter is always inside, because
	# every other mover clamps too.
	if started_inside:
		plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	knock_velocity = next


func _on_strike_sfx(kind: String, _attacker: Combatant, _defender: Combatant) -> void:
	# Emitted on the defender, so these are the defender-side contact sounds.
	# Moveset v1: a landed sweep sounds like the hit it is; the Mikiri stomp
	# has its own cue. Feel pass v2: the defender may step a cue's pitch (the
	# player's deflect chain); every other cue plays as synthesized.
	match kind:
		"deflect", "block", "hit":
			Sfx.play_from(get_tree(), kind, _cue_pitch(kind))
		"sweep":
			Sfx.play_from(get_tree(), "hit", _cue_pitch(kind))
		"mikiri":
			Sfx.play_from(get_tree(), "mikiri", _cue_pitch(kind))


func _on_posture_broken_sfx() -> void:
	Sfx.play_from(get_tree(), "stagger")


## Feel pass v2: the posture break is its own shake tier, fired once per break
## (apply_posture emits posture_broken only on the transition into broken).
func _on_posture_broken_shake() -> void:
	CameraShake.shake(get_tree(), "break")


## D26: the hit flash sprite rides the open-hit branch's own signal, the
## same once-per-event discipline as the cue above: every open hit (a
## landed sweep keeps its own kind and counts too) spawns one sprite on
## the victim. A child of the victim, so it rides them and dies with
## them; the D24 body flash stays as the anchored tint underneath it.
func _on_strike_fx(kind: String, _attacker: Combatant, _defender: Combatant) -> void:
	if kind != "hit" and kind != "sweep":
		return
	var fx := SpriteFx.make("hit")
	fx.name = "HitFlash"
	add_child(fx)
	fx.position = Vector2.ZERO


## D26: the posture-break burst, on the same transition-only signal as
## the break cue and shake: one burst sprite on the broken combatant,
## a child of the victim like the hit flash.
func _on_posture_broken_fx() -> void:
	var fx := SpriteFx.make("posture_break")
	fx.name = "PostureBreakBurst"
	add_child(fx)
	fx.position = Vector2.ZERO


## Feel pass v10 (D20): posture damage scales with the RECEIVER's missing
## health - scale = 1.0 + missing HP fraction (1.0x at full HP, 1.5x at half,
## 2.0x at zero). One receiver-side rule for every strike charge (the block
## cost here, the deflect and Mikiri charges on the attacker above), so it is
## symmetric by construction: a wounded combatant's guard is less steady,
## whichever side of the strike they stand on. The Cfg prices are the
## full-HP bases.
func posture_scale() -> float:
	if max_hp <= 0.0:
		return 1.0
	return 1.0 + (1.0 - clampf(hp, 0.0, max_hp) / max_hp)


func apply_posture(amount: float) -> void:
	if dead:
		return  # a corpse has no posture events: nothing may break it out of DEAD
	posture = clampf(posture + amount, 0.0, max_posture)
	posture_pause = _posture_pause_time()
	posture_changed.emit(posture, max_posture, broken)
	if posture >= max_posture and not broken:
		broken = true
		posture_broken.emit()
		_on_posture_break()


func distance_to(other: Combatant) -> float:
	return plane.distance_to(other.plane)


func angle_to(other: Combatant) -> float:
	return (other.plane - plane).angle()


# -- virtuals: subclasses override these -------------------------------------

## kind is the strike's kind (see take_strike). "sweep" never reaches here
## as a guard result (take_strike forces it to "none"), and since D25 a
## "thrust" never resolves through the guard either: the Player's guard
## answer to it is "none" at every guard age.
## D45: the multiplier on the final scaled blocked-strike posture
## charge. 1.0 in the base; the training dummy's braced guard (adaptation
## stage 1 and above) returns Cfg.ADAPT_BRACED_RELIEF.
func _blocked_charge_factor() -> float:
	return 1.0


func _resolve_guard(_attacker_bearing: float, _attacker: Combatant, _kind: String) -> String:
	return "none"


## D25: the dash answer, consulted by take_strike BEFORE the i-frame miss
## and the guard answer. The Player returns "mikiri" for a thrust met by a
## dash toward the attacker; the base (and every non-player combatant)
## returns "" (no dash answer).
func _resolve_dash(_attacker: Combatant, _kind: String) -> String:
	return ""


## D37: called on the DEFENDER in take_strike's deflect branch only, in
## the resolution itself. The base earns nothing; the Player turns the
## reward into a Prana charge (INV-57). No other resolution calls this:
## blocks, hits, sweeps, misses and the Mikiri pay nothing, by the
## CEO's clarified scope (deflecting builds the resource, and that's it).
func _on_defense_reward(_kind: String) -> void:
	pass


func is_guarding() -> bool:
	return false


func is_deathblow_ready() -> bool:
	return false


## Targetability (D49): the fact lock-on consults when picking and
## holding a target. The base rule is life itself; MultiPipEnemy
## narrows it across its transition (D46). The dead are never
## targetable.
func is_targetable() -> bool:
	return not dead


func execute_deathblow() -> void:
	pass


## Moveset v1: called on the attacker of a thrust that was Mikiri-countered,
## after its posture charge and shove. The base does nothing; the dummy commits
## to its extended recover here.
func _on_mikiri() -> void:
	pass


## Feel pass v8 (D18): called on the attacker of a strike that was DEFLECTED,
## after its posture charge, shove and the strike_resolved emit. The base does
## nothing (the dummy's hyper-armor shrugs a deflect off); the player recoils.
func _on_deflected() -> void:
	pass


func _on_posture_break() -> void:
	pass


func _on_hit(_damage: float) -> void:
	pass


## Feel pass v2: pitch scale for the defender-side cue of a resolved strike.
## The base plays everything as synthesized; Player steps its deflect / mikiri
## cues up along the deflect chain.
func _cue_pitch(_kind: String) -> float:
	return 1.0


func _posture_decay_rate() -> float:
	return 0.0


func _posture_pause_time() -> float:
	return 1.0
