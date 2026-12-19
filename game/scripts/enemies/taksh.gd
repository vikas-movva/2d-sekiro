class_name Taksh
extends MultiPipEnemy
## D48: Taksh, the Coiled Warden - the mid-boss, the D46 framework's
## first real consumer (docs/decisions.md D48, spec Section 4.15).
## pip_count 2 as data; HP 240 as one reservoir, posture 100 per pip
## on the dummy's decay row. He fights in the framework's
## _tick_fighting with his own fight states. His book is two families
## (spear, coil-lash) on the shipped swing grammar, the coil sweep at
## radius 1.6 as his one perilous, the standing deflect arm (counted
## blocks in a sliding window, the riposte a spear stab), and the
## Kolam Ring as per-owner record variants: taught generously in
## phase 1, tightened in phase 2, the payload never changing. He has
## no dash-attack, no burst, no lunge, no adaptation ladder and no
## respawn: the framework's DEAD is terminal.

enum FightState { DECIDE, ADVANCE, WINDUP, STRIKE, RECOVER }

const FACE_TURN_RATE := 9.0
const APPROACH_SLACK := 0.5            # tiles beyond strike range that trigger ADVANCE (the dummy's)

## Presentation constants: the dummy's, carried so the boss reads in
## the shipped visual language (his own scene tints the body).
const SWORD_PIVOT := Vector2.ZERO
const SWORD_LENGTH := 56.0
const SWORD_TAN := Color(0.82, 0.68, 0.45)
const WINDUP_SWORD_DEG := -50.0
const STRIKE_SWORD_DEG := 60.0
const RECOVER_SWORD_DEG := 80.0
const SWORD_RETURN_RATE_DEG := 240.0
const STAB_SWORD_DEG := 0.0
const SWEEP_WINDUP_SWORD_DEG := -120.0
const SWEEP_STRIKE_SWORD_DEG := 240.0
const STAB_TIP_REACH_FRAC := 0.92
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
const ARC_STEPS := 16
const DEFAULT_WINDUP := 0.4            # only used if WINDUP is forced with no combo loaded

## The coil: the naga ring drawn under his body. Its radius is his
## phase signature (D48, the sheet's Requirement 7): the base radius
## in phase 1, the tightened radius from the transition's rise start
## for the whole of phase 2. Through a sweep windup it tightens
## further with windup progress (the sweep's body tell).
const COIL_RADIUS_PX := 26.0
const COIL_TIGHTENED_RADIUS_PX := 20.0
const COIL_SWEEP_TIGHTEN := 0.18
const COIL_COLOR := Color(0.45, 0.75, 0.55, 0.8)
const COIL_SEGMENTS := 40

## The fiction the encounter layer speaks (boss design 2.1 and 4.4).
## Carried as data: no phase-line text exists for Taksh anywhere in
## the design, so none is invented here (D48).
const INTRO_LINES: Array[String] = [
	"Taksh keeps the water gate. The tank is his.",
	"Mind the coil. It is the whole lesson.",
]
const RING_LESSON := "The coil is the danger. Stand inside it."

@export var spawn_plane := Vector2(8, 8)
## Block-punish aggression (the roster dial): 1.0 for the boss.
@export var block_punish_aggression := 1.0

var fight_state: FightState = FightState.DECIDE:
	set(next):
		fight_state = next
		fight_time = 0.0
		entry_sword_offset = sword_offset
		_on_enter_fight_state(next)
var fight_time := 0.0

var combo: Array = []                  # Array of {"type", "windup", "gap", "heavy"}; one Cfg family row
var swing_index := 0
var phrase_family := ""                # "spear" | "lash" | "sweep" | "riposte": the live phrase's recover source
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
var recover_time := Cfg.TAKSH_RECOVER_SPEAR
var sweep_telegraph: Line2D
var danger_mark: Node2D
var perilous_fx: SpriteFx
var _danger_was_shown := false
var coil_ring: Line2D
var _coil_drawn_radius := -1.0
var silhouette_time := 0.0
var _death_presented := false

## Pressure (D17/D18, the dummy's terms): the no-resolution clock and
## its flip. His advance never bursts (no dash, no burst: D48).
var pressure := false
var no_resolution_time := 0.0

## Block-punish (D29, the dummy's clock at aggression 1.0).
var punish_clock := 0.0
var punishing := false
var _punish_clear_time := 0.0

## The deflect arm (D48): the ages (seconds since the block) of the
## counted blocks still inside the sliding window. A block is counted
## where it resolves, which is only ever a guarding state: counting
## in every guarding state is structural here.
var counted_blocks: Array[float] = []

## Phrase bookkeeping: the fight's first phrase is the spear family,
## and phase 1's first ring cast waits for the first phrase to have
## run. Phase 2 opens with the teaching cast, forced at the rise's
## end and run exactly once.
var first_phrase_pending := true
var phrases_started := 0
var opening_ring_pending := false
var teaching_cast_used := false

var kit: KitCaster


func _ready() -> void:
	add_to_group("enemies")
	body_radius = Cfg.ENEMY_BODY_RADIUS
	body_share = Cfg.BODY_SPLIT_ENEMY
	pip_count = 2
	max_hp = Cfg.TAKSH_MAX_HP
	hp = max_hp
	max_posture = Cfg.TAKSH_MAX_POSTURE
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
	coil_ring = Line2D.new()
	coil_ring.name = "CoilRing"
	coil_ring.closed = true
	coil_ring.width = 3.0
	coil_ring.default_color = COIL_COLOR
	add_child(coil_ring)
	move_child(coil_ring, 0)  # under the body: the ring he stands in
	sweep_telegraph = Line2D.new()
	sweep_telegraph.name = "SweepTelegraph"
	sweep_telegraph.closed = true
	sweep_telegraph.width = TELEGRAPH_WIDTH
	sweep_telegraph.default_color = TELEGRAPH_COLOR
	var ring := PackedVector2Array()
	for k in SWEEP_RING_SEGMENTS:
		ring.append(Vector2.from_angle(TAU * float(k) / float(SWEEP_RING_SEGMENTS)) * Cfg.TAKSH_SWEEP_RADIUS * Cfg.TILE_PX)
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
	kit.setup(self, [Cfg.TAKSH_RING_ID, Cfg.TAKSH_RING_TIGHTENED_ID, Cfg.TAKSH_RING_TEACHING_ID])
	kit.auto_cycle = false  # his casts are decision-point driven (D48)
	bars = TrainingDummy.DummyBars.new()
	bars.name = "Bars"
	bars.dummy = self
	add_child(bars)
	hp_changed.connect(_on_hp_changed)
	posture_changed.connect(_on_posture_changed)
	died.connect(_on_taksh_died)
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
	# source and the visual hides them (the coil ring too).
	var visual := CharacterVisual.attach(self, "res://assets/sprites/taksh/visual_data.json")
	move_child(visual, 2)


@onready var body: Polygon2D = $Body
@onready var sword: Line2D = $Sword
@onready var dropped_sword: Line2D = $DroppedSword


## D56: the visual state CharacterVisual drives the AnimationTree to.
## Taksh has no animation package: his clips were sequenced from the
## set's frames at the set's own preview timings (visual_data.json).
func _visual_state() -> String:
	match pip_state:
		PipState.STAGGERED:
			return "break"
		PipState.FALL:
			return "fall"
		PipState.RISE:
			return "rise"
		PipState.DEAD:
			return "death"
	if kit.is_casting():
		return "cast"
	match fight_state:
		FightState.ADVANCE:
			return "walk"
		FightState.WINDUP, FightState.STRIKE, FightState.RECOVER:
			match attack_kind:
				"stab":
					return "thrust"
				"lash":
					return "lash"
				"sweep":
					return "sweep"
				_:
					return "slash"
		_:
			if is_guarding():
				return "guard"
			var oct := CharacterVisual.octant_of(facing_angle)
			if oct in ["e", "se", "ne", "n"]:
				return "idle_hold_" + oct
			return "idle2" if current_phase() >= 2 else "idle"


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return  # every clock freezes together (the framework's pattern)
	super._physics_process(delta)
	_update_visuals(delta)


## The fiction lines, for the encounter layer (see the constants).
func boss_lines() -> Dictionary:
	return {"intro": INTRO_LINES, "ring_lesson": RING_LESSON}


## The coil's standing radius in px: the phase signature as a reader.
func coil_radius_px() -> float:
	return COIL_TIGHTENED_RADIUS_PX if signature_phase >= 2 else COIL_RADIUS_PX


## The arm is armed while at least TAKSH_ARM_BLOCKS counted blocks
## sit inside the sliding window.
func arm_armed() -> bool:
	return counted_blocks.size() >= Cfg.TAKSH_ARM_BLOCKS


# -- the fight tick (the framework's FIGHTING state) ---------------------------

func _tick_fighting(delta: float) -> void:
	var player := _player()
	kit.tick(delta, player)
	# The arm's sliding window: counted blocks age out.
	for i in counted_blocks.size():
		counted_blocks[i] += delta
	while not counted_blocks.is_empty() and counted_blocks[0] > Cfg.TAKSH_ARM_WINDOW:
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
	var player_node := player as Player
	var in_block_phase := player_node != null \
		and player_node.state == Player.State.GUARD \
		and player_node.guard_age > Cfg.DEFLECT_WINDOW \
		and Input.is_action_pressed("deflect")
	if in_block_phase and block_punish_aggression > 0.0 \
			and distance_to(player_node) <= Cfg.DUMMY_AGGRO_RANGE:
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
	match fight_state:
		FightState.DECIDE:
			_face_player(delta)
			_tick_decide()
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
				_enter_fight(FightState.DECIDE)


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
			# D29: a recover entered while punishing runs at the punish
			# tempo; otherwise the live phrase's own recover.
			recover_time = Cfg.BLOCK_PUNISH_RECOVER if punishing else _family_recover()
		FightState.DECIDE:
			if combo.is_empty():
				attack_kind = "slash"  # a forced WINDUP/STRIKE with no combo is a slash
		_:
			pass


func _family_recover() -> float:
	match phrase_family:
		"spear":
			return Cfg.TAKSH_RECOVER_SPEAR
		"lash":
			return Cfg.TAKSH_RECOVER_LASH
		"sweep":
			return Cfg.TAKSH_SWEEP_RECOVER
		_:
			return Cfg.DUMMY_RECOVER_TIME  # the riposte's one-row phrase


## The decision point. Priority order (D48): phase 2's opening ring
## cast (forced, ahead of the rest), a due ring cast, the sweep roll,
## then the weighted family draw over the families legal at the
## separation. A cast is its own phrase: while one runs, he holds.
func _tick_decide() -> void:
	if kit.is_casting():
		return  # the cast is the phrase; he holds, facing, guarding
	var player := _player()
	if player == null:
		return
	# The phase 2 opening cast begins on the samam at the rise's end:
	# it does not wait for the inter-phrase rest.
	if opening_ring_pending:
		if kit.start_cast(Cfg.TAKSH_RING_TEACHING_ID, player):
			opening_ring_pending = false
			teaching_cast_used = true
		return
	var rest := Cfg.BLOCK_PUNISH_GAP if punishing else Cfg.TAKSH_REST_TIME
	if fight_time < rest:
		return
	var dist := distance_to(player)
	if dist > Cfg.DUMMY_AGGRO_RANGE:
		return
	if _ring_due(player, dist):
		_start_ring_cast(player)
		return
	if dist < Cfg.TAKSH_SWEEP_PICK_RANGE and peril_cooldown <= 0.0 \
			and randf() < Cfg.TAKSH_SWEEP_PICK_CHANCE:
		start_sweep()
		return
	# The weighted draw over the legal families (renormalized over
	# the legal set, the Saran pattern). The fight's first phrase is
	# the spear family: a forced pick, the draw opens after it.
	var spear_legal := dist <= Cfg.DUMMY_STAB_RANGE + APPROACH_SLACK
	var lash_legal := dist <= Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK
	if first_phrase_pending:
		if spear_legal:
			start_spear()
		else:
			_enter_fight(FightState.ADVANCE)
		return
	var w_spear := float(Cfg.TAKSH_SPEAR_WEIGHT) if spear_legal else 0.0
	var w_lash := float(Cfg.TAKSH_LASH_WEIGHT) if lash_legal else 0.0
	var total := w_spear + w_lash
	if total <= 0.0:
		_enter_fight(FightState.ADVANCE)
		return
	var roll := randf() * total
	if roll < w_spear:
		start_spear()
	else:
		start_lash()


func _tick_advance(delta: float) -> void:
	var player := _player()
	if player == null:
		_enter_fight(FightState.DECIDE)
		return
	var dist := distance_to(player)
	# The approach stops when anything is on the table (a phrase is
	# legal, the sweep is in reach, or a ring cast is due) or the
	# player leaves aggro; the decision itself runs at DECIDE.
	var anything_legal := dist <= Cfg.DUMMY_STAB_RANGE + APPROACH_SLACK \
		or dist < Cfg.TAKSH_SWEEP_PICK_RANGE or _ring_due(player, dist)
	if anything_legal or dist > Cfg.DUMMY_AGGRO_RANGE:
		_enter_fight(FightState.DECIDE)
		return
	if dist > 0.001:
		# 5.0 tiles/s in and out of pressure: no burst exists for him.
		plane += (player.plane - plane) / dist * Cfg.TAKSH_MOVE_SPEED * delta
		plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)


## Is a ring cast due at this decision point? The live record's
## cooldown and the caster's cycle gap both ready, the player inside
## the record's range band (the kit's scheduling grammar), and, in
## phase 1, the fight's first phrase already run. Phase 2 due-ness
## reads BOTH tightened records' cooldowns, so consecutive casts
## keep the 12.0 s spacing across the teaching swap.
func _ring_due(player: Combatant, dist: float) -> bool:
	if player == null or kit.is_casting():
		return false
	if current_phase() == 1 and phrases_started < 1:
		return false
	var id := _ring_id()
	var spec := MoveKit.get_spec(id)
	if spec == null:
		return false
	if kit.cooldown_left(id) > 0.0 or kit.gap_left() > 0.0:
		return false
	if current_phase() >= 2 and kit.cooldown_left(Cfg.TAKSH_RING_TEACHING_ID) > 0.0:
		return false
	return dist >= spec.min_range and dist <= spec.max_range


## The record in play: phase 1 the teaching form; phase 2 the
## tightened form (the opening cast uses the teaching-length variant
## directly, not through here).
func _ring_id() -> String:
	return Cfg.TAKSH_RING_TIGHTENED_ID if current_phase() >= 2 else Cfg.TAKSH_RING_ID


func _start_ring_cast(player: Combatant) -> bool:
	return kit.start_cast(_ring_id(), player)


# -- phrase starters (the AI's and the suite's shared entry points) -----------

## The spear family. Deterministic entry point, the dummy's
## start_combo idiom: refuses only when he cannot fight.
func start_spear() -> bool:
	if dead or pip_state != PipState.FIGHTING:
		return false
	combo = Cfg.TAKSH_SPEAR_FAMILY
	swing_index = 0
	phrase_family = "spear"
	attack_kind = _swing_type()
	phrases_started += 1
	first_phrase_pending = false
	_enter_fight(FightState.WINDUP)
	return true


## The coil-lash family. Same contract as start_spear.
func start_lash() -> bool:
	if dead or pip_state != PipState.FIGHTING:
		return false
	combo = Cfg.TAKSH_LASH_FAMILY
	swing_index = 0
	phrase_family = "lash"
	attack_kind = _swing_type()
	phrases_started += 1
	_enter_fight(FightState.WINDUP)
	return true


## The coil sweep, his one perilous: the settled sweep at radius
## TAKSH_SWEEP_RADIUS. Refuses while the shared perilous cooldown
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
	phrases_started += 1
	_enter_fight(FightState.WINDUP)
	return true


## A ring cast on the record in play (the suite's entry point; the
## AI goes through the decision point). Phase 2's first cast is the
## teaching-length record, exactly once.
func start_ring_cast() -> bool:
	var player := _player()
	if player == null or dead or pip_state != PipState.FIGHTING:
		return false
	if current_phase() >= 2 and not teaching_cast_used:
		if kit.start_cast(Cfg.TAKSH_RING_TEACHING_ID, player):
			teaching_cast_used = true
			return true
		return false
	return _start_ring_cast(player)


## The riposte (D48): a spear stab on the shipped riposte windup,
## started the tick his deflect lands, interrupting any live phrase
## or cast - but only when the player stands inside the stab's reach
## at the deflect moment; beyond it the arm fires with no riposte.
func _start_riposte() -> void:
	var target := _player()
	if target == null or distance_to(target) > Cfg.DUMMY_STAB_RANGE:
		return
	kit.cancel_cast()
	combo = [{"type": "stab", "windup": Cfg.DUMMY_RIPOSTE_WINDUP, "gap": 0.0, "heavy": false}]
	swing_index = 0
	phrase_family = "riposte"
	attack_kind = "stab"
	phrases_started += 1
	_enter_fight(FightState.WINDUP)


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
	match attack_kind:
		"sweep":
			return Cfg.SWEEP_ACTIVE
		"stab":
			return Cfg.DUMMY_STAB_ACTIVE
	return Cfg.DUMMY_STRIKE_ACTIVE


## The sweep tests and draws at HIS radius; every other swing reads
## the shipped grammar.
func _sweep_radius() -> float:
	return Cfg.TAKSH_SWEEP_RADIUS


func _swing_range() -> float:
	return Cfg.DUMMY_STAB_RANGE if _swing_type() == "stab" else Cfg.ENEMY_STRIKE_RANGE


func _swing_arc() -> float:
	return Cfg.DUMMY_STAB_ARC_RAD if _swing_type() == "stab" else Cfg.ENEMY_STRIKE_ARC_RAD


func _tick_windup_drift(delta: float) -> void:
	var player := _player()
	if player == null:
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


## A strike resolution on either side ends pressure and restarts the
## no-resolution clock (D17/D18): only CONTACT resolutions count, so
## callers invoke this where a strike actually reaches its target.
func _note_resolution() -> void:
	no_resolution_time = 0.0
	pressure = false


func _on_own_resolution(_kind: String, _attacker: Combatant, _defender: Combatant) -> void:
	_note_resolution()


## The hit test at the resolve moment. Slash / stab: the player
## inside the swing's range x arc. Sweep: every living combatant
## inside his ring, 360 degrees.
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
		_enter_fight(FightState.RECOVER)


# -- guard, the arm, and the framework hooks ----------------------------------

## His guard covers the states he can fight from (the shipped
## grammar): DECIDE (which includes holding through a ring cast),
## ADVANCE, WINDUP and STRIKE. RECOVER is open.
func is_guarding() -> bool:
	if pip_state != PipState.FIGHTING:
		return false
	match fight_state:
		FightState.DECIDE, FightState.ADVANCE, FightState.WINDUP, FightState.STRIKE:
			return true
		_:
			return false


## The arm fires here: an armed arm makes the next blocked player
## strike a deflect at the standing prices, and the counted blocks
## clear. Combatant's deflect branch applies the prices, the shove,
## the hitstop and the Prana reward; the riposte rides the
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
## cast, combo and counted blocks die with the phrase (the break is
## a reset beat, and the transition that may follow starts clean).
func _on_posture_break() -> void:
	super._on_posture_break()
	if dead:
		return
	kit.cancel_cast()
	combo = []
	counted_blocks.clear()
	punishing = false
	punish_clock = 0.0
	_punish_clear_time = 0.0
	strike_flash.visible = false  # D21's fix, carried: no wedge burns across the window
	strike_flash_time = 0.0
	_enter_fight(FightState.DECIDE)


## The transition (the sheet's Requirement 5): a cast in progress at
## the deathblow's strike tick is cancelled here - the telegraph
## hides and nothing resolves during the fall or the rise - and the
## first phrase of phase 2 is the opening ring cast, which no phase
## 1 remainder can delay (start_cast bypasses the cycle gap, and the
## teaching record's cooldown is its own).
func _begin_transition() -> void:
	super._begin_transition()
	kit.cancel_cast()
	combo = []
	counted_blocks.clear()
	opening_ring_pending = false  # re-armed by transition_ended for phase 2
	_enter_fight(FightState.DECIDE)


func _on_transition_ended(phase: int) -> void:
	if phase == 2 and not teaching_cast_used:
		opening_ring_pending = true


## The phase signature (Requirement 7): the framework records the
## phase; the coil's drawn radius reads it (coil_radius_px), so the
## tighter set holds for the whole phase from the rise's start.
func _apply_phase_signature(phase: int) -> void:
	super._apply_phase_signature(phase)


func _posture_decay_rate() -> float:
	# D17/D18: pressure pauses decay outright, and the pause starts
	# when the pressure clock starts counting. Outside FIGHTING the
	# framework owns the bar (the rise runs it), so no decay there.
	if pip_state != PipState.FIGHTING:
		return 0.0
	if pressure:
		return 0.0
	var player := _player()
	if player != null and distance_to(player) > Cfg.ENEMY_STRIKE_RANGE:
		return 0.0
	return Cfg.DUMMY_POSTURE_DECAY


func _posture_pause_time() -> float:
	return Cfg.DUMMY_POSTURE_PAUSE


func _on_hit(_damage: float) -> void:
	if dead:
		_present_death()
		return
	body_flash_time = Cfg.HIT_FLASH_TIME
	_apply_body_flash()


func _on_taksh_died() -> void:
	_present_death()


## The death presentation: the framework's DEAD is terminal, so the
## corpse holds as a white silhouette for the shipped frames and
## then hides, once (died and _on_hit can both arrive).
func _present_death() -> void:
	if _death_presented:
		return
	_death_presented = true
	kit.cancel_cast()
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
			coil_ring.visible = false
			visible = false
	_update_sword(delta)
	_apply_body_flash()
	dropped_sword.visible = pip_state == PipState.STAGGERED and not dead
	_update_strike_flash(delta)
	_update_swing_trail(delta)
	_update_guard_ring()
	_update_telegraphs()
	_update_coil()


func _apply_body_flash() -> void:
	if body == null:
		return
	body.modulate = BODY_FLASH_MODULATE if body_flash_time > 0.0 else Color.WHITE


## The coil under his feet: its standing radius is the phase
## signature; through a sweep windup it tightens with progress (the
## sweep's body tell). Rebuilt only when the radius actually moves.
func _update_coil() -> void:
	var radius := coil_radius_px()
	if fight_state == FightState.WINDUP and attack_kind == "sweep" and not dead:
		radius *= 1.0 - COIL_SWEEP_TIGHTEN * _windup_progress()
	if absf(radius - _coil_drawn_radius) > 0.01:
		_coil_drawn_radius = radius
		var pts := PackedVector2Array()
		for k in COIL_SEGMENTS:
			pts.append(Vector2.from_angle(TAU * float(k) / float(COIL_SEGMENTS)) * radius)
		coil_ring.points = pts
	coil_ring.visible = not dead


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
			sword_offset = move_toward(sword_offset, 0.0, deg_to_rad(SWORD_RETURN_RATE_DEG) * delta)
	var tip := SWORD_PIVOT + Iso.project_dir(facing_angle + sword_offset) * _sword_length(active)
	sword.points = PackedVector2Array([SWORD_PIVOT, tip])
	sword.visible = not dead and pip_state != PipState.STAGGERED
	match fight_state:
		FightState.WINDUP:
			sword.modulate = TELEGRAPH_RED if _is_perilous() else Color.WHITE
		FightState.STRIKE:
			sword.modulate = Color.RED
		_:
			sword.modulate = SWORD_TAN


func _windup_sword_deg() -> float:
	match attack_kind:
		"sweep":
			return SWEEP_WINDUP_SWORD_DEG
		"stab":
			return STAB_SWORD_DEG
	if _swing().get("heavy", false):
		return Cfg.DUMMY_HEAVY_WINDUP_SWORD_DEG
	return WINDUP_SWORD_DEG


func _strike_sword_deg() -> float:
	match attack_kind:
		"sweep":
			return SWEEP_STRIKE_SWORD_DEG
		"stab":
			return STAB_SWORD_DEG  # a thrust stays on the line
	return STRIKE_SWORD_DEG


## A thrust shoots the blade out along the line over its active
## phase, peaking toward the swing's real reach.
func _sword_length(active: float) -> float:
	if fight_state != FightState.STRIKE or attack_kind != "stab":
		return SWORD_LENGTH
	var t := clampf(fight_time / active, 0.0, 1.0)
	return lerpf(SWORD_LENGTH, Cfg.DUMMY_STAB_RANGE * Cfg.TILE_PX * STAB_TIP_REACH_FRAC, sin(t * PI))


## The guard ring's reads, in the dummy's priority order: the
## block's red flash, pressure's steady orange, the arm's gold
## (brightening per counted block, full when armed), then the
## pressure build-up.
func _update_guard_ring() -> void:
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
		gold.a = clampf(0.4 + 0.6 * float(counted_blocks.size()) / float(Cfg.TAKSH_ARM_BLOCKS), 0.0, 1.0)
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
	if _swing_type() == "stab":
		return "whoosh_stab"
	var heavy: bool = _swing().get("heavy", false)
	return "whoosh_heavy" if heavy else "whoosh_light"


## The strike flash: the translucent red wedge of the real hitbox at
## the resolve moment (the sweep: his full ring at 1.6).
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
## his real ring at 1.6).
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
		"stab":
			outer = _swing_range() * Cfg.TILE_PX
			swing_trail.reveal_thrust(facing_angle, _swing_arc(), outer * SwingTrail.RIBBON_INNER_FRAC, outer, et, color)
		_:
			outer = _swing_range() * Cfg.TILE_PX
			swing_trail.reveal_arc(facing_angle, _swing_arc(), outer * SwingTrail.RIBBON_INNER_FRAC, outer, et, color)


## Telegraphs: the sweep's red ring at his real 1.6 radius and the
## danger mark, phase-locked to windup progress (D14); the hitbox
## fill telegraph (D28) under them.
func _update_telegraphs() -> void:
	var winding := fight_state == FightState.WINDUP or fight_state == FightState.STRIKE
	sweep_telegraph.visible = winding and attack_kind == "sweep"
	var show_mark := winding and _is_perilous()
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
