class_name Mahish
extends MultiPipEnemy
## D51: Mahish, the Buffalo King - the final boss (docs/decisions.md
## D51, spec Section 4.17). pip_count 3 as data; HP 300 as one
## reservoir, posture 100 per pip, decay 4 per s on his own row. He
## fights in the framework's _tick_fighting with his own fight
## states, on a TalaScheduler at a 7-beat cycle (D50) and a KitCaster
## carrying the floor records (D44). His book is three families on
## the shipped swing grammar, the sweep at radius 1.8, the standing
## deflect arm with a two-form riposte, and the charge pair - the
## high charge and the perilous horn-dip, one rectangle told apart
## by head height alone. Phase 2 adds the pair's second half, the
## floor and the korvai; phase 3 is desperation with his guard off
## entirely. The framework's DEAD is terminal: no respawn, no
## summons, no enrage, in any phase.
##
## D55: the tempo and targeting redesign (docs/decisions.md D55).
## The rests and recovers are re-beat-counted, dead time between
## phrases is capped by the dwell budget below, appointments hold
## DECIDE only inside their timeout, the charge runs its line to
## the wall under a capped steering bend, his dash terminates on
## proximity or its travel cap (never at its aim point), his floor
## casts live in his own records on his own cycle gap, and the
## korvai steps to the student and guards its phase 2 count-in.
## No price moved.

enum FightState { DECIDE, ADVANCE, WINDUP, STRIKE, RECOVER, DASH_GATHER, DASH_TRAVEL, RIPOSTE_STEP, CHARGE_CAST, CHARGE_TRAVEL, KORVAI }

const FACE_TURN_RATE := 9.0
const APPROACH_SLACK := 0.5            # tiles beyond strike range that trigger ADVANCE (the dummy's)

## Presentation constants: the dummy's and Taksh's, carried so the
## boss reads in the shipped visual language (his own scene tints
## the body; his head and crown are built in _ready).
const SWORD_PIVOT := Vector2.ZERO
const SWORD_LENGTH := 56.0
const SWORD_TAN := Color(0.82, 0.68, 0.45)
const WINDUP_SWORD_DEG := -50.0
const STRIKE_SWORD_DEG := 60.0
const RECOVER_SWORD_DEG := 80.0
const SWORD_RETURN_RATE_DEG := 240.0
const SWEEP_WINDUP_SWORD_DEG := -120.0
const SWEEP_STRIKE_SWORD_DEG := 240.0
const BODY_FLASH_TIME := 0.1
const BODY_FLASH_MODULATE := Color(3.0, 3.0, 3.0)
const GUARD_RING_RADIUS := 22.0
const GUARD_RING_SEGMENTS := 32
const GUARD_FLASH_COLOR := Color(1.0, 0.25, 0.1, 0.95)
const PRESSURE_RING_COLOR := Color(1.0, 0.6, 0.15, 0.85)
const DEFLECT_RING_COLOR := Color(1.0, 0.85, 0.4)
const STRIKE_FLASH_FADE := 0.12
const STRIKE_FLASH_ALPHA := 0.3
const STRIKE_FLASH_INNER := 10.0
const STRIKE_FLASH_COLOR := Color(1.0, 0.2, 0.2)
const TELEGRAPH_RED := Color(1.0, 0.15, 0.1)
const TELEGRAPH_COLOR := Color(1.0, 0.15, 0.1, 0.6)
const TELEGRAPH_WIDTH := 3.0
const SWEEP_RING_SEGMENTS := 48
const HITBOX_TELEGRAPH_FILL_COLOR := Color(1.0, 0.25, 0.2, 0.30)
const HITBOX_TELEGRAPH_GHOST_COLOR := Color(1.0, 0.25, 0.2, 0.08)
const CHARGE_FILL_COLOR := Color(1.0, 0.25, 0.2, 0.30)
const CHARGE_GHOST_COLOR := Color(1.0, 0.25, 0.2, 0.08)
const CHARGE_DIP_FILL_COLOR := Color(1.0, 0.15, 0.1, 0.45)
const ARC_STEPS := 16
const DEFAULT_WINDUP := 0.4            # only used if WINDUP is forced with no combo loaded
const DELAYED_SWORD_COLOR := Color(1.0, 0.8, 0.3)   # combo D's gold hold read, carried up
const HEAD_FORWARD := 13.0             # px from body centre to the head's seat
const HEAD_REST_Y := -10.0             # px: the shoulder line the head tell is measured against
const HEAD_LOW_Y := 5.0                # px: phase 3's lowered head (the signature)
const CROWN_COLOR := Color(0.95, 0.75, 0.3)
const CROWN_CRACKED_COLOR := Color(0.5, 0.38, 0.18)

## The fiction the encounter layer speaks (boss design 3 and the
## tuning sheet's section 6.2). Carried as data: no phase 3 line
## exists anywhere in the design, so none is invented here (D51).
const INTRO_LINES: Array[String] = [
	"Mahish holds the ford. No pilgrim passes.",
	"His boon made him a law. Break the law.",
]
const CHARGE_LESSON := "Meet the charge. Deflect it."
const DIP_PROMPT := "His head drops. Dash into it."

@export var spawn_plane := Vector2(8, 8)
## Block-punish aggression (the roster dial): 1.0 for the boss.
@export var block_punish_aggression := 1.0
## Dash-attack aggression (the D33 dial): 1.0 for the boss.
@export var dash_attack_aggression := 1.0
## Pressure mode as explicit data (the roster sheet's Requirement
## 5, boss form): a dash owner whose dash retires at a phase
## boundary, and the burst never engages in any phase. His advance
## is MAHISH_MOVE_SPEED in and out of pressure, always.
@export var pressure_mode := "neither"

var fight_state: FightState = FightState.DECIDE:
	set(next):
		fight_state = next
		fight_time = 0.0
		entry_sword_offset = sword_offset
		_on_enter_fight_state(next)
var fight_time := 0.0

var combo: Array = []                  # Array of {"type", "windup", "gap", "heavy"}; one Cfg family row
var swing_index := 0
var phrase_family := ""                # "horn" | "sword" | "delayed" | "sweep" | "riposte" | "dash" | "charge"
var sword_offset := 0.0
var entry_sword_offset := 0.0
var body_flash_time := 0.0
var last_posture := 0.0
var bars: TrainingDummy.DummyBars
var strike_flash_time := 0.0
var strike_flash: Polygon2D
var guard_flash_time := 0.0
var guard_ring: Line2D
var swing_trail: SwingTrail
var trail_mirror := false
var telegraph_fill: Polygon2D
var telegraph_ghost: Polygon2D
var attack_kind := "slash"
var swing_resolved := false
var peril_cooldown := 0.0
var recover_time := Cfg.MAHISH_RECOVER
var recover_override := -1.0           # a priced recover that replaces the family row (the stopped charge)
var sweep_telegraph: Line2D
var danger_mark: Node2D
var perilous_fx: SpriteFx
var _danger_was_shown := false
var head: Polygon2D
var crown: Polygon2D
var charge_ghost: Polygon2D
var charge_fill: Polygon2D
var silhouette_time := 0.0
var _death_presented := false

## Pressure (D17/D18, the dummy's terms): the no-resolution clock
## and its flip. It pauses his decay; it never moves him faster
## (pressure_mode "neither", above).
var pressure := false
var no_resolution_time := 0.0

## Block-punish (D29, the dummy's clock at aggression 1.0).
## Phases 1 and 2 only: phase 3 retires the system with the guard.
var punish_clock := 0.0
var punishing := false
var _punish_clear_time := 0.0

## The deflect arm (phases 1 and 2): the ages (seconds since the
## block) of the counted blocks still inside the sliding window. A
## block is counted where it resolves, which is only ever a
## guarding state: counting in every guarding state is structural.
var counted_blocks: Array[float] = []

## The dash-attack (D33, his overrides D55): the cooldown (from
## dash start, the dummy's idiom) at his own length, the aim point
## (the snapshot destination, re-aimed once at the travel's
## midpoint; it never terminates the travel), the travel's line and
## spent distance, and the roll's arming - per advance entry as
## shipped, and again whenever the cooldown expires (D55).
var dash_cooldown := 0.0
var dash_dest := Vector2.ZERO
var dash_dir := Vector2.ZERO
var dash_traveled := 0.0
var dash_basis := 0.0                  # the initial travel distance the midpoint is read off
var dash_reaimed := false
var dash_roll_armed := true

## The riposte's range form: the step's spent budget.
var riposte_step_traveled := 0.0

## The charge pair. charge_kind is "" | "high" | "dip"; the cast's
## length is fixed at cast start (the teaching rule reads the use
## counts); the travel locks its anchor and direction at cast end
## and resolves at most once.
var _vis_fall := 1
## D56: the pip transition the current FALL/RISE wears (fall1/rise1, fall2/rise2).
var charge_kind := ""
var charge_cast_time := 0.0
var charge_anchor := Vector2.ZERO
var charge_dir := Vector2.ZERO
var charge_travel_dist := 0.0          # the travel's cap (D55: MAHISH_CHARGE_MAX_TRAVEL, set at travel start)
var charge_traveled := 0.0
var charge_steer_left := 0.0           # the steering window still open (D55)
var charge_resolved := false
var charge_gate_left := 0.0
var high_uses := 0
var dip_uses := 0
## The phase 1 lesson: the high charge recurs until it has been
## deflected once.
var charge_deflected := false
## The phase 3 chain: a deflected high charge arms it; the next
## phrase, if the pair is drawn, is the dip (see _note_phrase_started).
var chain_armed := false

## Phrase bookkeeping. phrases_started counts the fight's true
## phrases (the teaching rests read it); phase_phrases counts the
## live phase's (the korvai's thresholds read it); ripostes count
## only in the second, being reactions, not phrases.
var phrases_started := 0
var phase_phrases := 0
var passes_left := 0                   # phase 3: the chained second pass still owed
var chain_gap_pending := false         # phase 3: the live RECOVER is the pattern gap, not a recover
var opening_charge_pending := false    # phase 2 opens with the high charge (armed at the rise's end)
var opening_pillar_pending := false    # phase 3 opens with the pillar (armed at the rise's end)
var intro_step := -1                   # phase 2's queue: -1 none, 0 dip, 1 bloom, 2 ring, 3 done

## The dead-time budget (D55): DECIDE dwell, accumulated on every
## tick in DECIDE except while a floor cast holds the state, and
## zeroed only by a counted phrase start (_note_phrase_started).
## No state change resets it, so a riposte chain - which enters
## and leaves DECIDE without ever starting a phrase - cannot
## restart it: at the phase's budget the rest yields and his book
## fires. See _deadtime_budget().
var decide_dwell := 0.0
## Appointment holds (D55): each appointment carries its own hold
## clock, accumulated only in DECIDE while the appointment is the
## blocker; at MAHISH_APPOINTMENT_TIMEOUT the appointment defers
## (its deferred flag stands) until the player has been seen
## beyond MAHISH_APPOINTMENT_REARM_RANGE.
var opening_charge_deferred := false
var opening_hold_time := 0.0
var intro_deferred := false
var intro_hold_time := 0.0
var phrases_at_intro_done := 0
var bloom_teaching_used := false
var ring_teaching_used := false
var pillar_fired := false
var phrases_at_pillar := 0

## Phase signatures (the framework's hook, recorded as data):
## boundary 1 cracks the crown; boundary 2 casts the sword down
## and lowers the head.
var crown_cracked := false
var sword_cast_down := false
var head_low := false

var kit: KitCaster
var tala: TalaScheduler


func _ready() -> void:
	add_to_group("enemies")
	body_radius = Cfg.ENEMY_BODY_RADIUS
	body_share = Cfg.BODY_SPLIT_ENEMY
	pip_count = 3
	max_hp = Cfg.MAHISH_MAX_HP
	hp = max_hp
	max_posture = Cfg.MAHISH_MAX_POSTURE
	posture = 0.0
	last_posture = posture
	spawn_plane = spawn_plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	plane = spawn_plane
	var player := _player()
	if player != null:
		facing_angle = angle_to(player)
	strike_flash = Polygon2D.new()
	strike_flash.name = "StrikeFlash"
	strike_flash.visible = false
	add_child(strike_flash)
	move_child(strike_flash, 0)
	swing_trail = SwingTrail.new()
	swing_trail.name = "SwingTrail"
	swing_trail.sheet_kind = "dummy"
	swing_trail.visible = false
	add_child(swing_trail)
	move_child(swing_trail, 1)
	guard_ring = Line2D.new()
	guard_ring.name = "GuardRing"
	guard_ring.closed = true
	guard_ring.width = 3.0
	guard_ring.default_color = GUARD_FLASH_COLOR
	var guard_pts := PackedVector2Array()
	for k in GUARD_RING_SEGMENTS:
		guard_pts.append(Vector2.from_angle(TAU * float(k) / float(GUARD_RING_SEGMENTS)) * GUARD_RING_RADIUS)
	guard_ring.points = guard_pts
	guard_ring.visible = false
	add_child(guard_ring)
	move_child(guard_ring, 2)
	sweep_telegraph = Line2D.new()
	sweep_telegraph.name = "SweepTelegraph"
	sweep_telegraph.closed = true
	sweep_telegraph.width = TELEGRAPH_WIDTH
	sweep_telegraph.default_color = TELEGRAPH_COLOR
	var ring := PackedVector2Array()
	for k in SWEEP_RING_SEGMENTS:
		ring.append(Vector2.from_angle(TAU * float(k) / float(SWEEP_RING_SEGMENTS)) * Cfg.MAHISH_SWEEP_RADIUS * Cfg.TILE_PX)
	sweep_telegraph.points = ring
	sweep_telegraph.visible = false
	add_child(sweep_telegraph)
	move_child(sweep_telegraph, 0)
	telegraph_ghost = Polygon2D.new()
	telegraph_ghost.name = "HitboxTelegraphGhost"
	telegraph_ghost.color = HITBOX_TELEGRAPH_GHOST_COLOR
	telegraph_ghost.visible = false
	add_child(telegraph_ghost)
	move_child(telegraph_ghost, 0)
	telegraph_fill = Polygon2D.new()
	telegraph_fill.name = "HitboxTelegraph"
	telegraph_fill.color = HITBOX_TELEGRAPH_FILL_COLOR
	telegraph_fill.visible = false
	add_child(telegraph_fill)
	move_child(telegraph_fill, 1)
	charge_ghost = Polygon2D.new()
	charge_ghost.name = "ChargeTelegraphGhost"
	charge_ghost.color = CHARGE_GHOST_COLOR
	charge_ghost.visible = false
	add_child(charge_ghost)
	move_child(charge_ghost, 0)
	charge_fill = Polygon2D.new()
	charge_fill.name = "ChargeTelegraph"
	charge_fill.color = CHARGE_FILL_COLOR
	charge_fill.visible = false
	add_child(charge_fill)
	move_child(charge_fill, 1)
	head = Polygon2D.new()
	head.name = "Head"
	head.color = Color(0.23, 0.19, 0.17, 1)
	head.polygon = PackedVector2Array([Vector2(-13, -3), Vector2(-7, -6), Vector2(-4, -2), Vector2(4, -2), Vector2(7, -6), Vector2(13, -3), Vector2(9, 2), Vector2(-9, 2)])
	add_child(head)
	crown = Polygon2D.new()
	crown.name = "Crown"
	crown.color = CROWN_COLOR
	crown.polygon = PackedVector2Array([Vector2(-6, 0), Vector2(-6, -5), Vector2(-2, -2), Vector2(0, -6), Vector2(2, -2), Vector2(6, -5), Vector2(6, 0)])
	add_child(crown)
	danger_mark = Node2D.new()
	danger_mark.name = "DangerMark"
	perilous_fx = SpriteFx.make("perilous")
	perilous_fx.name = "PerilousIndicator"
	perilous_fx.hold_last = true
	perilous_fx.visible = false
	danger_mark.add_child(perilous_fx)
	danger_mark.position = Vector2(0, Cfg.DANGER_MARK_Y)
	danger_mark.visible = false
	add_child(danger_mark)
	kit = KitCaster.new()
	kit.name = "KitCaster"
	add_child(kit)
	kit.setup(self, [Cfg.MAHISH_BLOOM_ID, Cfg.MAHISH_BLOOM_TEACHING_ID, Cfg.MAHISH_RING_ID, Cfg.MAHISH_RING_TEACHING_ID, Cfg.MAHISH_PILLAR_ID])
	kit.auto_cycle = false  # his casts are decision-point driven (D51)
	kit.gap_seconds = Cfg.MAHISH_KIT_GAP  # his own cycle gap (D55); every other caster keeps the global 8.0
	tala = TalaScheduler.new()
	tala.name = "TalaScheduler"
	add_child(tala)
	tala.setup(self, Cfg.MAHISH_CYCLE_BEATS)
	tala.korvai_contact.connect(_on_korvai_contact)
	tala.korvai_ended.connect(_on_korvai_ended)
	bars = TrainingDummy.DummyBars.new()
	bars.name = "Bars"
	bars.dummy = self
	add_child(bars)
	hp_changed.connect(_on_hp_changed)
	posture_changed.connect(_on_posture_changed)
	died.connect(_on_mahish_died)
	strike_resolved.connect(_on_strike_resolved)
	strike_resolved.connect(_on_own_resolution)
	posture_broken.connect(bars.on_posture_broken)
	transition_ended.connect(_on_transition_ended)
	super._ready()
	_enter_fight(FightState.DECIDE)
	_update_visuals(0.0)
	# D56: the sprite visual (an AnimationTree state machine over
	# AnimationPlayer clips, Godot's built-in systems) replaces the
	# code-drawn body; Body and Sword stay as the flash and geometry
	# source and the visual hides them (his code-drawn head and crown
	# too: the frames carry them now).
	var visual := CharacterVisual.attach(self, "res://assets/sprites/mahish/visual_data.json")
	move_child(visual, 2)


@onready var body: Polygon2D = $Body
@onready var sword: Line2D = $Sword
@onready var dropped_sword: Line2D = $DroppedSword


## D56: the visual state CharacterVisual drives the AnimationTree to.
## Mahish's clips were sequenced from the set's frames (the gate-passed
## fix pass's frames where they supersede) at the set's preview timings;
## his frames resolve through visual_data.json, so corrected frames drop
## in without code changes.
func _visual_state() -> String:
	match pip_state:
		PipState.STAGGERED:
			return "break"
		PipState.FALL:
			_vis_fall = clampi(current_phase(), 1, 2)
			return "fall" + str(_vis_fall)
		PipState.RISE:
			return "rise" + str(_vis_fall)
		PipState.DEAD:
			return "death"
	if fight_state == FightState.KORVAI:
		return "korvai_stance" if current_phase() == 2 and tala != null and tala.korvai_in_count_in() else "korvai_work"
	if kit.is_casting():
		match kit.active_spec.id:
			Cfg.MAHISH_BLOOM_ID, Cfg.MAHISH_BLOOM_TEACHING_ID:
				return "cast_bloom"
			Cfg.MAHISH_RING_ID, Cfg.MAHISH_RING_TEACHING_ID:
				return "cast_ring"
			Cfg.MAHISH_PILLAR_ID:
				return "cast_pillar"
	match fight_state:
		FightState.ADVANCE:
			return "walk"
		FightState.WINDUP, FightState.STRIKE, FightState.RECOVER:
			match phrase_family:
				"horn":
					return "horn"
				"delayed":
					return "delayed"
				"sweep":
					return "sweep"
				"dash":
					return "dash_followup"
				"riposte":
					return "riposte"
				_:
					return "sword"
		FightState.DASH_GATHER:
			return "dash_gather"
		FightState.DASH_TRAVEL:
			return "dash_travel"
		FightState.RIPOSTE_STEP:
			return "riposte"
		FightState.CHARGE_CAST:
			return "charge_cast_" + charge_kind
		FightState.CHARGE_TRAVEL:
			return "charge_travel_" + charge_kind
		_:
			if is_guarding():
				return "guard"
			var oct := CharacterVisual.octant_of(facing_angle)
			if oct in ["e", "se", "ne", "n"]:
				return "idle_hold_" + oct
			match current_phase():
				2:
					return "idle2"
				3:
					return "idle3"
				_:
					return "idle"


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return  # every clock freezes together (the framework's pattern)
	super._physics_process(delta)
	_update_visuals(delta)


## The fiction lines, for the encounter layer (see the constants).
func boss_lines() -> Dictionary:
	return {"intro": INTRO_LINES, "charge_lesson": CHARGE_LESSON, "dip_prompt": DIP_PROMPT}


## The arm is armed while at least MAHISH_ARM_BLOCKS counted blocks
## sit inside the sliding window (phases 1 and 2; phase 3 has no arm).
func arm_armed() -> bool:
	return current_phase() < 3 and counted_blocks.size() >= Cfg.MAHISH_ARM_BLOCKS


## The head-height tell as authored gather data (the sheet's
## Requirement 11): 0.0 until HEAD_SET_TIME into a charge cast, then
## the live charge's authored offset from his shoulder line, held
## to cast end. The head is drawn from this same value.
func charge_head_offset() -> float:
	if fight_state != FightState.CHARGE_CAST:
		return 0.0
	if fight_time < Cfg.MAHISH_CHARGE_HEAD_SET_TIME:
		return 0.0
	return Cfg.MAHISH_CHARGE_HEAD_HIGH if charge_kind == "high" else Cfg.MAHISH_CHARGE_HEAD_DIP


## The live charge's kind ("high" | "dip"), "" when no charge is
## being cast or travelled.
func live_charge_kind() -> String:
	return charge_kind if fight_state == FightState.CHARGE_CAST or fight_state == FightState.CHARGE_TRAVEL else ""


## The drum's subdivision (the pip spec, section 8.2): doubled from
## phase 3's re-entry onward, read off the signature state.
func drum_subdivision() -> int:
	return 2 if signature_phase >= 3 else 1


## The stance the live korvai is read by ("" when none is live).
func korvai_stance() -> String:
	return tala.korvai_stance()


# -- the fight tick (the framework's FIGHTING state) ---------------------------

func _tick_fighting(delta: float) -> void:
	var player := _player()
	kit.tick(delta, player)
	tala.tick(delta, player)
	# The arm's sliding window: counted blocks age out.
	for i in counted_blocks.size():
		counted_blocks[i] += delta
	while not counted_blocks.is_empty() and counted_blocks[0] > Cfg.MAHISH_ARM_WINDOW:
		counted_blocks.pop_front()
	# Pressure (D17): the no-resolution clock runs while a living
	# player camps outside strike range; only a strike resolution
	# (either side, _note_resolution) clears it.
	if player != null:
		if distance_to(player) > Cfg.ENEMY_STRIKE_RANGE:
			no_resolution_time += delta
			if no_resolution_time >= Cfg.PRESSURE_TIME and not pressure:
				pressure = true
				Sfx.play_from(get_tree(), "pressure_sting")
	# Block-punish (D29): the dummy's clock, at his aggression.
	# Phases 1 and 2 only: phase 3 has no guard economy to punish.
	var player_node := player as Player
	var in_block_phase := current_phase() < 3 and player_node != null \
		and player_node.state == Player.State.GUARD \
		and player_node.guard_age > Cfg.DEFLECT_WINDOW \
		and Input.is_action_pressed("deflect")
	if in_block_phase and block_punish_aggression > 0.0 \
			and distance_to(player_node) <= Cfg.MAHISH_AGGRO_RANGE:
		punish_clock += delta
		_punish_clear_time = 0.0
		if punish_clock >= Cfg.BLOCK_PUNISH_DELAY / block_punish_aggression:
			punishing = true
	else:
		punish_clock = 0.0
		if punishing:
			_punish_clear_time += delta
			if _punish_clear_time >= Cfg.BLOCK_PUNISH_GRACE:
				punishing = false
				_punish_clear_time = 0.0
	fight_time += delta
	body_flash_time = maxf(0.0, body_flash_time - delta)
	guard_flash_time = maxf(0.0, guard_flash_time - delta)
	peril_cooldown = maxf(0.0, peril_cooldown - delta)
	charge_gate_left = maxf(0.0, charge_gate_left - delta)
	var dash_cd_was := dash_cooldown
	dash_cooldown = maxf(0.0, dash_cooldown - delta)
	if dash_cd_was > 0.0 and dash_cooldown <= 0.0:
		dash_roll_armed = true  # the roll re-arms as the cooldown expires (D55)
	# The dead-time clocks (D55): DECIDE dwell (not while a floor
	# cast holds the state - the cast is an action in progress) and
	# the appointments' hold clocks, all inside DECIDE only.
	if fight_state == FightState.DECIDE:
		if not (kit.is_casting() and not _pillar_live()):
			decide_dwell += delta
		if opening_charge_pending and not opening_charge_deferred:
			opening_hold_time += delta
		if intro_step >= 0 and intro_step <= 2 and not intro_deferred:
			intro_hold_time += delta
	match fight_state:
		FightState.DECIDE:
			_face_player(delta)
			_tick_decide(delta)
		FightState.ADVANCE:
			_face_player(delta)
			_tick_advance(delta)
		FightState.WINDUP:
			_face_player(delta)
			_tick_windup_drift(delta)
			if fight_time >= _windup_time():
				_enter_fight(FightState.STRIKE)
		FightState.STRIKE:
			_tick_strike(delta)
		FightState.RECOVER:
			if fight_time >= recover_time:
				if chain_gap_pending:
					chain_gap_pending = false
					if not _start_chain_pass():
						_enter_fight(FightState.DECIDE)
				else:
					_enter_fight(FightState.DECIDE)
		FightState.DASH_GATHER:
			_face_player(delta)
			if fight_time >= Cfg.MAHISH_DASH_GATHER:
				_enter_fight(FightState.DASH_TRAVEL)
		FightState.DASH_TRAVEL:
			_tick_dash_travel(delta)
		FightState.RIPOSTE_STEP:
			_tick_riposte_step(delta)
		FightState.CHARGE_CAST:
			_face_player(delta)
			if fight_time >= charge_cast_time:
				_begin_charge_travel()
		FightState.CHARGE_TRAVEL:
			_tick_charge_travel(delta)
		FightState.KORVAI:
			_face_player(delta)
			_tick_korvai(delta)


func _enter_fight(next: FightState) -> void:
	fight_state = next


func _on_enter_fight_state(next: FightState) -> void:
	match next:
		FightState.STRIKE:
			swing_resolved = false  # one resolve per swing, mid-STRIKE (never on entry)
			trail_mirror = not trail_mirror
			swing_trail.mirrored = trail_mirror
			Sfx.play_from(get_tree(), _whoosh_cue())
		FightState.WINDUP:
			if _is_perilous():
				Sfx.play_from(get_tree(), "perilous_warn")
		FightState.RECOVER:
			# D29: a recover entered while punishing runs at the
			# punish tempo; a stopped charge runs at its priced
			# recover; a chained pass's first half ends at the
			# pattern gap; otherwise the live phase's family recover.
			if punishing:
				recover_time = Cfg.BLOCK_PUNISH_RECOVER
			elif recover_override >= 0.0:
				recover_time = recover_override
				recover_override = -1.0
			elif chain_gap_pending:
				recover_time = Cfg.MAHISH_PATTERN_GAP_PHASE3
			else:
				recover_time = _family_recover()
		FightState.ADVANCE:
			dash_roll_armed = true  # one dash roll per advance entry (the dummy's idiom)
		FightState.DECIDE:
			if combo.is_empty():
				attack_kind = "slash"  # a forced WINDUP/STRIKE with no combo is a slash
		_:
			pass


## The one recover after any phrase: exactly 2 beats, and exactly
## 1 beat in desperation (stated directly as its own constant,
## D55). No move's recover is repriced at a boundary beyond this
## phase term.
func _family_recover() -> float:
	return Cfg.MAHISH_RECOVER_PHASE3 if current_phase() >= 3 else Cfg.MAHISH_RECOVER


## The inter-phrase rest in seconds, counted in beats on his tala:
## the phase's beat count, plus the teaching beats before each of
## the fight's first two phrases; the punish tempo while punishing.
## The rest is waited out only inside the dead-time budget (see
## _tick_decide): the budget, not the rest, is the hard cap.
func _rest_seconds() -> float:
	if punishing:
		return Cfg.BLOCK_PUNISH_GAP
	var beats := Cfg.MAHISH_REST_BEATS_PHASE3 if current_phase() >= 3 else Cfg.MAHISH_REST_BEATS
	if phrases_started < 2:
		beats += Cfg.MAHISH_TEACHING_REST_BEATS
	return float(beats) * Cfg.TALA_BEAT


func _in_charge_band(dist: float) -> bool:
	return dist >= Cfg.MAHISH_CHARGE_MIN_RANGE and dist <= Cfg.MAHISH_CHARGE_MAX_RANGE


## A phrase start, counted once: the fight's phrase count (the
## teaching rests) and the phase's (the korvai's thresholds). The
## phase 3 chain lapses here: the phrase after a deflected high
## charge either IS the chain dip (chosen at the draw just before
## this call) or the follow never happens.
func _note_phrase_started() -> void:
	phrases_started += 1
	phase_phrases += 1
	chain_armed = false
	decide_dwell = 0.0  # the one reset the dwell clock has (D55)


# -- the decision point ---------------------------------------------------------

## The dead-time budget for the live phase (D55).
func _deadtime_budget() -> float:
	return Cfg.MAHISH_DEADTIME_BUDGET_PHASE3 if current_phase() >= 3 else Cfg.MAHISH_DEADTIME_BUDGET


## Priority order (D51, D55): phase 3's pillar appointment (which
## never holds the book), the cast hold, phase 2's opening charge
## (inside its appointment timeout), the rest (inside the dead-time
## budget; he advances through it when the player is out of reach),
## phase 2's introduction queue (inside its timeout), a due korvai,
## phase 1's charge lesson (bounded: deflected once or thrown three
## times), a due floor cast, the sweep roll, the pressure-forced
## dash, the dash roll, then the weighted draw over the phrases
## legal at the separation.
func _tick_decide(delta: float) -> void:
	var player := _player()
	if player == null:
		return
	var dist := distance_to(player)
	# Appointment re-arms (D55): a deferred appointment re-offers
	# only once the player has been seen beyond the re-arm range.
	if opening_charge_deferred and dist > Cfg.MAHISH_APPOINTMENT_REARM_RANGE:
		opening_charge_deferred = false
		opening_hold_time = 0.0
	if intro_deferred and dist > Cfg.MAHISH_APPOINTMENT_REARM_RANGE:
		intro_deferred = false
		intro_hold_time = 0.0
	if opening_pillar_pending:
		if _start_pillar_cast(player):
			opening_pillar_pending = false
		else:
			return
	if kit.is_casting() and not _pillar_live():
		return  # a floor cast is the phrase; he holds, facing, guarding
	if opening_charge_pending and not opening_charge_deferred:
		if charge_gate_left <= 0.0 and _in_charge_band(dist):
			if start_charge("high"):
				opening_charge_pending = false
				opening_hold_time = 0.0
				intro_step = 0  # the dip is the phase's second phrase
			return
		if dist > Cfg.MAHISH_CHARGE_MAX_RANGE:
			_enter_fight(FightState.ADVANCE)
			return
		if opening_hold_time < Cfg.MAHISH_APPOINTMENT_TIMEOUT:
			return  # the appointment holds, inside its timeout
		# The timeout is spent: the appointment defers to the book.
		opening_charge_deferred = true
		opening_hold_time = 0.0
	if fight_time < _rest_seconds() and decide_dwell < _deadtime_budget():
		# He closes while he waits (D55): the rest is time spent
		# walking at the player, not posing - unless he is already
		# in reach, where the rest is a held beat.
		if dist > Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK:
			_advance_toward(player, dist, delta)
		return
	if dist > Cfg.MAHISH_AGGRO_RANGE:
		return
	if intro_step >= 0 and intro_step <= 2 and not intro_deferred:
		if _tick_intro(player, dist):
			return
		# The queue deferred this tick: fall through to the book.
	if _korvai_due() and start_korvai():
		return
	if current_phase() == 1 and not charge_deflected and high_uses < 3 \
			and charge_gate_left <= 0.0 and _in_charge_band(dist):
		if start_charge("high"):
			return  # the lesson: the charge recurs until deflected once or thrown three times (D55)
	if current_phase() == 2:
		var due_id := _due_cast_id(player, dist)
		if due_id != "" and _start_floor_cast(due_id, player):
			return
	if dist < Cfg.MAHISH_SWEEP_PICK_RANGE and peril_cooldown <= 0.0 \
			and randf() < Cfg.MAHISH_SWEEP_PICK_CHANCE:
		if start_sweep():
			return
	if pressure and _try_dash_attack_forced(player, dist):
		return  # pressure comes to get them (D55)
	if dash_roll_armed:
		dash_roll_armed = false
		if _try_dash_attack(player, dist):
			return
	_draw_phrase(player, dist)


## Phase 2's introduction queue: one new thing per phrase, in the
## design's order, each first use at teaching length, and nothing
## else interleaved while the queue stands. Returns true when the
## queue consumed this decision (it fired, or it is holding inside
## its appointment timeout, D55); on timeout it defers - the flag
## stands, the hold clock resets - and returns false, so DECIDE
## falls through to the ordinary book for this decision. The queue
## re-arms at DECIDE once the player has been seen beyond the
## re-arm range.
func _tick_intro(player: Combatant, dist: float) -> bool:
	match intro_step:
		0:  # the horn-dip, one phrase after the opening high charge
			if charge_gate_left <= 0.0 and peril_cooldown <= 0.0 and _in_charge_band(dist):
				if start_charge("dip"):
					intro_step = 1
					intro_hold_time = 0.0
					return true
			elif dist > Cfg.MAHISH_CHARGE_MAX_RANGE:
				_enter_fight(FightState.ADVANCE)
				return true
			# in band with the gate closed, or too close: he holds
			# for the gate, inside the appointment timeout
		1:  # the bloom, alone
			if _start_floor_cast(Cfg.MAHISH_BLOOM_TEACHING_ID, player):
				intro_step = 2
				intro_hold_time = 0.0
				return true
		2:  # the ring, alone
			if _start_floor_cast(Cfg.MAHISH_RING_TEACHING_ID, player):
				intro_step = 3
				phrases_at_intro_done = phase_phrases
				intro_hold_time = 0.0
				return true
	if intro_hold_time < Cfg.MAHISH_APPOINTMENT_TIMEOUT:
		return true  # the queue holds, inside its timeout
	intro_deferred = true
	intro_hold_time = 0.0
	return false


## The weighted draw over the phrases legal at this separation,
## renormalized over the legal set (the Saran pattern). The charge
## pair is one entry; in phase 3 the draw arms the chained pass.
func _draw_phrase(player: Combatant, dist: float) -> void:
	var weights: Dictionary = Cfg.MAHISH_WEIGHTS[current_phase() - 1]
	var melee_legal := dist <= Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK
	var w_horn := float(weights["horn"]) if melee_legal else 0.0
	var w_sword := float(weights["sword"]) if melee_legal else 0.0
	var w_delayed := float(weights["delayed"]) if melee_legal else 0.0
	var w_charge := 0.0
	if charge_gate_left <= 0.0 and _in_charge_band(dist) and not _pillar_blocks_charge(player):
		w_charge = float(weights["charge"])
		if pressure:
			# Pressure prefers the charge (D55): its weight reads
			# as the table's maximum entry.
			var table_max := 0.0
			for key in weights.keys():
				table_max = maxf(table_max, float(weights[key]))
			w_charge = maxf(w_charge, table_max)
	var total := w_horn + w_sword + w_delayed + w_charge
	if total <= 0.0:
		_enter_fight(FightState.ADVANCE)
		return
	var roll := randf() * total
	if roll < w_horn:
		_start_family("horn")
		return
	roll -= w_horn
	if roll < w_sword:
		_start_family("sword")
		return
	roll -= w_sword
	if roll < w_delayed:
		_start_family("delayed")
		return
	_start_charge_from_pair()


## The pair's internal split (even, PROPOSAL; the sheet gives no
## ratio): phase 1 carries the high charge alone; the matured
## phase 3 chain names the dip; a dip never fires inside the
## perilous cooldown - the high charge fires instead.
func _start_charge_from_pair() -> void:
	var kind := "high"
	if current_phase() >= 2:
		if chain_armed and peril_cooldown <= 0.0:
			kind = "dip"
			chain_armed = false
		elif randf() < 0.5 and peril_cooldown <= 0.0:
			kind = "dip"
	start_charge(kind)


## The chained second pass of a phase 3 phrase: a fresh family draw
## with the silence deleted. No family legal ends the phrase.
func _start_chain_pass() -> bool:
	var player := _player()
	if player == null:
		return false
	var weights: Dictionary = Cfg.MAHISH_WEIGHTS[current_phase() - 1]
	if distance_to(player) > Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK:
		return false
	var total := float(weights["horn"]) + float(weights["sword"]) + float(weights["delayed"])
	if total <= 0.0:
		return false
	var roll := randf() * total
	if roll < float(weights["horn"]):
		_start_family("horn", false, false)
	elif roll < float(weights["horn"]) + float(weights["sword"]):
		_start_family("sword", false, false)
	else:
		_start_family("delayed", false, false)
	return true


## The approach step, shared by ADVANCE and by DECIDE's rest
## (D55): toward the player at his move speed - 6.5 tiles/s in and
## out of pressure, in every phase; the burst does not exist for
## him (pressure_mode "neither").
func _advance_toward(player: Combatant, dist: float, delta: float) -> void:
	if dist > 0.001:
		plane += (player.plane - plane) / dist * Cfg.MAHISH_MOVE_SPEED * delta
		plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)


func _tick_advance(delta: float) -> void:
	var player := _player()
	if player == null:
		_enter_fight(FightState.DECIDE)
		return
	var dist := distance_to(player)
	# The approach stops when anything is on the table or the player
	# leaves aggro; the decision itself runs at DECIDE.
	if _anything_legal(player, dist) or dist > Cfg.MAHISH_AGGRO_RANGE:
		_enter_fight(FightState.DECIDE)
		return
	_advance_toward(player, dist, delta)


func _anything_legal(player: Combatant, dist: float) -> bool:
	if dist <= Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK:
		return true
	if dist < Cfg.MAHISH_SWEEP_PICK_RANGE:
		return true
	if opening_charge_pending or intro_step == 0:
		if _in_charge_band(dist):
			return true
	elif charge_gate_left <= 0.0 and _in_charge_band(dist):
		return true
	if current_phase() < 3 and dash_cooldown <= 0.0 \
			and dist >= Cfg.DASH_ATTACK_MIN_RANGE and dist <= Cfg.DASH_ATTACK_MAX_RANGE:
		return true
	if current_phase() == 2 and intro_step == 3 and _due_cast_id(player, dist) != "":
		return true
	if _korvai_due():
		return true
	return false


## Is a floor cast due at this decision point? The live record's
## cooldown, its teaching variant's cooldown (so consecutive casts
## keep their spacing across the teaching swap, the Taksh rule) and
## the caster's cycle gap all ready, and the player inside the
## record's band. Bloom before ring: the introduction's order.
func _due_cast_id(player: Combatant, dist: float) -> String:
	if player == null or kit.is_casting():
		return ""
	for pair in [[Cfg.MAHISH_BLOOM_ID, Cfg.MAHISH_BLOOM_TEACHING_ID], [Cfg.MAHISH_RING_ID, Cfg.MAHISH_RING_TEACHING_ID]]:
		var id: String = pair[0]
		var spec := MoveKit.get_spec(id)
		if spec == null:
			continue
		if kit.cooldown_left(id) > 0.0 or kit.cooldown_left(pair[1]) > 0.0 or kit.gap_left() > 0.0:
			continue
		if dist >= spec.min_range and dist <= spec.max_range:
			return id
	return ""


## Is the phase's korvai due? The scheduling thresholds are the
## D51 entry's PROPOSAL readings of the sheet's "late in the
## phase" and the pillar appointment: phase 2, the introduction
## complete plus at least 2 ordinary phrases; phase 3, the pillar
## fired plus 1 phrase.
func _korvai_due() -> bool:
	var phase := current_phase()
	if phase < 2 or tala.korvai_used(phase):
		return false
	if phase == 2:
		return intro_step == 3 and phase_phrases - phrases_at_intro_done >= 2
	return pillar_fired and phase_phrases - phrases_at_pillar >= 1


## The pillar cast is live (its record is the caster's active one).
func _pillar_live() -> bool:
	return kit.active_spec != null and kit.active_spec.id == Cfg.MAHISH_PILLAR_ID


## The pillar's fork protection (PROPOSAL): while the pillar
## stands, a charge may not begin with the pillar's ring as its
## destination - built in its decision-point form, the player
## standing inside the ring.
func _pillar_blocks_charge(player: Combatant) -> bool:
	if not _pillar_live() or player == null:
		return false
	return player.plane.distance_to(spawn_plane) <= kit.active_spec.radius


# -- phrase starters (the AI's and the suite's shared entry points) -----------

## A combo family. Deterministic entry point, the dummy's
## start_combo idiom: refuses only when he cannot fight. A family
## started in phase 3 arms its chained second pass (the desperation
## phrase structure); the chain pass itself starts with chain off
## and does not count as a phrase of its own.
func _start_family(family: String, chain: bool = true, count: bool = true) -> bool:
	if dead or pip_state != PipState.FIGHTING:
		return false
	match family:
		"horn":
			combo = Cfg.MAHISH_HORN_FAMILY
		"sword":
			combo = Cfg.MAHISH_SWORD_FAMILY
		"delayed":
			combo = Cfg.MAHISH_DELAYED_FAMILY
		_:
			return false
	swing_index = 0
	phrase_family = family
	attack_kind = _swing_type()
	if chain and current_phase() >= 3:
		passes_left = 1
	if count:
		_note_phrase_started()
	_enter_fight(FightState.WINDUP)
	return true


func start_horn() -> bool:
	return _start_family("horn")


func start_sword() -> bool:
	return _start_family("sword")


func start_delayed() -> bool:
	return _start_family("delayed")


## The sweep, his standing perilous: the settled sweep at radius
## MAHISH_SWEEP_RADIUS. Refuses while the shared perilous cooldown
## runs, like the dummy's starter.
func start_sweep() -> bool:
	if dead or pip_state != PipState.FIGHTING:
		return false
	if peril_cooldown > 0.0:
		return false
	peril_cooldown = Cfg.PERIL_COOLDOWN  # at least this long between perilous attacks
	combo = []
	swing_index = 0
	phrase_family = "sweep"
	attack_kind = "sweep"
	_note_phrase_started()
	_enter_fight(FightState.WINDUP)
	return true


## The dash-attack (D33 form, his overrides D55), his closure in
## phases 1 and 2: a longer gather, then travel at 16.0 tiles/s on
## the line locked at dash start. The travel terminates on
## proximity to the player or on his travel cap only; the snapshot
## destination is an aim point, re-aimed once at the travel's
## midpoint, and never ends the travel. The follow-up is horn
## swing 1's silhouette at his shortened windup, behind the
## steering lunge (see _tick_windup_drift).
func start_dash_attack() -> bool:
	if dead or pip_state != PipState.FIGHTING:
		return false
	if dash_attack_aggression <= 0.0:
		return false
	var player := _player()
	if player == null:
		return false
	dash_cooldown = Cfg.MAHISH_DASH_COOLDOWN / dash_attack_aggression  # from dash start (the dummy's idiom)
	var dist := distance_to(player)
	var dir := (player.plane - plane) / dist if dist > 0.001 else Vector2.from_angle(facing_angle)
	dash_dir = dir
	dash_dest = (plane + dir * maxf(0.0, dist - (Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK))).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	dash_basis = maxf(0.0, dist - (Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK))
	dash_traveled = 0.0
	dash_reaimed = false
	_note_phrase_started()
	_enter_fight(FightState.DASH_GATHER)
	return true


## The decision-point dash roll (phases 1 and 2): the shipped band
## and roll at his aggression, his own cooldown.
func _try_dash_attack(player: Combatant, dist: float) -> bool:
	if current_phase() >= 3 or dash_attack_aggression <= 0.0 or dash_cooldown > 0.0:
		return false
	if dist < Cfg.DASH_ATTACK_MIN_RANGE or dist > Cfg.DASH_ATTACK_MAX_RANGE:
		return false
	if randf() >= clampf(Cfg.DASH_ATTACK_ROLL * dash_attack_aggression, 0.0, 1.0):
		return false
	return start_dash_attack()


## The pressure-forced dash (D55): while pressure stands the roll
## is treated as a success - the same band, cooldown and phase
## terms, no roll.
func _try_dash_attack_forced(player: Combatant, dist: float) -> bool:
	if current_phase() >= 3 or dash_attack_aggression <= 0.0 or dash_cooldown > 0.0:
		return false
	if dist < Cfg.DASH_ATTACK_MIN_RANGE or dist > Cfg.DASH_ATTACK_MAX_RANGE:
		return false
	return start_dash_attack()


## The travel (D55): one midpoint re-aim of the aim point, which
## re-sets the direction and nothing else; the travel ends on
## proximity (the gap at or under MAHISH_DASH_PROXIMITY), on the
## travel cap, or against the arena wall - never on arrival at the
## aim point, initial or re-aimed.
func _tick_dash_travel(delta: float) -> void:
	var player := _player()
	if not dash_reaimed and dash_basis > 0.0 and dash_traveled >= dash_basis * 0.5:
		dash_reaimed = true
		if player != null:
			var dist := distance_to(player)
			if dist > 0.001:
				dash_dir = (player.plane - plane) / dist
				dash_dest = (plane + dash_dir * maxf(0.0, dist - (Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK))).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	var step_len := Cfg.MAHISH_DASH_SPEED * delta
	var before := plane
	plane = (plane + dash_dir * step_len).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	dash_traveled += plane.distance_to(before)
	var arrived := plane.distance_to(before) < step_len * 0.5  # the wall ends it, as the charge's rule
	if player != null and distance_to(player) <= Cfg.MAHISH_DASH_PROXIMITY:
		arrived = true
	if dash_traveled >= Cfg.MAHISH_DASH_MAX_TRAVEL:
		arrived = true
	if arrived:
		# The follow-up: one light slash, horn swing 1's silhouette
		# at his shortened windup, a normal strike in every
		# respect, never perilous, and it never chains.
		combo = [{"type": "slash", "windup": Cfg.MAHISH_DASH_WINDUP, "gap": 0.0, "heavy": false}]
		swing_index = 0
		phrase_family = "dash"
		attack_kind = "slash"
		_enter_fight(FightState.WINDUP)


## The riposte (the arm's answer): the horn head sweep, a slash at
## the shipped riposte windup. Started the tick his deflect lands,
## interrupting any live phrase or cast. Inside the slash's own
## reach band it fires in place; from there to RIPOSTE_RANGE the
## step form runs first; beyond it the arm fires with no riposte.
func _start_riposte() -> void:
	if fight_state == FightState.KORVAI:
		return  # the riposte never fires into the scheduler's phrase (D55)
	var target := _player()
	if target == null:
		return
	var dist := distance_to(target)
	if dist <= Cfg.DUMMY_STAB_RANGE:
		kit.cancel_cast()
		_load_riposte(true)
	elif dist <= Cfg.MAHISH_RIPOSTE_RANGE:
		kit.cancel_cast()
		riposte_step_traveled = 0.0
		phrase_family = "riposte"
		phase_phrases += 1  # a reaction, not a phrase: the phase counts it, the fight's rests do not
		_enter_fight(FightState.RIPOSTE_STEP)


func _load_riposte(count_phrase: bool) -> void:
	combo = [{"type": "slash", "windup": Cfg.DUMMY_RIPOSTE_WINDUP, "gap": 0.0, "heavy": false}]
	swing_index = 0
	phrase_family = "riposte"
	attack_kind = "slash"
	if count_phrase:
		phase_phrases += 1
	_enter_fight(FightState.WINDUP)


## The step form's travel: a pure reposition (no contact, no
## rectangle, no charge prices) at the D33 closure speed, ending
## at slash range or when the step budget is spent, then the slash.
func _tick_riposte_step(delta: float) -> void:
	var player := _player()
	if player == null:
		_enter_fight(FightState.DECIDE)
		return
	_face_player(delta)
	var dist := distance_to(player)
	if dist <= Cfg.ENEMY_STRIKE_RANGE or riposte_step_traveled >= Cfg.MAHISH_RIPOSTE_STEP_MAX:
		_load_riposte(false)
		return
	var step_len := minf(Cfg.DASH_ATTACK_SPEED * delta, dist - Cfg.ENEMY_STRIKE_RANGE)
	step_len = minf(step_len, Cfg.MAHISH_RIPOSTE_STEP_MAX - riposte_step_traveled)
	if step_len > 0.0 and dist > 0.001:
		plane += (player.plane - plane) / dist * step_len
		plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		riposte_step_traveled += step_len


## A floor cast on a named record (the AI's path and the suite's):
## on success the cast is a phrase, counted once.
func _start_floor_cast(id: String, player: Combatant) -> bool:
	if player == null or dead or pip_state != PipState.FIGHTING:
		return false
	if not kit.start_cast(id, player):
		return false
	if id == Cfg.MAHISH_BLOOM_TEACHING_ID:
		bloom_teaching_used = true
	elif id == Cfg.MAHISH_RING_TEACHING_ID:
		ring_teaching_used = true
	_note_phrase_started()
	return true


## The bloom on the record in play (the suite's entry point; the
## AI goes through the decision point). Phase 2's first bloom is
## the teaching-length record, exactly once (the Taksh idiom).
func start_bloom_cast() -> bool:
	var player := _player()
	if player == null:
		return false
	if current_phase() == 2 and not bloom_teaching_used:
		return _start_floor_cast(Cfg.MAHISH_BLOOM_TEACHING_ID, player)
	return _start_floor_cast(Cfg.MAHISH_BLOOM_ID, player)


## The ring on the record in play: same contract as the bloom's.
func start_ring_cast() -> bool:
	var player := _player()
	if player == null:
		return false
	if current_phase() == 2 and not ring_teaching_used:
		return _start_floor_cast(Cfg.MAHISH_RING_TEACHING_ID, player)
	return _start_floor_cast(Cfg.MAHISH_RING_ID, player)


## The Pillar of the Ford (the suite's and the appointment's entry
## point): phase 3 only, seated at his spawn point, the crossing
## stone. The pillar is not a phrase and counts as none.
func start_pillar_cast() -> bool:
	var player := _player()
	if player == null or dead or pip_state != PipState.FIGHTING or current_phase() < 3:
		return false
	return _start_pillar_cast(player)


func _start_pillar_cast(player: Combatant) -> bool:
	if not kit.start_cast(Cfg.MAHISH_PILLAR_ID, player, spawn_plane):
		return false
	pillar_fired = true
	phrases_at_pillar = phase_phrases
	return true


# -- swings -------------------------------------------------------------------

func _is_perilous() -> bool:
	return attack_kind == "sweep"


func _swing() -> Dictionary:
	return combo[swing_index] if swing_index < combo.size() else {}


func _swing_time(key: String, fallback: float) -> float:
	var data := _swing()
	return float(data[key]) if data.has(key) else fallback


func _swing_type() -> String:
	return _swing().get("type", "slash")


func _windup_time() -> float:
	if attack_kind == "sweep":
		return Cfg.SWEEP_WINDUP
	return _swing_time("windup", DEFAULT_WINDUP)


func _swing_active() -> float:
	if attack_kind == "sweep":
		return Cfg.SWEEP_ACTIVE
	return Cfg.DUMMY_STRIKE_ACTIVE


## The sweep tests and draws at HIS radius; every other swing reads
## the shipped grammar.
func _sweep_radius() -> float:
	return Cfg.MAHISH_SWEEP_RADIUS


func _swing_range() -> float:
	return Cfg.ENEMY_STRIKE_RANGE


func _swing_arc() -> float:
	return Cfg.ENEMY_STRIKE_ARC_RAD


func _tick_windup_drift(delta: float) -> void:
	var player := _player()
	if player == null:
		return
	if phrase_family == "dash":
		# The dash follow-up's steering lunge (D55): the windup
		# closes on the player's current position at lunge speed,
		# stopping at body contact. His other windups drift at the
		# standard rate below; this is the follow-up's alone.
		var dist := distance_to(player)
		var step_len := minf(Cfg.MAHISH_DASH_LUNGE_SPEED * delta, maxf(0.0, dist - (body_radius + player.body_radius)))
		if step_len > 0.0 and dist > 0.001:
			plane += (player.plane - plane) / dist * step_len
			plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		return
	var to_player := player.plane - plane
	if to_player.length() <= Cfg.WINDUP_DRIFT_MIN_DIST:
		return
	plane += to_player.normalized() * Cfg.DUMMY_WINDUP_DRIFT * delta
	plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)


func _face_player(delta: float) -> void:
	var player := _player()
	if player == null:
		return
	facing_angle = lerp_angle(facing_angle, angle_to(player), clampf(FACE_TURN_RATE * delta, 0.0, 1.0))


func _tick_strike(_delta: float) -> void:
	var active := _swing_active()
	if not swing_resolved and fight_time >= active * Cfg.STRIKE_RESOLVE_FRAC:
		_resolve_now()
	if attack_kind == "sweep":
		if fight_time >= active:
			_cap_swing_trail()
			_enter_fight(FightState.RECOVER)
	elif fight_time >= active + _swing_time("gap", 0.0):
		_cap_swing_trail()
		_advance_swing()


func _resolve_now() -> void:
	swing_resolved = true
	_show_strike_flash()
	_resolve_swing()


## A strike resolution on either side ends pressure and restarts
## the no-resolution clock (D17/D18): only CONTACT resolutions
## count, so callers invoke this where a strike actually reaches
## its target.
func _note_resolution() -> void:
	no_resolution_time = 0.0
	pressure = false


func _on_own_resolution(_kind: String, _attacker: Combatant, _defender: Combatant) -> void:
	_note_resolution()


## The hit test at the resolve moment. Slash: the player inside
## the swing's range x arc. Sweep: every living combatant inside
## his ring, 360 degrees.
func _resolve_swing() -> void:
	match attack_kind:
		"sweep":
			var contacted := false
			for node in get_tree().get_nodes_in_group("combatants"):
				var target := node as Combatant
				if target == null or target == self or target.dead:
					continue
				if distance_to(target) <= _sweep_radius():
					contacted = true
					target.take_strike(Cfg.SWEEP_DAMAGE, 0.0, self, false, "sweep")
			if contacted:
				_note_resolution()
		_:
			var player := _player()
			if player == null:
				return
			if distance_to(player) > _swing_range():
				return
			if absf(angle_difference(facing_angle, angle_to(player))) > _swing_arc():
				return
			var heavy: bool = _swing().get("heavy", false)
			var damage: float = Cfg.ENEMY_DAMAGE_HEAVY if heavy else Cfg.ENEMY_DAMAGE_LIGHT
			player.take_strike(damage, 0.0, self, heavy, _swing_type())
			_note_resolution()  # contact only - the early returns above note nothing


func _advance_swing() -> void:
	if swing_index + 1 < combo.size():
		swing_index += 1
		attack_kind = _swing_type()
		_enter_fight(FightState.WINDUP)
	else:
		# A family phrase that ends in phase 3 with its chained
		# pass still owed closes at the pattern gap instead of a
		# recover (the desperation phrase structure).
		if passes_left > 0 and current_phase() >= 3 \
				and (phrase_family == "horn" or phrase_family == "sword" or phrase_family == "delayed"):
			passes_left -= 1
			chain_gap_pending = true
		_enter_fight(FightState.RECOVER)


# -- the charge pair ------------------------------------------------------------

## A charge cast (the AI's and the suite's shared entry point).
## The cast length is fixed here, at cast start, by the teaching
## rule: the high charge's first two uses and the dip's first run
## at teaching length. The dip does not exist in phase 1.
func start_charge(kind: String) -> bool:
	if dead or pip_state != PipState.FIGHTING:
		return false
	if kind != "high" and kind != "dip":
		return false
	if kind == "dip" and current_phase() < 2:
		return false
	if kit.is_casting() and not _pillar_live():
		return false  # a charge never overlaps a floor cast
	charge_kind = kind
	if kind == "high":
		charge_cast_time = Cfg.MAHISH_CHARGE_CAST_TEACHING if high_uses < 2 else Cfg.MAHISH_CHARGE_CAST
		high_uses += 1
	else:
		charge_cast_time = Cfg.MAHISH_CHARGE_CAST_TEACHING if dip_uses < 1 else Cfg.MAHISH_CHARGE_CAST
		dip_uses += 1
		peril_cooldown = Cfg.PERIL_COOLDOWN  # the dip shares the perilous budget from its cast
	phrase_family = "charge"
	charge_resolved = false
	_note_phrase_started()
	_enter_fight(FightState.CHARGE_CAST)
	return true


## Cast end: the direction locks, the rectangle anchors where he
## stands, and the travel runs the locked line to the arena bound,
## capped at MAHISH_CHARGE_MAX_TRAVEL (D55) - the player's position
## no longer sets its length. The steering window opens here.
func _begin_charge_travel() -> void:
	charge_anchor = plane
	charge_dir = Vector2.from_angle(facing_angle)
	charge_travel_dist = Cfg.MAHISH_CHARGE_MAX_TRAVEL
	charge_traveled = 0.0
	charge_steer_left = Cfg.MAHISH_CHARGE_STEER_TIME
	charge_resolved = false
	_enter_fight(FightState.CHARGE_TRAVEL)


func _tick_charge_travel(delta: float) -> void:
	# The steering (D55): for the travel's first steer-time seconds
	# the locked direction bends toward the player's current
	# bearing at the steer rate - a commitment curve, capped at
	# about 0.28 rad in total, over before the travel's second half.
	if charge_steer_left > 0.0:
		var steer_target := _player()
		if steer_target != null:
			var want := angle_to(steer_target)
			var bend := clampf(angle_difference(charge_dir.angle(), want),
				-Cfg.MAHISH_CHARGE_STEER_RATE * delta, Cfg.MAHISH_CHARGE_STEER_RATE * delta)
			charge_dir = charge_dir.rotated(bend)
		charge_steer_left = maxf(0.0, charge_steer_left - delta)
	var step_len := Cfg.MAHISH_CHARGE_SPEED * delta
	charge_traveled += step_len
	var before := plane
	var dest := (charge_anchor + charge_dir * charge_traveled).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	plane = dest
	if not charge_resolved:
		_charge_contact_test()
	if fight_state != FightState.CHARGE_TRAVEL:
		return  # a resolution (or a break inside one) ended the travel
	if charge_traveled >= charge_travel_dist or dest.distance_to(before) < step_len * 0.5:
		_end_charge(false)


## The swept rectangle test (the D42 construction, the kit's
## shape): from the anchor along the locked direction for the
## traveled distance plus the reach, the record's width to either
## side. One resolution per travel of any kind.
func _charge_contact_test() -> void:
	var player := _player()
	if player == null or player.dead:
		return
	var rel := player.plane - charge_anchor
	var along := rel.dot(charge_dir)
	var across := rel.dot(Vector2(charge_dir.y, -charge_dir.x))
	if along < 0.0 or along > charge_traveled + Cfg.KIT_CHARGE_REACH \
			or absf(across) > Cfg.MAHISH_CHARGE_WIDTH * 0.5:
		return
	if charge_kind == "dip":
		# The perilous twin resolves through the thrust path: the
		# Mikiri test lives inside the dash, i-frames and all, so
		# the dip probes where the high charge skips. A "miss" is
		# no resolution: the charge runs on and tests again.
		var outcome := player.take_strike(Cfg.MAHISH_DIP_DAMAGE, 0.0, self, true, "thrust")
		if outcome == "miss":
			return
		charge_resolved = true
		_note_resolution()
		if outcome == "mikiri":
			_end_charge(true)  # _on_mikiri may already have ended it; the end is state-guarded
		# "hit": caught, priced at the full 30 - the travel completes
	else:
		if player.invulnerable:
			return  # dash i-frames are not tested (the kit's rule)
		var outcome := player.take_strike(Cfg.ENEMY_DAMAGE_HEAVY, 0.0, self, true, "slash")
		if outcome == "miss":
			return
		charge_resolved = true
		_note_resolution()
		if outcome == "deflect":
			charge_deflected = true  # the lesson's completion, wherever it lands
			if current_phase() == 3:
				chain_armed = true  # the next phrase may be the dip (see _note_phrase_started)
			_end_charge(true)
		# "block" / "hit": priced, and the travel completes past them


## The travel's end, by stop or by completion: either way the
## shared gate starts from the resolution, and a stopped charge
## buys the priced punish window.
func _end_charge(stopped: bool) -> void:
	if fight_state != FightState.CHARGE_TRAVEL:
		return
	charge_gate_left = Cfg.MAHISH_CHARGE_GATE
	if stopped:
		recover_override = Cfg.MAHISH_CHARGE_STOPPED_RECOVER
	_enter_fight(FightState.RECOVER)


## The Mikiri's hook (Combatant calls it on the attacker of a
## countered thrust, inside the resolution): a Mikiri'd dip stops
## where it stands. Korvai thrusts are not charges and pass
## through untouched.
func _on_mikiri() -> void:
	if fight_state == FightState.CHARGE_TRAVEL and charge_kind == "dip":
		_end_charge(true)


# -- the korvai, resolved through him ------------------------------------------

## Schedules the phase's korvai (the AI's due-ness and the suite
## share this entry) and takes the KORVAI state: stance by phase,
## high in the Boon Thins, low in the Buffalo.
func start_korvai() -> bool:
	if dead or pip_state != PipState.FIGHTING:
		return false
	var phase := current_phase()
	var stance := "high" if phase == 2 else "low"
	if not tala.schedule_korvai(phase, stance):
		return false
	_note_phrase_started()
	_enter_fight(FightState.KORVAI)
	return true


func _tick_korvai(delta: float) -> void:
	# The abandonment trigger (PROPOSAL): fled past the flee range
	# after at least one contact, the phrase suspends on the
	# scheduler's terms - the decay hold and the samam resumption
	# are the scheduler's own (D50).
	if tala.is_korvai_suspended():
		# During a suspension he advances (D55): the examiner walks
		# back to the student who left the room, so the resumption
		# starts in contact range instead of across the ford.
		var fled := _player()
		if fled != null:
			_advance_toward(fled, distance_to(fled), delta)
		return
	if tala.korvai_contacts_fired() < 1:
		return
	var player := _player()
	if player != null and distance_to(player) > Cfg.MAHISH_KORVAI_FLEE_RANGE:
		tala.abandon_korvai()


## One beat's contact, resolved at once as his own move: the sword
## family's heavy slash at his tracked facing, the variation as
## his sweep or as a thrust at the heavy price (the swap changes
## the answer, not the price). Before the contact resolves he
## steps (D55): a player beyond contact range is stepped to, by
## enough to land at the step standoff, capped at the step
## maximum - the trigger is the contact range itself, so no
## parked band escapes the examination.
func _on_korvai_contact(_index: int, contact: Dictionary) -> void:
	if dead or pip_state != PipState.FIGHTING or fight_state != FightState.KORVAI:
		return
	var player := _player()
	if player == null or player.dead:
		return
	var dist0 := distance_to(player)
	if dist0 > Cfg.ENEMY_STRIKE_RANGE:
		var step_len := minf(Cfg.MAHISH_KORVAI_STEP_MAX, dist0 - Cfg.MAHISH_KORVAI_STEP_STANDOFF)
		if step_len > 0.0:
			plane += (player.plane - plane) / dist0 * step_len
			plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	var kind := String(contact.get("kind", "slash"))
	match kind:
		"sweep":
			var contacted := false
			for node in get_tree().get_nodes_in_group("combatants"):
				var target := node as Combatant
				if target == null or target == self or target.dead:
					continue
				if distance_to(target) <= _sweep_radius():
					contacted = true
					target.take_strike(Cfg.SWEEP_DAMAGE, 0.0, self, false, "sweep")
			if contacted:
				_note_resolution()
		"thrust":
			if distance_to(player) > Cfg.ENEMY_STRIKE_RANGE:
				return
			if absf(angle_difference(facing_angle, angle_to(player))) > Cfg.ENEMY_STRIKE_ARC_RAD:
				return
			var outcome := player.take_strike(Cfg.ENEMY_DAMAGE_HEAVY, 0.0, self, true, "thrust")
			if outcome != "" and outcome != "miss":
				_note_resolution()
		_:
			if distance_to(player) > Cfg.ENEMY_STRIKE_RANGE:
				return
			if absf(angle_difference(facing_angle, angle_to(player))) > Cfg.ENEMY_STRIKE_ARC_RAD:
				return
			var outcome := player.take_strike(Cfg.ENEMY_DAMAGE_HEAVY, 0.0, self, true, "slash")
			if outcome != "" and outcome != "miss":
				_note_resolution()


func _on_korvai_ended(_reason: String) -> void:
	if fight_state == FightState.KORVAI:
		_enter_fight(FightState.DECIDE)


# -- guard, the arm, and the framework hooks ----------------------------------

## His guard covers the states he can fight from (the shipped
## grammar): DECIDE (which includes holding through a floor cast),
## ADVANCE, WINDUP, STRIKE, and the dash's gather and travel (the
## dummy's dash rule). RECOVER, the charge states and the riposte
## step are open. The KORVAI state is open except for one window
## (D55): in phase 2 its count-in is guarded - the stance he holds
## through the announcement is a guard - while in phase 3 the
## count-in stays open with the rest of the phase. Phase 3 guards
## nothing, ever.
func is_guarding() -> bool:
	if pip_state != PipState.FIGHTING:
		return false
	if current_phase() >= 3:
		return false
	match fight_state:
		FightState.DECIDE, FightState.ADVANCE, FightState.WINDUP, FightState.STRIKE, \
				FightState.DASH_GATHER, FightState.DASH_TRAVEL:
			return true
		FightState.KORVAI:
			return current_phase() == 2 and tala != null and tala.korvai_in_count_in()
		_:
			return false


## The arm fires here: an armed arm makes the next blocked player
## strike a deflect at the standing prices, and the counted blocks
## clear. Combatant's deflect branch applies the prices, the
## shove, the hitstop and the Prana reward; the riposte rides the
## strike_resolved handler below.
func _resolve_guard(_attacker_bearing: float, attacker: Combatant, _kind: String) -> String:
	if not is_guarding():
		return "none"
	if attacker != null and attacker.is_in_group("player") and arm_armed():
		counted_blocks.clear()
		return "deflect"
	return "block"


## His own resolutions: the arm's counting (a block taken from the
## player, in any guarding state - a block only ever resolves in
## one), the deflect's spark and riposte, and the block's reads.
func _on_strike_resolved(kind: String, attacker: Combatant, _defender: Combatant) -> void:
	if not dead and attacker != null and attacker.is_in_group("player"):
		if kind == "block":
			# No arm accrual during the korvai (D55): the arm
			# resuming mid-examination would be a system collision.
			if fight_state != FightState.KORVAI:
				counted_blocks.append(0.0)
		elif kind == "deflect":
			# This defender's only "deflect" is his own arm firing.
			_spawn_deflect_spark(attacker)
			_start_riposte()
			return
	if kind == "block" and is_guarding():
		guard_flash_time = Cfg.GUARD_FLASH_TIME
		_update_guard_ring()
		_spawn_block_spark(attacker)


## The posture break: the framework enters the stagger; his live
## cast, combo, charge, korvai and counted blocks die with the
## phrase (the break is a reset beat, and the transition that may
## follow starts clean). A charge live at the break has resolved
## as interrupted: its gate starts here.
func _on_posture_break() -> void:
	super._on_posture_break()
	if dead:
		return
	if fight_state == FightState.CHARGE_CAST or fight_state == FightState.CHARGE_TRAVEL:
		charge_gate_left = Cfg.MAHISH_CHARGE_GATE
	kit.cancel_cast()
	tala.end_korvai("boss_broken")
	combo = []
	counted_blocks.clear()
	charge_kind = ""
	chain_armed = false
	chain_gap_pending = false
	passes_left = 0
	punishing = false
	punish_clock = 0.0
	_punish_clear_time = 0.0
	strike_flash.visible = false  # D21's fix, carried: no wedge burns across the window
	strike_flash_time = 0.0
	_enter_fight(FightState.DECIDE)


## The transition (the sheet's Requirement 4): everything live at
## the strike tick cancels - cast, charge, korvai - and nothing
## resolves during the fall or the rise; the gate and the beat
## hold because both tick only inside _tick_fighting. The next
## phase's opening is armed by transition_ended, below.
func _begin_transition() -> void:
	super._begin_transition()
	if fight_state == FightState.CHARGE_CAST or fight_state == FightState.CHARGE_TRAVEL:
		charge_gate_left = Cfg.MAHISH_CHARGE_GATE
	kit.cancel_cast()
	tala.end_korvai("transition")
	combo = []
	counted_blocks.clear()
	charge_kind = ""
	chain_armed = false
	chain_gap_pending = false
	passes_left = 0
	opening_charge_pending = false  # re-armed by transition_ended for phase 2
	opening_pillar_pending = false  # re-armed by transition_ended for phase 3
	intro_step = -1
	opening_charge_deferred = false  # the appointments start undeferred in a new phase (D55)
	opening_hold_time = 0.0
	intro_deferred = false
	intro_hold_time = 0.0
	_enter_fight(FightState.DECIDE)


## The resumption: the incoming phase's bookkeeping counts from
## here, and its opening appointment is armed - phase 2's high
## charge, phase 3's pillar.
func _on_transition_ended(phase: int) -> void:
	phase_phrases = 0
	if phase == 2:
		opening_charge_pending = true
	elif phase == 3:
		opening_pillar_pending = true


## The phase signature (the pip presentation design, section 5.3):
## boundary 1 cracks the gem crown; boundary 2 casts the sword
## down and lowers the head, and the guard never appears again.
func _apply_phase_signature(phase: int) -> void:
	super._apply_phase_signature(phase)
	if phase >= 2:
		crown_cracked = true
	if phase >= 3:
		sword_cast_down = true
		head_low = true


func _posture_decay_rate() -> float:
	# D17/D18 gating on his own row: pressure pauses decay, and the
	# pause starts when the pressure clock starts counting. Phase 3
	# pauses it permanently (the sheet's section 9.3 resolution).
	# Outside FIGHTING the framework owns the bar.
	if pip_state != PipState.FIGHTING:
		return 0.0
	if current_phase() >= 3:
		return 0.0
	if pressure:
		return 0.0
	var player := _player()
	if player != null and distance_to(player) > Cfg.ENEMY_STRIKE_RANGE:
		return 0.0
	return Cfg.MAHISH_POSTURE_DECAY


func _posture_pause_time() -> float:
	return Cfg.DUMMY_POSTURE_PAUSE


func _on_hit(_damage: float) -> void:
	if dead:
		_present_death()
		return
	body_flash_time = Cfg.HIT_FLASH_TIME
	_apply_body_flash()


func _on_mahish_died() -> void:
	_present_death()


## The death presentation: the framework's DEAD is terminal, so
## the corpse holds as a white silhouette for the shipped frames
## and then hides, once (died and _on_hit can both arrive).
func _present_death() -> void:
	if _death_presented:
		return
	_death_presented = true
	kit.cancel_cast()
	tala.end_korvai("owner_died")
	combo = []
	counted_blocks.clear()
	strike_flash.visible = false
	strike_flash_time = 0.0
	sweep_telegraph.visible = false
	swing_trail.visible = false
	swing_trail.time_left = 0.0
	guard_ring.visible = false
	guard_flash_time = 0.0
	telegraph_fill.visible = false
	telegraph_ghost.visible = false
	charge_fill.visible = false
	charge_ghost.visible = false
	danger_mark.visible = false
	silhouette_time = float(Cfg.DEATHBLOW_SILHOUETTE_FRAMES) / 60.0
	body_flash_time = silhouette_time
	_apply_body_flash()


func _on_hp_changed(_hp: float, _max_hp: float) -> void:
	bars.queue_redraw()


func _on_posture_changed(new_posture: float, _max_posture: float, _is_broken: bool) -> void:
	var rise := new_posture - last_posture
	last_posture = new_posture
	if rise > 0.0 and rise >= Cfg.DEFLECT_POSTURE:
		body_flash_time = BODY_FLASH_TIME
		_apply_body_flash()
		bars.flash(Cfg.DEFLECT_BAR_FLASH_TIME, Cfg.DEFLECT_BAR_FLASH_COLOR, Cfg.DEFLECT_BAR_FLASH_SCALE)
	elif rise >= Cfg.BLOCK_BAR_FLASH_MIN:
		bars.flash(Cfg.BLOCK_BAR_FLASH_TIME, Cfg.BLOCK_BAR_FLASH_COLOR, 1.0)
	bars.on_posture_changed()


## The deflect contact spark at the blade midpoint (the dummy's
## read, D26's authored burst riding the two fighters).
func _spawn_deflect_spark(attacker: Combatant) -> void:
	var host := get_parent()
	if host == null or attacker == null or not is_instance_valid(attacker):
		return
	var spark := SpriteFx.make("deflect")
	spark.name = "DeflectSpark"
	spark.track_a = self
	spark.track_b = attacker
	host.add_child(spark)
	spark.global_position = (global_position + attacker.global_position) * 0.5


## The block contact spark, the deflect spark's sibling (D26).
func _spawn_block_spark(attacker: Combatant) -> void:
	var host := get_parent()
	if host == null or attacker == null or not is_instance_valid(attacker):
		return
	var spark := SpriteFx.make("block")
	spark.name = "BlockSpark"
	spark.track_a = self
	spark.track_b = attacker
	host.add_child(spark)
	spark.global_position = (global_position + attacker.global_position) * 0.5


# -- presentation ---------------------------------------------------------------

func _update_visuals(delta: float) -> void:
	if dead and silhouette_time > 0.0:
		silhouette_time = maxf(0.0, silhouette_time - delta)
		if silhouette_time <= 0.0:
			body.visible = false
			sword.visible = false
			dropped_sword.visible = false
			head.visible = false
			crown.visible = false
			visible = false
	_update_sword(delta)
	_apply_body_flash()
	dropped_sword.visible = pip_state == PipState.STAGGERED and not dead
	_update_strike_flash(delta)
	_update_swing_trail(delta)
	_update_guard_ring()
	_update_telegraphs()
	_update_head()
	_update_charge_telegraph()


func _apply_body_flash() -> void:
	if body == null:
		return
	body.modulate = BODY_FLASH_MODULATE if body_flash_time > 0.0 else Color.WHITE


## The head rides the body's front; through a charge cast its
## height is the tell itself, drawn from charge_head_offset();
## phase 3's signature holds it low.
func _update_head() -> void:
	if head == null:
		return
	var drop := 0.0
	if fight_state == FightState.CHARGE_CAST:
		drop = -charge_head_offset() * Cfg.TILE_PX
	elif head_low:
		drop = HEAD_LOW_Y
	head.position = Iso.project_dir(facing_angle) * HEAD_FORWARD + Vector2(0, HEAD_REST_Y + drop)
	head.visible = not dead
	if crown != null:
		crown.position = head.position + Vector2(0, -8)
		crown.modulate = CROWN_CRACKED_COLOR if crown_cracked else Color.WHITE
		crown.visible = not dead


## The charge telegraph (the D42 rule at boss width): the ghost is
## the rectangle the travel will test - from his position along his
## facing for the wall run (the travel cap or the arena bound,
## D55) plus the reach - and the fill grows along it with cast
## progress. The dip draws in the perilous family. Both hide when
## the travel begins: the body is the tell from there.
func _update_charge_telegraph() -> void:
	if fight_state != FightState.CHARGE_CAST or dead:
		charge_fill.visible = false
		charge_ghost.visible = false
		return
	var dir0 := Vector2.from_angle(facing_angle)
	var far := (plane + dir0 * Cfg.MAHISH_CHARGE_MAX_TRAVEL).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	var len_tiles := plane.distance_to(far) + Cfg.KIT_CHARGE_REACH
	var progress := clampf(fight_time / charge_cast_time, 0.0, 1.0) if charge_cast_time > 0.0 else 1.0
	charge_ghost.polygon = _charge_rect_points(len_tiles)
	charge_fill.polygon = _charge_rect_points(len_tiles * progress)
	charge_fill.color = CHARGE_DIP_FILL_COLOR if charge_kind == "dip" else CHARGE_FILL_COLOR
	charge_ghost.visible = true
	charge_fill.visible = true


func _charge_rect_points(len_tiles: float) -> PackedVector2Array:
	var dir := Iso.project_dir(facing_angle)
	var perp := Vector2(dir.y, -dir.x)
	var half := Cfg.MAHISH_CHARGE_WIDTH * 0.5 * Cfg.TILE_PX
	var front := dir * len_tiles * Cfg.TILE_PX
	return PackedVector2Array([perp * half, front + perp * half, front - perp * half, -perp * half])


func _update_sword(delta: float) -> void:
	if sword == null:
		return
	var active := _swing_active()
	match fight_state:
		FightState.WINDUP:
			var wind := clampf(fight_time / _windup_time(), 0.0, 1.0)
			if wind <= Cfg.WINDUP_HOLD_FRAC:
				sword_offset = lerpf(entry_sword_offset, deg_to_rad(_windup_sword_deg()), _ease_out(wind / Cfg.WINDUP_HOLD_FRAC))
			else:
				sword_offset = deg_to_rad(_windup_sword_deg())  # the hold
		FightState.STRIKE:
			var sweep := clampf(fight_time / active, 0.0, 1.0)
			sword_offset = lerpf(deg_to_rad(_windup_sword_deg()), deg_to_rad(_strike_sword_deg()), _ease_out(sweep))
		FightState.RECOVER:
			var lower := clampf(fight_time / recover_time, 0.0, 1.0)
			sword_offset = lerpf(entry_sword_offset, deg_to_rad(RECOVER_SWORD_DEG), _ease_in_out(lower))
		_:
			# Phase 3's signature: at rest the sword stays cast down.
			var rest_deg := RECOVER_SWORD_DEG if sword_cast_down else 0.0
			sword_offset = move_toward(sword_offset, deg_to_rad(rest_deg), deg_to_rad(SWORD_RETURN_RATE_DEG) * delta)
	var tip := SWORD_PIVOT + Iso.project_dir(facing_angle + sword_offset) * SWORD_LENGTH
	sword.points = PackedVector2Array([SWORD_PIVOT, tip])
	sword.visible = not dead and pip_state != PipState.STAGGERED
	match fight_state:
		FightState.WINDUP:
			if _is_perilous():
				sword.modulate = TELEGRAPH_RED
			elif _swing().get("delayed", false):
				sword.modulate = DELAYED_SWORD_COLOR  # the held beat reads gold (the dummy's D read)
			else:
				sword.modulate = Color.WHITE
		FightState.STRIKE:
			sword.modulate = Color.RED
		_:
			sword.modulate = SWORD_TAN


func _windup_sword_deg() -> float:
	if attack_kind == "sweep":
		return SWEEP_WINDUP_SWORD_DEG
	if _swing().get("heavy", false):
		return Cfg.DUMMY_HEAVY_WINDUP_SWORD_DEG
	return WINDUP_SWORD_DEG


func _strike_sword_deg() -> float:
	if attack_kind == "sweep":
		return SWEEP_STRIKE_SWORD_DEG
	return STRIKE_SWORD_DEG


## The guard ring's reads, in the dummy's priority order: the
## block's red flash, pressure's steady orange, the arm's gold
## (brightening per counted block, full when armed), then the
## pressure build-up. In phase 3 the ring never appears: its
## absence is the phase's signature read.
func _update_guard_ring() -> void:
	if current_phase() >= 3:
		guard_ring.visible = false
		return
	if guard_flash_time > 0.0:
		guard_ring.visible = true
		var color := GUARD_FLASH_COLOR
		color.a = GUARD_FLASH_COLOR.a * guard_flash_time / Cfg.GUARD_FLASH_TIME
		guard_ring.default_color = color
	elif pressure and not dead:
		guard_ring.visible = true
		guard_ring.default_color = PRESSURE_RING_COLOR
	elif not counted_blocks.is_empty() and not dead and is_guarding():
		guard_ring.visible = true
		var gold := DEFLECT_RING_COLOR
		gold.a = clampf(0.4 + 0.6 * float(counted_blocks.size()) / float(Cfg.MAHISH_ARM_BLOCKS), 0.0, 1.0)
		guard_ring.default_color = gold
	elif no_resolution_time >= Cfg.PRESSURE_TIME * 0.5 and not dead and pip_state == PipState.FIGHTING:
		guard_ring.visible = true
		var build := PRESSURE_RING_COLOR
		build.a = PRESSURE_RING_COLOR.a * clampf(no_resolution_time / Cfg.PRESSURE_TIME, 0.0, 1.0)
		guard_ring.default_color = build
	else:
		guard_ring.visible = false


func _whoosh_cue() -> String:
	if _is_perilous():
		return "whoosh_perilous"
	var heavy: bool = _swing().get("heavy", false)
	return "whoosh_heavy" if heavy else "whoosh_light"


## The strike flash: the translucent red wedge of the real hitbox
## at the resolve moment (the sweep: his full ring at 1.8).
func _show_strike_flash() -> void:
	var pts := PackedVector2Array()
	var half_span_deg := rad_to_deg(_swing_arc())
	match attack_kind:
		"sweep":
			pts = _arc_points(facing_angle, 180.0, _sweep_radius() * Cfg.TILE_PX)
			pts.append_array(_arc_points(facing_angle, -180.0, STRIKE_FLASH_INNER))
		_:
			pts = _arc_points(facing_angle, half_span_deg, _swing_range() * Cfg.TILE_PX)
			pts.append_array(_arc_points(facing_angle, -half_span_deg, STRIKE_FLASH_INNER))
	strike_flash.polygon = pts
	strike_flash.color = STRIKE_FLASH_COLOR
	strike_flash.visible = true
	strike_flash_time = STRIKE_FLASH_FADE


func _update_strike_flash(delta: float) -> void:
	if strike_flash_time <= 0.0:
		strike_flash.visible = false
		return
	strike_flash_time = maxf(0.0, strike_flash_time - delta)
	var fade := STRIKE_FLASH_COLOR
	fade.a = STRIKE_FLASH_ALPHA * strike_flash_time / STRIKE_FLASH_FADE
	strike_flash.color = fade
	strike_flash.visible = strike_flash_time > 0.0


## The swing trail: the ribbon along the swing arc for the active
## phase, from the same range / arc the hit test uses (the sweep:
## his real ring at 1.8).
func _update_swing_trail(delta: float) -> void:
	if fight_state == FightState.STRIKE and not dead:
		_reveal_swing_trail(clampf(fight_time / _swing_active(), 0.0, 1.0))
	swing_trail.tick(delta)


func _cap_swing_trail() -> void:
	_reveal_swing_trail(1.0)


func _reveal_swing_trail(t: float) -> void:
	var color := SwingTrail.PERILOUS_COLOR if _is_perilous() else SwingTrail.NORMAL_COLOR
	var et := _ease_out(clampf(t, 0.0, 1.0))
	var outer := 0.0
	match attack_kind:
		"sweep":
			outer = _sweep_radius() * Cfg.TILE_PX
			swing_trail.reveal_arc(facing_angle, PI, outer * SwingTrail.RIBBON_INNER_FRAC, outer, et, color)
		_:
			outer = _swing_range() * Cfg.TILE_PX
			swing_trail.reveal_arc(facing_angle, _swing_arc(), outer * SwingTrail.RIBBON_INNER_FRAC, outer, et, color)


## Telegraphs: the sweep's red ring at his real 1.8 radius and the
## danger mark, phase-locked to windup progress (D14); the dip's
## gather and travel carry the mark too (its perilous ink); the
## hitbox fill telegraph (D28) under them.
func _update_telegraphs() -> void:
	var winding := fight_state == FightState.WINDUP or fight_state == FightState.STRIKE
	sweep_telegraph.visible = winding and attack_kind == "sweep"
	var show_mark := (winding and _is_perilous()) \
		or (charge_kind == "dip" and (fight_state == FightState.CHARGE_CAST or fight_state == FightState.CHARGE_TRAVEL))
	if show_mark and not _danger_was_shown:
		perilous_fx.restart()
	perilous_fx.visible = show_mark
	danger_mark.visible = show_mark
	_danger_was_shown = show_mark
	if sweep_telegraph.visible:
		var progress := _windup_progress()
		var pulse_color := TELEGRAPH_COLOR
		pulse_color.a = lerpf(Cfg.TELEGRAPH_PULSE_MIN, Cfg.TELEGRAPH_PULSE_MAX, progress)
		danger_mark.scale = Vector2.ONE * (Cfg.DANGER_MARK_SCALE_MIN + Cfg.DANGER_MARK_SCALE_GAIN * progress)
		sweep_telegraph.default_color = pulse_color
	_update_hitbox_telegraph()


## D28's hitbox fill telegraph: the attack's actual hitbox as a
## faint ghost under a fill that grows with windup progress. In a
## combo only the first swing shows it.
func _update_hitbox_telegraph() -> void:
	var show := not dead and swing_index == 0 \
		and (fight_state == FightState.WINDUP or (fight_state == FightState.STRIKE and not swing_resolved))
	if not show:
		telegraph_fill.visible = false
		telegraph_ghost.visible = false
		return
	var progress := _windup_progress()
	telegraph_ghost.polygon = _hitbox_shape(1.0)
	telegraph_fill.polygon = _hitbox_shape(progress)
	telegraph_ghost.visible = true
	telegraph_fill.visible = true


func _hitbox_shape(f: float) -> PackedVector2Array:
	match attack_kind:
		"sweep":
			var radius := _sweep_radius() * Cfg.TILE_PX * f
			var disc := PackedVector2Array()
			for i in range(SWEEP_RING_SEGMENTS + 1):
				disc.append(Vector2(cos(TAU * float(i) / float(SWEEP_RING_SEGMENTS)), sin(TAU * float(i) / float(SWEEP_RING_SEGMENTS))) * radius)
			return disc
		_:
			var outer2 := lerpf(STRIKE_FLASH_INNER, _swing_range() * Cfg.TILE_PX, f)
			return _sector_points(Vector2.ZERO, facing_angle, _swing_arc(), STRIKE_FLASH_INNER, outer2)


func _sector_points(centre: Vector2, angle: float, half_span: float, inner: float, outer: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	points.append(centre + Iso.project_dir(angle) * inner)
	var steps := 12
	for i in range(steps + 1):
		var a := angle - half_span + 2.0 * half_span * float(i) / float(steps)
		points.append(centre + Iso.project_dir(a) * outer)
	return points


func _windup_progress() -> float:
	if fight_state == FightState.STRIKE:
		return 1.0
	return clampf(fight_time / _windup_time(), 0.0, 1.0)


func _arc_points(center_angle: float, half_span_deg: float, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in ARC_STEPS + 1:
		var a := center_angle + deg_to_rad(lerpf(-half_span_deg, half_span_deg, float(k) / float(ARC_STEPS)))
		pts.append(Iso.project_dir(a) * radius)
	return pts


static func _ease_out(t: float) -> float:
	return 1.0 - (1.0 - t) * (1.0 - t)


static func _ease_in_out(t: float) -> float:
	return 0.5 - 0.5 * cos(PI * t)
