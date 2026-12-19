class_name MultiPipEnemy
extends Combatant
## D46: the multi-pip enemy framework. A boss-class enemy carries its
## lives as data: pip_count deathblows owed before it can die, posture
## per pip (max_posture), one HP reservoir across all pips (max_hp).
## A deathblow on a non-final pip consumes the pip and runs the
## transition beat (FALL, then RISE, on the physics clock) instead of
## killing; the final pip's deathblow is the shipped kill. Boss passes
## subclass this and fight in _tick_fighting; the framework owns the
## break, the window, the transition, the kolam pattern hook, the phase
## signature hook, the silence state and the HP floor. The training
## dummy is not one of these and is untouched, and a one-pip enemy of
## this class behaves exactly as today's enemies do.

## Fired once on the pip deathblow's resolve tick, with the pips
## remaining. The HUD pip row hollows off this signal, on that tick.
signal pip_consumed(pips_left: int)
## Fired once per transition, on the strike tick (the silence starts).
signal transition_began(phase: int)
## Fired once per transition, on the rise's end tick (the silence ends).
signal transition_ended(phase: int)
## Fired once per transition, at the fall/rise boundary, with the new
## pattern state (phase - 1). The TileMap kolam layer consumes this
## when it exists; the pip-lab rig's placeholder disc does meanwhile.
signal kolam_pattern_changed(pattern_state: int)

enum PipState { FIGHTING, STAGGERED, FALL, RISE, DEAD }

## The lives this enemy starts with, as data. 1 = an ordinary enemy:
## no transition machinery ever runs.
@export var pip_count := 1

var pips_left := 1
var pip_state := PipState.FIGHTING
var state_time := 0.0
## The kolam pattern state the floor should be showing: phase - 1,
## changed only at a transition's fall/rise boundary.
var kolam_pattern_state := 0
## The phase whose signature the body currently wears (1 = the base
## phase). Persistent state, set only by the transition (D46).
var signature_phase := 1
## The transition silence as an explicit mix state (the pip
## presentation design, section 7.3): true from the strike tick to
## the rise's end tick. The drum track that obeys it arrives with
## the tala scheduler; until then the state itself is the contract.
var silence_active := false


func _ready() -> void:
	pips_left = pip_count
	died.connect(_on_died_sfx)  # the deathblow boom, as the dummy rides it
	died.connect(_on_died_state)
	super._ready()


func current_phase() -> int:
	return pip_count - pips_left + 1


## Untargetable is a resolution and lock-on fact (D49): while it
## holds, strikes and kit hits resolve "miss" (the invulnerable path),
## no deathblow is ready, and the player's lock-on neither acquires
## nor holds this enemy. It covers exactly the transition, strike
## tick to rise end.
func is_targetable() -> bool:
	return not dead and pip_state != PipState.FALL and pip_state != PipState.RISE \
		and pip_state != PipState.DEAD


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return  # the transition clock freezes with every combat timer
	state_time += delta
	match pip_state:
		PipState.FIGHTING:
			_tick_fighting(delta)
		PipState.STAGGERED:
			# The stagger IS the deathblow window (Section 4.8's terms).
			if state_time >= Cfg.DEATHBLOW_WINDOW:
				_exit_stagger()
		PipState.FALL:
			if state_time >= Cfg.TRANSITION_FALL_TIME:
				_begin_rise()
		PipState.RISE:
			_update_rise_posture()
			if state_time >= Cfg.TRANSITION_RISE_TIME:
				_end_rise()
		_:
			pass
	super._physics_process(delta)


func _enter(next: PipState) -> void:
	pip_state = next
	state_time = 0.0


## The window declined: no pip is consumed and no transition stage
## starts; the recovery is the dummy's (the break was earned, so the
## enemy comes back at half posture, under real pressure).
func _exit_stagger() -> void:
	posture = Cfg.DEATHBLOW_RECOVER_POSTURE_FRAC * max_posture
	if broken:
		broken = false
		unbroken.emit()
	posture_changed.emit(posture, max_posture, broken)
	_enter(PipState.FIGHTING)


func _begin_transition() -> void:
	invulnerable = true  # untargetable from the strike tick
	knock_velocity = Vector2.ZERO  # no slide carries into the fall
	silence_active = true
	_reset_player_posture()
	transition_began.emit(current_phase())
	_enter(PipState.FALL)


## The boundary tick: the kolam swaps while dimmest, and the incoming
## phase's signature begins (it completes inside the rise).
func _begin_rise() -> void:
	kolam_pattern_state = current_phase() - 1
	kolam_pattern_changed.emit(kolam_pattern_state)
	_apply_phase_signature(current_phase())
	_enter(PipState.RISE)


## The bar is the rise's timer: posture runs from full to exactly 0
## across the rise, emitted per tick so the readout moves with it.
func _update_rise_posture() -> void:
	var frac := clampf(state_time / Cfg.TRANSITION_RISE_TIME, 0.0, 1.0)
	var next := max_posture * (1.0 - frac)
	if not is_equal_approx(next, posture):
		posture = next
		posture_changed.emit(posture, max_posture, broken)


func _end_rise() -> void:
	posture = 0.0
	broken = false
	unbroken.emit()
	posture_changed.emit(posture, max_posture, broken)
	invulnerable = false
	silence_active = false
	_enter(PipState.FIGHTING)
	transition_ended.emit(current_phase())


## The transition reset (the boss design, carried by the pip
## presentation design, section 3.3): the player's posture goes to
## its standing value, 0, on the fall's first tick, silently. The
## value only: a player inside their own stagger keeps that state
## and its exit terms.
func _reset_player_posture() -> void:
	var player := _player()
	if player == null:
		return
	player.posture = 0.0
	player.posture_changed.emit(player.posture, player.max_posture, player.broken)


## The kolam ink level the redraw runs on (the pip presentation
## design, section 4.2): full outside a transition, fading across
## the fall's second beat to Cfg.KOLAM_DIM_ALPHA, settling back to
## full across the rise's first two beats.
func kolam_ink_alpha() -> float:
	match pip_state:
		PipState.FALL:
			if state_time <= Cfg.TRANSITION_BEAT:
				return 1.0
			var fade := clampf((state_time - Cfg.TRANSITION_BEAT) / Cfg.TRANSITION_BEAT, 0.0, 1.0)
			return lerpf(1.0, Cfg.KOLAM_DIM_ALPHA, fade)
		PipState.RISE:
			var settle := clampf(state_time / (2.0 * Cfg.TRANSITION_BEAT), 0.0, 1.0)
			return lerpf(Cfg.KOLAM_DIM_ALPHA, 1.0, settle)
		_:
			return 1.0


## The dummy's idiom: the nearest living player.
func _player() -> Combatant:
	var best: Combatant = null
	var best_dist := INF
	for node in get_tree().get_nodes_in_group("player"):
		var combatant := node as Combatant
		if combatant == null or combatant.dead:
			continue
		var dist := distance_to(combatant)
		if dist < best_dist:
			best_dist = dist
			best = combatant
	return best


func _on_died_sfx() -> void:
	Sfx.play_from(get_tree(), "deathblow")


func _on_died_state() -> void:
	if pip_state != PipState.DEAD:
		_enter(PipState.DEAD)


## The dummy's death-spot burst: a child of the parent, not of the
## enemy, so it plays its full life at the strike spot whatever the
## body does next (on a kill the corpse hides under it; on a pip the
## fall begins under it).
func _spawn_death_flash() -> void:
	var host := get_parent()
	if host == null:
		return
	var flash := SpriteFx.make("deathblow")
	flash.name = "DeathblowFlash"
	host.add_child(flash)
	flash.global_position = global_position


# -- the HP floor -------------------------------------------------------------
# Cfg.MULTIPIP_HP_FLOOR_AT_ONE is the ruling as one named constant:
# while it holds and pips remain beyond the current one, the damage
# argument of both damage paths is clamped so hp cannot fall below 1.
# On the final pip (or with the constant off) damage lands whole.

func take_strike(damage: float, posture_damage: float, attacker: Combatant, is_heavy: bool, kind: String = "slash") -> String:
	return super.take_strike(_floored_damage(damage), posture_damage, attacker, is_heavy, kind)


func take_kit_hit(damage: float, posture_charge: float, attacker: Combatant, is_heavy: bool) -> String:
	return super.take_kit_hit(_floored_damage(damage), posture_charge, attacker, is_heavy)


func _floored_damage(damage: float) -> float:
	if Cfg.MULTIPIP_HP_FLOOR_AT_ONE and pips_left > 1 and not dead:
		return minf(damage, maxf(hp - 1.0, 0.0))
	return damage


# -- Combatant virtuals -------------------------------------------------------

func _on_posture_break() -> void:
	if dead:
		return
	_enter(PipState.STAGGERED)


func is_deathblow_ready() -> bool:
	# The posture break is the ONLY readiness (D20's grammar), here as
	# on the dummy: no HP level ever makes a multi-pip enemy ready.
	return not dead and pip_state == PipState.STAGGERED


func execute_deathblow() -> void:
	# The executor re-checks readiness itself, like the dummy's (INV-15).
	if dead or pip_state != PipState.STAGGERED:
		return
	# The strike's presentation is the shipped one on both outcomes
	# (the pip presentation design, section 3.2: the blow never
	# pre-announces whether it kills): the screen flash, the deflect
	# ping layered at 0.7, the burst sprite at the strike spot.
	CombatHud.flash_screen(get_tree(), Cfg.DEATHBLOW_FLASH_ALPHA, float(Cfg.DEATHBLOW_SILHOUETTE_FRAMES) / 60.0)
	Sfx.play_from(get_tree(), "deflect", Cfg.DEATHBLOW_PING_PITCH)
	_spawn_death_flash()
	if pips_left > 1:
		# The deathblow cue plays exactly as shipped; on a kill it
		# rides died (above), which a pip consumption does not fire,
		# so the pip path plays it directly.
		Sfx.play_from(get_tree(), "deathblow")
		pips_left -= 1
		pip_consumed.emit(pips_left)
		_begin_transition()
		return
	dead = true
	hp = 0.0
	hp_changed.emit(hp, max_hp)
	died.emit()
	_enter(PipState.DEAD)


# -- subclass hooks -----------------------------------------------------------

## The fighting tick. The base stands (the rig's whole behavior);
## boss subclasses run their AI here.
func _tick_fighting(_delta: float) -> void:
	pass


## The phase signature hook (the pip presentation design, section 5):
## called once per transition at the rise's start with the incoming
## phase. The base records it as persistent state; a boss override
## hangs its phase body state on it.
func _apply_phase_signature(phase: int) -> void:
	signature_phase = phase
