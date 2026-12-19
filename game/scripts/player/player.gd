class_name Player
extends Combatant
## Player controller: plane-space movement, cursor / right-stick 360 facing
## (D8, D3 gamepad), lock-on, 3-hit attack combo, one-button guard/deflect,
## dash, stagger and deathblow execution. Input polling forwards to the public
## press_*/release_*/toggle_* methods so tests can drive the exact same code path.
## Feel pass v2 (D12): owns the camera shake node and the deathblow zoom punch
## (both under its Camera2D), the swing ribbon + whoosh, the 0.18 s input
## buffer and the deflect chain counter.
## Feel pass v3 (D13): the dash is buffered, eased and ghosted; an attack press
## lands through the whole guard; hitstun buffers presses; the blade winds up
## with an anticipation hold; the deflect zoom-kicks the camera; blocks spark.
## Feel pass v5 (D15): input is polled during hitstop too (a press landing in a
## freeze is captured, never dropped), a guard press in the guard's final
## 0.06 s buffers a renewal, and the deathblow arc renders white-hot (red is
## reserved for enemy danger and hitboxes).

enum State { IDLE, ATTACK, GUARD, DASH, HITSTUN, STAGGERED, DEATHBLOW_EXEC, DEAD, RECOIL, DRINK }
## D3 gamepad: which device last aimed. A deflected right stick owns the facing
## (raw stick axes, read in _pad_aim); any mouse motion hands it back to the
## cursor (_input). When both are idle the last device keeps it: a centred
## stick holds its angle instead of snapping to wherever the cursor sits.
enum AimDevice { CURSOR, PAD }

## Length of the deathblow beat. The player's DEATHBLOW_EXEC state is the ONE
## timer for it: the victim only dies and plays its flash, it must not also
## trigger a global hitstop, because Combatants skip _physics_process while
## Hitstop is active, which would stall this state and double the freeze.
const DEATHBLOW_EXEC_TIME := Cfg.HITSTOP_DEATHBLOW
const GUARD_MOVE_FRAC := 0.4
## Feel pass v2: the deathblow zoom punch reaches its peak over this fraction of
## the beat (fast in, then held to the beat's end) and eases back over roughly
## ZOOM_EASE_BACK seconds once the beat is over.
const ZOOM_PUNCH_FRAC := 0.35
const ZOOM_EASE_BACK := 0.3
# Top-down presentation (D9): the body sits centered on the plane point and
# the sword is a ray from that point along facing_angle. Radii are screen px
# (one tile = Cfg.TILE_PX).
const SWORD_PIVOT := Vector2.ZERO
# Feel pass v1: a 60 px blade plus the ~18 px body reaches the 1.6-tile attack
# range, so a landed hit always looks like the blades touched.
const SWORD_LENGTH := 60.0
const GUARD_ARC_RADIUS := 30.0
# Honest guard cone: derived from the logic constant, never a second number.
const GUARD_ARC_HALF_SPAN_DEG := rad_to_deg(Cfg.GUARD_ARC_RAD)
const GUARD_DIM_COLOR := Color(1.0, 0.85, 0.2, 0.55)
const DEATHBLOW_ARC_OUTER := 70.0
const DEATHBLOW_ARC_INNER := 40.0
const DEATHBLOW_ARC_HALF_SPAN_DEG := 70.0
## Feel pass v5 (D15): the deathblow arc's slash tone. Red is reserved for
## enemy danger and hitboxes (the dummy's telegraphs, strike flash and guard
## ring); the player's deathblow payoff is white-hot. Applied to the scene
## node in _ready so the scene file cannot drift back to red.
const DEATHBLOW_ARC_COLOR := Color(1.0, 0.98, 0.95, 1.0)
const ARC_STEPS := 16
# Feel pass v1: body flash on a DEFLECT / MIKIRI (0.1 s, the contact flash);
# feel pass v2 keeps it distinct from the HP-damage hit flash (Cfg.HIT_FLASH_TIME).
const BODY_FLASH_TIME := 0.1
## Over-bright body modulate during the flash: body (0.18, 0.22, 0.42) * this clamps to white.
const BODY_FLASH_MODULATE := Color(5.5, 4.6, 2.4)
const DEAD_BODY_MODULATE := Color(0.45, 0.45, 0.5)
## While guarding without lock-on, facing eases toward the nearest living enemy
## within this range (tiles) and bearing cone, so mouse jitter cannot spin the
## deflect cone. The cursor rules everywhere else; Q lock-on covers the locked case.
const GUARD_THREAT_RANGE := 4.0
const GUARD_THREAT_ARC_RAD := deg_to_rad(100.0)
const GUARD_TRACK_RATE := 6.0
## Feel pass v3 (D13): the dash afterimages' starting opacity, and the cocked
## windup angle / strike arc of the blade easing (endpoints of the old linear
## swing, kept so the readable shape is unchanged).
const DASH_GHOST_ALPHA := 0.35
const WINDUP_COCK_DEG := -40.0
const STRIKE_END_DEG := 50.0
## Godot's JOYPADS_MAX (joypad device slots); the engine exposes no constant.
const PAD_SLOTS := 16

@export var spawn_plane := Vector2(8, 8)

var state: State = State.IDLE
var state_time := 0.0
var swing := 0
var swing_time := 0.0
var swing_resolved := false
var combo_buffer := 0.0
var guard_age := 0.0
## D29: the re-grip grace bookkeeping. When a guard ends BY RELEASE, the age
## it had reached is remembered for Cfg.GUARD_RENEWAL_BUFFER seconds; a fresh
## press inside that span whose remembered guard had passed its window
## resumes in the block phase (guard_age continues past the window) instead
## of opening a new window. Forced exits (a cancel, a break, a hit) leave no
## memory: the grace is a release phenomenon only.
var _regrip_age := -1.0  # age of the last release-ended guard; -1 = no memory
var _regrip_left := 0.0  # seconds left in the grace span
var dash_cooldown := 0.0
var dash_dir := Vector2.ZERO
var lock_on_target: Combatant = null
## D54: the in-world indicator of the held lock (see LockOnMarker).
## Created in _ready; _update_visuals binds it to the locked enemy on
## every tick the lock holds and clears it the tick the lock ends.
var lock_on_marker: LockOnMarker = null
# D3 gamepad: last device that aimed (see AimDevice).
var aim_device: AimDevice = AimDevice.CURSOR
## Feel pass v1: normalized active-window progress at the previous lunge step,
## body flash countdown (seconds).
var lunge_t := 0.0
var body_flash_time := 0.0
## Feel pass v2: one whoosh per swing, at active-phase entry; the ribbon is
## completed once on the first recover frame (see _tick_attack).
var swing_whooshed := false
var trail_capped := false
## Feel pass v2: the input buffer. A press landing inside the final
## Cfg.INPUT_BUFFER of an attack / guard / dash sets its timer; the timer is
## consumed the tick that state ends (see _consume_input_buffers) and decays
## every other tick, so a press is forgiven exactly that far ahead and never
## lengthens a committed state.
var attack_buffer := 0.0
var guard_buffer := 0.0
## Feel pass v3 (D13): the dash buffer (accepted through guard, an attack's
## recovery tail and hitstun) and the eased-dash bookkeeping: the dash leaves
## DASH_GHOSTS afterimages, one per DASH_GHOST_INTERVAL, and runs its
## displacement through _dash_ease_frac so the stop eases out.
var dash_buffer := 0.0
var ghosts_spawned := 0
## Feel pass v3: countdown of the deflect zoom kick (RISE + FALL from Cfg).
var kick_time := 0.0
## Feel pass v2: deathblow zoom punch, 0 (resting zoom) .. 1 (peak).
var zoom_t := 0.0
## Feel pass v2: the deflect chain. deflect_chain counts consecutive deflects
## (Mikiri counts) within Cfg.DEFLECT_CHAIN_WINDOW of each other, capped at
## Cfg.DEFLECT_CHAIN_CAP; deflect_chain_time is the gap since the last one.
var deflect_chain := 0
var deflect_chain_time := 0.0
## Feel pass v8 (D18): the kill streak - consecutive enemy defeats without a
## player death. Run state, so it lives in class statics like the dummy's
## retry_phase (D17): it survives the dummy's respawn and the death-retry
## scene reload, a cold start begins at 0, and the player's own death resets
## the live streak (the best is kept for the HUD's run record).
static var kill_streak := 0
static var best_streak := 0
var _streak_bound_ids: Array[int] = []   # instance ids of enemies already wired for the streak
## Feel pass v8 (D18): the healing flask. Charges are spent when the drink
## starts; drink_healed tracks how much of Cfg.FLASK_HEAL this drink has
## delivered so far (a hit interrupts and keeps only what was drunk).
var flask_charges := 0
var drink_healed := 0.0
var heal_buffer := 0.0
## D37: the Prana charges. A successful deflect pays one
## (Combatant._on_defense_reward below, fired from the resolution
## itself), capped at Cfg.PRANA_MAX; a block pays nothing. There is no
## spend yet by design: the charge is a banked meter awaiting a future
## CEO decision on what it buys. Run state on the flask's terms: the
## player's death clears them, so the retry starts whole.
var prana_charges := 0
## Reused every swing: the v2 ribbon along the swing arc, drawn from the real
## hitbox's range x arc (Cfg) over the active phase.
var swing_trail: SwingTrail
## D28: consecutive swings alternate the trail crescent's mirror (variety);
## toggled at every swing start, chained swings included (_start_swing and
## the chain branch of _tick_attack).
var trail_mirror := false

@onready var body: Polygon2D = $Body
@onready var sword: Line2D = $Sword
@onready var guard_arc: Line2D = $GuardArc
@onready var deathblow_arc: Polygon2D = $DeathblowArc
@onready var cam: Camera2D = $Camera2D


func _ready() -> void:
	add_to_group("player")
	body_radius = Cfg.PLAYER_BODY_RADIUS  # D10 solid body
	body_share = Cfg.BODY_SPLIT_PLAYER
	strike_resolved.connect(_on_strike_resolved)
	# Feel pass v8 (D18): a fresh start carries a full flask, and the death
	# itself refills it and clears the streak for the retry (see _on_own_death).
	flask_charges = Cfg.FLASK_CHARGES
	died.connect(_on_own_death)
	plane = spawn_plane
	max_hp = Cfg.PLAYER_MAX_HP
	hp = max_hp
	max_posture = Cfg.PLAYER_MAX_POSTURE
	posture = 0.0
	deathblow_arc.color = DEATHBLOW_ARC_COLOR  # feel pass v5 (D15): white-hot, never the enemy's red
	lock_on_marker = LockOnMarker.new()
	lock_on_marker.top_level = true  # world space: it seats on the enemy, not on the player
	add_child(lock_on_marker)
	print("2D Sekiro player ready (top-down combat)")
	# D3 gamepad: visible confirmation in the log when a pad pairs (or drops).
	var pads := Input.get_connected_joypads()
	print("2D Sekiro gamepads connected: ", pads.size())
	for device in pads:
		print("  gamepad ", device, ": ", Input.get_joy_name(device))
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	# Feel pass v2: the swing trail is a ribbon revealed along the arc over the
	# active phase (was the v1 hitbox wedge at the resolve moment).
	swing_trail = SwingTrail.new()
	swing_trail.name = "SwingTrail"
	swing_trail.sheet_kind = "player"  # D26: the authored player crescent set
	swing_trail.visible = false
	add_child(swing_trail)
	move_child(swing_trail, 0)  # beneath Body and Sword
	# Feel pass v2: the camera shake lives under the camera it drives, and the
	# resting zoom comes from Cfg (the scene file carries the same preview value).
	var shake := CameraShake.new()
	shake.name = "CameraShake"
	cam.add_child(shake)
	cam.zoom = Vector2.ONE * Cfg.CAMERA_ZOOM
	super._ready()
	cam.reset_smoothing()  # feel pass v1: no glide-in from the origin on spawn
	# D56: the sprite visual (an AnimationTree state machine over
	# AnimationPlayer clips, Godot's built-in systems) replaces the
	# code-drawn body. Body and Sword stay as the flash and geometry
	# source; the visual hides them.
	var visual := CharacterVisual.attach(self, "res://assets/sprites/player/visual_data.json")
	move_child(visual, 2)


## D56: the visual state CharacterVisual drives the AnimationTree to for
## the combat state the player is in. Reactions (deflect, block, mikiri)
## ride strike_resolved through the visual's own reaction channel.
func _visual_state() -> String:
	match state:
		State.ATTACK:
			return "slash" + str(swing + 1)
		State.GUARD:
			return "block_hold" if guard_age > Cfg.DEFLECT_WINDOW else "guard"
		State.DASH:
			return "dash"
		State.HITSTUN, State.STAGGERED, State.RECOIL, State.DEAD:
			return "struck"
		State.DEATHBLOW_EXEC:
			return "deathblow"
		State.DRINK:
			return "flask"
		_:
			return "walk" if _move_input() != Vector2.ZERO else "idle"


func _physics_process(delta: float) -> void:
	# Feel pass v5 (D15): poll BEFORE the hitstop early-return. A press whose
	# just-pressed frame lands inside a freeze used to be dropped whole,
	# because the poll sat behind this check and the edge is gone by the first
	# unfrozen frame. Every combat timer is frozen, so a press handled now is
	# indistinguishable from one fired on the first unfrozen tick: an immediate
	# start cannot advance until the freeze ends, and a buffered press
	# consumes through the usual priority when its state ends.
	_poll_input()
	if Hitstop.active():
		return
	_tick_state(delta)
	super._physics_process(delta)
	_update_visuals(delta)


# -- input: polling only, every decision lives in a public method -----------

func _poll_input() -> void:
	if Input.is_action_just_pressed("attack"):
		press_attack()
	if Input.is_action_just_pressed("deflect"):
		press_guard()  # D10: a fixed-duration press; there is no release edge to poll
	if Input.is_action_just_pressed("dash"):
		press_dash()
	if Input.is_action_just_pressed("heal"):
		press_heal()  # feel pass v8 (D18): the flask rides the same trusted poll
	if Input.is_action_just_pressed("lock_on"):
		toggle_lock_on()


## D3 gamepad: mouse motion makes the cursor the active aim device again. The
## deflected right stick re-claims it in _update_facing, so last device wins.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		aim_device = AimDevice.CURSOR


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		print("2D Sekiro gamepad %d connected: %s" % [device, Input.get_joy_name(device)])
	else:
		print("2D Sekiro gamepad %d disconnected" % device)


## Keyboard keys give 0/1 strengths; the left stick (0.2 action deadzone, D3)
## gives its analog tilt. So the length is only ever above 1 for a keyboard
## diagonal, and a half tilt walks at roughly half speed untouched.
func _move_input() -> Vector2:
	var dir := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_down") - Input.get_action_strength("move_up"),
	)
	if dir.length() > 1.0:
		dir = dir.normalized()
	return dir


## D3 gamepad: the right stick as an aim vector, from the RAW joypad axes
## (JOY_AXIS_RIGHT_X / RIGHT_Y), never the aim_* action strengths: the
## per-axis action deadzone remap bends the aim angle by up to ~15 degrees,
## and the exact stick angle is the whole point. Zero below the 0.25
## deflection threshold (D3), so a resting stick never claims the facing.
## The deflected stick is its own device list: an empty or idle slot reads
## as zero, so the first deflected right stick wins. (Input offers no way to
## register a pad from script, so gating on get_connected_joypads() would
## tie the headless suite to a real controller.)
func _pad_aim() -> Vector2:
	for device in PAD_SLOTS:
		var v := Vector2(
			Input.get_joy_axis(device, JOY_AXIS_RIGHT_X),
			Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y)
		)
		if v.length() > 0.25:
			return v
	return Vector2.ZERO


# -- public actions (also the test API) ---------------------------------------

func press_attack() -> void:
	# D41: a combat press during the drink cuts it short first; the
	# press then resolves exactly as it would from IDLE (see
	# _cut_drink_short).
	if state == State.DRINK:
		_cut_drink_short()
	match state:
		State.IDLE:
			_start_swing(0)
		State.ATTACK:
			combo_buffer = Cfg.COMBO_BUFFER
			# Feel pass v2: a press in the recovery tail also buffers a fresh
			# combo for when this swing ends, so the heavy (no chain partner)
			# forgives an early next-attack press too. For swings 0 / 1 the chain
			# below consumes the combo buffer first and this one decays.
			if _attack_time_left() <= Cfg.INPUT_BUFFER:
				attack_buffer = Cfg.INPUT_BUFFER
		State.GUARD:
			# Feel pass v4 (D14): past the deflect window an attack press
			# cancels the guard at once (D29: the block phase is the new
			# past-the-window; the cancel is unchanged) - the perfect deflect
			# no longer has the longest dead time. Inside the window the
			# press keeps the feel-pass-v3 buffered path below (never dropped).
			if guard_age > Cfg.DEFLECT_WINDOW:
				_cancel_guard()
				_start_swing(0)
				return
			# Feel pass v3 (D13): the playtest found the post-deflect attack
			# drop - a press in the guard's first 0.16 s landed inside the
			# deflect window and was ignored. A press INSIDE the window lands
			# through the rest of the guard (D14 keeps that path; past the
			# window it cancels, see above). D29: buffer = the remaining
			# WINDOW (_state_time_left reads the window in GUARD now), so
			# the attack starts the tick the window ends and the guard ends
			# then, even if the button is still held.
			attack_buffer = maxf(Cfg.INPUT_BUFFER, _state_time_left())
		State.DASH:
			# Feel pass v2: the whole 0.18 s dash is tail; the attack starts
			# when it ends.
			if _state_time_left() <= Cfg.INPUT_BUFFER:
				attack_buffer = Cfg.INPUT_BUFFER
		State.HITSTUN, State.RECOIL, State.STAGGERED:
			# Feel pass v3: presses during hitstun buffer at the remaining
			# time and fire when the stagger ends (via _end_action). Feel
			# pass v8 (D18): the deflect recoil is the same kind of open
			# state, so presses buffer through it identically. D31: the
			# posture-break stagger joins the family - a press the old code
			# silently discarded now buffers and fires on the exit tick.
			attack_buffer = maxf(Cfg.INPUT_BUFFER, _state_time_left())


func press_guard() -> void:
	# D29: the guard is HELD. From IDLE a press edge raises it and opens the
	# deflect window - unless the re-grip grace applies: a release that ended
	# a block-phase guard within Cfg.GUARD_RENEWAL_BUFFER resumes that guard
	# in its block phase, guard_age continuing past the window, and NO new
	# window opens (the grace only ever removes windows). A release that
	# ended a guard still inside its window leaves no memory, so a quick
	# re-press after a tap re-opens a fresh window as normal.
	# D14 restated: a press while a guard is already up is IGNORED - no
	# window re-arm, ever. Windows open only on press edges into a guard
	# that is not already up, so mashing cannot widen deflect coverage.
	# D41: a combat press during the drink cuts it short first; the
	# press then resolves exactly as it would from IDLE (see
	# _cut_drink_short).
	if state == State.DRINK:
		_cut_drink_short()
	if state == State.IDLE:
		if _regrip_left > 0.0 and _regrip_age > Cfg.DEFLECT_WINDOW:
			guard_age = _regrip_age
		else:
			guard_age = 0.0
		_regrip_age = -1.0
		_regrip_left = 0.0
		_enter(State.GUARD)
		return
	if state == State.GUARD:
		return
	# Feel pass v2: a press inside an attack's recovery tail, or during the
	# dash, buffers into a guard raised the moment that state ends.
	# Feel pass v3: a press during hitstun buffers the same way.
	# D31: a press during the posture-break stagger buffers the same way.
	# D34: the ATTACK case is its own branch setting the finite constant,
	# like press_attack / press_dash / press_heal on theirs. It used to
	# share the line below, whose _state_time_left() has no ATTACK case
	# and returns INF, so that buffer never decayed (the D32 finding).
	if state == State.ATTACK:
		if _attack_time_left() <= Cfg.INPUT_BUFFER:
			guard_buffer = Cfg.INPUT_BUFFER
	elif state == State.DASH or state == State.HITSTUN or state == State.RECOIL \
			or state == State.STAGGERED:
		guard_buffer = maxf(Cfg.INPUT_BUFFER, _state_time_left())


## Seconds until the current swing ends (windup + active + recover), read
## before this frame's tick like every poll.
func _attack_time_left() -> float:
	var times := _swing_phase_times()
	return times.x + times.y + times.z - swing_time


## Seconds until the committed guard / dash / hitstun ends (the input buffer's
## tail).
func _state_time_left() -> float:
	match state:
		State.GUARD:
			# D29: the guard has no total any more; the only timed span left
			# is the deflect window, and the window is what the in-window
			# buffer paths measure against (they fire the tick it ends).
			return Cfg.DEFLECT_WINDOW - guard_age
		State.DASH:
			return Cfg.DASH_TIME - state_time
		State.HITSTUN:
			return Cfg.HITSTUN - state_time
		State.RECOIL:
			return Cfg.PLAYER_RECOIL_TIME - state_time
		State.STAGGERED:
			# D31: the stagger is a committed state with a known end, so
			# presses buffer against its remaining time like hitstun's.
			return Cfg.PLAYER_BREAK_STAGGER - state_time
		State.DRINK:
			return Cfg.FLASK_DRINK_TIME - state_time
	return INF


## Feel pass v2: swing 0 from IDLE or from a buffered press.
func _start_swing(index: int) -> void:
	swing = index
	swing_time = 0.0
	swing_resolved = false
	swing_whooshed = false
	trail_capped = false
	lunge_t = 0.0
	combo_buffer = 0.0
	trail_mirror = not trail_mirror  # D28: alternate the crescent's mirror per swing
	swing_trail.mirrored = trail_mirror
	_enter(State.ATTACK)


## Feel pass v2: called the tick a committed state ends. A live attack buffer
## starts the next attack (it wins a tie with a guard buffer); a live guard
## buffer raises the guard; a live dash buffer (feel pass v3) starts the dash
## if the cooldown allows. Nothing else changes: no state ran longer.
func _consume_input_buffers() -> void:
	# D29: a buffered guard is consumed only if the deflect input is still
	# held at this tick (a guard is a hold now, not a tap). A tap that ended
	# before its state did drops the buffer here, before priority runs, so
	# the dash and heal buffers below keep their chances.
	if guard_buffer > 0.0 and not Input.is_action_pressed("deflect"):
		guard_buffer = 0.0
	if attack_buffer > 0.0:
		attack_buffer = 0.0
		guard_buffer = 0.0
		dash_buffer = 0.0
		heal_buffer = 0.0
		_start_swing(0)
	elif guard_buffer > 0.0:
		guard_buffer = 0.0
		dash_buffer = 0.0
		heal_buffer = 0.0
		guard_age = 0.0
		_enter(State.GUARD)
	elif dash_buffer > 0.0:
		dash_buffer = 0.0
		heal_buffer = 0.0
		if dash_cooldown <= 0.0:
			_start_dash()
	elif heal_buffer > 0.0:
		# Feel pass v8 (D18): the flask consumes LAST - it is the longest
		# commitment on the kit, so it never steals a combat answer.
		heal_buffer = 0.0
		if flask_charges > 0:
			_start_drink()


## The timer exit of a committed state (guard, dash, attack): back to IDLE,
## then a buffered press takes over at once.
func _end_action() -> void:
	_enter(State.IDLE)
	_consume_input_buffers()


## D29: the release that ends a held guard is the deflect input's LEVEL,
## polled inside the GUARD tick (see _tick_state), so a release swallowed by
## a deflect's hitstop is caught on the first unfrozen tick - the D10
## stuck-guard fix carries over to the hold model. This API twin of
## press_guard stays a deliberate no-op: the input level is the only
## release signal, and the suite's historical calls remain harmless.
func release_guard() -> void:
	pass


func press_dash() -> void:
	# D41: a combat press during the drink cuts it short first; the
	# press then resolves exactly as it would from IDLE (see
	# _cut_drink_short).
	if state == State.DRINK:
		_cut_drink_short()
	match state:
		State.IDLE:
			if dash_cooldown > 0.0:
				return
			_start_dash()
			return
		State.GUARD:
			# Feel pass v4 (D14): past the deflect window the dash cancels the
			# guard at once - the dash IS the answer to the sweep, and a
			# player who has just deflected must not wait out the guard to
			# move. Inside the window the buffered path stays.
			# D29: past the window with the dash still cooling down, the press
			# now buffers at the standard window instead of being refused; it
			# fires if the cooldown ends inside the buffer (the GUARD tick
			# watches for that), and the guard does NOT end for a dash that
			# never fires.
			if guard_age > Cfg.DEFLECT_WINDOW:
				if dash_cooldown > 0.0:
					dash_buffer = Cfg.DASH_BUFFER
					return
				_cancel_guard()
				_start_dash()
				return
			dash_buffer = maxf(Cfg.DASH_BUFFER, _state_time_left())
		# Feel pass v3 (D13): the dash is buffered from hitstun, an attack's
		# recovery tail or the guard's deflect window, and consumed when that
		# state ends (below the attack and guard buffers). D29: from the guard
		# the lead is the window only - the buffered dash fires the tick the
		# window ends, not at some later guard end.
		State.HITSTUN, State.RECOIL, State.STAGGERED:
			dash_buffer = maxf(Cfg.DASH_BUFFER, _state_time_left())
		State.ATTACK:
			if _attack_time_left() <= Cfg.DASH_BUFFER:
				dash_buffer = Cfg.DASH_BUFFER


## Feel pass v4 (D14): the guard cancel - drops a live guard for an immediate
## attack or dash and clears every pending input buffer, so a press buffered
## inside the window cannot fire a second action when the new one ends.
func _cancel_guard() -> void:
	attack_buffer = 0.0
	guard_buffer = 0.0
	dash_buffer = 0.0
	heal_buffer = 0.0


## Feel pass v3: the dash start, shared by the direct press and the buffered
## consumption. Sets the i-frames, the ghost schedule and the whoosh.
func _start_dash() -> void:
	var dir := _move_input()
	if dir == Vector2.ZERO:
		dir = _facing_dir()
	dash_dir = dir
	dash_cooldown = Cfg.DASH_COOLDOWN
	invulnerable = true
	ghosts_spawned = 0
	Sfx.play_from(get_tree(), "whoosh_dash")
	_enter(State.DASH)


## Feel pass v8 (D18): the flask press, on the same trusted path as the
## combat presses (polled in _poll_input, so a press inside a hitstop is
## captured too). From IDLE it drinks at once; from a committed state it
## buffers like the dash (the tail of an attack, or the remaining time of a
## guard / dash / hitstun / recoil / stagger) and fires when that state ends.
## At zero charges the press does nothing at all.
func press_heal() -> void:
	if dead or flask_charges <= 0:
		return
	match state:
		State.IDLE:
			_start_drink()
		State.ATTACK:
			if _attack_time_left() <= Cfg.INPUT_BUFFER:
				heal_buffer = Cfg.INPUT_BUFFER
		State.GUARD:
			# D29, per the guard-overhaul spec's recommendation, and
			# approved by the CEO as part of D41: past the window the
			# heal press cancels the hold into the drink at once - the
			# flask is a survival action
			# and waiting out a hold the player is choosing to end is dead
			# time. Inside the window the press buffers like the other
			# in-window presses and fires the tick the window ends.
			if guard_age > Cfg.DEFLECT_WINDOW:
				_cancel_guard()
				_start_drink()
			else:
				heal_buffer = maxf(Cfg.INPUT_BUFFER, _state_time_left())
		State.DASH, State.HITSTUN, State.RECOIL, State.STAGGERED:
			heal_buffer = maxf(Cfg.INPUT_BUFFER, _state_time_left())


## The drink starts: the charge is spent NOW (D18), so a hit that interrupts
## the drink has already cost the charge; only the heal not yet drunk is lost.
func _start_drink() -> void:
	flask_charges -= 1
	drink_healed = 0.0
	# Feel pass v9 (D19): the flask raise cue, once per drink start.
	Sfx.play_from(get_tree(), "flask_raise")
	_enter(State.DRINK)


## D41: the drink cut short by a combat press (attack, guard or dash).
## The charge was spent at drink start (D18) and is not refunded; the
## heal already delivered stays delivered, because healing lands per
## tick and there is nothing to claw back; flask_done does not fire -
## the cue belongs to a drink that completes (INV-27). Enters IDLE
## directly, NOT through _end_action: the cutting press is the action
## that follows, and buffer consumption here would let a stale buffer
## fire ahead of it.
func _cut_drink_short() -> void:
	_enter(State.IDLE)


## The lock-on press (D54): with no lock held it acquires the nearest
## targetable enemy, as before; with a lock held it CYCLES to the next
## targetable enemy instead of releasing (see cycle_lock_target), and
## releases only when there is no other target to cycle to. One press on
## every device: Tab, MMB and RB all ride the lock_on action, so the
## input map is unchanged.
func toggle_lock_on() -> void:
	if lock_on_target != null and is_instance_valid(lock_on_target) and not lock_on_target.dead:
		cycle_lock_target()
		return
	lock_on_target = _nearest_enemy(Cfg.LOCKON_RANGE)


## D54: move the held lock to the next targetable enemy. Candidates are
## the other targetable enemies inside LOCKON_RANGE, ordered by bearing
## around the player: the winner holds the smallest clockwise step
## (increasing plane angle, wrapped into [0, TAU)) from the current
## target's bearing, so repeated presses walk the lock around the group
## and a full round returns to the first target. An enemy standing on
## the current bearing steps 0 and wins first; equal steps tie-break by
## distance, then by tree order, so the order is deterministic.
## Untargetable enemies are skipped through is_targetable(), exactly as
## acquisition skips them (D49). When no other targetable enemy is in
## range the lock drops to null: the press is then the release, which
## keeps the single-enemy toggle bit-identical to its pre-D54 form.
func cycle_lock_target() -> void:
	if lock_on_target == null or not is_instance_valid(lock_on_target):
		return
	var origin := angle_to(lock_on_target)
	var best: Combatant = null
	var best_step := 0.0
	var best_dist := 0.0
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Combatant
		if enemy == null or enemy == lock_on_target or not enemy.is_targetable():
			continue
		var dist := distance_to(enemy)
		if dist > Cfg.LOCKON_RANGE:
			continue
		var step := wrapf(angle_to(enemy) - origin, 0.0, TAU)
		if best == null or step < best_step or (step == best_step and dist < best_dist):
			best = enemy
			best_step = step
			best_dist = dist
	lock_on_target = best


# -- state machine ------------------------------------------------------------

func _enter(next: State) -> void:
	state = next
	state_time = 0.0
	if next != State.DASH:
		invulnerable = false  # i-frames belong to DASH alone; never leak into another state
	if next == State.DEAD:
		body.modulate = DEAD_BODY_MODULATE


func _tick_state(delta: float) -> void:
	state_time += delta
	_bind_streak_enemies()  # feel pass v8: wire any newly spawned enemy into the streak
	dash_cooldown = maxf(0.0, dash_cooldown - delta)
	if _regrip_left > 0.0:
		_regrip_left = maxf(0.0, _regrip_left - delta)  # D29: the re-grip grace span runs down
	if combo_buffer > 0.0:
		combo_buffer = maxf(0.0, combo_buffer - delta)
	if lock_on_target != null and (not is_instance_valid(lock_on_target) or lock_on_target.dead or not lock_on_target.is_targetable()):
		lock_on_target = null  # D49: a target that turns untargetable (a boss across its transition) breaks the lock too
	_tick_deflect_chain(delta)
	match state:
		State.IDLE:
			_update_facing(delta)
			plane += _move_input() * Cfg.PLAYER_MOVE_SPEED * delta
			_clamp_to_arena()
		State.GUARD:
			var prev_age := guard_age
			guard_age += delta
			_update_facing(delta)
			plane += _move_input() * Cfg.PLAYER_MOVE_SPEED * GUARD_MOVE_FRAC * delta
			_clamp_to_arena()
			if not Input.is_action_pressed("deflect"):
				# D29: the release ends the hold. The level is polled here,
				# inside the tick, so a release swallowed by a deflect's
				# hitstop is caught on the first unfrozen tick. A release
				# that ends a block-phase guard arms the re-grip grace; a
				# release inside the window leaves no memory.
				if guard_age > Cfg.DEFLECT_WINDOW:
					_regrip_age = guard_age
					_regrip_left = Cfg.GUARD_RENEWAL_BUFFER
				else:
					_regrip_age = -1.0
					_regrip_left = 0.0
				_end_action()
			elif prev_age < Cfg.DEFLECT_WINDOW and guard_age >= Cfg.DEFLECT_WINDOW \
					and (attack_buffer > 0.0 or dash_buffer > 0.0 or heal_buffer > 0.0):
				# D29: a press buffered inside the window fires the tick the
				# window ends, and the guard ends then even if the button is
				# still held (D14's split, re-based from the old guard end
				# to the window's end).
				_end_action()
			elif guard_age > Cfg.DEFLECT_WINDOW and dash_buffer > 0.0 and dash_cooldown <= 0.0:
				# D29: a dash pressed in the block phase while its cooldown
				# was running fires the tick the cooldown ends inside its
				# buffer; a dash that never fires never ends the guard.
				_end_action()
		State.ATTACK:
			_tick_attack(delta)
		State.DASH:
			invulnerable = state_time < Cfg.DASH_IFRAME
			# Feel pass v3 (D13): the dash eases out over its final tail so the
			# stop is not a wall. Displacement steps through the exact integral
			# of the eased profile (the lunge's trick), so the covered distance
			# is still exactly DASH_SPEED * DASH_TIME and the i-frame window is
			# untouched.
			var u0 := clampf((state_time - delta) / Cfg.DASH_TIME, 0.0, 1.0)
			var u1 := clampf(state_time / Cfg.DASH_TIME, 0.0, 1.0)
			plane += dash_dir * (Cfg.DASH_SPEED * Cfg.DASH_TIME) * (_dash_ease_frac(u1) - _dash_ease_frac(u0))
			_clamp_to_arena()
			while ghosts_spawned < Cfg.DASH_GHOSTS \
					and state_time >= float(ghosts_spawned) * Cfg.DASH_GHOST_INTERVAL:
				_spawn_dash_ghost()
				ghosts_spawned += 1
			if state_time >= Cfg.DASH_TIME:
				invulnerable = false
				_end_action()
		State.HITSTUN:
			if state_time >= Cfg.HITSTUN:
				# Feel pass v3: through _end_action so buffered attack / guard /
				# dash presses fire the tick the stagger ends.
				_end_action()
		State.RECOIL:
			# Feel pass v8 (D18): the deflect recoil - a short open state
			# after the dummy turns a swing back. Through _end_action like
			# hitstun, so a press buffered during it still answers the riposte.
			if state_time >= Cfg.PLAYER_RECOIL_TIME:
				_end_action()
		State.DRINK:
			# Feel pass v8 (D18): the flask drink, healing evenly across
			# Cfg.FLASK_DRINK_TIME. D41: the drink is mobile - movement
			# integrates at full speed for the whole drink (facing does
			# not update; the Section 3 facing rule is unchanged). A
			# combat press cuts the drink in the press handlers (see
			# _cut_drink_short); a hit leaves the state through _on_hit;
			# both keep only the heal already delivered.
			plane += _move_input() * Cfg.PLAYER_MOVE_SPEED * delta
			_clamp_to_arena()
			if drink_healed < Cfg.FLASK_HEAL:
				var amount := minf(Cfg.FLASK_HEAL / Cfg.FLASK_DRINK_TIME * delta, Cfg.FLASK_HEAL - drink_healed)
				drink_healed += amount
				var new_hp := minf(hp + amount, max_hp)
				if not is_equal_approx(new_hp, hp):
					hp = new_hp
					hp_changed.emit(hp, max_hp)
			if state_time >= Cfg.FLASK_DRINK_TIME:
				# Feel pass v9 (D19): the completion tick - only an
				# uninterrupted drink reaches this line (an interrupt
				# leaves DRINK through _on_hit instead).
				Sfx.play_from(get_tree(), "flask_done")
				_end_action()
		State.STAGGERED:
			if state_time >= Cfg.PLAYER_BREAK_STAGGER:
				posture = Cfg.POSTURE_BREAK_RESET_FRAC * max_posture
				broken = false
				posture_changed.emit(posture, max_posture, broken)
				unbroken.emit()
				# D31: out through _end_action like hitstun and recoil, so
				# a press buffered during the stagger fires on this tick.
				_end_action()
		State.DEATHBLOW_EXEC:
			if state_time >= DEATHBLOW_EXEC_TIME:
				_enter(State.IDLE)
		State.DEAD:
			pass
	# Feel pass v2: the input buffers decay AFTER the state logic, so a press
	# that landed in a recovery tail is still live on the very tick its state
	# ends (the dash is exactly INPUT_BUFFER long; decaying first would drop a
	# press made on its first frame by one tick).
	attack_buffer = maxf(0.0, attack_buffer - delta)
	guard_buffer = maxf(0.0, guard_buffer - delta)
	dash_buffer = maxf(0.0, dash_buffer - delta)
	heal_buffer = maxf(0.0, heal_buffer - delta)


## Feel pass v2: the deflect chain window. The counter survives a gap of up to
## Cfg.DEFLECT_CHAIN_WINDOW since the last deflect, then resets.
func _tick_deflect_chain(delta: float) -> void:
	if deflect_chain <= 0:
		return
	deflect_chain_time += delta
	if deflect_chain_time > Cfg.DEFLECT_CHAIN_WINDOW:
		deflect_chain = 0
		deflect_chain_time = 0.0


## Spark scale and cue pitch of the current deflect chain step: 1.0 on the
## first deflect, +Cfg.DEFLECT_CHAIN_STEP per further step, capped at
## Cfg.DEFLECT_CHAIN_CAP steps.
func deflect_chain_scale() -> float:
	if deflect_chain <= 0:
		return 1.0
	return 1.0 + Cfg.DEFLECT_CHAIN_STEP * float(deflect_chain - 1)


func _update_facing(delta: float) -> void:
	if lock_on_target != null and is_instance_valid(lock_on_target) and not lock_on_target.dead:
		facing_angle = lerp_angle(facing_angle, angle_to(lock_on_target), clampf(Cfg.LOCKON_TURN_RATE * delta, 0.0, 1.0))
		return
	if state == State.GUARD:
		# Feel pass v1: soft threat tracking while guarding (see GUARD_THREAT_*).
		var threat := _guard_threat()
		if threat != null:
			facing_angle = lerp_angle(facing_angle, angle_to(threat), clampf(GUARD_TRACK_RATE * delta, 0.0, 1.0))
			return
	# D3 gamepad: a deflected right stick owns the facing, snapped to the stick
	# angle (atan2) the way the cursor aims instantly. Mouse motion flips
	# aim_device back to CURSOR in _input; a centred stick then keeps its last
	# angle until the cursor moves again.
	var aim := _pad_aim()
	if aim != Vector2.ZERO:
		aim_device = AimDevice.PAD
		facing_angle = aim.angle()
		return
	if aim_device == AimDevice.PAD:
		return
	facing_angle = (Iso.to_plane(get_global_mouse_position()) - plane).angle()


func _tick_attack(delta: float) -> void:
	_update_facing(delta)
	swing_time += delta
	var times := _swing_phase_times()
	if swing_time < times.x:
		return  # windup
	if swing_time < times.x + times.y:
		if not swing_whooshed:
			swing_whooshed = true
			# Feel pass v2: the attacker-side whoosh lands at active-phase entry
			# (was at windup entry), pitched and sized by the swing's weight.
			Sfx.play_from(get_tree(), "whoosh_heavy" if swing == 2 else "whoosh_light")
		var t := clampf((swing_time - times.x) / times.y, 0.0, 1.0)
		if not swing_resolved and t >= Cfg.STRIKE_RESOLVE_FRAC:
			# D10: the hit lands mid-swing, 45% into the active phase (never at
			# animation start).
			swing_resolved = true
			_resolve_swing()
		if state == State.ATTACK:
			_show_swing_trail(t)  # the deathblow path draws its own arc instead
			# Feel pass v1: eased lunge. d(t) = total * (1 - (1 - t)^2), i.e. the
			# speed 2 * total * (1 - t) / active starts high and is exactly 0 at
			# the end of the window. Stepped as the exact integral over this
			# frame so the total lands on PLAYER_ATTACK_LUNGE_DIST[swing] at any
			# frame rate (the raw per-frame velocity undershoots by up to 10%).
			var speed := float(Cfg.PLAYER_ATTACK_LUNGE_DIST[swing]) * (_lunge_ease_out(t) - _lunge_ease_out(lunge_t)) / delta
			plane += _facing_dir() * speed * delta
			lunge_t = t
			_clamp_to_arena()
		return
	# Recover: committed until the swing's full length (spec recover time). A
	# buffered press chains the next swing (cancels the recovery); otherwise
	# the attack ends once the recover time has elapsed.
	if not trail_capped:
		# Feel pass v2: the active phase ends between ticks (its last frame lands
		# at t < 1), so finish the sweep here: the ribbon's final shape is the
		# whole real hitbox arc, and its fade starts from full on the next tick.
		trail_capped = true
		_show_swing_trail(1.0)
	if combo_buffer > 0.0 and swing < 2:
		swing += 1
		swing_time = 0.0
		swing_resolved = false
		swing_whooshed = false
		trail_capped = false
		lunge_t = 0.0
		combo_buffer = 0.0
		trail_mirror = not trail_mirror  # D28: a chained swing is a new swing for the mirror
		swing_trail.mirrored = trail_mirror
	elif swing_time >= times.x + times.y + times.z:
		_end_action()


func _resolve_swing() -> void:
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Combatant
		if enemy == null or enemy.dead:
			continue
		var dist := distance_to(enemy)
		if dist > Cfg.PLAYER_ATTACK_RANGE:
			continue
		if absf(angle_difference(facing_angle, angle_to(enemy))) > Cfg.PLAYER_ATTACK_ARC_RAD:
			continue
		if enemy.is_deathblow_ready() and dist <= Cfg.DEATHBLOW_RANGE:
			# Feel pass v2: the deathblow shake tier fires once, here, at the
			# beat's owner (the DEATHBLOW_EXEC timer below); the zoom punch
			# rides the same state in _update_camera_zoom.
			CameraShake.shake(get_tree(), "deathblow")
			_build_deathblow_arc()
			_enter(State.DEATHBLOW_EXEC)
			enemy.execute_deathblow()
			return
		enemy.take_strike(Cfg.PLAYER_ATTACK_DAMAGE[swing], Cfg.PLAYER_ATTACK_GUARD_POSTURE[swing], self, swing == 2)
		return


# -- Combatant overrides ------------------------------------------------------

func _resolve_guard(attacker_bearing: float, attacker: Combatant, kind: String) -> String:
	if state != State.GUARD:
		return "none"
	if kind == "thrust":
		# D25 (superseding moveset v1): perilous. A thrust is never deflected,
		# blocked, or countered by a guard, whatever the guard age: a raised
		# guard eats it whole. The Mikiri counter belongs to the dash
		# (_resolve_dash below), not to this answer.
		return "none"
	if kind == "sweep":
		return "none"  # unblockable and undeflectable (Combatant.take_strike forces this too)
	var frontal := absf(angle_difference(facing_angle, attacker_bearing)) <= Cfg.GUARD_ARC_RAD
	if not frontal and attacker != null:
		frontal = attacker == lock_on_target
	if not frontal:
		return "none"
	if guard_age <= Cfg.DEFLECT_WINDOW:
		return "deflect"
	return "block"


## D25: the Mikiri counter. A thrust resolving while the player dashes
## INTO it is stomped: the dash direction must point at the attacker (the
## dot with the direction to the attacker above Cfg.MIKIRI_DASH_DOT:
## within 60 degrees of straight at them; a straight dash scores 1.0, the
## 45-degree diagonal 0.71, perpendicular 0.0, away negative). Consulted
## before the i-frame miss, so a qualifying dash counters instead of
## whiffing; the window is the whole DASH state, not only the i-frames.
## Thrust only: sweeps and stabs earn no counter here.
func _resolve_dash(attacker: Combatant, kind: String) -> String:
	if kind != "thrust" or state != State.DASH or attacker == null:
		return ""
	var to_attacker := attacker.plane - plane
	if to_attacker.length() < 0.001 or dash_dir == Vector2.ZERO:
		return ""
	return "mikiri" if dash_dir.dot(to_attacker.normalized()) > Cfg.MIKIRI_DASH_DOT else ""


func is_guarding() -> bool:
	return state == State.GUARD


func _on_posture_break() -> void:
	_enter(State.STAGGERED)


## Feel pass v8 (D18): this player's swing was deflected (the dummy's guard
## escalation). The swing ends in a recoil: a short open state the riposte
## attacks into. A posture break from the same deflect charge is the bigger
## punish and wins (the state is already STAGGERED by then).
func _on_deflected() -> void:
	if state == State.ATTACK and not broken and not dead:
		_enter(State.RECOIL)


## Feel pass v8 (D18): the death resets the live streak and refills the
## flask, so the retry starts whole. The best streak is run record and stays.
## D37: held Prana charges clear on the same rule.
func _on_own_death() -> void:
	kill_streak = 0
	flask_charges = Cfg.FLASK_CHARGES
	prana_charges = 0


## D37: a deflect resolved against this player pays one Prana charge
## (fired from Combatant.take_strike's deflect branch only, INV-57),
## capped at Cfg.PRANA_MAX. Blocks and Mikiri counters pay nothing: they
## never reach this hook, by the CEO's clarified scope.
func _on_defense_reward(_kind: String) -> void:
	prana_charges = mini(prana_charges + 1, Cfg.PRANA_MAX)


## Feel pass v8 (D18): every enemy's death (deathblow or HP kill alike -
## both are defeats the player earned) extends the streak. Wired lazily per
## enemy, like the dummy's phase binding, because spawn order varies; a
## respawning enemy is the same node and stays wired.
func _bind_streak_enemies() -> void:
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Combatant
		if enemy == null or _streak_bound_ids.has(enemy.get_instance_id()):
			continue
		_streak_bound_ids.append(enemy.get_instance_id())
		enemy.died.connect(_on_enemy_died_streak)


func _on_enemy_died_streak() -> void:
	kill_streak += 1
	best_streak = maxi(best_streak, kill_streak)


func _on_hit(_damage: float) -> void:
	# Feel pass v2: the HP-damage hit flash is Cfg.HIT_FLASH_TIME (0.08 s, was
	# the 0.1 s contact flash of deflects); applied at once because hitstop
	# skips _physics_process, so the white body shows through the freeze.
	body_flash_time = Cfg.HIT_FLASH_TIME
	_apply_body_flash()
	if dead:
		_enter(State.DEAD)
	elif state == State.STAGGERED:
		pass  # a staggered guard stays broken until the stagger runs out
	else:
		_enter(State.HITSTUN)


func _posture_decay_rate() -> float:
	return Cfg.PLAYER_POSTURE_DECAY


func _posture_pause_time() -> float:
	return Cfg.PLAYER_POSTURE_PAUSE


## Feel pass v2: the deflect and mikiri cues step up along the deflect chain.
func _cue_pitch(kind: String) -> float:
	if kind == "deflect" or kind == "mikiri":
		return deflect_chain_scale()
	return 1.0


# -- helpers ------------------------------------------------------------------

func _swing_phase_times() -> Vector3:
	return Vector3(Cfg.PLAYER_ATTACK_WINDUP[swing], Cfg.PLAYER_ATTACK_ACTIVE[swing], Cfg.PLAYER_ATTACK_RECOVER[swing])


func _facing_dir() -> Vector2:
	return Vector2(cos(facing_angle), sin(facing_angle))


func _clamp_to_arena() -> void:
	plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)


## Ease-out lunge displacement curve, normalized to 1 at t = 1.
static func _lunge_ease_out(t: float) -> float:
	return 1.0 - (1.0 - t) * (1.0 - t)


## Ease-in-out (sine), 0 at t = 0 and 1 at t = 1: the blade's recover.
static func _ease_in_out(t: float) -> float:
	return 0.5 - 0.5 * cos(PI * t)


## Feel pass v3 (D13): normalized displacement of the eased dash at progress u.
## Constant speed for the first (1 - DASH_EASE_TIME / DASH_TIME) of the run,
## then a linear ramp to 0 across the ease tail. The whole profile is scaled
## by 1 / (1 - tail/2) so its integral stays exactly 1: the eased dash covers
## the same DASH_SPEED * DASH_TIME distance the straight run did.
static func _dash_ease_frac(u: float) -> float:
	var tail := Cfg.DASH_EASE_TIME / Cfg.DASH_TIME
	var straight := 1.0 - tail
	var k := 1.0 / (1.0 - tail * 0.5)
	if u <= straight:
		return u * k
	return k * (straight + ((u - u * u * 0.5) - (straight - straight * straight * 0.5)) / tail)


## Nearest living enemy inside GUARD_THREAT_RANGE whose bearing lies within
## GUARD_THREAT_ARC_RAD of the current facing, or null (cursor keeps control).
func _guard_threat() -> Combatant:
	var best: Combatant = null
	var best_dist := GUARD_THREAT_RANGE
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Combatant
		if enemy == null or enemy.dead:
			continue
		var dist := distance_to(enemy)
		if dist > best_dist:
			continue
		if absf(angle_difference(facing_angle, angle_to(enemy))) > GUARD_THREAT_ARC_RAD:
			continue
		best_dist = dist
		best = enemy
	return best


func _nearest_enemy(max_range: float) -> Combatant:
	var best: Combatant = null
	var best_dist := max_range
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Combatant
		if enemy == null or not enemy.is_targetable():
			continue  # D49: the dead and the untargetable are never picked
		var dist := distance_to(enemy)
		if dist <= best_dist:
			best_dist = dist
			best = enemy
	return best


func _arc_points(center_angle: float, half_span_deg: float, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in ARC_STEPS + 1:
		var a := center_angle + deg_to_rad(lerpf(-half_span_deg, half_span_deg, float(k) / float(ARC_STEPS)))
		pts.append(Iso.project_dir(a) * radius)
	return pts


# -- presentation -------------------------------------------------------------

## D54: the marker is present exactly while a lock is held: bound to
## the locked enemy (and reseated on its position) on every visual
## tick, cleared on the first tick the lock is gone, however it ended
## (a release, a death, a target turning untargetable, D49).
func _update_lock_on_marker() -> void:
	if lock_on_marker == null:
		return
	if lock_on_target != null and is_instance_valid(lock_on_target):
		lock_on_marker.bind(lock_on_target)
	else:
		lock_on_marker.clear()


func _update_visuals(delta: float) -> void:
	_update_lock_on_marker()
	sword.points = PackedVector2Array([SWORD_PIVOT, SWORD_PIVOT + Iso.project_dir(_sword_angle()) * SWORD_LENGTH])
	_update_body_flash(delta)
	_update_swing_trail(delta)
	_update_guard_arc()
	_update_deathblow_arc()
	_update_camera_zoom(delta)


## Feel pass v2: the deathblow zoom punch. The DEATHBLOW_EXEC state timer owns
## the beat (no global hitstop): the zoom eases from Cfg.CAMERA_ZOOM up to
## Cfg.CAMERA_ZOOM_DEATHBLOW over the first ZOOM_PUNCH_FRAC of the beat and
## holds there until the beat ends, then eases back (a rate that shrinks with
## the remaining punch, so it leaves fast and settles) and lands exactly on
## the resting zoom.
## Feel pass v3: the deflect zoom kick rides the same camera: a small pulse to
## Cfg.CAMERA_ZOOM_DEFLECT rising over ZOOM_KICK_RISE and easing back over
## ZOOM_KICK_FALL. Never overlaps the deathblow punch (different states); if
## it somehow did, the punch wins and the kick sits on top of it.
func _update_camera_zoom(delta: float) -> void:
	if state == State.DEATHBLOW_EXEC:
		var t := clampf(state_time / (DEATHBLOW_EXEC_TIME * ZOOM_PUNCH_FRAC), 0.0, 1.0)
		zoom_t = _lunge_ease_out(t)
	elif zoom_t > 0.0:
		zoom_t = maxf(0.0, zoom_t - delta * (0.5 + zoom_t) / ZOOM_EASE_BACK)
	var kick := 0.0
	if kick_time > 0.0:
		kick_time = maxf(0.0, kick_time - delta)
		var risen := (Cfg.ZOOM_KICK_RISE + Cfg.ZOOM_KICK_FALL) - kick_time
		if risen <= Cfg.ZOOM_KICK_RISE:
			kick = _lunge_ease_out(risen / Cfg.ZOOM_KICK_RISE)
		else:
			kick = pow(kick_time / Cfg.ZOOM_KICK_FALL, 1.5)
	var base := lerpf(Cfg.CAMERA_ZOOM, Cfg.CAMERA_ZOOM_DEATHBLOW, zoom_t)
	cam.zoom = Vector2.ONE * lerpf(base, Cfg.CAMERA_ZOOM_DEFLECT, kick)


func _sword_angle() -> float:
	if state != State.ATTACK:
		return facing_angle
	var times := _swing_phase_times()
	var offset_deg := 0.0
	if swing_time < times.x:
		# Feel pass v3 (D13): anticipation. The blade eases OUT to the cocked
		# angle over the first WINDUP_HOLD_FRAC of the windup and HOLDS there
		# for the rest - the readable draw-back beat. The endpooint (and the
		# strike that follows) is unchanged.
		var u := clampf(swing_time / times.x, 0.0, 1.0)
		if u <= Cfg.WINDUP_HOLD_FRAC:
			offset_deg = lerpf(0.0, WINDUP_COCK_DEG, _lunge_ease_out(u / Cfg.WINDUP_HOLD_FRAC))
		else:
			offset_deg = WINDUP_COCK_DEG
	elif swing_time < times.x + times.y:
		offset_deg = lerpf(WINDUP_COCK_DEG, STRIKE_END_DEG, _lunge_ease_out((swing_time - times.x) / times.y))
	else:
		offset_deg = lerpf(STRIKE_END_DEG, 0.0, _ease_in_out(clampf((swing_time - times.x - times.y) / times.z, 0.0, 1.0)))
	return facing_angle + deg_to_rad(offset_deg)


func _update_body_flash(delta: float) -> void:
	body_flash_time = maxf(0.0, body_flash_time - delta)
	_apply_body_flash()

## Pushes the flash state onto the body immediately. The hit handlers call this
## too: hitstop skips _physics_process and the player ticks before the dummy,
## so a strike landing on the player would otherwise not show its flash until
## the freeze ends.
func _apply_body_flash() -> void:
	if dead:
		body.modulate = DEAD_BODY_MODULATE
	elif body_flash_time > 0.0:
		body.modulate = BODY_FLASH_MODULATE
	else:
		body.modulate = Color.WHITE

## Visual truth (feel pass v2): the ribbon along the swing arc, revealed from
## the swing's start edge toward its end edge as the active phase progresses
## (t = 0..1). A full t is exactly the real hitbox: PLAYER_ATTACK_RANGE x
## PLAYER_ATTACK_ARC_RAD around the facing, as a band along the blade tip.
## D28: the reveal takes the blade's EASED progress (_sword_angle sweeps
## ease-out over the same window), so the crescent's front tracks the blade
## instead of lagging it on a linear clock.
func _show_swing_trail(t: float) -> void:
	var outer := Cfg.PLAYER_ATTACK_RANGE * Cfg.TILE_PX
	swing_trail.reveal_arc(facing_angle, Cfg.PLAYER_ATTACK_ARC_RAD, outer * SwingTrail.RIBBON_INNER_FRAC, outer, _lunge_ease_out(clampf(t, 0.0, 1.0)), SwingTrail.NORMAL_COLOR)


func _update_swing_trail(delta: float) -> void:
	swing_trail.tick(delta)  # holds while revealed this frame, then fades over Cfg.SWING_TRAIL_FADE

## Contact spark at the screen-space midpoint between the deflecting player
## and the shoved attacker. One short-lived node per deflect, scaled by the
## deflect chain step (feel pass v2).
## D26: the authored deflect burst sprite (SpriteFx), on the same seat and
## tracking contract; its physics-ticked age honors hitstop, which the
## code-drawn spark's never did.
func _spawn_deflect_spark(attacker: Combatant) -> void:
	var host := get_parent()
	if host == null or attacker == null or not is_instance_valid(attacker):
		return
	var spark := SpriteFx.make("deflect")
	spark.name = "DeflectSpark"
	spark.scale = Vector2.ONE * deflect_chain_scale()
	# Feel pass v10 (D20): the spark rides the live midpoint of the two
	# fighters (SpriteFx.track_a / track_b).
	spark.track_a = self
	spark.track_b = attacker
	host.add_child(spark)
	spark.global_position = (global_position + attacker.global_position) * 0.5


func _update_guard_arc() -> void:
	guard_arc.visible = state == State.GUARD
	if not guard_arc.visible:
		return
	guard_arc.points = _arc_points(facing_angle, GUARD_ARC_HALF_SPAN_DEG, GUARD_ARC_RADIUS)
	# Bright white while inside the deflect window, dim yellow once the press has aged into a block.
	guard_arc.modulate = Color.WHITE if guard_age <= Cfg.DEFLECT_WINDOW else GUARD_DIM_COLOR


func _build_deathblow_arc() -> void:
	var pts := _arc_points(facing_angle, DEATHBLOW_ARC_HALF_SPAN_DEG, DEATHBLOW_ARC_OUTER)
	pts.append_array(_arc_points(facing_angle, -DEATHBLOW_ARC_HALF_SPAN_DEG, DEATHBLOW_ARC_INNER))
	deathblow_arc.polygon = pts


func _update_deathblow_arc() -> void:
	deathblow_arc.visible = state == State.DEATHBLOW_EXEC
	if deathblow_arc.visible:
		deathblow_arc.modulate = Color(1.0, 1.0, 1.0, clampf(1.0 - state_time / DEATHBLOW_EXEC_TIME, 0.0, 1.0))


func _on_strike_resolved(kind: String, attacker: Combatant, _defender: Combatant) -> void:
	# Feel pass v2: the camera shake is fired per tier from Combatant.take_strike
	# (every resolution, whoever the defender), not from here.
	if kind == "deflect" or kind == "mikiri":
		# Feel pass v2: the deflect chain. This handler runs before the base
		# class's cue (connected first in _ready), so the pitch below already
		# reads the stepped-up chain. Mikiri counts as a deflect for the chain.
		if deflect_chain > 0 and deflect_chain_time <= Cfg.DEFLECT_CHAIN_WINDOW:
			deflect_chain = mini(deflect_chain + 1, Cfg.DEFLECT_CHAIN_CAP)
		else:
			deflect_chain = 1
		deflect_chain_time = 0.0
	if kind == "deflect":
		body_flash_time = BODY_FLASH_TIME  # feel pass v1: the deflect flashes and sparks at the contact point
		_apply_body_flash()
		_spawn_deflect_spark(attacker)
		# Feel pass v3 (D13): the core verb zoom-kicks the camera.
		kick_time = Cfg.ZOOM_KICK_RISE + Cfg.ZOOM_KICK_FALL
	if kind == "mikiri":
		# Moveset v1: the stomp flashes the player white and bursts a ring at their feet.
		body_flash_time = BODY_FLASH_TIME
		_apply_body_flash()
		_spawn_stomp_flash()
		# D25: the stomp ends the dash that delivered it - the foot plants
		# on the blade and the run stops, so the dash's leftover travel
		# cannot body-shove the dummy past the Mikiri shove (the contact
		# resolution above resolves mid-dash by design).
		if state == State.DASH:
			_enter(State.IDLE)
	if kind == "block":
		# Feel pass v3 (D13): the player's own block sparks warm at the contact.
		_spawn_block_spark(attacker)


## Mikiri stomp flash (moveset v1): the counter effect at the player's own
## feet, scaled by the deflect chain.
## D26: the authored Mikiri sprite - its anchor is the ground pin point,
## so seated on the player it lands where the blade is caught, and it
## rides the player per tick like the ring did.
func _spawn_stomp_flash() -> void:
	var host := get_parent()
	if host == null:
		return
	var spark := SpriteFx.make("mikiri")
	spark.name = "MikiriStomp"
	spark.scale = Vector2.ONE * deflect_chain_scale()
	spark.track_a = self  # feel pass v10 (D20): the effect rides the player's feet
	host.add_child(spark)
	spark.global_position = global_position


## Feel pass v3 (D13): the block contact spark at the blade midpoint, so
## steel-on-steel reads as contact.
## D26: the authored block sheet - it IS the smaller, duller variant, so
## the old tint / 0.6 scale the ring needed no longer apply; the sprite
## renders at authored scale on the same midpoint seat.
func _spawn_block_spark(attacker: Combatant) -> void:
	var host := get_parent()
	if host == null or attacker == null or not is_instance_valid(attacker):
		return
	var spark := SpriteFx.make("block")
	spark.name = "BlockSpark"
	spark.track_a = self  # feel pass v10 (D20): rides the live midpoint
	spark.track_b = attacker
	host.add_child(spark)
	spark.global_position = (global_position + attacker.global_position) * 0.5


## Feel pass v3 (D13): one dash afterimage - a copy of the body polygon fading
## out where the dash passed. Tests count them through the "dash_ghosts" group.
func _spawn_dash_ghost() -> void:
	var host := get_parent()
	if host == null:
		return
	var ghost := DashGhost.new()
	ghost.name = "DashGhost%d" % ghosts_spawned
	ghost.polygon = body.polygon
	ghost.color = body.color
	ghost.modulate = Color(1.0, 1.0, 1.0, DASH_GHOST_ALPHA)
	host.add_child(ghost)
	ghost.global_transform = body.global_transform


## Inner class: the afterimage. Holds its shape for DASH_GHOST_FADE, fades to
## invisible and frees itself.
class DashGhost extends Polygon2D:
	func _ready() -> void:
		add_to_group("dash_ghosts")
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, Cfg.DASH_GHOST_FADE)
		tw.tween_callback(queue_free)
