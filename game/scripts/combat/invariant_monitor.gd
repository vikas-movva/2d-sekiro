class_name InvariantMonitor
extends Node

## D32 (GAP-3): per-tick invariant checking for the combat spec
## (docs/combat-spec.md). Until this pass the spec's invariants were only
## asserted at observation points: a suite block saw a property when it
## happened to look, so a breach that opened and closed between two looks
## was invisible. The monitor closes that gap by observing END-OF-TICK
## state on every physics tick and naming any invariant it finds broken,
## with the physics tick it broke on.
##
## Observation point: the check is deferred out of _physics_process, the
## same end-of-tick slot the D10/D22 machinery uses. ArenaFloor queues
## Hitstop.tick and BodyCollision.resolve deferred from its own
## _physics_process, and this node sits under the arena floor, so its
## deferred check is queued after both and flushes last, at the end of
## SceneTree.physics_process. What it reads is the settled state of the
## tick: post-resolution positions, post-tick timers, post-decay gauges.
## A value forced out of range between ticks that the next tick's own
## logic consumes or resets before the tick ends is therefore NOT
## observable here; that class belongs to the model-checking item in
## spec Section 8, not to per-tick sweeps (recorded in D32).
##
## Activation: ArenaFloor adds one monitor in _ready, but only in a debug
## build (OS.is_debug_build) running a real scene (a current_scene), so
## a release build has no monitor and no cost, and the headless suite,
## whose current_scene is null, never gets one implicitly. The suite's
## D32 block creates its own monitor explicitly and drives it through a
## free-running soak. The monitor only reads; it never writes to a node
## it watches, so it cannot change gameplay.
##
## Reporting: a violation is recorded once per (invariant, subject) pair
## with the first physics tick it was seen on; repeat sightings are
## counted, not re-reported, so a persistent breach does not flood the
## log. Each first sighting is also push_error'd, so a debug run shows
## it in the debugger and the suite can read the `violations` list.
##
## Labels: resource, plane and cross-fighter properties carry their spec
## invariant numbers (INV-1, INV-2, INV-4, INV-12, INV-13, INV-15,
## INV-19, INV-26, INV-27, INV-28, INV-30, INV-31, INV-33, INV-36,
## INV-37, INV-38, INV-43, INV-45, plus the dummy's guard bookkeeping
## under INV-23). State-machine legality (a state value outside its
## enum, a negative state_time, a timed state outliving the duration
## Sections 3 and 4 give it, the machine's own timers out of range) is
## reported as SM-player / SM-dummy: the invariant there is the machine
## definition itself, and the detail names the state and the bound.
##
## D35 (the Section 8 model-checking item): the same SM-player /
## SM-dummy labels also carry transition-table legality. The monitor
## remembers each fighter's previous end-of-tick state and asserts that
## every observed change is an edge of the legal table below
## (PLAYER_TRANSITIONS / DUMMY_TRANSITIONS, derived from the spec's
## Sections 3 and 4 reconciled against every _enter call site in
## player.gd and training_dummy.gd; the derivation is recorded in
## D35). The tables are stated at end-of-tick granularity: a state a
## machine passes through inside one tick (the player's _end_action
## enters IDLE and may immediately consume a buffer into ATTACK, GUARD,
## DASH or DRINK) is not an observation point, so the tables license
## the end-of-tick edge directly (HITSTUN -> ATTACK, never a phantom
## HITSTUN -> IDLE -> ATTACK pair). A fighter's first observation is a
## spawn, not a transition: the player's DEAD has no exit on one
## instance (the retry is a scene reload, a fresh instance whose first
## observed state is IDLE), while the dummy's respawn IS an edge
## (DEAD -> IDLE_GUARD on the same instance). Every observed edge,
## self-loops included, is counted in `transitions_seen`, and
## unexercised_edges() reports the legal edges no observation has
## exercised yet, for coverage accounting.

const EPS := 0.0001
const TICK := 1.0 / 60.0  # one physics tick of slack on duration bounds

## One formatted line per (invariant, subject) pair, first sighting.
var violations: Array[String] = []
## Pair key ("INV|subject") -> number of ticks the breach was seen on.
var violation_counts := {}
## Physics ticks this monitor has run its checks on.
var ticks_observed := 0

var _sightings := {}
var _snapshots := {}  # combatant instance id -> last tick's record
var _prev_hitstop := 0.0

## D35: every observed state-to-state edge, keyed "player:IDLE>ATTACK"
## or "dummy:WINDUP>STRIKE", self-loops included, with a tick count.
## Coverage tooling: the suite reads this to prove the rare edges were
## exercised, and unexercised_edges() lists what is still unproven.
var transitions_seen := {}

## D35: the legal transition tables, at end-of-tick granularity (see
## the header). Rows are keyed by the from-state; every row carries its
## self-loop (a state persisting across a tick boundary, which also
## covers the re-entries this granularity cannot see: the player's
## chained swing inside ATTACK, a fresh hit inside HITSTUN).
##
## Player derivation (spec Section 3; player.gd). The committed states
## exit through _end_action, which enters IDLE and consumes live
## buffers in one tick, so ATTACK, GUARD, DASH, HITSTUN, RECOIL,
## STAGGERED and DRINK each reach IDLE, ATTACK, GUARD, DASH and DRINK
## directly at this granularity (DRINK is the partial exception: no
## press handler buffers out of a drink, so a finished drink reaches
## IDLE only; the D41 cut-short adds DRINK -> ATTACK / GUARD / DASH, a
## combat press ending the drink into the pressed action on the press
## tick itself). The guard's
## cancels add GUARD -> ATTACK / DASH / DRINK inside the hold itself.
## STAGGERED is entered from _on_posture_break, which neither the
## spec ("from any state", Sections 3.1 and 3.7) nor apply_posture
## gates by state - only death refuses it - so every state but DEAD
## and DEATHBLOW_EXEC lists it; in play posture only rises in GUARD
## (a block charge) and ATTACK (a deflected swing's charge), and the
## other sources are structural edges, recorded as such in D35.
## DEATHBLOW_EXEC lists only its timer exit: during the beat the sole
## enemy is dead (execute_deathblow runs on entry), so no strike or
## posture source exists that could move the player out of it, and
## Section 3.8 gives the state exactly one exit. DEAD is terminal on
## an instance (Section 3.11). STAGGERED never reaches HITSTUN: a
## non-killing hit inside the stagger is an explicit no-op in
## Player._on_hit, and a killing one reaches DEAD, which is listed.
const PLAYER_TRANSITIONS := {
	Player.State.IDLE: [Player.State.IDLE, Player.State.ATTACK, Player.State.GUARD,
		Player.State.DASH, Player.State.DRINK, Player.State.HITSTUN,
		Player.State.STAGGERED, Player.State.DEAD],
	Player.State.ATTACK: [Player.State.ATTACK, Player.State.IDLE, Player.State.GUARD,
		Player.State.DASH, Player.State.DRINK, Player.State.DEATHBLOW_EXEC,
		Player.State.RECOIL, Player.State.HITSTUN, Player.State.STAGGERED,
		Player.State.DEAD],
	Player.State.GUARD: [Player.State.GUARD, Player.State.IDLE, Player.State.ATTACK,
		Player.State.DASH, Player.State.DRINK, Player.State.HITSTUN,
		Player.State.STAGGERED, Player.State.DEAD],
	Player.State.DASH: [Player.State.DASH, Player.State.IDLE, Player.State.ATTACK,
		Player.State.GUARD, Player.State.DRINK, Player.State.HITSTUN,
		Player.State.STAGGERED, Player.State.DEAD],
	Player.State.HITSTUN: [Player.State.HITSTUN, Player.State.IDLE, Player.State.ATTACK,
		Player.State.GUARD, Player.State.DASH, Player.State.DRINK,
		Player.State.STAGGERED, Player.State.DEAD],
	Player.State.STAGGERED: [Player.State.STAGGERED, Player.State.IDLE,
		Player.State.ATTACK, Player.State.GUARD, Player.State.DASH,
		Player.State.DRINK, Player.State.DEAD],
	Player.State.DEATHBLOW_EXEC: [Player.State.DEATHBLOW_EXEC, Player.State.IDLE],
	Player.State.DEAD: [Player.State.DEAD],
	Player.State.RECOIL: [Player.State.RECOIL, Player.State.IDLE, Player.State.ATTACK,
		Player.State.GUARD, Player.State.DASH, Player.State.DRINK,
		Player.State.HITSTUN, Player.State.STAGGERED, Player.State.DEAD],
	Player.State.DRINK: [Player.State.DRINK, Player.State.IDLE, Player.State.ATTACK,
		Player.State.GUARD, Player.State.DASH, Player.State.HITSTUN,
		Player.State.STAGGERED, Player.State.DEAD],
}

## Dummy derivation (spec Section 4; training_dummy.gd). The AI's own
## choices are narrower than the table: the forced starters
## (start_combo, start_sweep, start_lunge, start_dash_attack) refuse
## only while dead or staggered, so WINDUP and the closing DASH are
## code-legal from every fighting state, and the riposte enters WINDUP
## from any guarding state the deflect fired in. STAGGERED's sources
## are the guarding states: posture reaches the dummy only as a block
## charge (IDLE_GUARD, ADVANCE, WINDUP, STRIKE, DASH), a deflect
## charge on its own deflected strike (STRIKE), or the Mikiri charge
## (STRIKE) - RECOVER is open, takes hits only, and has no posture
## source, so RECOVER -> STAGGERED is not an edge. DEAD's sources are
## the open states the same way: HP damage requires the open branch
## of take_strike, whose guard answer is "none" only outside the
## guarding states, and the deathblow requires STAGGERED (Section
## 4.8), so DEAD is entered from RECOVER or STAGGERED only. The
## respawn is DEAD -> IDLE_GUARD on the same instance (Section 4.10).
const DUMMY_TRANSITIONS := {
	TrainingDummy.State.IDLE_GUARD: [TrainingDummy.State.IDLE_GUARD,
		TrainingDummy.State.ADVANCE, TrainingDummy.State.WINDUP,
		TrainingDummy.State.DASH, TrainingDummy.State.STAGGERED],
	TrainingDummy.State.ADVANCE: [TrainingDummy.State.ADVANCE,
		TrainingDummy.State.IDLE_GUARD, TrainingDummy.State.WINDUP,
		TrainingDummy.State.DASH, TrainingDummy.State.STAGGERED],
	TrainingDummy.State.WINDUP: [TrainingDummy.State.WINDUP,
		TrainingDummy.State.STRIKE, TrainingDummy.State.DASH,
		TrainingDummy.State.STAGGERED],
	TrainingDummy.State.STRIKE: [TrainingDummy.State.STRIKE,
		TrainingDummy.State.WINDUP, TrainingDummy.State.RECOVER,
		TrainingDummy.State.DASH, TrainingDummy.State.STAGGERED],
	TrainingDummy.State.RECOVER: [TrainingDummy.State.RECOVER,
		TrainingDummy.State.IDLE_GUARD, TrainingDummy.State.WINDUP,
		TrainingDummy.State.DASH, TrainingDummy.State.DEAD],
	TrainingDummy.State.STAGGERED: [TrainingDummy.State.STAGGERED,
		TrainingDummy.State.IDLE_GUARD, TrainingDummy.State.DEAD],
	TrainingDummy.State.DEAD: [TrainingDummy.State.DEAD,
		TrainingDummy.State.IDLE_GUARD],
	TrainingDummy.State.DASH: [TrainingDummy.State.DASH,
		TrainingDummy.State.WINDUP, TrainingDummy.State.STAGGERED],
}


func _physics_process(_delta: float) -> void:
	_run_checks.call_deferred()


func _run_checks() -> void:
	ticks_observed += 1
	var root := _scene_root()
	if root == null:
		return
	var combatants: Array = []
	var shakes: Array = []
	var effects: Array = []
	_collect(root, combatants, shakes, effects)
	_check_global(shakes)
	for c in combatants:
		_check_combatant(c)
	_check_overlaps(combatants)
	for c in combatants:
		if c is Player:
			_check_player(c)
		elif c is TrainingDummy:
			_check_dummy(c)
	for fx in effects:
		_check_effect(fx)
	_check_transitions(combatants)
	_check_slices(combatants)
	_update_snapshots(combatants)
	_prev_hitstop = Hitstop.remaining


## The topmost node below the tree root: the scene this monitor lives in.
## The sweep is scoped to that subtree, so suite fixtures sharing the
## tree root never leak into each other's checks.
func _scene_root() -> Node:
	# D53: a deferred _run_checks can land after this monitor has left
	# the tree during a scene swap (every travel and death return).
	# get_tree() is null out of tree and reading .root off it printed an
	# engine error and a script error per swap (QA sign-off F1); out of
	# tree there is no scene to sweep, so the root reads null and
	# _run_checks stands down.
	if not is_inside_tree():
		return null
	var tree := get_tree()
	var n: Node = self
	while n.get_parent() != null and n.get_parent() != tree.root:
		n = n.get_parent()
	return n


func _collect(n: Node, combatants: Array, shakes: Array, effects: Array) -> void:
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var node := stack.pop_back() as Node
		if node is Combatant:
			combatants.append(node)
		elif node is CameraShake:
			shakes.append(node)
		elif node is SpriteFx or node is DeflectSpark or node is SwingTrail:
			effects.append(node)
		for child in node.get_children():
			stack.append(child)


func _violate(inv: String, subject: String, detail: String) -> void:
	var key := inv + "|" + subject
	var seen := int(_sightings.get(key, 0)) + 1
	_sightings[key] = seen
	violation_counts[key] = seen
	if seen == 1:
		var msg := "%s violated (%s) at physics tick %d: %s" % [
			inv, subject, Engine.get_physics_frames(), detail]
		violations.append(msg)
		push_error("InvariantMonitor: " + msg)


# ---------------------------------------------------------------------------
# Global state: the hitstop budget (INV-31 slice), the streak statics
# (INV-28 slice), camera trauma bounds (INV-45 slice).

func _check_global(shakes: Array) -> void:
	# INV-31 slice: remaining is set only by Hitstop.trigger, whose four
	# call sites pass HITSTOP_DEFLECT / HITSTOP_HIT / HITSTOP_BLOCK /
	# HITSTOP_MIKIRI (HITSTOP_DEATHBLOW names the player's DEATHBLOW_EXEC
	# timer and is never a trigger value), and it only ever decays or is
	# raised to a trigger value, so the end-of-tick reading is bounded by
	# the largest trigger. The "never increases except by trigger" half
	# of INV-31 happens inside the tick and is not observable from
	# end-of-tick snapshots; it stays with GAP-7 (recorded in D32).
	var hitstop_max: float = maxf(
		maxf(Cfg.HITSTOP_DEFLECT, Cfg.HITSTOP_HIT),
		maxf(Cfg.HITSTOP_BLOCK, Cfg.HITSTOP_MIKIRI))
	if Hitstop.remaining < -EPS or Hitstop.remaining > hitstop_max + EPS:
		_violate("INV-31", "Hitstop", "remaining %.4f outside [0, %.4f]" % [
			Hitstop.remaining, hitstop_max])
	if Player.kill_streak < 0 or Player.best_streak < Player.kill_streak:
		_violate("INV-28", "Player", "kill_streak %d, best_streak %d" % [
			Player.kill_streak, Player.best_streak])
	for s in shakes:
		var shake := s as CameraShake
		if shake.trauma < -EPS or shake.trauma > 1.0 + EPS:
			_violate("INV-45", "CameraShake", "trauma %.4f outside [0, 1]" % shake.trauma)


# ---------------------------------------------------------------------------
# Every Combatant: gauge bounds (INV-1, INV-2), the posture-pause timer
# (INV-13 machinery), and the arena plane (INV-37) under the D31
# starts-inside discipline: a fighter is containment-armed only once it
# has been observed inside the arena, so a position placed outside by
# fiat (a spawn point, a suite fixture) is not policed until it has been
# inside at least once. In play and in the soak everyone starts inside,
# so the check is fully strict there.

func _check_combatant(c: Combatant) -> void:
	var subject := String(c.name)
	if is_nan(c.posture):
		_violate("INV-1", subject, "posture is NaN")
	elif c.posture < -EPS or c.posture > c.max_posture + EPS:
		_violate("INV-1", subject, "posture %.3f outside [0, %.3f]" % [c.posture, c.max_posture])
	if is_nan(c.hp):
		_violate("INV-2", subject, "hp is NaN")
	elif c.hp < -EPS or c.hp > c.max_hp + EPS:
		_violate("INV-2", subject, "hp %.3f outside [0, %.3f]" % [c.hp, c.max_hp])
	if is_nan(c.plane.x) or is_nan(c.plane.y):
		_violate("INV-37", subject, "plane %s has a NaN component" % str(c.plane))
		return
	# The base tick decrements posture_pause with no floor, so only the
	# upper bound (the fighter's own pause duration) is a property.
	if c.posture_pause > c._posture_pause_time() + EPS:
		_violate("INV-13", subject, "posture_pause %.4f exceeds its pause %.4f" % [
			c.posture_pause, c._posture_pause_time()])
	var outside := c.plane.distance_to(c.plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX))
	var rec: Dictionary = _snapshots.get(c.get_instance_id(), {})
	if bool(rec.get("inside", false)) and outside > 0.001:
		_violate("INV-37", subject, "plane %s is %.3f tiles outside the arena %s..%s" % [
			str(c.plane), outside, str(Cfg.ARENA_MIN), str(Cfg.ARENA_MAX)])


## INV-36: at the end of the tick, no two living bodied combatants
## overlap. The sweep runs after BodyCollision.resolve in the deferred
## order, so it observes exactly the state the invariant claims.
func _check_overlaps(combatants: Array) -> void:
	for i in combatants.size():
		var a := combatants[i] as Combatant
		if a.dead or a.body_radius <= 0.0:
			continue
		for j in range(i + 1, combatants.size()):
			var b := combatants[j] as Combatant
			if b.dead or b.body_radius <= 0.0:
				continue
			var need := a.body_radius + b.body_radius
			var dist := a.plane.distance_to(b.plane)
			if dist < need - 0.001:
				_violate("INV-36", "%s+%s" % [a.name, b.name],
					"living bodies overlap: %.3f tiles apart, radii sum %.3f" % [dist, need])


# ---------------------------------------------------------------------------
# The player's machine (Section 3): state legality and durations, the
# i-frame containment direction of INV-33, the flask bounds (INV-26,
# INV-27 slice), and the machine's timers.

func _check_player(p: Player) -> void:
	var subject := String(p.name)
	if p.state < 0 or p.state >= Player.State.size():
		_violate("SM-player", subject, "state value %d outside the Player.State enum" % p.state)
		return
	var state_name := String(Player.State.keys()[p.state])
	if p.state_time < -EPS:
		_violate("SM-player", subject, "state_time %.4f is negative in %s" % [p.state_time, state_name])
	var bound := -1.0
	match p.state:
		Player.State.ATTACK:
			var idx := clampi(p.swing, 0, Cfg.PLAYER_ATTACK_WINDUP.size() - 1)
			bound = (Cfg.PLAYER_ATTACK_WINDUP[idx] + Cfg.PLAYER_ATTACK_ACTIVE[idx]
				+ Cfg.PLAYER_ATTACK_RECOVER[idx])
		Player.State.DASH:
			bound = Cfg.DASH_TIME
		Player.State.HITSTUN:
			bound = Cfg.HITSTUN
		Player.State.RECOIL:
			bound = Cfg.PLAYER_RECOIL_TIME
		Player.State.STAGGERED:
			bound = Cfg.PLAYER_BREAK_STAGGER
		Player.State.DRINK:
			bound = Cfg.FLASK_DRINK_TIME
		Player.State.DEATHBLOW_EXEC:
			bound = Player.DEATHBLOW_EXEC_TIME
	if bound >= 0.0 and p.state_time > bound + TICK + EPS:
		_violate("SM-player", subject, "%s state_time %.4f exceeds its duration %.4f" % [
			state_name, p.state_time, bound])
	if p.swing < 0 or p.swing >= Cfg.PLAYER_ATTACK_WINDUP.size():
		_violate("SM-player", subject, "swing index %d outside the swing table" % p.swing)
	if p.state == Player.State.ATTACK and (p.swing_time < -EPS or p.swing_time > bound + TICK + EPS):
		_violate("SM-player", subject, "swing_time %.4f outside the swing's %.4f" % [p.swing_time, bound])
	# INV-33, the leak direction: invulnerable may only be observed
	# inside the dash's i-frame span. (The converse - dashing inside the
	# span is invulnerable - is set and cleared inside the same tick and
	# is covered by the suite's dash checks.)
	if p.invulnerable and not (p.state == Player.State.DASH and p.state_time < Cfg.DASH_IFRAME + EPS):
		_violate("INV-33", subject, "invulnerable outside the dash i-frames (state %s, state_time %.4f)" % [
			state_name, p.state_time])
	if p.dead != (p.state == Player.State.DEAD):
		_violate("SM-player", subject, "dead flag %s disagrees with state %s" % [str(p.dead), state_name])
	if p.guard_age < -EPS:
		_violate("SM-player", subject, "guard_age %.4f is negative" % p.guard_age)
	# Buffers are set to max(INPUT_BUFFER, the current state's remaining
	# time); the longest state is the 1.0 s stagger, so 1.0 s bounds all
	# four values. combo_buffer is set to COMBO_BUFFER exactly. Every
	# buffer is a finite countdown timer (Section 3.10): NaN, a negative,
	# a value past the bound, and INF on any buffer are all violations.
	# (D32 recorded an INF exception on guard_buffer while press_guard's
	# ATTACK branch routed through _state_time_left(); D34 fixed that
	# branch to set the constant directly, so the bound is uniform.)
	var buffer_max: float = maxf(Cfg.INPUT_BUFFER, Cfg.PLAYER_BREAK_STAGGER)
	for pair in [["attack_buffer", p.attack_buffer], ["guard_buffer", p.guard_buffer],
			["dash_buffer", p.dash_buffer], ["heal_buffer", p.heal_buffer]]:
		var value := float(pair[1])
		if is_nan(value) or value < -EPS:
			_violate("SM-player", subject, "%s %.4f is negative or NaN" % [String(pair[0]), value])
		elif is_inf(value):
			_violate("SM-player", subject, "%s is INF" % String(pair[0]))
		elif not is_inf(value) and value > buffer_max + EPS:
			_violate("SM-player", subject, "%s %.4f outside [0, %.4f]" % [String(pair[0]), value, buffer_max])
	if is_nan(p.combo_buffer) or p.combo_buffer < -EPS or p.combo_buffer > Cfg.COMBO_BUFFER + EPS:
		_violate("SM-player", subject, "combo_buffer %.4f outside [0, %.4f]" % [p.combo_buffer, Cfg.COMBO_BUFFER])
	if p.dash_cooldown < -EPS or p.dash_cooldown > Cfg.DASH_COOLDOWN + EPS:
		_violate("SM-player", subject, "dash_cooldown %.4f outside [0, %.4f]" % [p.dash_cooldown, Cfg.DASH_COOLDOWN])
	if p.deflect_chain < 0 or p.deflect_chain > Cfg.DEFLECT_CHAIN_CAP:
		_violate("SM-player", subject, "deflect_chain %d outside [0, %d]" % [p.deflect_chain, Cfg.DEFLECT_CHAIN_CAP])
	if p.deflect_chain_time < -EPS or p.deflect_chain_time > Cfg.DEFLECT_CHAIN_WINDOW + EPS:
		_violate("SM-player", subject, "deflect_chain_time %.4f outside [0, %.4f]" % [
			p.deflect_chain_time, Cfg.DEFLECT_CHAIN_WINDOW])
	if p.flask_charges < 0 or p.flask_charges > Cfg.FLASK_CHARGES:
		_violate("INV-26", subject, "flask_charges %d outside [0, %d]" % [p.flask_charges, Cfg.FLASK_CHARGES])
	if p.drink_healed < -EPS or p.drink_healed > Cfg.FLASK_HEAL + EPS:
		_violate("INV-27", subject, "drink_healed %.3f outside [0, %.3f]" % [p.drink_healed, Cfg.FLASK_HEAL])


# ---------------------------------------------------------------------------
# The dummy's machine (Section 4): state legality and durations, the
# state/flag consistencies, the deathblow readiness identity (INV-15),
# the pressure implication slice (INV-19), the deflect bookkeeping
# (INV-22..INV-24 family), the phase range (INV-38) and the machine's
# timers. Duration bounds mirror the machine's own arithmetic: the
# windup from the loaded swing row (Cfg for the perilous kinds), the
# strike as its active span plus the row's follow-up gap for slash and
# stab, RECOVER from the live recover_time (the Mikiri extension lands
# after entry, so the field itself is the bound).

func _dummy_row(d: TrainingDummy) -> Dictionary:
	if d.swing_index >= 0 and d.swing_index < d.combo.size():
		var row = d.combo[d.swing_index]
		if row is Dictionary:
			return row
	return {}


func _dummy_windup_bound(d: TrainingDummy) -> float:
	if d.attack_kind == "sweep":
		return Cfg.SWEEP_WINDUP
	if d.attack_kind == "lunge":
		return Cfg.LUNGE_WINDUP
	return float(_dummy_row(d).get("windup", TrainingDummy.DEFAULT_WINDUP))


func _check_dummy(d: TrainingDummy) -> void:
	var subject := String(d.name)
	if d.state < 0 or d.state >= TrainingDummy.State.size():
		_violate("SM-dummy", subject, "state value %d outside the TrainingDummy.State enum" % d.state)
		return
	var state_name := String(TrainingDummy.State.keys()[d.state])
	if d.state_time < -EPS:
		_violate("SM-dummy", subject, "state_time %.4f is negative in %s" % [d.state_time, state_name])
	var bound := -1.0
	match d.state:
		TrainingDummy.State.WINDUP:
			bound = _dummy_windup_bound(d)
		TrainingDummy.State.STRIKE:
			var active := Cfg.DUMMY_STRIKE_ACTIVE
			var gap := 0.0
			match d.attack_kind:
				"sweep":
					active = Cfg.SWEEP_ACTIVE
				"lunge":
					active = Cfg.LUNGE_DASH_TIME
				"stab":
					active = Cfg.DUMMY_STAB_ACTIVE
					gap = float(_dummy_row(d).get("gap", 0.0))
				_:
					gap = float(_dummy_row(d).get("gap", 0.0))
			bound = active + gap
		TrainingDummy.State.DASH:
			# D33's dash: the gather plus the longest possible travel
			# (a full band-width run at dash speed); arrival, a break
			# or a death only ever ends it sooner.
			bound = Cfg.DASH_ATTACK_GATHER + Cfg.DASH_ATTACK_MAX_RANGE / Cfg.DASH_ATTACK_SPEED
		TrainingDummy.State.RECOVER:
			bound = d.recover_time
		TrainingDummy.State.STAGGERED:
			bound = Cfg.DEATHBLOW_WINDOW
		TrainingDummy.State.DEAD:
			bound = Cfg.DUMMY_RESPAWN_TIME
	if bound >= 0.0 and d.state_time > bound + TICK + EPS:
		_violate("SM-dummy", subject, "%s state_time %.4f exceeds its duration %.4f" % [
			state_name, d.state_time, bound])
	if (d.state == TrainingDummy.State.WINDUP or d.state == TrainingDummy.State.STRIKE) \
			and not d.combo.is_empty() \
			and (d.swing_index < 0 or d.swing_index >= d.combo.size()):
		_violate("SM-dummy", subject, "swing_index %d outside the loaded combo of %d" % [
			d.swing_index, d.combo.size()])
	if d.state == TrainingDummy.State.STAGGERED and not d.broken:
		_violate("SM-dummy", subject, "STAGGERED without the broken flag")
	if d.dead != (d.state == TrainingDummy.State.DEAD):
		_violate("SM-dummy", subject, "dead flag %s disagrees with state %s" % [str(d.dead), state_name])
	if d.is_deathblow_ready() != (not d.dead and d.state == TrainingDummy.State.STAGGERED):
		_violate("INV-15", subject, "is_deathblow_ready() disagrees with (not dead and STAGGERED)")
	# INV-19 slice: the pressure clock and the engagement flag are
	# written in the same block of the same tick, so a clock at or past
	# PRESSURE_TIME is never observed without pressure engaged. The
	# comparison uses the code's exact threshold, no EPS slack: the
	# accumulated clock can sit a float residue below PRESSURE_TIME for
	# one tick with pressure correctly disengaged, and an EPS band
	# flags that tick as a false positive (found by D35's fixture P,
	# proven at full precision there; D35). (The clock's reset half -
	# any contact resolution zeroes it - is an event property, covered
	# by the suite's pressure checks.)
	if d.no_resolution_time < -EPS:
		_violate("INV-19", subject, "no_resolution_time %.4f is negative" % d.no_resolution_time)
	elif d.no_resolution_time >= Cfg.PRESSURE_TIME and not d.pressure:
		_violate("INV-19", subject, "pressure clock %.4f at/past %.4f with pressure disengaged" % [
			d.no_resolution_time, Cfg.PRESSURE_TIME])
	# The ladder bookkeeping (D45): the counter never goes negative, the
	# stage is one of its three values, the decay clock sits inside its
	# interval (the decay loop keeps it there at every tick end), and the
	# parry arm exists only in the parry stage.
	if d.adapt_count < 0:
		_violate("INV-23", subject, "adapt_count %d is negative" % d.adapt_count)
	if d.adapt_stage < 0 or d.adapt_stage > 2:
		_violate("INV-23", subject, "adapt_stage %d outside [0, 2]" % d.adapt_stage)
	if d.adapt_quiet_time < -EPS or d.adapt_quiet_time > Cfg.ADAPT_DECAY_INTERVAL + EPS:
		_violate("INV-23", subject, "adapt_quiet_time %.4f outside [0, %.4f]" % [
			d.adapt_quiet_time, Cfg.ADAPT_DECAY_INTERVAL])
	if d.adapt_parry_armed and d.adapt_stage != 2:
		_violate("INV-23", subject, "parry armed outside the parry stage (stage %d)" % d.adapt_stage)
	if d.peril_cooldown < -EPS or d.peril_cooldown > Cfg.PERIL_COOLDOWN + EPS:
		_violate("SM-dummy", subject, "peril_cooldown %.4f outside [0, %.4f]" % [d.peril_cooldown, Cfg.PERIL_COOLDOWN])
	if d.punish_clock < -EPS:
		_violate("SM-dummy", subject, "punish_clock %.4f is negative" % d.punish_clock)
	if d.phase < 1 or d.phase > 5:
		_violate("INV-38", subject, "phase %d outside [1, 5]" % d.phase)


# ---------------------------------------------------------------------------
# Effect lifetimes (INV-43 family): a SpriteFx age lives inside its
# sheet's total (hold_last sheets clamp at total; one-shots free at
# total, so the freeing tick may read up to one tick past it), the
# legacy DeflectSpark inside its LIFE, a SwingTrail's fade timer inside
# SWING_TRAIL_FADE. DashGhost lifetimes are tween-driven on the wall
# clock by design and are not physics-tick bounds (recorded in D32).

func _check_effect(fx: Node) -> void:
	var subject := String(fx.name)
	if fx is SpriteFx:
		var sfx := fx as SpriteFx
		if sfx.age < -EPS or sfx.age > sfx.total + TICK + EPS:
			_violate("INV-43", subject, "SpriteFx '%s' age %.4f outside [0, %.4f]" % [
				sfx.effect_id, sfx.age, sfx.total])
	elif fx is DeflectSpark:
		var spark := fx as DeflectSpark
		if spark.age < -EPS or spark.age > DeflectSpark.LIFE + TICK + EPS:
			_violate("INV-43", subject, "DeflectSpark age %.4f outside [0, %.4f]" % [spark.age, DeflectSpark.LIFE])
	elif fx is SwingTrail:
		var trail := fx as SwingTrail
		if trail.time_left < -EPS or trail.time_left > Cfg.SWING_TRAIL_FADE + EPS:
			_violate("INV-43", subject, "SwingTrail time_left %.4f outside [0, %.4f]" % [
				trail.time_left, Cfg.SWING_TRAIL_FADE])


# ---------------------------------------------------------------------------
# Snapshot slices: properties stated across two consecutive ticks.
# INV-12 (a broken fighter's posture never rises while the break
# holds), INV-4 (a corpse's hp is fixed and its posture never rises;
# its posture MAY decay - the base tick decays a dead fighter whose
# break flag is down, so only the rise is a breach), and INV-30 (on a
# tick the freeze covers whole, a fighter whose state did not change
# has its state_time and posture untouched; the state condition skips
# the input-poll entries a freeze legitimately allows, and planes are
# excluded because BodyCollision resolves unconditionally at the end of
# every tick, frozen or not).

func _state_of(c: Combatant) -> int:
	if c is Player:
		return (c as Player).state
	if c is TrainingDummy:
		return (c as TrainingDummy).state
	return -9999


func _state_time_of(c: Combatant) -> float:
	if c is Player:
		return (c as Player).state_time
	if c is TrainingDummy:
		return (c as TrainingDummy).state_time
	return 0.0


func _check_slices(combatants: Array) -> void:
	for c in combatants:
		var fighter := c as Combatant
		var rec: Dictionary = _snapshots.get(fighter.get_instance_id(), {})
		if rec.is_empty() or rec.get("node") != fighter:
			continue
		var subject := String(fighter.name)
		var prev_posture := float(rec.get("posture", 0.0))
		if bool(rec.get("broken", false)) and fighter.broken \
				and fighter.posture > prev_posture + EPS:
			_violate("INV-12", subject, "posture rose %.3f -> %.3f while broken" % [
				prev_posture, fighter.posture])
		if bool(rec.get("dead", false)) and fighter.dead:
			if absf(fighter.hp - float(rec.get("hp", 0.0))) > EPS:
				_violate("INV-4", subject, "corpse hp changed %.3f -> %.3f" % [
					float(rec.get("hp", 0.0)), fighter.hp])
			if fighter.posture > prev_posture + EPS:
				_violate("INV-4", subject, "corpse posture rose %.3f -> %.3f" % [
					prev_posture, fighter.posture])
		if _prev_hitstop > 0.0:
			var state := _state_of(fighter)
			if state != -9999 and state == int(rec.get("state", -9999)):
				if absf(_state_time_of(fighter) - float(rec.get("state_time", 0.0))) > EPS:
					_violate("INV-30", subject, "state_time moved %.4f -> %.4f under hitstop" % [
						float(rec.get("state_time", 0.0)), _state_time_of(fighter)])
				if absf(fighter.posture - prev_posture) > EPS:
					_violate("INV-30", subject, "posture moved %.3f -> %.3f under hitstop" % [
						prev_posture, fighter.posture])


# ---------------------------------------------------------------------------
# Transition-table legality (D35): each fighter's end-of-tick state is
# compared with the previous tick's record for the same instance. A
# first observation (no record, or a record left by a different node
# whose instance id was recycled) is a spawn and checks nothing - that
# is what makes the player's death-and-reload a non-event here, while
# the dummy's same-instance respawn is observed as DEAD -> IDLE_GUARD
# and checked like any other edge. The violation subject carries the
# edge itself, so each distinct illegal edge is recorded once, not
# collapsed into the first.

func _check_transitions(combatants: Array) -> void:
	for c in combatants:
		var fighter := c as Combatant
		var machine := ""
		var table: Dictionary = {}
		var names: Array = []
		if fighter is Player:
			machine = "player"
			table = PLAYER_TRANSITIONS
			names = Player.State.keys()
		elif fighter is TrainingDummy:
			machine = "dummy"
			table = DUMMY_TRANSITIONS
			names = TrainingDummy.State.keys()
		else:
			continue
		var cur := _state_of(fighter)
		if cur < 0 or cur >= names.size():
			continue  # outside the enum: _check_player / _check_dummy names it
		var rec: Dictionary = _snapshots.get(fighter.get_instance_id(), {})
		if rec.is_empty() or rec.get("node") != fighter:
			continue  # first observation of this instance: a spawn, not a transition
		var prev := int(rec.get("state", -9999))
		if prev < 0 or prev >= names.size():
			continue
		var edge := "%s:%s>%s" % [machine, String(names[prev]), String(names[cur])]
		transitions_seen[edge] = int(transitions_seen.get(edge, 0)) + 1
		var legal: Array = table.get(prev, [])
		if not legal.has(cur):
			_violate("SM-" + machine, "%s %s" % [String(fighter.name), edge],
				"illegal transition %s -> %s: no such edge in the %s transition table" % [
					String(names[prev]), String(names[cur]), machine])


## D35 coverage accounting: was this edge observed, on any tick, by
## this monitor? Names are the enum keys ("player", "IDLE", "ATTACK").
func edge_seen(machine: String, from_name: String, to_name: String) -> bool:
	return transitions_seen.has("%s:%s>%s" % [machine, from_name, to_name])


## D35 coverage accounting: the legal edges (self-loops included) this
## monitor has never observed, as "machine:FROM>TO" strings, sorted.
## An unexercised legal edge is a coverage note, not a violation.
func unexercised_edges() -> Array[String]:
	var out: Array[String] = []
	for machine in ["player", "dummy"]:
		var table: Dictionary = PLAYER_TRANSITIONS if machine == "player" else DUMMY_TRANSITIONS
		var names: Array = Player.State.keys() if machine == "player" else TrainingDummy.State.keys()
		for from_state in table.keys():
			for to_state in table[from_state]:
				var edge := "%s:%s>%s" % [machine, String(names[int(from_state)]), String(names[int(to_state)])]
				if not transitions_seen.has(edge):
					out.append(edge)
	out.sort()
	return out


func _update_snapshots(combatants: Array) -> void:
	var next := {}
	for c in combatants:
		var fighter := c as Combatant
		var id := fighter.get_instance_id()
		var prev: Dictionary = _snapshots.get(id, {})
		var outside := fighter.plane.distance_to(
			fighter.plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX))
		next[id] = {
			"node": fighter,
			"posture": fighter.posture,
			"hp": fighter.hp,
			"broken": fighter.broken,
			"dead": fighter.dead,
			"state": _state_of(fighter),
			"state_time": _state_time_of(fighter),
			"inside": bool(prev.get("inside", false)) or outside <= 0.000001,
		}
	_snapshots = next
