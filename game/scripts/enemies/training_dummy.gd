class_name TrainingDummy
extends Combatant
## Sparring dummy for the duel loop. Guards by default with hyper-armor (player
## strikes cost it posture, never HP, and never interrupt it), attacks with the
## telegraphed combo patterns A/B/C from Cfg.DUMMY_COMBOS plus the two perilous
## attacks of moveset v1 (D10: the 360-degree sweep and the lunge thrust, both
## telegraphed red from windup start and sharing one cooldown), is open during
## RECOVER / STAGGERED / DEAD, staggers on posture break (D28: no overhead
## marker marks the stagger; the read is the posture bar and the HUD), and
## respawns after a deathblow or an HP death.
##
## `state` is public: assigning it runs the same entry path as the AI, so tests
## can force any state (a forced STRIKE with no combo is a slash with
## DEFAULT_WINDUP timings). Damage resolves mid-swing, Cfg.STRIKE_RESOLVE_FRAC
## into STRIKE, never on entry. To force a perilous attack deterministically
## call start_sweep() / start_lunge(): the AI uses the same two methods, both
## honour the shared cooldown and return false when refused.
##
## Feel pass v2 (D12): each swing draws a ribbon along its real arc for the
## active phase (white; red for the two perilous swings) and plays its
## weight's whoosh at STRIKE entry; an HP hit flashes the body white
## (Cfg.HIT_FLASH_TIME), a blocked strike flashes the red guard ring, and the
## floating posture bar eases toward the true value and flashes on a break.
## Feel pass v3 (D13): readable attacks (the windup eases out to the cocked
## angle and HOLDS it, windup facing 9 rad/s, longer windups in Cfg), a
## perilous warn sting + pulsing telegraphs + a red danger mark, a 2-frame
## white silhouette at the deathblow's impact frame, and a block that sparks.
## Feel pass v6 (D16): the encounter teaches in stages. `phase` (1 to 5)
## gates which moves the AI may SELECT (never how a move executes): a single
## teach slash, then combo A, then the sweep alone, then the lunge alone,
## then the full moveset above. Advancement is by demonstrated answer only
## (deflects / break + deathblow / sweeps survived / a Mikiri, counted in
## Cfg.TEACH_*), with no timers and no fail states; a respawn keeps the live
## phase, and phase_prompt() is the one text the HUD prompt shows.
## Feel pass v7 (D17): the real duel gets honest. A posture break opens a
## timed deathblow window (Cfg.DEATHBLOW_WINDOW) instead of an open-ended
## stagger: execute inside it or the dummy recovers at half posture. While
## the player camps outside strike range the dummy builds PRESSURE
## (Cfg.PRESSURE_TIME): posture decay pauses and its advance bursts to
## Cfg.PRESSURE_ADVANCE_SPEED until the next strike resolves. Combo D adds
## a delayed second swing whose long-held cock breaks the learned rhythm.
## Phase 3 counts only sweeps the player took no damage from, and a player
## death records the live phase so the retry reload restores the lesson
## instead of returning to phase 1 (a cold start still begins at phase 1).
## Dash-attack (D33): in phase 5 the dummy may close mid distance with a
## DASH instead of running at the player (the CEO's playtest direction):
## a 0.12 s gather, travel at 14.0 tiles per second on a line locked at
## dash start to the usual 2.2 tile stop, then exactly one light slash at
## a 0.40 s windup. The travel is movement only (no hitbox) and the dash
## is a guarding state whose blocks count toward the deflect arm like
## ADVANCE blocks. For a dash-enabled enemy the pressure burst is
## retired: pressure-engaged ADVANCE stays at walk speed and the dash
## does the closing (the burst survives at dash_attack_aggression 0).

enum State { IDLE_GUARD, ADVANCE, WINDUP, STRIKE, RECOVER, STAGGERED, DEAD, DASH }

## Feel pass v3 (D13): 9.0 rad/s (was 6.0) toward the player while guarding and
## winding up - the playtest circled the dummy faster than the old arc could
## turn, so the orbit was free. The facing still LOCKS at STRIKE.
const FACE_TURN_RATE := 9.0
# Feel pass v1: 0.5 (was 1.5) so combos start close enough for the 56 px blade to reach.
const APPROACH_SLACK := 0.5            # tiles beyond strike range that trigger ADVANCE
# Top-down presentation (D9): the body sits centered on the plane point and
# the sword is a ray from that point. Radii are screen px (one tile = Cfg.TILE_PX).
const SWORD_PIVOT := Vector2.ZERO
# Feel pass v1: 56 px blade + ~18 px body reaches the 1.7-tile strike range.
const SWORD_LENGTH := 56.0
const SWORD_TAN := Color(0.82, 0.68, 0.45)
const WINDUP_SWORD_DEG := -50.0        # sword pulls back over the windup
const STRIKE_SWORD_DEG := 60.0         # ...and sweeps to this over the active phase
const RECOVER_SWORD_DEG := 80.0        # lowered while open
const SWORD_RETURN_RATE_DEG := 240.0   # deg/s ease back to the guard angle
# Moveset v1: the stab and the lunge point the sword straight at the player
# (that IS their telegraph) and thrust along that line; the sweep winds far
# back and carries the blade a full circle over its active phase.
const STAB_SWORD_DEG := 0.0
const SWEEP_WINDUP_SWORD_DEG := -120.0
const SWEEP_STRIKE_SWORD_DEG := 240.0
const STAB_TIP_REACH_FRAC := 0.92      # how far toward the swing's reach the blade shoots on a thrust
## Feel pass v1: the body's over-bright flash on a DEFLECT / MIKIRI posture
## charge (0.1 s); feel pass v2 keeps the HP-damage hit flash separate
## (Cfg.HIT_FLASH_TIME). One mechanism (body_flash_time -> body.modulate), so
## a hit never double-flashes.
const BODY_FLASH_TIME := 0.1
const BODY_FLASH_MODULATE := Color(3.0, 3.0, 3.0)  # over-bright: clamps the gray-brown body to white
## Feel pass v2: the dummy's guard is omnidirectional (hyper-armor, no bearing
## test), so its guard arc is a full ring hugging the body; it shows only as
## the red flash when posture lands through a block (Cfg.GUARD_FLASH_TIME).
## Radius inside the sweep telegraph's ring, so the two never read the same.
const GUARD_RING_RADIUS := 22.0
const GUARD_RING_SEGMENTS := 32
const GUARD_FLASH_COLOR := Color(1.0, 0.25, 0.1, 0.95)
## Feel pass v7 (D17): the pressure state's read - the guard ring holds in
## this warm orange while pressure is active (the block flash's red keeps
## priority), and a delayed swing's blade reads gold through its windup.
const PRESSURE_RING_COLOR := Color(1.0, 0.6, 0.15, 0.85)
const DELAYED_SWORD_COLOR := Color(1.0, 0.8, 0.2)
## Feel pass v8 (D18): the guard escalation's read - while counted blocks
## stand against the player (phase 5), the guard ring holds in this pale
## gold, brightening with each counted block, under the block flash's red
## and the pressure orange in priority.
const DEFLECT_RING_COLOR := Color(1.0, 0.85, 0.4)
## Feel pass v9 (D19): phase 5's two one-time lessons. The guard lesson
## shows on first entry into phase 5; the flask lesson arms the first time
## the dummy hurts the player in phase 5 while charges remain. Each shows
## once per run (the statics below), in the prompt's established voice.
const P5_GUARD_LESSON := "THE GUARD LEARNS - watch the gold ring: blocked swings arm its deflect"
const P5_FLASK_LESSON := "YOU ARE HURT - drink the flask (Q / D-pad up) when the dance gives you room"
## Dash-attack (D33): the third phase 5 lesson, in the same form - armed
## by the first dash-attack trigger in a run, shown once per run.
const P5_DASH_LESSON := "IT DASHES TO CLOSE - deflect the swing that follows"
## Adaptation ladder (D45): the fourth and fifth phase 5 lessons, in the
## same form - armed by the ladder's stage entries (the block stage, then
## the parry stage), shown once per run.
const P5_ADAPT1_LESSON := "IT HAS YOUR MEASURE - IT GUARDS YOUR STRIKES NOW"
const P5_ADAPT2_LESSON := "IT PARRIES - STOP FEEDING IT STRIKES"
## Adaptation ladder (D45): how long the guard ring holds its full-gold
## snap on a stage entry.
const ADAPT_SNAP_TIME := 0.35
const ARC_STEPS := 16
const DEFAULT_WINDUP := 0.4            # only used if STRIKE/WINDUP is forced with no combo loaded
# Feel pass v1: strike flash, a fading red wedge of the ACTUAL hitbox (range x
# arc of the swing) drawn at the resolve moment.
# D28: the fade is a brief 0.12 s. At 0.25 s the wedge lingered on the D26
# sprite crescent and read as the old code-drawn swing arc drawn over the
# art; its settled role is the resolve CONFIRMATION - a flash at the
# resolve instant, same geometry, same red, same peak alpha.
const STRIKE_FLASH_FADE := 0.12
const STRIKE_FLASH_ALPHA := 0.3
const STRIKE_FLASH_INNER := 10.0
const STRIKE_FLASH_COLOR := Color(1.0, 0.2, 0.2)
# Moveset v1: perilous telegraphs read red from windup start; the sweep draws
# its ring at the real hit radius, the lunge a line along its dash path.
const TELEGRAPH_RED := Color(1.0, 0.15, 0.1)
const TELEGRAPH_COLOR := Color(1.0, 0.15, 0.1, 0.6)
const TELEGRAPH_WIDTH := 3.0
const SWEEP_RING_SEGMENTS := 48
# D28: the hitbox fill telegraph (every enemy windup, first combo swing
# only): a faint full-shape ghost under a fill that grows radially with
# windup progress, both in the hitbox red family (D15's language).
const HITBOX_TELEGRAPH_FILL_COLOR := Color(1.0, 0.25, 0.2, 0.30)
const HITBOX_TELEGRAPH_GHOST_COLOR := Color(1.0, 0.25, 0.2, 0.08)
# D28: the lunge's coil (windup presentation): body and sword translate
# backward along the facing by these px at full cock, so the thrust reads
# as a draw-back before it fires. The sword travels further, so the blade
# retracts toward the body. Presentation only; no timing changes.
const LUNGE_COIL_PX := 10.0
const LUNGE_COIL_SWORD_PX := 16.0
# Dash-attack (D33): the closing dash's gather coil (the same draw-back
# language as the lunge's, on the dash's own numbers) and the forward
# lean the body carries through the travel. Presentation only.
const DASH_COIL_PX := 8.0
const DASH_COIL_SWORD_PX := 12.0
const DASH_LEAN_PX := 4.0
## Dash-attack (D33): the afterimage's starting alpha, the player's own
## dash value (player.gd's DASH_GHOST_ALPHA) - one dash language.
const DASH_GHOST_ALPHA := 0.35
# D28: the thrust lance (interim code-drawn, until Art's thrust trail
# sheet lands): a tapered lance with a white-hot core along the locked
# lunge direction, extending past the blade over the dash.
const THRUST_STREAK_LEN := 64.0
const THRUST_STREAK_COLOR := Color(1.0, 0.3, 0.25, 0.5)
const THRUST_STREAK_CORE_COLOR := Color(1.0, 0.95, 0.9, 0.85)

## Where the dummy stands at start and after every respawn (tile units).
@export var spawn_plane := Vector2(8, 12)

var state: State = State.IDLE_GUARD:
	set(next):
		state = next
		state_time = 0.0
		entry_sword_offset = sword_offset
		_on_enter_state(next)
var state_time := 0.0
## D56: the sprite visual (CharacterVisual) and the package it loads;
## Saran points the path at his own package before super._ready().
var visual: CharacterVisual
var visual_data_path := "res://assets/sprites/katha/visual_data.json"
## Feel pass v6 (D16): the teaching phase (1 to 5). Public on purpose: the
## HUD reads it for the prompt, the suite sets it to reach a phase directly
## (5 restores the pre-D16 full-moveset AI), and _advance_phase() is the only
## path that moves it forward in play. Per-phase answer counters sit below;
## they reset on every advance and persist across respawns inside a phase.
signal phase_changed(new_phase: int)

## Feel pass v7 (D17): the phase a player died in, recorded on the death
## and consumed by the next dummy's _ready (the retry reload restores the
## lesson). Static, so it survives the scene reload; 0 means no death is
## owed a restore, and a cold start (a fresh process) always begins at 1.
static var retry_phase := 0

## Feel pass v9 (D19): the phase 5 lessons' shown latches. Static like
## retry_phase, so they survive respawns and the death-retry reload inside
## a run; a cold start teaches again.
static var p5_guard_lesson_shown := false
static var p5_flask_lesson_shown := false
## Dash-attack (D33): the dash lesson's shown latch, static like the two
## above so it survives respawns and the death-retry reload inside a run.
static var p5_dash_lesson_shown := false
## Adaptation ladder (D45): the two adaptation lessons' shown latches,
## static like the three above.
static var p5_adapt1_lesson_shown := false
static var p5_adapt2_lesson_shown := false

var phase := 1
var phase_deflects := 0                # phase 1: player deflects of this dummy's strikes
var phase_break_seen := false          # phase 2: a posture break has landed, the deathblow is still owed
var phase_sweeps := 0                  # phase 3: sweeps the player survived or escaped
var phase_mikiris := 0                 # phase 4: Mikiri counters landed
var _phase_player_bound := false       # the player's strike_resolved is tapped once, lazily (spawn order varies)
## Feel pass v9 (D19): the flask lesson's arm - set when this dummy first
## hurts the player in phase 5 while the player still holds charges.
var flask_lesson_armed := false
## Dash-attack (D33): the dash lesson's arm - set on the first
## dash-attack trigger (start_dash_attack), so the lesson appears before
## the player's first answer to the maneuver is judged.
var dash_lesson_armed := false
## Adaptation ladder (D45): the two adaptation lessons' arms - set on the
## stage entries themselves (the block stage arms the first, the parry
## stage the second).
var adapt1_lesson_armed := false
var adapt2_lesson_armed := false
var combo: Array = []                  # Array of {"type", "windup", "gap", "heavy"}; one Cfg.DUMMY_COMBOS row
var swing_index := 0
var last_combo_index := 0              # start_combo(-1) never repeats this one
var sword_offset := 0.0                # radians relative to facing_angle
var entry_sword_offset := 0.0          # sword_offset when the current state began
var body_flash_time := 0.0
var last_posture := 0.0
var bars: DummyBars
## Feel pass v1: strike flash fade countdown (seconds) and its reused wedge node.
var strike_flash_time := 0.0
var strike_flash: Polygon2D
## Feel pass v2: the red guard-ring flash countdown (seconds; a block landed),
## its reused ring node, and the ribbon along the swing arc (one node, reused
## every swing: white, or red for a perilous swing).
var guard_flash_time := 0.0
var guard_ring: Line2D
var swing_trail: SwingTrail
## D28: consecutive swings alternate the trail crescent's mirror; toggled
## on each STRIKE entry (the riposte's swing counts too).
var trail_mirror := false
## D28: the hitbox fill telegraph (see _update_hitbox_telegraph): the
## growing fill and its full-shape ghost, rebuilt per tick in WINDUP.
var telegraph_fill: Polygon2D
var telegraph_ghost: Polygon2D
## D28: the lunge's thrust lance (see _update_thrust_streak): a container
## with a tapered polygon and a core line, plus its fade countdown.
var thrust_streak: Node2D
var streak_lance: Polygon2D
var streak_core: Line2D
var streak_time_left := 0.0
## Moveset v1: what the current WINDUP / STRIKE is doing. "slash" / "stab" for
## combo swings, "sweep" / "lunge" for the perilous attacks (the latter two
## share peril_cooldown). swing_resolved gates the one mid-swing resolve;
## lunge_angle is the thrust direction locked at windup end; lunge_start
## is where the dummy stood at that same lock (D42: the hit rectangle's
## anchor).
var attack_kind := "slash"
var swing_resolved := false
var lunge_angle := 0.0
var lunge_start := Vector2.ZERO
var peril_cooldown := 0.0
var recover_time := Cfg.DUMMY_RECOVER_TIME  # RECOVER length; a Mikiri extends it
var was_in_lunge_band := false         # one lunge roll per entry into the band while advancing
var sweep_telegraph: Line2D
var lunge_telegraph: Line2D
## Feel pass v7 (D17): anti-stalemate pressure. no_resolution_time counts
## the seconds the player has spent outside strike range with no strike
## resolving on either side; at Cfg.PRESSURE_TIME, pressure turns true and
## holds until the next resolution (see _note_resolution).
var pressure := false
var no_resolution_time := 0.0
## Guard overhaul (D29): block-punish, pressure's in-range mirror. While the
## player holds a guard in its block phase inside aggro range, punish_clock
## runs; at the effective delay (Cfg.BLOCK_PUNISH_DELAY /
## block_punish_aggression) punishing turns true and holds until the player
## has been continuously out of the block phase for Cfg.BLOCK_PUNISH_GRACE.
## block_punish_aggression is per-enemy temperament: 1.0 is the standard
## dummy, 0 disables the punish for this enemy outright, higher values
## punish sooner. The timings it shortens live in Cfg (shared).
@export var block_punish_aggression := 1.0
var punish_clock := 0.0
var punishing := false
var _punish_clear_time := 0.0
## Dash-attack (D33): the closing dash, per-enemy temperament on the
## block_punish_aggression precedent. dash_attack_aggression scales the
## shared Cfg timings: the effective cooldown is Cfg.DASH_ATTACK_COOLDOWN
## / aggression and the effective selection roll is Cfg.DASH_ATTACK_ROLL
## * aggression (clamped to 1.0); 1.0 is the standard dummy, 0 disables
## the dash for this enemy outright (and, in DASH pressure mode,
## restores its pressure burst),
## 2.0 halves the cooldown. dash_dir and dash_target are locked at dash
## start: the travel runs at the player's position at dash start and
## stops 2.2 tiles short of it, and never tracks or curves after.
@export var dash_attack_aggression := 1.0
## Pressure mode (D47): what pressure does to the advance, per enemy
## (the roster tuning sheet, Requirement 5). DASH is the shipped D33
## behavior: the burst belongs to an enemy whose dash-attack is
## disabled by its parameter. BURST keeps the 9.0 burst under pressure
## regardless of the dash dial; NEITHER never bursts, so an archetype
## can have the dash off and the burst off at once.
enum PressureMode { DASH, BURST, NEITHER }
@export var pressure_mode := PressureMode.DASH
## The pattern gap as per-enemy data (D47, Requirement 2): the tempo
## between decision points. Defaults to the shipped dummy value, so
## Katha's tempo is unchanged; a trash mob tier sets its own.
@export var pattern_gap := Cfg.DUMMY_PATTERN_GAP
## Only a teaching enemy binds as the HUD's teach dummy (D47); trash
## mobs clear this so the HUD never teaches off them.
var teaches := true
var dash_cooldown := 0.0
var dash_dir := Vector2.ZERO
var dash_target := Vector2.ZERO
var dash_ghosts_spawned := 0
var was_in_dash_band := false         # one dash roll per entry into the band while advancing
## Adaptation ladder (D45): the dummy's answer to being fed strikes,
## replacing the D18 counting arm whole. adapt_count climbs on resolved
## player strikes in phase 5 (blocked +ADAPT_BLOCKED_WEIGHT in every
## guarding state, clean hit +ADAPT_CLEAN_WEIGHT) and decays 1 per
## ADAPT_DECAY_INTERVAL of strike-quiet (adapt_quiet_time). adapt_stage
## latches per duel: 0 open, 1 block stage (braced coverage and relief),
## 2 parry stage (the shipped deflect, adapt_parry_armed, re-arming when
## the counter reaches adapt_rearm_at). adapt_snap_time is the stage-entry
## ring snap. reset_adaptation() clears all of it; respawn calls it.
var adapt_count := 0
var adapt_stage := 0
var adapt_parry_armed := false
var adapt_rearm_at := 0
var adapt_quiet_time := 0.0
var adapt_snap_time := 0.0
## Feel pass v8 (D18): combo D's delayed hold accent fires once per delayed
## windup, at the moment the cocked pose settles into the hold.
var delayed_cue_fired := false
## Feel pass v3 (D13): the deathblow impact frame - the corpse holds as a white
## silhouette for DEATHBLOW_SILHOUETTE_FRAMES before it hides - and the red
## danger mark shown above the dummy during a perilous windup/strike.
var silhouette_time := 0.0
var danger_mark: Node2D
## D26: the danger mark's drawing is the authored perilous indicator
## sprite (a SpriteFx child of the mark container, hold_last set), and
## _danger_was_shown edges its draw-in replay per windup.
var perilous_fx: SpriteFx
var _danger_was_shown := false
## D24: the DeathblowFlash is parented to the arena host, not to the dummy,
## so the corpse hide cannot reach it through the tree; the reference was
## kept to free it beside the body/sword hides in the DEAD branch.
## D26: the flash is now the deathblow burst sprite, which frees itself at
## its authored end (see _spawn_death_flash); the reference is kept for
## the suite, and the DEAD branch no longer frees it.
var death_flash: Node2D

@onready var body: Polygon2D = $Body
@onready var sword: Line2D = $Sword
@onready var dropped_sword: Line2D = $DroppedSword


func _ready() -> void:
	# Feel pass v7 (D17): a retry after a death restores the phase the
	# player died in; the record is consumed here so it restores once.
	if retry_phase > 1:
		phase = retry_phase
		retry_phase = 0
	add_to_group("enemies")
	body_radius = Cfg.ENEMY_BODY_RADIUS  # D10 solid body
	body_share = Cfg.BODY_SPLIT_ENEMY
	max_hp = Cfg.DUMMY_MAX_HP
	hp = max_hp
	max_posture = Cfg.DUMMY_MAX_POSTURE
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
	move_child(strike_flash, 0)  # beneath Body, Sword and Bars
	# Feel pass v2: the ribbon along the swing arc (a motion trail, distinct from
	# the strike flash above) and the guard ring that flashes red on a block.
	swing_trail = SwingTrail.new()
	swing_trail.name = "SwingTrail"
	swing_trail.sheet_kind = "dummy"  # D26: the authored dummy crescent set
	swing_trail.visible = false
	add_child(swing_trail)
	move_child(swing_trail, 1)  # above the strike flash, beneath the telegraphs and Body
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
		ring.append(Vector2.from_angle(TAU * float(k) / float(SWEEP_RING_SEGMENTS)) * Cfg.SWEEP_RADIUS * Cfg.TILE_PX)
	sweep_telegraph.points = ring
	sweep_telegraph.visible = false
	add_child(sweep_telegraph)
	move_child(sweep_telegraph, 0)
	lunge_telegraph = Line2D.new()
	lunge_telegraph.name = "LungeTelegraph"
	lunge_telegraph.width = TELEGRAPH_WIDTH
	lunge_telegraph.default_color = TELEGRAPH_COLOR
	lunge_telegraph.visible = false
	add_child(lunge_telegraph)
	move_child(lunge_telegraph, 0)
	# D28: the hitbox fill telegraph - under everything else, so the fill
	# reads as floor truth beneath the fighters, the trails and the wedge.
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
	# D28: the thrust lance container (lance polygon + core line), drawn
	# above the body it emanates from; _update_thrust_streak drives it.
	thrust_streak = Node2D.new()
	thrust_streak.name = "ThrustStreak"
	thrust_streak.visible = false
	streak_lance = Polygon2D.new()
	streak_lance.name = "Lance"
	streak_lance.color = THRUST_STREAK_COLOR
	thrust_streak.add_child(streak_lance)
	streak_core = Line2D.new()
	streak_core.name = "Core"
	streak_core.width = 2.0
	streak_core.default_color = THRUST_STREAK_CORE_COLOR
	thrust_streak.add_child(streak_core)
	add_child(thrust_streak)
	# Feel pass v3 (D13): the danger mark - a red exclamation above the dummy,
	# the screen-symbol read the playtest asked for, up for the whole perilous
	# windup + strike.
	danger_mark = Node2D.new()
	danger_mark.name = "DangerMark"
	# D26: the authored perilous indicator sprite replaces the code-drawn
	# exclamation (two polygons). The container keeps the D13 contract the
	# suite pins: seated at Cfg.DANGER_MARK_Y above the head, visible for
	# the whole perilous windup + strike, swelling with windup progress.
	# The sprite's anchor is its bottom centre, so the glyph stands on
	# the mark point; it draws itself in on windup entry and holds its
	# final frame for the rest of the telegraph (SpriteFx.hold_last).
	perilous_fx = SpriteFx.make("perilous")
	perilous_fx.name = "PerilousIndicator"
	perilous_fx.hold_last = true
	perilous_fx.visible = false
	danger_mark.add_child(perilous_fx)
	danger_mark.position = Vector2(0, Cfg.DANGER_MARK_Y)
	danger_mark.visible = false
	add_child(danger_mark)
	bars = DummyBars.new()
	bars.name = "Bars"
	bars.dummy = self
	add_child(bars)
	hp_changed.connect(_on_hp_changed)
	posture_changed.connect(_on_posture_changed)
	died.connect(_on_died_sfx)  # feel pass v1: deathblow and HP death share the boom
	strike_resolved.connect(_on_strike_resolved)  # feel pass v2: the block's red guard ring
	strike_resolved.connect(_on_own_resolution)  # feel pass v7: a resolution on the dummy ends pressure
	posture_broken.connect(bars.on_posture_broken)  # feel pass v2: the posture bar flashes on a break
	posture_broken.connect(_on_phase_posture_broken)  # feel pass v6: phase 2 arms on the break
	_bind_phase_player.call_deferred()  # feel pass v6: the player may spawn after the dummy
	super._ready()
	_enter(State.IDLE_GUARD)
	_update_visuals(0.0)
	# D56: the sprite visual (an AnimationTree state machine over
	# AnimationPlayer clips, Godot's built-in systems) replaces the
	# code-drawn body; Body and Sword stay as the flash and geometry
	# source and the visual hides them.
	visual = CharacterVisual.attach(self, visual_data_path)
	move_child(visual, 3)


## D56: the visual state CharacterVisual drives the AnimationTree to.
## Katha's package has one attack clip (the teaching slash), so every
## sword phrase wears it; ADVANCE and DASH have no frames in the package
## (named gaps in its manifest) and hold the guard stance. Saran
## overrides this with his own manifest's states.
func _visual_state() -> String:
	match state:
		State.WINDUP, State.STRIKE, State.RECOVER:
			return "teach_slash"
		State.STAGGERED:
			return "break_settle" if state_time < 2.1 else "deathblow_ready"
		State.DEAD:
			return "deathblow"
		State.IDLE_GUARD:
			var p := _player()
			return "idle" if p == null or distance_to(p) > Cfg.DUMMY_AGGRO_RANGE else "guard_hold"
		_:
			return "guard_hold"


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return
	_tick_state(delta)
	super._physics_process(delta)
	_update_visuals(delta)

# -- state machine ------------------------------------------------------------

func _enter(next: State) -> void:
	state = next

func _on_enter_state(next: State) -> void:
	match next:
		State.STRIKE:
			swing_resolved = false  # one resolve per swing, mid-STRIKE (never on entry)
			trail_mirror = not trail_mirror  # D28: alternate the crescent's mirror per swing
			swing_trail.mirrored = trail_mirror
			if attack_kind == "lunge":
				lunge_angle = facing_angle  # the facing LOCKS at windup end
				lunge_start = plane  # D42: the hit rectangle anchors where the dash begins
			# Feel pass v2: the attacker-side whoosh at active-phase entry, by weight.
			Sfx.play_from(get_tree(), _whoosh_cue())
		State.WINDUP:
			delayed_cue_fired = false  # feel pass v8: the hold accent is per-windup
			# Feel pass v3 (D13): the perilous attack announces itself the
			# instant it commits - the warn sting rides the danger mark and the
			# pulsing telegraph (different cue from the STRIKE whoosh, so the
			# "no whoosh during windup" rule still holds).
			if _is_perilous():
				Sfx.play_from(get_tree(), "perilous_warn")
		State.ADVANCE:
			was_in_lunge_band = false  # one lunge roll per entry into the band
			was_in_dash_band = false  # D33: one dash roll per entry into its band
		State.RECOVER:
			# D29: a recover entered while punishing runs at the punish
			# tempo; _on_mikiri lengthens it after entering.
			recover_time = Cfg.BLOCK_PUNISH_RECOVER if punishing else Cfg.DUMMY_RECOVER_TIME
		State.STAGGERED, State.DEAD:
			# D29: the punish never survives the enemy's own stagger or
			# death (nor the player's death: the clock's conditions fail
			# and the grace clears it, and the respawn below resets it).
			punishing = false
			punish_clock = 0.0
			_punish_clear_time = 0.0
			if combo.is_empty():
				attack_kind = "slash"  # a forced WINDUP/STRIKE with no combo is a slash
		State.IDLE_GUARD:
			if combo.is_empty():
				attack_kind = "slash"  # a forced WINDUP/STRIKE with no combo is a slash
		_:
			pass

func _tick_state(delta: float) -> void:
	if not _phase_player_bound:
		_bind_phase_player()  # feel pass v6: retry until the player exists
	# Feel pass v7 (D17): the no-resolution clock. It runs only while a
	# living player camps outside strike range and this dummy can fight;
	# stepping into range does not clear it, only a strike resolution does.
	var live_player := _player()
	if live_player != null and state != State.STAGGERED and state != State.DEAD:
		if distance_to(live_player) > Cfg.ENEMY_STRIKE_RANGE:
			no_resolution_time += delta
			if no_resolution_time >= Cfg.PRESSURE_TIME and not pressure:
				pressure = true
				# Feel pass v9 (D19): the pressure sting, once per engagement.
				Sfx.play_from(get_tree(), "pressure_sting")
	# Guard overhaul (D29): the block-punish clock. It accumulates only while
	# EVERY condition holds (a living player - _player() returns none for a
	# dead one - holding a guard in its block phase with the deflect input
	# still down, this dummy able to fight, the player inside aggro range);
	# any failing tick resets it to zero, no grace on the clock. While
	# punishing, the clear timer runs instead: BLOCK_PUNISH_GRACE of
	# continuous time out of the block phase ends the punish.
	var player_node := live_player as Player
	var in_block_phase := player_node != null \
		and player_node.state == Player.State.GUARD \
		and player_node.guard_age > Cfg.DEFLECT_WINDOW \
		and Input.is_action_pressed("deflect")
	if in_block_phase and state != State.STAGGERED and state != State.DEAD \
			and block_punish_aggression > 0.0 \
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
	state_time += delta
	body_flash_time = maxf(0.0, body_flash_time - delta)
	guard_flash_time = maxf(0.0, guard_flash_time - delta)
	peril_cooldown = maxf(0.0, peril_cooldown - delta)
	dash_cooldown = maxf(0.0, dash_cooldown - delta)  # D33: the dash-attack's own clock
	# Adaptation ladder (D45): the counter decays 1 per full
	# ADAPT_DECAY_INTERVAL of strike-quiet (no resolved player strike);
	# stages latch, so decay never un-enters one. The while keeps
	# adapt_quiet_time inside [0, ADAPT_DECAY_INTERVAL) at every tick end.
	adapt_quiet_time += delta
	while adapt_quiet_time >= Cfg.ADAPT_DECAY_INTERVAL:
		adapt_quiet_time -= Cfg.ADAPT_DECAY_INTERVAL
		if adapt_count > 0:
			adapt_count -= 1
	adapt_snap_time = maxf(0.0, adapt_snap_time - delta)
	match state:
		State.IDLE_GUARD:
			_face_player(delta)
			_tick_idle_guard()
		State.ADVANCE:
			_face_player(delta)
			_tick_advance(delta)
		State.DASH:
			_tick_dash(delta)
		State.WINDUP:
			_face_player(delta)
			_tick_windup_drift(delta)
			# Feel pass v8 (D18): combo D's delayed hold gets its low accent
			# at the exact moment the cocked pose settles into the hold (the
			# WINDUP_HOLD_FRAC point of the windup), once per windup.
			if _swing_delayed() and not delayed_cue_fired \
					and state_time >= _windup_time() * Cfg.WINDUP_HOLD_FRAC:
				delayed_cue_fired = true
				Sfx.play_from(get_tree(), "delayed_hold")
			if state_time >= _windup_time():
				_enter(State.STRIKE)
		State.STRIKE:
			_tick_strike(delta)
		State.RECOVER:
			if state_time >= recover_time:
				_enter(State.IDLE_GUARD)
		State.STAGGERED:
			# Feel pass v7 (D17): the stagger IS the deathblow window; its
			# expiry is the recovery at DEATHBLOW_RECOVER_POSTURE_FRAC.
			if state_time >= Cfg.DEATHBLOW_WINDOW:
				_exit_stagger()
		State.DEAD:
			# Feel pass v3 (D13): the deathblow impact frame - the corpse holds
			# as a white silhouette for DEATHBLOW_SILHOUETTE_FRAMES before it
			# hides (set in _enter_dead), so the enemy is cut, not deleted.
			# Feel pass v4 (D14): the HP death takes the same hold-then-hide.
			if silhouette_time > 0.0:
				silhouette_time = maxf(0.0, silhouette_time - delta)
				if silhouette_time <= 0.0:
					body.visible = false
					sword.visible = false
					dropped_sword.visible = false
					# D26: the deathblow burst is NOT freed here. It is the
					# deathblow's own effect playing out at the death spot
					# on its physics clock (D24 freed the old slash line at
					# this hide; the sprite's contract replaced it, D26).
					visible = false
			if state_time >= Cfg.DUMMY_RESPAWN_TIME:
				_respawn()

## Forces combo A (idx 0), B (idx 1) or C (idx 2); -1 picks a different combo
## than the last one played. The AI uses the same call. Returns false when the
## dummy cannot fight (dead or staggered).
func start_combo(idx: int = -1) -> bool:
	if dead or state == State.DEAD or state == State.STAGGERED:
		return false
	var chosen := idx
	if chosen < 0 or chosen >= Cfg.DUMMY_COMBOS.size():
		# Moveset v1: never the same combo twice running, otherwise a uniform
		# pick over A / B / C (was: A/B alternation, before C existed).
		var n := Cfg.DUMMY_COMBOS.size()
		chosen = (last_combo_index + 1 + randi() % (n - 1)) % n
	last_combo_index = chosen
	combo = Cfg.DUMMY_COMBOS[chosen]
	swing_index = 0
	attack_kind = _swing_type()
	_enter(State.WINDUP)
	return true

## Moveset v1: the two perilous attacks, deterministic entry points for tests
## and the AI alike. Both refuse while the shared cooldown runs or when the
## dummy cannot fight, and otherwise start the red-telegraphed WINDUP. Returns
## false when refused.
func start_sweep() -> bool:
	return _start_perilous("sweep")

func start_lunge() -> bool:
	return _start_perilous("lunge")

func _start_perilous(kind: String) -> bool:
	if dead or state == State.DEAD or state == State.STAGGERED:
		return false
	if peril_cooldown > 0.0:
		return false
	peril_cooldown = Cfg.PERIL_COOLDOWN  # at least this long between perilous attacks
	combo = []
	swing_index = 0
	attack_kind = kind
	_enter(State.WINDUP)
	return true

## Dash-attack (D33): the closing dash's deterministic entry point, for
## tests and the AI alike (the start_combo / start_sweep / start_lunge
## pattern). Bypasses phase and band gating like the other forced
## starters; refuses while the dummy cannot fight, while its cooldown
## runs, or when this enemy's dash_attack_aggression disables the dash.
## On entry the cooldown starts, the travel line locks at the player's
## current position (the stop is the usual 2.2 tiles short of it), the
## phase 5 dash lesson arms, and the whoosh_dash cue fires once - the
## player's own dash cue, fired by the attacker as the dash starts.
func start_dash_attack() -> bool:
	if dead or state == State.DEAD or state == State.STAGGERED:
		return false
	if dash_attack_aggression <= 0.0 or dash_cooldown > 0.0:
		return false
	var player := _player()
	if player == null:
		return false
	dash_cooldown = Cfg.DASH_ATTACK_COOLDOWN / dash_attack_aggression
	var to_player := player.plane - plane
	var dist := to_player.length()
	dash_dir = to_player / dist if dist > 0.001 else Vector2.from_angle(facing_angle)
	dash_target = player.plane - dash_dir * (Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK)
	if dist <= Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK:
		dash_target = plane  # already inside the stop (a forced start): the gather alone, no travel
	dash_ghosts_spawned = 0
	combo = []
	swing_index = 0
	attack_kind = "slash"  # the maneuver's only strike is the follow-up slash
	dash_lesson_armed = true
	Sfx.play_from(get_tree(), "whoosh_dash")
	_enter(State.DASH)
	return true

## Dash-attack (D33): the AI's dash choice, shared by the idle-guard
## decision and the advance's band entry. Every trigger condition lives
## here: phase 5 only, separation inside the band, the cooldown ready,
## the parameter live, and the selection roll (scaled by the enemy's
## aggression, the obvious direction). Returns true when the dash began.
func _try_dash_attack() -> bool:
	if phase < 5 or dash_attack_aggression <= 0.0 or dash_cooldown > 0.0:
		return false
	var player := _player()
	if player == null:
		return false
	var dist := distance_to(player)
	if dist < Cfg.DASH_ATTACK_MIN_RANGE or dist > Cfg.DASH_ATTACK_MAX_RANGE:
		return false
	if randf() >= clampf(Cfg.DASH_ATTACK_ROLL * dash_attack_aggression, 0.0, 1.0):
		return false
	return start_dash_attack()

## The pressure burst is the pressure mode's call (D47). DASH keeps
## the D33 coupling (the burst is the consolation for a disabled
## dash); BURST and NEITHER answer directly.
func _pressure_burst_active() -> bool:
	match pressure_mode:
		PressureMode.BURST:
			return true
		PressureMode.NEITHER:
			return false
		_:
			return dash_attack_aggression <= 0.0

# -- teaching phases (feel pass v6, D16) ----------------------------------------

## The player's strike_resolved carries this dummy's teaching answers
## (deflects in phase 1, the Mikiri in phase 4): tapped once, lazily, because
## the spawn order of the player and the dummy varies by scene.
func _bind_phase_player() -> void:
	if _phase_player_bound:
		return
	var player := _player()
	if player == null:
		return
	player.strike_resolved.connect(_on_phase_answer)
	player.died.connect(_record_retry_phase)  # feel pass v7: the retry restores this phase
	_phase_player_bound = true


## Feel pass v7 (D17): on the player's death, remember the live phase for
## the reload the reset performs. Phase 1 records nothing (it is where a
## cold start begins anyway).
func _record_retry_phase() -> void:
	if phase > 1:
		retry_phase = phase


func _on_phase_answer(kind: String, attacker, defender) -> void:
	if attacker != self:
		return  # only this dummy's own strikes teach its phases
	# Feel pass v9 (D19): the flask lesson arms the first time this dummy
	# hurts the player in phase 5 while the player still holds charges.
	if phase >= 5 and (kind == "hit" or kind == "sweep") and defender is Player and (defender as Player).flask_charges > 0:
		flask_lesson_armed = true
	match phase:
		1:
			if kind == "deflect":
				phase_deflects += 1
				if phase_deflects >= Cfg.TEACH_DEFLECTS:
					_advance_phase()
		4:
			if kind == "mikiri":
				phase_mikiris += 1
				if phase_mikiris >= Cfg.TEACH_MIKIRIS:
					_advance_phase()


## Phase 2's first half: the break arms the advance; the deathblow (in
## execute_deathblow) completes it.
func _on_phase_posture_broken() -> void:
	if phase == 2:
		phase_break_seen = true


## Exactly one phase forward, only once per completion: the counters reset
## on entry, so a trigger that already fired cannot fire the next phase too.
func _advance_phase() -> void:
	if phase >= 5:
		return
	phase += 1
	phase_deflects = 0
	phase_break_seen = false
	phase_sweeps = 0
	phase_mikiris = 0
	phase_changed.emit(phase)


## The HUD prompt for the live phase: one source for the screen and the
## suite. Counts ride along in phases 1 and 3, where the phase counts
## answers; phase 5's line is the completion note the HUD fades.
func phase_prompt() -> String:
	match phase:
		1:
			return "DEFLECT THE SLASH - press deflect as the blade lands (%d / %d)" % [phase_deflects, Cfg.TEACH_DEFLECTS]
		2:
			return "BLOCKING FILLS YOUR POSTURE - DEFLECTING FILLS THEIRS. Break the dummy's posture, then strike the deathblow"
		3:
			return "THE SWEEP CANNOT BE BLOCKED OR DEFLECTED - dash out of the ring untouched, a hit you eat does not count (%d / %d)" % [phase_sweeps, Cfg.TEACH_SWEEPS]
		4:
			return "THE LUNGE IGNORES GUARD - dash INTO the thrust as it lands: the MIKIRI counter"
		_:
			# Feel pass v9 (D19): phase 5's one-time lessons come first -
			# the guard lesson, then the flask lesson once it arms - and
			# the completion line returns when both are retired.
			match phase5_lesson_id():
				"guard":
					return P5_GUARD_LESSON
				"flask":
					return P5_FLASK_LESSON
				"dash":
					return P5_DASH_LESSON
				"adapt1":
					return P5_ADAPT1_LESSON
				"adapt2":
					return P5_ADAPT2_LESSON
			return "FULL MOVESET - the lesson is over, the duel is real"


## Feel pass v9 (D19): which phase 5 lesson is owed, if any: "guard" on
## first entry into phase 5, then "flask" once the flask lesson has armed
## and not yet shown. Dash-attack (D33): then "dash" once the dash lesson
## has armed (the first dash-attack trigger) and not yet shown.
## Adaptation ladder (D45): then "adapt1" and "adapt2" once the ladder's
## stage entries have armed them (the block stage, then the parry stage)
## and not yet shown. Empty when no lesson is owed.
func phase5_lesson_id() -> String:
	if phase < 5:
		return ""
	if not p5_guard_lesson_shown:
		return "guard"
	if flask_lesson_armed and not p5_flask_lesson_shown:
		return "flask"
	if dash_lesson_armed and not p5_dash_lesson_shown:
		return "dash"
	if adapt1_lesson_armed and not p5_adapt1_lesson_shown:
		return "adapt1"
	if adapt2_lesson_armed and not p5_adapt2_lesson_shown:
		return "adapt2"
	return ""


## Feel pass v9 (D19): retire a phase 5 lesson (the HUD calls this when
## the lesson's prompt window expires, so each lesson shows once per run).
func mark_phase5_lesson(id: String) -> void:
	if id == "guard":
		p5_guard_lesson_shown = true
	elif id == "flask":
		p5_flask_lesson_shown = true
	elif id == "dash":
		p5_dash_lesson_shown = true
	elif id == "adapt1":
		p5_adapt1_lesson_shown = true
	elif id == "adapt2":
		p5_adapt2_lesson_shown = true


## Phase 1's only attack: combo A swing 1 alone (Cfg.DUMMY_TEACH_SLASH), so
## the first deflect lesson is one readable beat with no follow-up. Same
## refusal rules as start_combo; the AI is the only caller.
func _start_teach_slash() -> bool:
	if dead or state == State.DEAD or state == State.STAGGERED:
		return false
	combo = Cfg.DUMMY_TEACH_SLASH
	swing_index = 0
	attack_kind = _swing_type()
	_enter(State.WINDUP)
	return true

func _is_perilous() -> bool:
	return attack_kind == "sweep" or attack_kind == "lunge"

func _swing() -> Dictionary:
	return combo[swing_index] if swing_index < combo.size() else {}

func _swing_time(key: String, fallback: float) -> float:
	var data := _swing()
	return float(data[key]) if data.has(key) else fallback

func _swing_type() -> String:
	return _swing().get("type", "slash")

## Feel pass v7 (D17): combo D's second swing carries the "delayed" flag:
## its long windup holds the cocked pose past every learned beat.
func _swing_delayed() -> bool:
	return bool(_swing().get("delayed", false))

## Feel pass v8 (D18): combo E's second swing carries the "quickened" flag:
## its short windup arrives ahead of every learned beat.
func _swing_quickened() -> bool:
	return bool(_swing().get("quickened", false))

## Per swing type: the windup, the active length, the body-center reach and the
## half-arc of the hit test (all from Cfg, the doc table's mirror).
func _windup_time() -> float:
	match attack_kind:
		"sweep":
			return Cfg.SWEEP_WINDUP
		"lunge":
			return Cfg.LUNGE_WINDUP
	return _swing_time("windup", DEFAULT_WINDUP)

func _swing_active() -> float:
	match attack_kind:
		"sweep":
			return Cfg.SWEEP_ACTIVE
		"lunge":
			return Cfg.LUNGE_DASH_TIME
		"stab":
			return Cfg.DUMMY_STAB_ACTIVE
	return Cfg.DUMMY_STRIKE_ACTIVE

func _swing_range() -> float:
	return Cfg.DUMMY_STAB_RANGE if _swing_type() == "stab" else Cfg.ENEMY_STRIKE_RANGE

func _swing_arc() -> float:
	return Cfg.DUMMY_STAB_ARC_RAD if _swing_type() == "stab" else Cfg.ENEMY_STRIKE_ARC_RAD

func _tick_idle_guard() -> void:
	# D29: while punishing, the pattern gap shrinks to BLOCK_PUNISH_GAP; the
	# decision itself still happens only here, at the normal decision point.
	# D47: the normal gap is per-enemy data (the pattern_gap export).
	var gap_now := Cfg.BLOCK_PUNISH_GAP if punishing else pattern_gap
	if state_time < gap_now:
		return
	# Adaptation ladder (D45): the D30 guard hold is retired. The ladder
	# counts in every guarding state, so the counter needs no hold to be
	# reachable, and the decision point runs exactly as shipped in every
	# stage (INV-52 as amended).
	var player := _player()
	if player == null:
		return  # no living player: keep the guard up
	var dist := distance_to(player)
	if dist > Cfg.DUMMY_AGGRO_RANGE:
		return
	# Feel pass v6 (D16): the teaching phases gate move SELECTION here, at the
	# one decision point. The forced starters (start_combo / start_sweep /
	# start_lunge) stay ungated - they are how the suite and this AI both
	# enter a move - and no execution number changes per phase.
	match phase:
		1:
			if dist > Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK:
				_enter(State.ADVANCE)
			else:
				_start_teach_slash()
		2:
			if dist > Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK:
				_enter(State.ADVANCE)
			else:
				start_combo(0)  # combo A only: the phase 1 swing, now chained
		3:
			if dist > Cfg.SWEEP_PICK_RANGE:
				_enter(State.ADVANCE)
			elif peril_cooldown <= 0.0:
				start_sweep()
			# on cooldown at ring range the dummy holds its guard: the next
			# sweep comes off the shared cooldown like any perilous attack
		4:
			if dist > Cfg.LUNGE_PICK_MAX:
				_enter(State.ADVANCE)
			elif dist >= Cfg.LUNGE_PICK_MIN and peril_cooldown <= 0.0:
				start_lunge()
			# inside the band minimum the dummy holds its guard (D16): the
			# lunge needs its band, and spacing is the player's lever
		_:
			# D29: while punishing, the phase 5 selection is BIASED, not
			# rewritten: a perilous attack is preferred when its cooldown
			# allows and the range is legal (the sweep inside its pick
			# range, the lunge from its band), ahead of the usual roll -
			# but the bias never shortens the perilous cooldown, never
			# breaks a fairness floor, and never unlocks a gated move.
			# Otherwise the normal flow runs, which starts a full combo
			# in range. Phases 1-4 get tempo only, never this bias.
			if punishing and peril_cooldown <= 0.0:
				if dist < Cfg.SWEEP_PICK_RANGE:
					start_sweep()
					return
				if dist >= Cfg.LUNGE_PICK_MIN and dist <= Cfg.LUNGE_PICK_MAX:
					start_lunge()
					return
			if _try_perilous(dist):
				return
			# D33: the dash-attack is chosen here, behind the perilous
			# roll (the lunge keeps priority where the bands touch at
			# 3.4 tiles), in place of the advance it replaces. Inside
			# the band a passed roll dashes; outside it, or on a failed
			# roll, the standing flow below runs unchanged.
			if _try_dash_attack():
				return
			if dist > Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK:
				_enter(State.ADVANCE)
			else:
				start_combo()

func _tick_advance(delta: float) -> void:
	var player := _player()
	if player == null:
		_enter(State.IDLE_GUARD)
		return
	var dist := distance_to(player)
	# Feel pass v6 (D16): in phase 3 the approach closes to sweep pick range
	# before stopping - the strike-range stop would park the dummy outside
	# its own ring and the sweep lesson would never start.
	var stop_dist := Cfg.SWEEP_PICK_RANGE if phase == 3 else Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK
	if dist <= stop_dist or dist > Cfg.DUMMY_AGGRO_RANGE:
		_enter(State.IDLE_GUARD)
		return
	# Moveset v1: one lunge roll each time the approach crosses into the band.
	var in_band := dist >= Cfg.LUNGE_PICK_MIN and dist <= Cfg.LUNGE_PICK_MAX
	if in_band and not was_in_lunge_band:
		was_in_lunge_band = true
		if _try_perilous(dist):
			return
	# Dash-attack (D33): one dash roll each time the approach crosses
	# into the dash band, on the lunge's idiom above. A pure approach
	# contains no idle-guard decision point, so without this the dash
	# could never fire inside one - and the approach from far away is
	# the very case the maneuver exists for. The perilous roll above
	# runs first where the bands touch, as at the decision point.
	var in_dash_band := dist >= Cfg.DASH_ATTACK_MIN_RANGE and dist <= Cfg.DASH_ATTACK_MAX_RANGE
	if in_dash_band and not was_in_dash_band:
		was_in_dash_band = true
		if _try_dash_attack():
			return
	if dist > 0.001:
		# Feel pass v7 (D17): pressure turns the advance into a burst at
		# PRESSURE_ADVANCE_SPEED; every other movement number is untouched.
		# Dash-attack (D33): the burst belonged to an enemy whose dash is
		# disabled by its parameter. D47: the burst is the pressure mode's
		# call (_pressure_burst_active); DASH keeps the D33 rule exactly.
		var speed := Cfg.DUMMY_MOVE_SPEED
		if pressure and _pressure_burst_active():
			speed = Cfg.PRESSURE_ADVANCE_SPEED
		plane += (player.plane - plane) / dist * speed * delta
		plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)

## Dash-attack (D33): the closing dash's tick. The first
## DASH_ATTACK_GATHER seconds are the gather: the enemy coils in place
## (the coil is presentation, in _update_coil) and does not travel - the
## gather is the first frame of the tell. Then the travel: a locked
## straight line at DASH_ATTACK_SPEED toward the point locked at dash
## start, body afterimages on the player's dash schedule, facing along
## the line. The travel has no hitbox and resolves nothing; body
## collision (BodyCollision, deferred after every physics frame) still
## separates the fighters if the player steps into the path. Arrival
## hands off to the follow-up's WINDUP.
func _tick_dash(delta: float) -> void:
	if state_time < Cfg.DASH_ATTACK_GATHER:
		return  # the gather: coiled, announced, not yet moving
	facing_angle = dash_dir.angle()
	while dash_ghosts_spawned < Cfg.DASH_GHOSTS \
			and state_time - Cfg.DASH_ATTACK_GATHER >= float(dash_ghosts_spawned) * Cfg.DASH_GHOST_INTERVAL:
		_spawn_dash_ghost()
		dash_ghosts_spawned += 1
	var to_target := dash_target - plane
	var step_len := Cfg.DASH_ATTACK_SPEED * delta
	if to_target.length() <= step_len:
		plane = dash_target.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		_start_dash_follow_up()
	else:
		plane += to_target.normalized() * step_len
		plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)

## Dash-attack (D33): the follow-up - exactly one light slash, combo A
## swing 1's row with the shortened DASH_ATTACK_WINDUP, through the
## normal windup / strike / recover path (the riposte's one-row idiom).
## It shows the hitbox fill telegraph as a first swing (swing_index 0),
## and after it resolves _advance_swing hands off to RECOVER: the
## maneuver never chains into a combo.
func _start_dash_follow_up() -> void:
	combo = [{"type": "slash", "windup": Cfg.DASH_ATTACK_WINDUP, "gap": 0.0, "heavy": false}]
	swing_index = 0
	attack_kind = "slash"
	_enter(State.WINDUP)

## Moveset v1 AI: the perilous roll, shared by the idle decision and the
## approach. The sweep only when the player is already inside its ring, the
## lunge only from its separation band; both behind the one cooldown. Returns
## true when one started.
## Feel pass v6 (D16): the roll is a phase 5 behavior - the teaching phases
## start their one perilous attack directly from the idle decision, so a
## phase can never leak the other perilous move through the approach roll.
func _try_perilous(dist: float) -> bool:
	if phase < 5:
		return false
	if peril_cooldown > 0.0:
		return false
	if dist < Cfg.SWEEP_PICK_RANGE and randf() < Cfg.SWEEP_PICK_CHANCE:
		return start_sweep()
	if dist >= Cfg.LUNGE_PICK_MIN and dist <= Cfg.LUNGE_PICK_MAX and randf() < Cfg.LUNGE_PICK_CHANCE:
		return start_lunge()
	return false

## Feel pass v1: creep toward the player during windup so the strike reaches,
## never closer than Cfg.WINDUP_DRIFT_MIN_DIST. Nothing else touches plane
## during WINDUP, so a deflect shove is never snapped back.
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

## Damage resolves mid-swing (Cfg.STRIKE_RESOLVE_FRAC of the active phase),
## once per swing; the strike flash is drawn at that same moment. The lunge is
## the one exception (spec): its thrust lands at dash end, with the body
## collision resolver having stopped the dash at the player's body if it got there.
func _tick_strike(delta: float) -> void:
	var active := _swing_active()
	if attack_kind == "lunge":
		plane += Vector2.from_angle(lunge_angle) * Cfg.LUNGE_DASH_DIST / Cfg.LUNGE_DASH_TIME * delta
		plane = plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		# D25: a player dashing INTO the thrust meets the blade at first
		# contact, not only at dash end. The two bodies collide mid-dash and
		# the collision separation can carry the player out of the dash-end
		# test entirely (a hair of lunge tilt seeds it), which would whiff a
		# correct Mikiri; the same rectangle test (D42), watched on the
		# way in, resolves the strike the moment a qualifying dash-in
		# enters it.
		# Every other case keeps the dash-end test untouched, so a dash
		# away still escapes exactly as before.
		if not swing_resolved and _lunge_contact_dash_in():
			_resolve_now()
		if not swing_resolved and state_time >= active:
			_resolve_now()
		if state_time >= active:
			_cap_swing_trail()  # feel pass v2: finish the ribbon at STRIKE's exit
			_enter(State.RECOVER)
		return
	if not swing_resolved and state_time >= active * Cfg.STRIKE_RESOLVE_FRAC:
		_resolve_now()
	if attack_kind == "sweep":
		if state_time >= active:
			_cap_swing_trail()
			_enter(State.RECOVER)
	elif state_time >= active + _swing_time("gap", 0.0):
		_cap_swing_trail()
		_advance_swing()

## D25: is the player dashing into this lunge's hit test right now (the
## Mikiri entry)? Inside the hit rectangle (D42) and within
## LUNGE_HIT_RANGE of the dummy's live position (the blade-arrival
## proximity the old sector's radius carried), plus the dash direction
## test of Player._resolve_dash (dot with the direction to the attacker
## above Cfg.MIKIRI_DASH_DOT). Watched per tick during the lunge's STRIKE
## so a qualifying dash-in resolves at first contact.
func _lunge_contact_dash_in() -> bool:
	var p := _player()
	if p == null or p.dead or p.state != Player.State.DASH:
		return false
	var to_player := p.plane - plane
	if to_player.length() > Cfg.LUNGE_HIT_RANGE or to_player.length() < 0.001:
		return false
	if not _in_lunge_rect(p.plane):
		return false
	return p.dash_dir.dot(-to_player.normalized()) > Cfg.MIKIRI_DASH_DOT


## D42: the lunge's hit rectangle, decomposed against a plane point:
## x = distance along the locked direction from the lunge start,
## y = signed distance to the side of it. A point is inside at
## 0..LUNGE_HIT_LENGTH along and LUNGE_HIT_HALF_WIDTH to either side.
func _lunge_rect_coords(point: Vector2) -> Vector2:
	var rel := point - lunge_start
	var dir := Vector2.from_angle(lunge_angle)
	return Vector2(rel.dot(dir), rel.x * dir.y - rel.y * dir.x)


func _in_lunge_rect(point: Vector2) -> bool:
	var coords := _lunge_rect_coords(point)
	return coords.x >= 0.0 and coords.x <= Cfg.LUNGE_HIT_LENGTH \
		and absf(coords.y) <= Cfg.LUNGE_HIT_HALF_WIDTH


func _resolve_now() -> void:
	swing_resolved = true
	_show_strike_flash()
	_resolve_swing()


## Feel pass v7 (D17): a strike resolution on either side ends pressure and
## restarts the no-resolution clock. Feel pass v8 (D18): only CONTACT
## resolutions count - _resolve_swing calls this at each strike that
## actually reaches its target (a hit, block, deflect, Mikiri, or a dash
## i-frame miss), and the dummy's own strike_resolved (the player's
## strikes) calls it through _on_own_resolution. A swing that resolves
## into air notes nothing: the clock and the pressure survive a whiff.
func _note_resolution() -> void:
	no_resolution_time = 0.0
	pressure = false


func _on_own_resolution(_kind: String, _attacker: Combatant, _defender: Combatant) -> void:
	_note_resolution()

## The hit test at the resolve moment. Slash / stab: the player inside the
## swing's range x arc (the stab reaches 1.9 tiles in a 12-degree cone). Sweep:
## every living combatant inside the ring, 360 degrees. Lunge: the player
## inside the charge rectangle (D42) at dash end.
## A "deflect" / "mikiri" result needs no follow-up here: the player's
## take_strike already applied the posture, shove and hitstop.
func _resolve_swing() -> void:
	match attack_kind:
		"sweep":
			var sweep_player := _player()
			var player_hurt := false
			var contacted := false
			for node in get_tree().get_nodes_in_group("combatants"):
				var target := node as Combatant
				if target == null or target == self or target.dead:
					continue
				if distance_to(target) <= Cfg.SWEEP_RADIUS:
					contacted = true  # feel pass v8: the ring reached a body (a dash i-frame miss counts too)
					var res := target.take_strike(Cfg.SWEEP_DAMAGE, 0.0, self, false, "sweep")
					if target == sweep_player and res == "sweep":
						player_hurt = true  # the open branch landed: the player ate it
			if contacted:
				_note_resolution()
			# Feel pass v7 (D17, amending D16): phase 3 counts only a sweep
			# resolved with NO player damage - dashed through (the strike
			# resolves "miss"), dashed away, or out of the ring entirely. A
			# sweep the player eats and survives no longer counts: eating it
			# is not the dash answer the lesson teaches. A killing sweep
			# counts for nothing, as before.
			if phase == 3 and sweep_player != null and not sweep_player.dead and not player_hurt:
				phase_sweeps += 1
				if phase_sweeps >= Cfg.TEACH_SWEEPS:
					_advance_phase()
		"lunge":
			var player := _player()
			if player == null:
				return
			if _in_lunge_rect(player.plane):
				player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, self, true, "thrust")
				_note_resolution()  # feel pass v8: contact (a Mikiri lands here too)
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
			_note_resolution()  # feel pass v8: contact only - the early returns above note nothing

func _advance_swing() -> void:
	if swing_index + 1 < combo.size():
		swing_index += 1
		attack_kind = _swing_type()  # combo C mixes stabs with a slash
		_enter(State.WINDUP)
	else:
		_enter(State.RECOVER)

## Feel pass v7 (D17): the deathblow window's remaining seconds and its
## fraction, read by the suite (D28 removed the marker that presented the
## countdown over the dummy's head). Both are 0 outside the stagger.
func deathblow_window_left() -> float:
	if state != State.STAGGERED:
		return 0.0
	return maxf(0.0, Cfg.DEATHBLOW_WINDOW - state_time)


func deathblow_window_frac() -> float:
	if state != State.STAGGERED:
		return 0.0
	return clampf(1.0 - state_time / Cfg.DEATHBLOW_WINDOW, 0.0, 1.0)


func _exit_stagger() -> void:
	# Feel pass v7 (D17): window expiry recovers at half posture (was the
	# 40 percent POSTURE_BREAK_RESET_FRAC reset): the break was earned, so
	# the dummy comes back under real pressure, not nearly reset.
	posture = Cfg.DEATHBLOW_RECOVER_POSTURE_FRAC * max_posture
	if broken:
		broken = false
		unbroken.emit()
	posture_changed.emit(posture, max_posture, broken)
	_enter(State.IDLE_GUARD)
	if visual != null:
		visual.play_once("break_recover")  # D56: the authored recovery out of the break

## Idempotent: a corpse never re-enters DEAD (that would restart the respawn
## timer). Called for deathblows and, through _on_hit, for HP deaths.
func _enter_dead(from_deathblow: bool) -> void:
	if state == State.DEAD:
		return
	combo = []
	attack_kind = "slash"
	_enter(State.DEAD)
	# Lingering-hitbox fix: the strike wedge and the perilous telegraphs must
	# not survive the death. The wedge normally finishes its fade under the
	# hidden corpse, but _respawn only zeroed the fade timer and never the
	# node's `visible`, and _update_strike_flash leaves `visible` alone once the
	# timer is 0, so a wedge still up at respawn would be re-shown by the body
	# becoming visible again. Hide them here AND on respawn.
	strike_flash.visible = false
	strike_flash_time = 0.0
	sweep_telegraph.visible = false
	lunge_telegraph.visible = false
	# Feel pass v2: the ribbon and the guard ring die with the dummy too.
	swing_trail.visible = false
	swing_trail.time_left = 0.0
	guard_ring.visible = false
	guard_flash_time = 0.0
	# D28: the thrust lance dies with the dummy too (its fade is
	# timer-driven, so hide it explicitly like the trail above).
	thrust_streak.visible = false
	streak_time_left = 0.0
	if from_deathblow:
		# Deliberately NO global hitstop here: the player's DEATHBLOW_EXEC state
		# is the one timer for the deathblow beat (Cfg.HITSTOP_DEATHBLOW). A
		# Hitstop on top would stall that state (Combatants skip
		# _physics_process while frozen) and double the beat to ~0.9 s.
		_spawn_death_flash()
	# Feel pass v3 (D13): the impact frame - the corpse holds as an
	# over-bright white silhouette for DEATHBLOW_SILHOUETTE_FRAMES (0.033 s)
	# before it hides, so the enemy is cut rather than popping out of
	# existence. The DEAD branch in _tick_state does the hiding.
	# Feel pass v4 (D14): the HP death holds the same silhouette - it used to
	# pop out of existence the tick it died.
	silhouette_time = float(Cfg.DEATHBLOW_SILHOUETTE_FRAMES) / 60.0
	body_flash_time = silhouette_time  # the body flash drives the white modulate
	_apply_body_flash()

func _respawn() -> void:
	plane = spawn_plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	# Frame-rate decoupling (D22): a respawn is a teleport. Sync the node to
	# the spawn point now and reset the physics interpolation, so the
	# renderer does not glide the body from the corpse's spot to the spawn.
	position = Iso.to_screen(plane)
	reset_physics_interpolation()
	hp = max_hp
	posture = 0.0
	broken = false
	dead = false
	last_posture = 0.0
	combo = []
	swing_index = 0
	attack_kind = "slash"
	swing_resolved = false
	recover_time = Cfg.DUMMY_RECOVER_TIME
	peril_cooldown = 0.0
	# D29: a respawn starts the block-punish slate clean.
	punishing = false
	punish_clock = 0.0
	_punish_clear_time = 0.0
	dash_cooldown = 0.0  # D33: the dash-attack's clock never survives a respawn either
	# Feel pass v6 (D16): phase and its counters are deliberately NOT reset
	# here - a deathblow respawn respects the live teaching phase. Only the
	# scene reload behind the R reset returns the encounter to phase 1.
	silhouette_time = 0.0  # feel pass v3: never respawn into a pending hide
	danger_mark.visible = false
	perilous_fx.visible = false  # D26: the indicator sprite hides with its container
	_danger_was_shown = false
	sword_offset = 0.0
	body_flash_time = 0.0
	strike_flash_time = 0.0
	strike_flash.visible = false  # see _enter_dead: never re-show a stale wedge
	guard_flash_time = 0.0
	guard_ring.visible = false
	swing_trail.visible = false
	swing_trail.time_left = 0.0
	thrust_streak.visible = false  # D28: the lance never survives a respawn either
	streak_time_left = 0.0
	sweep_telegraph.visible = false
	lunge_telegraph.visible = false
	pressure = false  # feel pass v7: pressure and its clock never survive a respawn
	no_resolution_time = 0.0
	reset_adaptation()  # D45: the ladder never survives a respawn either
	knock_velocity = Vector2.ZERO  # feel pass v1: a shove never survives the respawn
	var player := _player()
	if player != null:
		facing_angle = angle_to(player)
	visible = true
	body.visible = true
	sword.visible = true
	dropped_sword.visible = false
	position = Iso.to_screen(plane)
	hp_changed.emit(hp, max_hp)
	posture_changed.emit(posture, max_posture, broken)
	_enter(State.IDLE_GUARD)
	print("dummy respawned")

# -- Combatant virtuals -------------------------------------------------------

## Hyper-armor: the guard holds in every fighting state regardless of bearing,
## so player strikes cost posture (never HP) and never interrupt a combo.
## RECOVER / STAGGERED / DEAD are open: full damage. (Enemy strikes carry the
## kinds the PLAYER answers to; nothing guards the dummy against a kind.)
## Adaptation ladder (D45): in phase 5 the guard LEARNS. Resolved player
## strikes feed one counter (counted in _on_strike_resolved, where the
## resolution kind is final): a blocked strike +1 in every guarding state,
## a clean hit +2. At the block stage the coverage extends into RECOVER
## (the braced guard, _guards_player_strike) and blocked strikes charge
## posture at the braced relief (_blocked_charge_factor). At the parry
## stage the mirrored deflect goes live under D30's firing rule: an armed
## dummy deflects the next player swing it blocks in ANY guarding state,
## the braced RECOVER included - Combatant charges the player the standard
## deflect posture, shoves them, and the dummy ripostes out of the opening
## (see _on_strike_resolved). The arm re-arms on the counter's +4 climb
## past its firing value. The teaching phases never count, never
## block-stage and never parry: phases 1 to 4 keep the D16 contract.
func _resolve_guard(_attacker_bearing: float, attacker: Combatant, _kind: String) -> String:
	if not _guards_player_strike():
		return "none"
	if phase >= 5 and attacker != null and attacker.is_in_group("player") \
			and adapt_stage >= 2 and adapt_parry_armed:
		adapt_parry_armed = false
		adapt_rearm_at = adapt_count + Cfg.ADAPT_PARRY_REARM
		return "deflect"
	return "block"


## Adaptation ladder (D45): does a player strike resolve against this
## dummy's guard right now? is_guarding()'s states, plus RECOVER from the
## block stage on (the braced coverage). is_guarding() itself is NOT
## widened: posture decay, the block-punish read and every other consumer
## keep their shipped meanings; the coverage is a strike-resolution rule.
func _guards_player_strike() -> bool:
	return is_guarding() or (adapt_stage >= 1 and state == State.RECOVER)


## Adaptation ladder (D45): the braced-guard relief. From the block stage
## on, a blocked player strike charges this dummy's posture at
## ADAPT_BRACED_RELIEF times the final scaled charge (Combatant applies
## the factor after posture_scale).
func _blocked_charge_factor() -> float:
	return Cfg.ADAPT_BRACED_RELIEF if adapt_stage >= 1 else 1.0


## Adaptation ladder (D45): one counted feed. Every resolved player strike
## zeroes the decay clock; a counted weight climbs the counter, enters the
## stages as they are crossed (arming their lessons and the ring snap),
## and re-arms the parry when the climb reaches adapt_rearm_at.
func _adapt_feed(weight: int) -> void:
	adapt_quiet_time = 0.0
	if weight <= 0:
		return
	adapt_count += weight
	if adapt_stage < 1 and adapt_count >= Cfg.ADAPT_BLOCK_STAGE:
		adapt_stage = 1
		adapt1_lesson_armed = true
		adapt_snap_time = ADAPT_SNAP_TIME
	if adapt_stage < 2 and adapt_count >= Cfg.ADAPT_PARRY_STAGE:
		adapt_stage = 2
		adapt_parry_armed = true
		adapt2_lesson_armed = true
		adapt_snap_time = ADAPT_SNAP_TIME
	if adapt_stage >= 2 and not adapt_parry_armed and adapt_count >= adapt_rearm_at:
		adapt_parry_armed = true


## Adaptation ladder (D45): the ladder entire, cleared. Respawn calls it;
## the player's death clears it through the retry reload (a fresh dummy).
func reset_adaptation() -> void:
	adapt_count = 0
	adapt_stage = 0
	adapt_parry_armed = false
	adapt_rearm_at = 0
	adapt_quiet_time = 0.0
	adapt_snap_time = 0.0

func is_guarding() -> bool:
	match state:
		State.IDLE_GUARD, State.ADVANCE, State.WINDUP, State.STRIKE, State.DASH:
			return true
		_:
			return false

func is_deathblow_ready() -> bool:
	# Feel pass v10 (D20): the posture break is the ONLY readiness. The
	# HP-threshold path (EXECUTE_HP_FRAC) is deleted, so no amount of HP
	# damage alone ever makes a deathblow available; the dummy dies by HP
	# only when a strike takes it to 0.
	return not dead and state == State.STAGGERED

func execute_deathblow() -> void:
	# Feel pass v10 (D20) hardening: the execution itself refuses outside
	# the break window, not only its callers' readiness check.
	if dead or state != State.STAGGERED:
		return
	dead = true
	hp = 0.0
	hp_changed.emit(hp, max_hp)
	died.emit()
	# Feel pass v3 (D13): the impact frame - a 2-frame 0.6-alpha screen flash
	# and the deflect ping layered at pitch 0.7 under the boom (_on_died_sfx
	# plays the boom above), so the climax hits like the rest of the game.
	CombatHud.flash_screen(get_tree(), Cfg.DEATHBLOW_FLASH_ALPHA, float(Cfg.DEATHBLOW_SILHOUETTE_FRAMES) / 60.0)
	Sfx.play_from(get_tree(), "deflect", Cfg.DEATHBLOW_PING_PITCH)
	_enter_dead(true)
	# Feel pass v6 (D16): phase 2 completes on a posture break FOLLOWED BY a
	# deathblow - since D20 the break is the only deathblow path there is,
	# and phase_break_seen is its gate, so a break that never gets its
	# deathblow leaves the phase where it is.
	if phase == 2 and phase_break_seen:
		_advance_phase()

func _on_posture_break() -> void:
	if dead:
		return
	# D21 fix: clear the strike wedge on the break, mirroring _enter_dead.
	# The break-causing strike raised the wedge in the same _resolve_now
	# call that lands here, and its fade holds through the deflect hitstop,
	# so without this the red hitbox burns across the break beat into the
	# deathblow window (QA investigation 2026-12-17). Every break path
	# (deflect, block, Mikiri) funnels through this override.
	strike_flash.visible = false
	strike_flash_time = 0.0
	_enter(State.STAGGERED)

## Moveset v1: the Mikiri stomp. Combatant.take_strike already charged the
## posture and the shove; here the dummy commits to the extended recover. A
## posture break from that charge wins (the stagger is the bigger punish).
func _on_mikiri() -> void:
	if broken or state == State.STAGGERED:
		return
	_enter(State.RECOVER)
	# D29: the Mikiri extension rides on the recover base the entry just set
	# (the punish tempo while punishing, the standard time otherwise).
	recover_time += Cfg.MIKIRI_EXTRA_RECOVER

func _on_hit(_damage: float) -> void:
	if dead:
		# HP death (take_strike's open branch set `dead` without a state change):
		# the dummy must still hide, stop its combat states and respawn like a
		# deathblow corpse. Idempotent on an existing corpse (timer kept).
		_enter_dead(false)
		return
	# Feel pass v2: the HP-damage hit flash (Cfg.HIT_FLASH_TIME, 0.08 s), the
	# same single body-flash mechanism as the deflect charge below. Applied at
	# once because the hitstop this hit triggers skips _physics_process, so
	# the white body shows through the freeze instead of after it.
	body_flash_time = Cfg.HIT_FLASH_TIME
	_apply_body_flash()

func _posture_decay_rate() -> float:
	# Feel pass v7 (D17): pressure pauses posture decay outright, so a
	# retreating player cannot drain earned progress by camping range.
	# Feel pass v8 (D18): the pause starts when the pressure CLOCK starts,
	# not when it flips - while a living player is outside strike range
	# with this dummy able to fight, the clock is counting and the decay
	# is already paused. (The clock's own conditions in _tick_state.)
	if pressure:
		return 0.0
	if state != State.STAGGERED and state != State.DEAD:
		var player := _player()
		if player != null and distance_to(player) > Cfg.ENEMY_STRIKE_RANGE:
			return 0.0
	return Cfg.DUMMY_POSTURE_DECAY

func _posture_pause_time() -> float:
	return Cfg.DUMMY_POSTURE_PAUSE

# -- helpers ------------------------------------------------------------------

## Nearest living node in group "player" (plane distance), or null.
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


func _on_hp_changed(_hp: float, _max_hp: float) -> void:
	bars.queue_redraw()


## Feel pass v1: deathblow execute and HP death both emit died, so one hook.
func _on_died_sfx() -> void:
	Sfx.play_from(get_tree(), "deathblow")


## Feel pass v2: a block is the one outcome with a guard in the way, and the
## strike_resolved "block" event is emitted on this defender exactly once per
## blocked strike: the guard ring flashes red (Cfg.GUARD_FLASH_TIME) and the
## body does NOT also flash white, so one outcome reads as one cue (deflect =
## white body + white bars + spark; block = the red ring + its own contact spark).
func _on_strike_resolved(kind: String, attacker: Combatant, _defender: Combatant) -> void:
	# Adaptation ladder (D45): the count is taken here, where the
	# resolution kind is final (a sweep forced to "none" by take_strike
	# can never masquerade as a block, and kit contact, which never routes
	# through the guard, never counts). Phase 5 only, player strikes only:
	# a block +ADAPT_BLOCKED_WEIGHT, a clean hit +ADAPT_CLEAN_WEIGHT; the
	# deflected strike itself does not count (the parry consumes the
	# moment, and the re-arm clock starts after it).
	if phase >= 5 and not dead and attacker != null and attacker.is_in_group("player"):
		if kind == "block":
			_adapt_feed(Cfg.ADAPT_BLOCKED_WEIGHT)
		elif kind == "hit":
			_adapt_feed(Cfg.ADAPT_CLEAN_WEIGHT)
	if kind == "deflect":
		# Feel pass v8 (D18): THIS dummy deflected the player's swing (the
		# only "deflect" this defender can produce is its own, from
		# _resolve_guard). The read mirrors the player's deflect: the same
		# contact spark at the blade midpoint - then the riposte, a prompt
		# single slash out of the guard into the player's recoil.
		_spawn_deflect_spark(attacker)
		_start_riposte()
		return
	if kind == "block" and _guards_player_strike():
		guard_flash_time = Cfg.GUARD_FLASH_TIME
		_update_guard_ring()
		# Feel pass v3 (D13): the block contact spark - the deflect ring, 0.6
		# scale and warm-white, at the blade midpoint, so steel-on-steel reads
		# as contact instead of the sword passing through. D45: a braced
		# block (stage 1 and above) spawns it duller and dimmer, so the
		# relief reads as a different kind of block.
		_spawn_block_spark(attacker, adapt_stage >= 1)


## Feel pass v8 (D18): the riposte - one light attack on a short windup,
## started the tick the deflect lands. A plain combo row of one, so the
## swing flows through the normal windup / strike / recover path and the
## player answers it with the normal verbs.
## Feel pass v9 (D19): the riposte has a second form. The deflect's range
## decides it, read here at the deflect moment (before the deflect shove
## integrates): at or beyond Cfg.DUMMY_RIPOSTE_STAB_RANGE the riposte is a
## stab - the combo C silhouette (Cfg.DUMMY_STAB_RANGE reach, the narrow
## arc, light damage), a normal deflectable strike, never perilous -
## inside it, the slash.
func _start_riposte() -> void:
	var form := "slash"
	var target := _player()
	if target != null and distance_to(target) >= Cfg.DUMMY_RIPOSTE_STAB_RANGE:
		form = "stab"
	combo = [{"type": form, "windup": Cfg.DUMMY_RIPOSTE_WINDUP, "gap": 0.0, "heavy": false}]
	swing_index = 0
	attack_kind = form
	_enter(State.WINDUP)


## Feel pass v8 (D18): the deflect contact spark, the player's own read
## mirrored - the burst at the blade midpoint between the two fighters.
## D26: the authored deflect burst sprite (SpriteFx), same seat and
## tracking contract as the ring it replaces.
func _spawn_deflect_spark(attacker: Combatant) -> void:
	var host := get_parent()
	if host == null or attacker == null or not is_instance_valid(attacker):
		return
	var spark := SpriteFx.make("deflect")
	spark.name = "DeflectSpark"
	# Feel pass v10 (D20): the spark rides the live midpoint of the two
	# fighters (SpriteFx.track_a / track_b).
	spark.track_a = self
	spark.track_b = attacker
	host.add_child(spark)
	spark.global_position = (global_position + attacker.global_position) * 0.5


## Dash-attack (D33): one dash afterimage - a copy of the body polygon
## fading out where the travel passed, the player's own dash pattern
## (player.gd's _spawn_dash_ghost). Tests count them through the
## "dash_ghosts" group, as they do for the player's dash.
func _spawn_dash_ghost() -> void:
	var host := get_parent()
	if host == null:
		return
	var ghost := DashGhost.new()
	ghost.name = "DashGhost%d" % dash_ghosts_spawned
	ghost.polygon = body.polygon
	ghost.color = body.color
	ghost.modulate = Color(1.0, 1.0, 1.0, DASH_GHOST_ALPHA)
	host.add_child(ghost)
	ghost.global_transform = body.global_transform


## Inner class: the afterimage. Holds its shape for DASH_GHOST_FADE,
## fades to invisible and frees itself (the player's DashGhost contract).
class DashGhost extends Polygon2D:
	func _ready() -> void:
		add_to_group("dash_ghosts")
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, Cfg.DASH_GHOST_FADE)
		tw.tween_callback(queue_free)


## Feel pass v3 (D13): the block spark, spawned on the parent like every other
## flash so it survives the dummy's presentation changes.
## D26: the authored block sheet at authored scale (the old tint / 0.6
## scale the ring needed no longer apply), same midpoint seat.
func _spawn_block_spark(attacker: Combatant, braced := false) -> void:
	var host := get_parent()
	if host == null or attacker == null or not is_instance_valid(attacker):
		return
	var spark := SpriteFx.make("block")
	spark.name = "BlockSpark"
	spark.track_a = self  # feel pass v10 (D20): rides the live midpoint
	spark.track_b = attacker
	if braced:
		# D45: the braced block's duller, dimmer spark.
		spark.modulate = Color(0.72, 0.68, 0.62, 0.85)
	host.add_child(spark)
	spark.global_position = (global_position + attacker.global_position) * 0.5


func _on_posture_changed(new_posture: float, _max_posture: float, _is_broken: bool) -> void:
	var rise := new_posture - last_posture
	last_posture = new_posture
	# Feel pass v4 (D14): the tiers read by COLOR - a block-tier rise flashes
	# the bar orange, a deflect-tier rise flashes it white and pops it x1.3.
	if rise > 0.0 and rise >= Cfg.DEFLECT_POSTURE:
		# Feel pass v1: the DEFLECT / MIKIRI posture charge flashes body and bars
		# white. (Before feel pass v2 a block's small rise flashed the body too;
		# the block now reads as the red guard ring, see _on_strike_resolved.)
		body_flash_time = BODY_FLASH_TIME
		_apply_body_flash()
		bars.flash(Cfg.DEFLECT_BAR_FLASH_TIME, Cfg.DEFLECT_BAR_FLASH_COLOR, Cfg.DEFLECT_BAR_FLASH_SCALE)
	elif rise >= Cfg.BLOCK_BAR_FLASH_MIN:
		# Feel pass v3 (D13): a BLOCKED strike lands 8-12 posture - the bar
		# flash used to fire only at 26+, so blocks never lit the bar. Any
		# rise of at least BLOCK_BAR_FLASH_MIN now flashes it briefly; a
		# deflect-tier rise keeps the longer flash above.
		bars.flash(Cfg.BLOCK_BAR_FLASH_TIME, Cfg.BLOCK_BAR_FLASH_COLOR, 1.0)
	bars.on_posture_changed()  # feel pass v2: the visual bar eases toward the new value


# -- presentation -------------------------------------------------------------

func _update_visuals(delta: float) -> void:
	_update_sword(delta)
	_update_coil()
	_apply_body_flash()
	dropped_sword.visible = state == State.STAGGERED and not dead
	_update_strike_flash(delta)
	_update_swing_trail(delta)
	_update_thrust_streak(delta)
	_update_guard_ring()
	_update_telegraphs()


func _apply_body_flash() -> void:
	body.modulate = BODY_FLASH_MODULATE if body_flash_time > 0.0 else Color.WHITE


## Visual truth (feel pass v2): the ribbon along the swing arc for the active
## phase, revealed with the swing (t = 0..1 over the active time) and drawn from
## the SAME range / arc the hit test in _resolve_swing uses: slash = the swing's
## range x arc, stab = its narrow cone growing along the thrust, sweep = the
## real ring (a full circle), lunge = the thrust's reach x arc at dash end.
## White; red for the two perilous swings. Not the strike flash: a thin band
## along the blade tip's path, not the hitbox telegraph.
## D28: the lunge reveals nothing here - its thrust lance
## (_update_thrust_streak) is the thrust's visual, not a slash crescent.
func _update_swing_trail(delta: float) -> void:
	if state == State.STRIKE and not dead and attack_kind != "lunge":
		_reveal_swing_trail(clampf(state_time / _swing_active(), 0.0, 1.0))
	swing_trail.tick(delta)


## Called on STRIKE's exit (see _tick_strike): the active phase ends between
## ticks, so finish the sweep here; the ribbon's final shape is the whole
## real hitbox and its fade starts from full on the next tick.
## D28: skipped for the lunge (no crescent to finish; the lance fades).
func _cap_swing_trail() -> void:
	if attack_kind == "lunge":
		return
	_reveal_swing_trail(1.0)


func _reveal_swing_trail(t: float) -> void:
	var color := SwingTrail.PERILOUS_COLOR if _is_perilous() else SwingTrail.NORMAL_COLOR
	# D28: the reveal takes the blade's EASED progress (_update_sword
	# sweeps ease-out over the same window), so the crescent's front
	# tracks the blade instead of lagging it on a linear clock.
	var et := _ease_out(clampf(t, 0.0, 1.0))
	var outer := 0.0
	match attack_kind:
		"sweep":
			outer = Cfg.SWEEP_RADIUS * Cfg.TILE_PX
			swing_trail.reveal_arc(facing_angle, PI, outer * SwingTrail.RIBBON_INNER_FRAC, outer, et, color)
		"stab":
			outer = _swing_range() * Cfg.TILE_PX
			swing_trail.reveal_thrust(facing_angle, _swing_arc(), outer * SwingTrail.RIBBON_INNER_FRAC, outer, et, color)
		_:
			outer = _swing_range() * Cfg.TILE_PX
			swing_trail.reveal_arc(facing_angle, _swing_arc(), outer * SwingTrail.RIBBON_INNER_FRAC, outer, et, color)


## D28: the lunge's coil. Through the lunge windup the body and the sword
## translate BACKWARD along the facing - the draw-back that makes the
## coming thrust readable as a thrust - following the windup's own cock
## shape (ease-out over WINDUP_HOLD_FRAC, then hold), driven by windup
## progress. In every other state both nodes sit at the origin; the snap
## to zero on STRIKE entry coincides with the dash launch and reads as
## the release. Presentation only: the logic runs on `plane`, never on
## child positions, and the telegraphs, bars and danger mark are root
## children that do not move with the body, so hitbox truth is untouched.
func _update_coil() -> void:
	if state == State.WINDUP and attack_kind == "lunge" and not dead:
		var u := clampf(state_time / _windup_time(), 0.0, 1.0)
		var k := _ease_out(clampf(u / Cfg.WINDUP_HOLD_FRAC, 0.0, 1.0))
		var back := -Iso.project_dir(facing_angle)
		body.position = back * LUNGE_COIL_PX * k
		sword.position = back * LUNGE_COIL_SWORD_PX * k
	elif state == State.DASH and not dead:
		# Dash-attack (D33): the gather coils on the lunge's pattern (the
		# draw-back is the dash's first tell), and through the travel the
		# body leans into the run. Presentation only, like the coil above:
		# the logic runs on `plane`, never on child positions.
		if state_time < Cfg.DASH_ATTACK_GATHER:
			var g := _ease_out(clampf(state_time / Cfg.DASH_ATTACK_GATHER, 0.0, 1.0))
			var back := -Iso.project_dir(facing_angle)
			body.position = back * DASH_COIL_PX * g
			sword.position = back * DASH_COIL_SWORD_PX * g
		else:
			var lean := Iso.project_dir(facing_angle) * DASH_LEAN_PX
			body.position = lean
			sword.position = lean
	else:
		body.position = Vector2.ZERO
		sword.position = Vector2.ZERO


## D28: the thrust lance, the lunge's strike visual in place of the slash
## crescent (interim code-drawn until Art's thrust trail sheet lands). A
## tapered lance with a white-hot core along the locked lunge direction,
## extending ease-out over the dash to THRUST_STREAK_LEN (past the blade's
## own reach), then fading over Cfg.SWING_TRAIL_FADE - the trail's own
## fade contract, so the two systems share one lifetime language.
func _update_thrust_streak(delta: float) -> void:
	if state == State.STRIKE and attack_kind == "lunge" and not dead:
		var t := clampf(state_time / Cfg.LUNGE_DASH_TIME, 0.0, 1.0)
		var ext := lerpf(0.3, 1.0, _ease_out(t))
		var dir := Iso.project_dir(lunge_angle)
		var perp := Vector2(-dir.y, dir.x)
		var tip := dir * THRUST_STREAK_LEN * ext
		var mid := dir * THRUST_STREAK_LEN * 0.35 * ext
		streak_lance.polygon = PackedVector2Array([
			-perp * 3.0 - dir * 8.0, mid - perp * 5.0, tip, mid + perp * 5.0, perp * 3.0 - dir * 8.0])
		streak_core.points = PackedVector2Array([Vector2.ZERO, tip])
		streak_lance.color = THRUST_STREAK_COLOR
		streak_core.default_color = THRUST_STREAK_CORE_COLOR
		streak_time_left = Cfg.SWING_TRAIL_FADE
		thrust_streak.visible = true
	elif streak_time_left > 0.0:
		streak_time_left = maxf(0.0, streak_time_left - delta)
		var a := streak_time_left / Cfg.SWING_TRAIL_FADE
		var lance_color := THRUST_STREAK_COLOR
		lance_color.a = THRUST_STREAK_COLOR.a * a
		streak_lance.color = lance_color
		var core_color := THRUST_STREAK_CORE_COLOR
		core_color.a = THRUST_STREAK_CORE_COLOR.a * a
		streak_core.default_color = core_color
		thrust_streak.visible = streak_time_left > 0.0
	else:
		thrust_streak.visible = false


## The guard ring shows only while a block's red flash runs, fading over it.
## Feel pass v7 (D17): under pressure the ring instead holds steady in the
## pressure orange, the stance signal that the dummy has stopped waiting.
## Feel pass v8 (D18): two more reads join, in priority order under the two
## above: the deflect escalation (pale gold, brightening per counted block,
## so the arm is visible before it fires) and the pressure BUILD-UP (the
## D45 note: the escalation read is now the ladder's - the count glow
## tracks the adaptation counter, a stage entry snaps the ring to full
## gold, and the parry stage locks it at full in every state.
## ring kindles once the clock is half spent and blends toward the full
## pressure orange as the clock completes, so the flip gathers visibly
## instead of landing from nowhere; a banked clock under half is not yet
## a stance worth signalling, and the ring stays dark for it).
func _update_guard_ring() -> void:
	if guard_flash_time > 0.0:
		guard_ring.visible = true
		var color := GUARD_FLASH_COLOR
		color.a = GUARD_FLASH_COLOR.a * guard_flash_time / Cfg.GUARD_FLASH_TIME
		guard_ring.default_color = color
	elif pressure and not dead:
		guard_ring.visible = true
		guard_ring.default_color = PRESSURE_RING_COLOR
	elif adapt_snap_time > 0.0 and phase >= 5 and not dead:
		# D45: a stage entry snaps the ring to full gold briefly.
		guard_ring.visible = true
		var snap := DEFLECT_RING_COLOR
		snap.a = 1.0
		guard_ring.default_color = snap
	elif adapt_stage >= 2 and phase >= 5 and not dead:
		# D45: in the parry stage the glow locks at full and stays lit in
		# every state - the parry is armed or one climb away, always.
		guard_ring.visible = true
		var locked := DEFLECT_RING_COLOR
		locked.a = 1.0
		guard_ring.default_color = locked
	elif adapt_count > 0 and phase >= 5 and not dead and is_guarding():
		# D45: the count glow remapped to the ladder counter, brightening
		# monotonically across both climbs toward the parry threshold.
		guard_ring.visible = true
		var gold := DEFLECT_RING_COLOR
		gold.a = clampf(0.4 + 0.6 * float(adapt_count) / float(Cfg.ADAPT_PARRY_STAGE), 0.0, 1.0)
		guard_ring.default_color = gold
	elif no_resolution_time >= Cfg.PRESSURE_TIME * 0.5 and not dead and state != State.STAGGERED:
		guard_ring.visible = true
		var build := PRESSURE_RING_COLOR
		build.a = PRESSURE_RING_COLOR.a * clampf(no_resolution_time / Cfg.PRESSURE_TIME, 0.0, 1.0)
		guard_ring.default_color = build
	else:
		guard_ring.visible = false


## Feel pass v2: which whoosh this swing carries, by weight.
func _whoosh_cue() -> String:
	if _is_perilous():
		return "whoosh_perilous"
	# Feel pass v9 (D19): the quickened swing's own whoosh.
	if _swing_quickened():
		return "whoosh_quickened"
	if _swing_type() == "stab":
		return "whoosh_stab"
	var heavy: bool = _swing().get("heavy", false)
	return "whoosh_heavy" if heavy else "whoosh_light"

## Visual truth: a translucent red wedge of the real hitbox, drawn at the
## resolve moment. Slash / stab: the swing's range x arc around the facing.
## Sweep: the full 1.1-tile ring. Lunge: the charge rectangle (D42),
## anchored at the lunge start.
func _show_strike_flash() -> void:
	var pts := PackedVector2Array()
	var half_span_deg := rad_to_deg(_swing_arc())
	match attack_kind:
		"sweep":
			pts = _arc_points(facing_angle, 180.0, Cfg.SWEEP_RADIUS * Cfg.TILE_PX)
			pts.append_array(_arc_points(facing_angle, -180.0, STRIKE_FLASH_INNER))
		"lunge":
			pts = _lunge_rect_points(Iso.to_screen(lunge_start - plane), lunge_angle, Cfg.LUNGE_HIT_LENGTH * Cfg.TILE_PX)
		_:
			pts = _arc_points(facing_angle, half_span_deg, _swing_range() * Cfg.TILE_PX)
			pts.append_array(_arc_points(facing_angle, -half_span_deg, STRIKE_FLASH_INNER))
	strike_flash.polygon = pts
	strike_flash.color = STRIKE_FLASH_COLOR
	strike_flash.visible = true
	strike_flash_time = STRIKE_FLASH_FADE

## Physics-timed fade: holds at full alpha through a deflect's hitstop freeze.
## The timer is the one thing that ends the wedge, so a spent timer always
## clears `visible` too (never leave a stale wedge flagged up).
func _update_strike_flash(delta: float) -> void:
	if strike_flash_time <= 0.0:
		strike_flash.visible = false
		return
	strike_flash_time = maxf(0.0, strike_flash_time - delta)
	var fade := STRIKE_FLASH_COLOR
	fade.a = STRIKE_FLASH_ALPHA * strike_flash_time / STRIKE_FLASH_FADE
	strike_flash.color = fade
	strike_flash.visible = strike_flash_time > 0.0

## Moveset v1 telegraphs: the sweep's red ring at its real 1.1-tile radius and
## the lunge's red line along the thrust path (following the facing through the
## windup, locked from windup end). Both live for the attack's WINDUP + STRIKE.
## Feel pass v3 (D13): the red danger mark rides above the dummy for the whole
## perilous windup + strike - the screen-symbol read.
## Feel pass v4 (D14): the telegraph is PHASE-LOCKED - its alpha fills
## TELEGRAPH_PULSE_MIN -> TELEGRAPH_PULSE_MAX with windup progress
## (state_time / windup time) and holds MAX through the strike, and the danger
## mark swells with the same progress, so the ring and line read
## time-to-resolve instead of a free-running pulse.
func _update_telegraphs() -> void:
	var winding := state == State.WINDUP or state == State.STRIKE
	sweep_telegraph.visible = winding and attack_kind == "sweep"
	lunge_telegraph.visible = winding and attack_kind == "lunge"
	var show_mark := winding and _is_perilous()
	if show_mark and not _danger_was_shown:
		perilous_fx.restart()  # D26: a fresh windup replays the draw-in
	perilous_fx.visible = show_mark
	danger_mark.visible = show_mark
	_danger_was_shown = show_mark
	var pulse_color := TELEGRAPH_COLOR
	if sweep_telegraph.visible or lunge_telegraph.visible:
		var progress := _windup_progress()
		pulse_color.a = lerpf(Cfg.TELEGRAPH_PULSE_MIN, Cfg.TELEGRAPH_PULSE_MAX, progress)
		danger_mark.scale = Vector2.ONE * (Cfg.DANGER_MARK_SCALE_MIN + Cfg.DANGER_MARK_SCALE_GAIN * progress)
	sweep_telegraph.default_color = pulse_color
	lunge_telegraph.default_color = pulse_color
	if lunge_telegraph.visible:
		var dir := Iso.project_dir(lunge_angle if state == State.STRIKE else facing_angle)
		lunge_telegraph.points = PackedVector2Array([Vector2.ZERO, dir * Cfg.LUNGE_DASH_DIST * Cfg.TILE_PX])
	_update_hitbox_telegraph()


## D28: the hitbox fill telegraph (the CEO's settlement). Every enemy
## windup displays the attack's ACTUAL hitbox - the geometry _resolve_now
## will test, built by the same construction as the strike flash wedge -
## as a faint full-shape ghost under a fill that grows radially from the
## shape's inner radius to its outer radius with _windup_progress(), the
## state machine's own progress, so the fill cannot desync from the
## resolve; the strike flash at the resolve is the confirmation. In a
## combo only the FIRST swing (swing_index 0) shows it; follow-ups omit
## it. It stays through the unresolved part of STRIKE (progress is 1
## there) and hides on the resolve tick. Perilous attacks keep their
## ring / line / danger mark on top (above). Player attacks have none.
func _update_hitbox_telegraph() -> void:
	var show := not dead and swing_index == 0 \
		and (state == State.WINDUP or (state == State.STRIKE and not swing_resolved))
	if not show:
		telegraph_fill.visible = false
		telegraph_ghost.visible = false
		return
	var progress := _windup_progress()
	telegraph_ghost.polygon = _hitbox_shape(1.0)
	telegraph_fill.polygon = _hitbox_shape(progress)
	telegraph_ghost.visible = true
	telegraph_fill.visible = true


## The current attack's hitbox outline at fill fraction f (0..1): the
## outer radius lerps from the shape's inner radius (f 0) to its true
## outer radius (f 1). Same geometry as _show_strike_flash, per kind:
## slash / stab are the swing's range x arc sector around the facing;
## the sweep is the full disc at SWEEP_RADIUS; the lunge is its hit
## rectangle (D42) - anchored at the dummy along the live facing through
## the windup, and at the recorded lunge start along the locked angle
## once the dash is running (the resolve tests exactly that rectangle);
## its fill grows along the path at the true width.
func _hitbox_shape(f: float) -> PackedVector2Array:
	match attack_kind:
		"sweep":
			var radius := Cfg.SWEEP_RADIUS * Cfg.TILE_PX * f
			var disc := PackedVector2Array()
			for i in range(SWEEP_RING_SEGMENTS + 1):
				disc.append(Vector2(cos(TAU * float(i) / float(SWEEP_RING_SEGMENTS)), sin(TAU * float(i) / float(SWEEP_RING_SEGMENTS))) * radius)
			return disc
		"lunge":
			var anchor := Vector2.ZERO
			var angle := facing_angle
			if state == State.STRIKE:
				angle = lunge_angle
				anchor = Iso.to_screen(lunge_start - plane)
			var length_px := lerpf(STRIKE_FLASH_INNER, Cfg.LUNGE_HIT_LENGTH * Cfg.TILE_PX, f)
			return _lunge_rect_points(anchor, angle, length_px)
		_:
			var outer2 := lerpf(STRIKE_FLASH_INNER, _swing_range() * Cfg.TILE_PX, f)
			return _sector_points(Vector2.ZERO, facing_angle, _swing_arc(), STRIKE_FLASH_INNER, outer2)


## D42: the lunge's hit rectangle as a polygon: from the anchor (local
## px), along the angle for length_px, LUNGE_HIT_HALF_WIDTH to either
## side. The same rectangle _in_lunge_rect tests in plane space.
func _lunge_rect_points(anchor: Vector2, angle: float, length_px: float) -> PackedVector2Array:
	var dir := Iso.project_dir(angle)
	var side := Vector2(-dir.y, dir.x) * Cfg.LUNGE_HIT_HALF_WIDTH * Cfg.TILE_PX
	var far := anchor + dir * length_px
	return PackedVector2Array([anchor + side, far + side, far - side, anchor - side])


## A sector polygon: the inner-radius point at the centre angle, the arc
## from -half_span to +half_span at the outer radius, closed. The same
## construction _show_strike_flash builds its wedge from.
func _sector_points(centre: Vector2, angle: float, half_span: float, inner: float, outer: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	points.append(centre + Iso.project_dir(angle) * inner)
	var steps := 12
	for i in range(steps + 1):
		var a := angle - half_span + 2.0 * half_span * float(i) / float(steps)
		points.append(centre + Iso.project_dir(a) * outer)
	return points


## Feel pass v4 (D14): how far into its windup the live attack is, 0 at windup
## entry, 1 at windup end - and 1 for the whole strike (the telegraph holds).
func _windup_progress() -> float:
	if state == State.STRIKE:
		return 1.0
	return clampf(state_time / _windup_time(), 0.0, 1.0)

## Feel pass v3 (D13): blade anticipation, same shape as the player's - the
## windup eases OUT to the cocked angle over the first WINDUP_HOLD_FRAC and
## HOLDS it for the rest (the draw-back read), the strike eases out, the
## recover eases in-out. Endpoints unchanged, so every cue anchored to a phase
## boundary lands where it did before.

static func _ease_out(t: float) -> float:
	return 1.0 - (1.0 - t) * (1.0 - t)


static func _ease_in_out(t: float) -> float:
	return 0.5 - 0.5 * cos(PI * t)


func _update_sword(delta: float) -> void:
	var active := _swing_active()
	match state:
		State.WINDUP:
			var wind := clampf(state_time / _windup_time(), 0.0, 1.0)
			if wind <= Cfg.WINDUP_HOLD_FRAC:
				sword_offset = lerpf(entry_sword_offset, deg_to_rad(_windup_sword_deg()), _ease_out(wind / Cfg.WINDUP_HOLD_FRAC))
			else:
				sword_offset = deg_to_rad(_windup_sword_deg())  # the hold
		State.STRIKE:
			var sweep := clampf(state_time / active, 0.0, 1.0)
			sword_offset = lerpf(deg_to_rad(_windup_sword_deg()), deg_to_rad(_strike_sword_deg()), _ease_out(sweep))
		State.RECOVER:
			var lower := clampf(state_time / recover_time, 0.0, 1.0)
			sword_offset = lerpf(entry_sword_offset, deg_to_rad(RECOVER_SWORD_DEG), _ease_in_out(lower))
		_:
			sword_offset = move_toward(sword_offset, 0.0, deg_to_rad(SWORD_RETURN_RATE_DEG) * delta)
	var tip := SWORD_PIVOT + Iso.project_dir(facing_angle + sword_offset) * _sword_length(active)
	sword.points = PackedVector2Array([SWORD_PIVOT, tip])
	sword.visible = not dead and state != State.STAGGERED
	match state:
		State.WINDUP:
			# Feel pass v7 (D17): a delayed swing reads gold through its
			# windup (perilous red keeps priority): the held cock is a read.
			if _is_perilous():
				sword.modulate = TELEGRAPH_RED  # perilous reads red from windup start
			elif _swing_delayed():
				sword.modulate = DELAYED_SWORD_COLOR
			else:
				sword.modulate = Color.WHITE
		State.STRIKE:
			sword.modulate = Color.RED
		_:
			sword.modulate = SWORD_TAN

func _windup_sword_deg() -> float:
	match attack_kind:
		"sweep":
			return SWEEP_WINDUP_SWORD_DEG
		"stab", "lunge":
			return STAB_SWORD_DEG
	# Feel pass v4 (D14): a heavy slash cocks further back than a light one, so
	# the finisher reads from the windup alone. Visual only: the hit test is
	# the Cfg arc, not the drawn sword.
	if _swing().get("heavy", false):
		return Cfg.DUMMY_HEAVY_WINDUP_SWORD_DEG
	return WINDUP_SWORD_DEG

func _strike_sword_deg() -> float:
	match attack_kind:
		"sweep":
			return SWEEP_STRIKE_SWORD_DEG
		"stab", "lunge":
			return STAB_SWORD_DEG  # a thrust stays on the line
	return STRIKE_SWORD_DEG

## A thrust shoots the blade out along the line over its active phase (peaking
## toward the swing's real reach), then it returns to the guard length.
func _sword_length(active: float) -> float:
	if state != State.STRIKE or (attack_kind != "stab" and attack_kind != "lunge"):
		return SWORD_LENGTH
	var reach := Cfg.DUMMY_STAB_RANGE if attack_kind == "stab" else Cfg.LUNGE_HIT_RANGE
	var t := clampf(state_time / active, 0.0, 1.0)
	return lerpf(SWORD_LENGTH, reach * Cfg.TILE_PX * STAB_TIP_REACH_FRAC, sin(t * PI))

## The deathblow effect at the dummy's position, spawned on the parent so
## it survives the dummy being hidden.
## Through D24 this was a code-drawn slash line on a wall-clock
## wipe-hold-fade tween, and D24 freed it with the corpse hide because the
## lone line fading after the enemy vanished read as a sword left behind.
## D26: the authored deathblow burst sprite (SpriteFx) replaces it - a
## burst (slash beam, gold ring, sparks, ember tail) on a physics-ticked
## age, playing its authored 800 ms at the death spot and freeing itself.
## It is deliberately NOT freed in the DEAD-branch hide: it is the
## deathblow's own effect, not a leftover of the enemy. Suite block P14
## pins this contract.
func _spawn_death_flash() -> void:
	var host := get_parent()
	if host == null:
		return
	var flash := SpriteFx.make("deathblow")
	flash.name = "DeathblowFlash"
	death_flash = flash
	host.add_child(flash)
	flash.global_position = global_position

func _arc_points(center_angle: float, half_span_deg: float, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in ARC_STEPS + 1:
		var a := center_angle + deg_to_rad(lerpf(-half_span_deg, half_span_deg, float(k) / float(ARC_STEPS)))
		pts.append(Iso.project_dir(a) * radius)
	return pts


## Floating HP / posture bars, drawn in the dummy's local space. HP is instant.
## Feel pass v2: the posture bar fills and drains over Cfg.POSTURE_TWEEN_TIME
## with an ease-out toward the true value (posture_frac_true() reads it at
## once), flashes on a deflect (feel pass v1) and on a posture break.
## Feel pass v4 (D14): the flash takes a COLOR and a SCALE - a block-tier rise
## flashes orange at x1, a deflect-tier rise flashes white and pops the bar
## xDEFLECT_BAR_FLASH_SCALE for the flash - and the decay ticks in
## _physics_process so --fixed-fps makes it deterministic.
class DummyBars extends Node2D:
	const WIDTH := 64.0
	const HP_Y := -40.0        # bars float just above the compact top-down body
	const HP_HEIGHT := 5.0
	const POSTURE_Y := -33.0
	const POSTURE_HEIGHT := 4.0
	const FLASH_TIME := 0.1
	const BREAK_FLASH_TIME := 0.25  # feel pass v2: a posture break flashes its bar
	const BACK_COLOR := Color(0.08, 0.08, 0.1, 0.85)
	const HP_COLOR := Color(0.9, 0.2, 0.2)
	const POSTURE_COLOR := Color(1.0, 0.6, 0.15)
	const BROKEN_COLOR := Color(1.0, 0.3, 0.1)

	var dummy: Combatant
	var flash_time := 0.0
	var break_flash_time := 0.0
	## Feel pass v4 (D14): the live flash's tint (orange block tier / white deflect tier).
	var flash_color := Color.WHITE
	## The VISUAL posture fraction (eased) and its tween: posture_from is what
	## was shown when the value last changed, tween_t the 0..1 ease progress.
	var posture_shown := 0.0
	var posture_from := 0.0
	var tween_t := 1.0

	## Feel pass v4 (D14): ticks in _physics_process, not _process - the flash
	## decay is asserted by the fixed-fps suite, and a wall-clock delta made the
	## bar run on a different clock than the posture logic it mirrors.
	func _physics_process(delta: float) -> void:
		var dirty := false
		if flash_time > 0.0:
			flash_time = maxf(0.0, flash_time - delta)
			dirty = true
			if flash_time <= 0.0:
				scale = Vector2.ONE  # the deflect-tier pop ends with the flash
		if break_flash_time > 0.0:
			break_flash_time = maxf(0.0, break_flash_time - delta)
			dirty = true
		if tween_t < 1.0:
			tween_t = minf(1.0, tween_t + delta / Cfg.POSTURE_TWEEN_TIME)
			var k := 1.0 - pow(1.0 - tween_t, 2.0)  # ease-out
			posture_shown = lerpf(posture_from, posture_frac_true(), k)
			dirty = true
		if dirty:
			queue_redraw()


	## The true posture fraction: immediate and Cfg-accurate (the logic value).
	func posture_frac_true() -> float:
		if dummy == null or dummy.max_posture <= 0.0:
			return 0.0
		return clampf(dummy.posture / dummy.max_posture, 0.0, 1.0)


	## Feel pass v2: a change retargets the ease from what is shown right now.
	func on_posture_changed() -> void:
		posture_from = posture_shown
		tween_t = 0.0
		queue_redraw()


	## Feel pass v4 (D14): flash the posture bar in `tint` for `time` seconds,
	## at `bar_scale` for the flash's length (1.0 = no pop).
	func flash(time: float, tint: Color, bar_scale := 1.0) -> void:
		flash_time = time
		flash_color = tint
		scale = Vector2.ONE * bar_scale
		queue_redraw()


	func on_posture_broken() -> void:
		break_flash_time = BREAK_FLASH_TIME
		queue_redraw()

	func _draw() -> void:
		if dummy == null or dummy.max_hp <= 0.0 or dummy.max_posture <= 0.0:
			return
		var hp_frac := clampf(dummy.hp / dummy.max_hp, 0.0, 1.0)
		draw_rect(Rect2(-WIDTH * 0.5, HP_Y, WIDTH, HP_HEIGHT), BACK_COLOR)
		draw_rect(Rect2(-WIDTH * 0.5, HP_Y, WIDTH * hp_frac, HP_HEIGHT), HP_COLOR)
		draw_rect(Rect2(-WIDTH * 0.5, POSTURE_Y, WIDTH, POSTURE_HEIGHT), BACK_COLOR)
		var posture_color := BROKEN_COLOR if dummy.broken else POSTURE_COLOR
		if flash_time > 0.0:
			posture_color = flash_color  # feel pass v4: orange for a block, white for a deflect
		if break_flash_time > 0.0:
			posture_color = Color.WHITE  # posture break flash (feel pass v2)
		draw_rect(Rect2(-WIDTH * 0.5, POSTURE_Y, WIDTH * posture_shown, POSTURE_HEIGHT), posture_color)
