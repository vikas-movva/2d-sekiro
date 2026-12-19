class_name Cfg
## Single in-code source of truth for combat tunables (D4). Names and values are
## a contract for every other combat script; they mirror docs/combat-system.md.

## Top-down projection (D9): screen px per plane tile. Plane (x, y) renders at
## (x * TILE_PX, y * TILE_PX); square tiles; the inverse is screen / TILE_PX.
const TILE_PX := 48.0

const DEFLECT_WINDOW := 0.16
## Guard overhaul (D29): the guard is HELD, not timed. A press edge raises the
## guard and opens the deflect window (its first DEFLECT_WINDOW); past the
## window the guard is a continuous block for as long as the deflect input
## stays held, and it ends on release, never on a timer (GUARD_TOTAL is
## retired). A press during a live guard is IGNORED (D14 restated: windows
## open only on press edges, so mashing cannot widen deflect coverage). An
## attack or dash press past DEFLECT_WINDOW cancels the guard at once;
## presses inside the window keep the buffered path and fire the tick the
## window ends.
## D29 (was D15's renewal window): the re-grip grace. A press edge within
## GUARD_RENEWAL_BUFFER of a release that ended a guard which had passed
## its window resumes in the block phase, guard_age continuing past the
## window - the grace only ever REMOVES windows, never creates one.
const GUARD_RENEWAL_BUFFER := 0.06
const GUARD_ARC_RAD := deg_to_rad(75.0)

const LOCKON_RANGE := 12.5
const LOCKON_TURN_RATE := 12.0

const PLAYER_MOVE_SPEED := 8.0
const PLAYER_MAX_HP := 100.0
const PLAYER_MAX_POSTURE := 100.0
const PLAYER_POSTURE_DECAY := 12.0
const PLAYER_POSTURE_PAUSE := 1.1

const PLAYER_ATTACK_DAMAGE: Array = [12.0, 12.0, 20.0]
const PLAYER_ATTACK_GUARD_POSTURE: Array = [8.0, 8.0, 12.0]
const PLAYER_ATTACK_WINDUP: Array = [0.16, 0.16, 0.22]
const PLAYER_ATTACK_ACTIVE: Array = [0.08, 0.08, 0.10]
const PLAYER_ATTACK_RECOVER: Array = [0.22, 0.22, 0.30]

## Body-center reach of a swing in tiles. Feel pass v1: tightened to blade reach
## (60 px blade + ~18 px body), so a hit only lands when the blades can touch.
const PLAYER_ATTACK_RANGE := 1.6
const PLAYER_ATTACK_ARC_RAD := deg_to_rad(55.0)
## Total eased lunge displacement per swing, in tiles (fast start, still by the
## end of the active window). Feel pass v1: replaces the old constant-speed slide.
const PLAYER_ATTACK_LUNGE_DIST: Array = [0.55, 0.55, 0.70]
const COMBO_BUFFER := 0.35
## Both combatants resolve damage this far into the active phase (D10): the hit
## lands mid-swing, never at animation start. One resolve per swing.
const STRIKE_RESOLVE_FRAC := 0.45

const DEFLECT_POSTURE := 26.0
const DEFLECT_POSTURE_HEAVY := 34.0
const BLOCK_POSTURE := 14.0
const BLOCK_POSTURE_HEAVY := 20.0

const ENEMY_DAMAGE_LIGHT := 18.0
const ENEMY_DAMAGE_HEAVY := 28.0
const ENEMY_STRIKE_RANGE := 1.7
const ENEMY_STRIKE_ARC_RAD := deg_to_rad(60.0)

## Solid bodies (D10): circle radii in tiles (0 = no body) and how the
## post-movement resolver (BodyCollision) splits an overlap between the two
## combatants. Applies during dashes, lunges and knockback slides alike.
const PLAYER_BODY_RADIUS := 0.30
const ENEMY_BODY_RADIUS := 0.38
const BODY_SPLIT_PLAYER := 0.75
const BODY_SPLIT_ENEMY := 0.25

## Knockback (feel pass v1). All distances are total displacement in tiles; the
## linear KNOCK_DECAY (tiles per s squared) stops the slide, so the initial
## speed is sqrt(2 * KNOCK_DECAY * dist). Open hits shove the victim, a deflect
## shoves the attacker, a block nudges the blocker. Guarding dummy states never
## take hit knockback (hyper-armor), only the block push.
const KNOCKBACK_HIT := 0.35
const KNOCKBACK_HIT_HEAVY := 0.45
const DEFLECT_SHOVE := 0.5
const BLOCK_PUSH := 0.12
const KNOCK_DECAY := 22.0

const DASH_TIME := 0.18
const DASH_IFRAME := 0.15
const DASH_SPEED := 16.0
const DASH_COOLDOWN := 0.8
## Feel pass v3 (D13) dash feel: the whole 2.88-tile run is preserved but the
## final DASH_EASE_TIME seconds ease out (the stop is no longer a wall); the
## dash leaves DASH_GHOSTS body afterimages, one every DASH_GHOST_INTERVAL
## seconds, each fading over DASH_GHOST_FADE; presses from guard, an attack's
## recovery tail or hitstun buffer for DASH_BUFFER (consumed when the state
## ends, below the attack and guard buffers).
const DASH_BUFFER := 0.18
const DASH_EASE_TIME := 0.06
const DASH_GHOSTS := 3
const DASH_GHOST_INTERVAL := 0.03
const DASH_GHOST_FADE := 0.15
const HITSTUN := 0.25

const PLAYER_BREAK_STAGGER := 1.0
## Feel pass v8 (D18): the healing flask (gourd / Estus model, directed by
## Vikas; the "heal" action, Q on keyboard and D-pad up on a pad). 3 charges:
## the genre's starting gourd, and the prototype has no other sustain, so 2
## would make one interrupted drink plus one mistake a death sentence. The
## heal is 40 (40 percent of max HP: one heavy hit is 28, so a full drink
## buys back a heavy and a light, never a whole bar). The drink takes 0.9 s
## standing still, heals evenly across those 0.9 s, and the charge is spent
## when the flask is raised: a hit interrupts the drink and keeps only the
## heal already drunk. Charges refill on the player's death and on a fresh
## start, and on nothing else (a dummy kill does NOT refill: the duel's
## economy stays closed).
const FLASK_CHARGES := 3
const FLASK_HEAL := 40.0
const FLASK_DRINK_TIME := 0.9
const POSTURE_BREAK_RESET_FRAC := 0.4
const DEATHBLOW_RANGE := 2.5
## Feel pass v7 (D17): the deathblow is a timed execution choice (Sekiro
## model, settled by Vikas). A posture break opens a DEATHBLOW_WINDOW second
## stunned window (it replaces the old fixed 2.5 s break stagger): an attack
## resolving inside the window executes, and an attack outside it no longer
## auto-converts. If the window expires the enemy recovers at
## DEATHBLOW_RECOVER_POSTURE_FRAC of max posture (half: the break was earned,
## so recovery must not hand the whole bar back, but the duel resumes under
## real pressure instead of at the old 40 percent reset). 3.0 s is long
## enough to cross the deathblow range from anywhere a break can land and
## still choose, short enough that hesitating costs the payoff.
const DEATHBLOW_WINDOW := 3.0
const DEATHBLOW_RECOVER_POSTURE_FRAC := 0.5
## D46: the multi-pip framework. MULTIPIP_HP_FLOOR_AT_ONE is the boss
## HP floor ruling as ONE named constant read by every multi-pip enemy
## and nothing else (the tuning sheets' requirement): while it holds,
## a multi-pip enemy's HP floors at 1 before its last pip, so chipping
## can never skip a phase. It ships set to the floor (the boss design's
## recommendation); the ruling itself is still the CEO's, and its other
## form (0 HP consumes a pip) is unbuilt - see the D46 entry.
const MULTIPIP_HP_FLOOR_AT_ONE := true
## The beat (D50): one beat is TALA_BEAT, the pip spec's number
## (0.5 s, PROPOSAL). The tuning sheets' beat counts are the durable
## part; the seconds scale with this one constant, and every system
## that counts in beats reads it: the tala scheduler (D50), the
## transition below, and Taksh's beat-counted rests.
const TALA_BEAT := 0.5
## The transition beat: a pip deathblow runs a fall and a rise counted
## in beats of TRANSITION_BEAT, which is TALA_BEAT since D50 (before
## that it was the same 0.5 value, transition-local). The fall is 2
## beats, the rise 4 beats (2.0 s, the boss design's rise value,
## carried by the pip presentation design).
const TRANSITION_BEAT := TALA_BEAT
const TRANSITION_FALL_TIME := TRANSITION_BEAT * 2.0
const TRANSITION_RISE_TIME := TRANSITION_BEAT * 4.0
## The kolam redraw's dim floor (PROPOSAL): the pattern's ink fades
## toward the floor's base tone across the fall's second beat and
## settles back to full across the rise's first two beats.
const KOLAM_DIM_ALPHA := 0.35
## D37: the Prana charge. A successful deflect pays the player 1 charge
## on the sword's vow tag, capped at PRANA_MAX (PROPOSAL, the CEO tunes at
## playtest); a block pays nothing. There is deliberately NO spend yet:
## the charge is a banked meter awaiting a future CEO decision on what
## it buys (the tag, detonate and bank-conversion mechanics from the
## Nine Sols research were explicitly excluded by his 2026-12-19
## clarification; see the D37 entry). Charges reset on the flask's
## terms: the player's death clears them, a fresh start refills none.
const PRANA_MAX := 3

## D38: the move kit's scheduler gap and telegraph grammar colors. The
## gap is the design's frequency budget at its proposed default (one
## ground move per 9 to 12 s of duel): a cast's resolution buys
## KIT_CYCLE_GAP seconds before the owner's next cast may start, and
## each record's own cooldown (9.0 s on the foundation three) runs from
## its cast start on top of it. The telegraph colors are the D28 hitbox
## telegraph's danger red family (its fill and ghost values), so the
## floor speaks one red across systems; the white-hot rim and origin
## mark are the parryable grammar's distinguishing marks.
const KIT_CYCLE_GAP := 8.0
const KIT_FILL_COLOR := Color(1.0, 0.25, 0.2, 0.30)
const KIT_FILL_COLOR_DEEP := Color(1.0, 0.15, 0.1, 0.45)
const KIT_GHOST_COLOR := Color(1.0, 0.25, 0.2, 0.08)
const KIT_RIM_COLOR := Color(1.0, 0.97, 0.90, 0.80)
const KIT_RIM_COLOR_HOT := Color(1.0, 0.97, 0.90, 1.0)
const KIT_RIM_WIDTH := 3.0
const KIT_ORIGIN_RADIUS := 5.0
## D44: the completed kit's constants, all PROPOSAL. The charge travels
## its locked line at KIT_CHARGE_SPEED once the cast's fill completes,
## and its contact rectangle reaches KIT_CHARGE_REACH past the travelled
## front (the LUNGE_HIT_RANGE precedent, D42). A lingering move's puddle
## lives KIT_PUDDLE_SECONDS (the design's 3.0 s). The pillar speaks pale
## gold, outside the danger grammar (the design: the ford's demand is
## not a danger zone), and its fill drains instead of growing; the
## hybrid's shove chevrons ride the rim's white-hot family.
const KIT_CHARGE_SPEED := 12.0
const KIT_CHARGE_REACH := 0.9
const KIT_PUDDLE_SECONDS := 3.0
const KIT_PUDDLE_COLOR := Color(1.0, 0.25, 0.2, 0.18)
const KIT_PILLAR_FILL_COLOR := Color(0.95, 0.85, 0.55, 0.30)
const KIT_PILLAR_GHOST_COLOR := Color(0.95, 0.85, 0.55, 0.08)
const KIT_CHEVRON_COLOR := Color(1.0, 0.97, 0.90, 0.55)

const DUMMY_MAX_HP := 120.0
const DUMMY_MAX_POSTURE := 100.0
const DUMMY_POSTURE_DECAY := 6.0
const DUMMY_POSTURE_PAUSE := 1.4
## Feel pass v7 (D17): the break stagger IS the deathblow window now
## (DEATHBLOW_WINDOW above, 3.0 s); the old fixed DUMMY_BREAK_STAGGER is gone.
## Feel pass v3 (D13): 5.0 (was 3.75) - the dummy closes on a spacing player
## before the next poke lands, so retreating stops being free.
const DUMMY_MOVE_SPEED := 5.0
## Feel pass v7 (D17): anti-stalemate pressure. While the player stays
## outside strike range with no strike resolving, the dummy's no-resolution
## clock runs; at PRESSURE_TIME the dummy enters PRESSURE: its posture decay
## pauses (earned progress stops draining away) and its ADVANCE speeds up
## to PRESSURE_ADVANCE_SPEED (faster than the player's 8.0, so a retreat
## cannot hold distance forever; the burst exists only inside ADVANCE, so
## no windup, strike or drift number changes). Pressure ends on the next
## strike resolution on either side.
## D33: the burst now belongs only to enemies whose dash-attack is
## disabled by their dash_attack_aggression parameter. A dash-enabled
## enemy (the dummy at its default) keeps ADVANCE at DUMMY_MOVE_SPEED
## under pressure and closes with the closing dash instead (see the
## DASH_ATTACK block below); the clock, the decay pause and the contact
## reset above are untouched.
const PRESSURE_TIME := 2.5
const PRESSURE_ADVANCE_SPEED := 9.0
## Guard overhaul (D29): block-punish, the in-range mirror of pressure. While
## the player holds a guard in its BLOCK phase (guard_age past DEFLECT_WINDOW,
## window taps never count) inside this enemy's aggro range, a per-enemy clock
## runs; at BLOCK_PUNISH_DELAY seconds of continuous block phase (scaled by
## the enemy's own block_punish_aggression export: effective delay =
## BLOCK_PUNISH_DELAY / aggression, 0 disables) the enemy PUNISHES: its
## pattern gap and recover shrink to BLOCK_PUNISH_GAP / BLOCK_PUNISH_RECOVER
## and, in the phase that has them, its selection prefers a perilous attack
## when legal - all only at its normal decision points, never interrupting a
## combo in flight, never shortening the perilous cooldown or a fairness
## floor. Any tick the conditions fail resets the clock to zero. Punish
## clears after BLOCK_PUNISH_GRACE seconds continuously out of the block
## phase, and on respawn, player death, or the enemy's stagger / death.
## Blocked strikes reset pressure (the existing rule) but never clear punish.
const BLOCK_PUNISH_DELAY := 0.75
const BLOCK_PUNISH_GAP := 0.25
const BLOCK_PUNISH_RECOVER := 0.55
const BLOCK_PUNISH_GRACE := 0.25
## Enemy dash-attack (D33): the closing dash replaces the fast run as the
## mid-distance closure. From inside the band (MIN_RANGE to MAX_RANGE tiles;
## the lower edge is the lunge band's upper edge, so the two never compete),
## at its decision points and behind the perilous roll, the enemy may dash
## instead of advancing: a GATHER-second coil, then travel at SPEED on a
## line locked at dash start to the usual 2.2 tile approach stop, then
## exactly one light slash at the shortened WINDUP, then a normal recover.
## The travel is movement only: no hitbox, no floor telegraph. COOLDOWN
## runs from dash start and ROLL is the selection probability at an
## eligible decision point (plus one roll per advance entry into the band,
## the lunge's idiom); both scale by the enemy's own dash_attack_aggression
## export (effective cooldown = COOLDOWN / aggression, effective roll =
## ROLL * aggression clamped to 1; 0 disables the dash for that enemy).
## Phase 5 only. Pressure composition: for a dash-enabled enemy the
## PRESSURE_ADVANCE_SPEED burst is retired - pressure-engaged ADVANCE
## stays at DUMMY_MOVE_SPEED and the dash does the closing; the burst
## survives only for an enemy whose dash is disabled by its parameter.
const DASH_ATTACK_MIN_RANGE := 3.4
const DASH_ATTACK_MAX_RANGE := 8.0
const DASH_ATTACK_SPEED := 14.0
const DASH_ATTACK_GATHER := 0.12
const DASH_ATTACK_COOLDOWN := 4.0
const DASH_ATTACK_ROLL := 0.6
const DASH_ATTACK_WINDUP := 0.40
## Feel pass v8 (D18): pressure proof. The clock now resets only on CONTACT
## resolutions (a strike that actually reaches a guard, a body, or a dash's
## i-frames); a swing that resolves into air changes nothing, and the dummy's
## posture decay pauses while the clock is COUNTING (a living player outside
## strike range), not only once pressure has flipped.

## Adaptation ladder (D45, all PROPOSAL): the dummy's answer to being fed
## strikes. One counter climbs on resolved player strikes in phase 5 (a
## blocked strike +ADAPT_BLOCKED_WEIGHT, counted in every guarding state; a
## clean hit +ADAPT_CLEAN_WEIGHT) and decays 1 per ADAPT_DECAY_INTERVAL of
## strike-quiet. At ADAPT_BLOCK_STAGE the block stage latches: guard
## coverage extends into RECOVER and blocked strikes charge posture at
## ADAPT_BRACED_RELIEF times the final scaled charge. At ADAPT_PARRY_STAGE
## the parry stage latches: the shipped deflect and riposte go live, the
## arm re-arming ADAPT_PARRY_REARM counter past its firing value. Stages
## latch per duel; the ladder resets on respawn.
const ADAPT_BLOCK_STAGE := 6
const ADAPT_PARRY_STAGE := 14
const ADAPT_CLEAN_WEIGHT := 2
const ADAPT_BLOCKED_WEIGHT := 1
const ADAPT_DECAY_INTERVAL := 3.0  # seconds of strike-quiet per counter point lost
const ADAPT_PARRY_REARM := 4
const ADAPT_BRACED_RELIEF := 0.5
const DUMMY_RIPOSTE_WINDUP := 0.45
## Feel pass v9 (D19): the riposte's second form. When the deflect happens
## at or beyond DUMMY_RIPOSTE_STAB_RANGE the riposte is a stab (the combo C
## silhouette: DUMMY_STAB_RANGE reach, the narrow arc, light damage, a
## normal deflectable strike, never perilous); inside it, the slash. The
## threshold sits mid-band of the distances a deflect can happen at (body
## contact out to the player's 1.6 reach, closed by the swing's lunge), so
## both forms occur in real play: point-blank pressure is slashed, a
## deflect at the edge of blade reach is stabbed back down the line.
const DUMMY_RIPOSTE_STAB_RANGE := 1.25
## The player's recoil after its swing is deflected: a short open state
## (buffered presses still fire at its end, like hitstun). Feel pass v9
## (D19): 0.35 -> 0.42. The guard that answers the riposte can only start
## when the recoil ends, so the recoil's length sets where the deflect
## window [recoil, recoil + 0.16] falls against the riposte's resolve at
## windup + 45% of active = 0.504 s: at 0.35 the window closed at 0.51,
## 0.006 s past the resolve (a coin flip on tick alignment); at 0.42 the
## resolve lands at guard age 0.084, with 0.076 s of slack, and the guard
## itself still covers a block out to 0.76 s for a later press. The
## riposte's 0.45 s windup is untouched: the punish stays prompt, the
## answer becomes honest.
const PLAYER_RECOIL_TIME := 0.42

## Feel pass v10 (D20): the HP-threshold deathblow is gone. EXECUTE_HP_FRAC is
## deleted and readiness is the posture-break window only (see
## TrainingDummy.is_deathblow_ready); an enemy dies by HP only at 0 HP.

const HITSTOP_DEFLECT := 0.09
const HITSTOP_HIT := 0.05
## Feel pass v3 (D13): a blocked strike is an impact now, not a pass-through.
const HITSTOP_BLOCK := 0.03
## Mikiri counter (moveset v1): the stomp freezes longer than a deflect.
const HITSTOP_MIKIRI := 0.12
## Deathblow beat. NOT a global Hitstop: it is the length of the player's
## DEATHBLOW_EXEC lock (player.gd) and of the dummy's death-flash hold. A
## global freeze on top would stall that state timer (Combatants skip
## _physics_process while Hitstop is active) and double the beat.
const HITSTOP_DEATHBLOW := 0.45

const ARENA_MIN := Vector2(1, 1)
const ARENA_MAX := Vector2(15, 15)

## The ladder (D52): the connective numbers of the four-rung sequence, all
## PROPOSAL from the ladder encounter flow design (its Sections 2 to 4).
## The fade covers a layout swap at a rung boundary (0.4 s out, 0.4 s in in
## the design); the rest and marker radii are the walk-over trigger sizes;
## the death delay is the beat between the player's death and the return.
const LADDER_FADE_TIME := 0.4
const LADDER_REST_RADIUS := 1.2
const LADDER_MARKER_RADIUS := 0.9
const LADDER_DEATH_DELAY := 1.0

## Feel pass v2 (D12): presentation numbers, mirrored from the doc table like
## every combat number above, so each effect draws from what the logic checks.
## Camera shake per event tier: screen px amplitude and life in seconds. The
## shake is frozen while Hitstop is active, so it lands as the freeze releases.
const SHAKE_LIGHT_PX := 3.0
const SHAKE_LIGHT_TIME := 0.12
const SHAKE_HEAVY_PX := 5.0
const SHAKE_HEAVY_TIME := 0.16
const SHAKE_DEFLECT_PX := 4.0
const SHAKE_DEFLECT_TIME := 0.14
const SHAKE_MIKIRI_PX := 6.0
const SHAKE_MIKIRI_TIME := 0.18
## Feel pass v3 (D13): a blocked strike shakes its own small tier.
const SHAKE_BLOCK_PX := 2.0
const SHAKE_BLOCK_TIME := 0.10
const SHAKE_BREAK_PX := 8.0
const SHAKE_BREAK_TIME := 0.25
const SHAKE_DEATHBLOW_PX := 10.0
const SHAKE_DEATHBLOW_TIME := 0.40
## Feel pass v9 (D19): the trauma model (Eiserloh). The tiers above are now
## trauma INPUTS: an event adds sqrt(px / SHAKE_MAX_PX) trauma (so a lone
## event still peaks at its tier's px), trauma decays linearly at
## TRAUMA_DECAY_RATE per second, and the shake's output amplitude is
## SHAKE_MAX_PX * trauma^2 - light hits stay subtle, stacked hits escalate
## toward the deathblow's 10 px ceiling, and the response is a pure
## function of the accumulated trauma.
const SHAKE_MAX_PX := 10.0
const TRAUMA_DECAY_RATE := 2.5
## Feel pass v3: the deflect tier also kicks 3 px along attacker -> defender as
## its first offset when the freeze releases, and the deathblow tier rotates
## the camera up to +/- this many degrees so the big shake reads as a kick.
const SHAKE_KICK_PX := 3.0
const SHAKE_DEATHBLOW_ROT := 1.5
## Feel pass v4 (D14): the player's death beat - its own shake tier, a red
## screen flash (PLAYER_DEATH_FLASH_ALPHA fading over PLAYER_DEATH_FLASH_TIME,
## tinted PLAYER_DEATH_FLASH_COLOR) and the "player_death" cue. The HUD owns the
## beat and fires all three on player.died.
const SHAKE_DEATH_PX := 9.0
const SHAKE_DEATH_TIME := 0.30
const PLAYER_DEATH_FLASH_ALPHA := 0.35
const PLAYER_DEATH_FLASH_TIME := 0.30
const PLAYER_DEATH_FLASH_COLOR := Color(1.0, 0.1, 0.1)
## Deathblow zoom punch: the camera's resting zoom and the peak it reaches
## across the deathblow beat (owned by the player's DEATHBLOW_EXEC timer),
## easing back after. The player's Camera2D carries CAMERA_ZOOM in the scene
## file too; _ready re-applies it from here so Cfg stays the one truth.
const CAMERA_ZOOM := 1.5
const CAMERA_ZOOM_DEATHBLOW := 1.62
## Feel pass v3: the deflect zoom kick - the core verb gets its own small zoom
## pulse, rising over ZOOM_KICK_RISE and easing back over ZOOM_KICK_FALL.
## Feel pass v4 (D14): the peak goes 1.515 -> 1.56, a visible 4% punch.
const CAMERA_ZOOM_DEFLECT := 1.56
const ZOOM_KICK_RISE := 0.05
const ZOOM_KICK_FALL := 0.12
## Victim hit flash (white body tint) on HP damage, and the red guard-arc flash
## when posture lands through a block. D24: 0.08 -> 0.15 - with the floor
## decals removed, this anchored flash carries the open-hit landing read.
const HIT_FLASH_TIME := 0.15
const GUARD_FLASH_TIME := 0.10
## Swing trail: a ribbon along the swing arc for the active phase, then this
## many seconds of fade (white; perilous swings red).
const SWING_TRAIL_FADE := 0.15
## Input buffer: attack and deflect presses landing inside the final 0.18 s of
## an attack / guard / dash recovery buffer into the next action. Forgiveness
## only: no committed state gets longer, presses are just not dropped. Feel
## pass v5 (D15): input is also polled while Hitstop is active, so a press
## landing inside a freeze is captured by the same buffers instead of being
## dropped (Player._physics_process polls before its hitstop early-return).
const INPUT_BUFFER := 0.18
## Posture bars fill and drain over this many seconds (ease-out) instead of
## snapping; the true value stays readable at once.
const POSTURE_TWEEN_TIME := 0.12
## Deflect chain: consecutive deflects (Mikiri counts) within this many seconds
## step the spark scale and the cue pitch up by CHAIN_STEP per step, capped at
## CHAIN_CAP steps. The counter resets once the gap passes.
const DEFLECT_CHAIN_WINDOW := 1.2
const DEFLECT_CHAIN_STEP := 0.15
const DEFLECT_CHAIN_CAP := 5

## Feel pass v3 (D13): readable attacks, real impacts. Every constant below is
## mirrored from the doc table like everything above.
## Blade anticipation: the windup eases out to the cocked angle over this
## fraction of its time and HOLDS the rest (the draw-back read); strike eases
## out; recover eases in-out. Endpoints and the resolve point are unchanged.
const WINDUP_HOLD_FRAC := 0.7
## Block feedback beyond the hitstop/shake above: the block spark's scale and
## warm-white tint, and the floating-bar flash any posture rise of at least
## BLOCK_BAR_FLASH_MIN earns (BLOCK_BAR_FLASH_TIME; a deflect-tier rise of
## DEFLECT_POSTURE or more keeps the longer DEFLECT_BAR_FLASH_TIME). Feel pass
## v4 (D14): the tiers read by COLOR - a block-tier rise flashes
## BLOCK_BAR_FLASH_COLOR, a deflect-tier rise flashes DEFLECT_BAR_FLASH_COLOR and
## scales the bar xDEFLECT_BAR_FLASH_SCALE for the flash's length.
const BLOCK_SPARK_SCALE := 0.6
const BLOCK_SPARK_TINT := Color(1.0, 0.9, 0.7)
const BLOCK_BAR_FLASH_MIN := 4.0
const BLOCK_BAR_FLASH_TIME := 0.06
const BLOCK_BAR_FLASH_COLOR := Color(1.0, 0.6, 0.2)
const DEFLECT_BAR_FLASH_TIME := 0.10
const DEFLECT_BAR_FLASH_COLOR := Color.WHITE
const DEFLECT_BAR_FLASH_SCALE := 1.3
## Perilous attack indicators: the warn sting cue at windup entry, the
## telegraph, and the red danger mark above the dummy. Feel pass v4 (D14): the
## telegraph alpha is PHASE-LOCKED - it fills TELEGRAPH_PULSE_MIN ->
## TELEGRAPH_PULSE_MAX with windup progress and holds MAX through the strike
## (the free-running pulse is gone); the danger mark scales
## DANGER_MARK_SCALE_MIN + DANGER_MARK_SCALE_GAIN x the same progress.
const TELEGRAPH_PULSE_MIN := 0.4
const TELEGRAPH_PULSE_MAX := 0.9
const DANGER_MARK_Y := -60.0
const DANGER_MARK_SCALE_MIN := 0.9
const DANGER_MARK_SCALE_GAIN := 0.35
## Deathblow impact frame: the victim holds a white silhouette for this many
## 60-fps frames before hiding (0.033 s), the slash line wipes in over
## DEATHBLOW_SLASH_WIPE, the HUD flashes the screen at DEATHBLOW_FLASH_ALPHA
## for the same 2 frames, and the layered ping sits DEATHBLOW_PING_PITCH under
## the boom.
const DEATHBLOW_SILHOUETTE_FRAMES := 2
const DEATHBLOW_SLASH_WIPE := 0.08
const DEATHBLOW_FLASH_ALPHA := 0.6
const DEATHBLOW_PING_PITCH := 0.7
## HUD HP damage ghost: a dark-red trailing bar holds this long, then eases to
## the true HP over HUD_GHOST_EASE.
const HUD_GHOST_HOLD := 0.15
const HUD_GHOST_EASE := 0.35
## Feel pass v4 (D14): heavy anticipation - the dummy's heavy swings cock the
## sword this far back over the draw-back hold (light slashes keep the dummy's
## own -50, the player's its own -40), so the finisher reads from the windup.
const DUMMY_HEAVY_WINDUP_SWORD_DEG := -75.0

## Dummy combo patterns, one dict per swing: type ("slash" or "stab", moveset
## v1), windup seconds before the active frames, gap seconds before the next
## swing, heavy swings deal heavy damage.
const DUMMY_COMBOS: Array = [
	[
		# Feel pass v3 (D13): windups lengthened across the board - the playtest
		# found every attack too fast to react to; the windup hold (see
		# WINDUP_HOLD_FRAC) is the readable draw-back beat.
		{"type": "slash", "windup": 0.55, "gap": 0.25, "heavy": false},
		{"type": "slash", "windup": 0.48, "gap": 0.22, "heavy": false},
		{"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true},
	],
	[
		{"type": "slash", "windup": 0.58, "gap": 0.30, "heavy": false},
		{"type": "slash", "windup": 0.68, "gap": 0.0, "heavy": true},
	],
	# Moveset v1 (D10): combo C, the stab chain. Longest reach, narrowest arc;
	# its telegraph is the sword pointing at the player through the draw-back
	# hold (windup v3: 0.55 / 0.60 - the playtest called the fast stabs unfair).
	# Feel pass v10 (D20): the fairness floor - no combo thrust windup below
	# the taught lunge windup (LUNGE_WINDUP 0.62), so the stabs rise to
	# 0.62 / 0.65 and the chain's second beat buys back its re-press time.
	[
		{"type": "stab", "windup": 0.62, "gap": 0.20, "heavy": false},
		{"type": "stab", "windup": 0.65, "gap": 0.24, "heavy": false},
		{"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true},
	],
	# Feel pass v7 (D17): combo D, the delayed rhythm. Its second swing is
	# flagged "delayed": a 0.95 s windup (the longest in the moveset) whose
	# cocked pose therefore HOLDS far longer than any learned beat, and the
	# blade reads gold through that windup, so the broken rhythm is a read,
	# not a trick. A phase 5 selection like every other combo.
	[
		{"type": "slash", "windup": 0.55, "gap": 0.25, "heavy": false},
		{"type": "slash", "windup": 0.95, "gap": 0.22, "heavy": false, "delayed": true},
		{"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true},
	],
	# Feel pass v8 (D18): combo E, the quickened rhythm - tempo moves in both
	# directions now. Its second swing is flagged "quickened": a 0.40 s
	# windup, the shortest in the moveset, arriving distinctly ahead of every
	# learned beat (the standard second beat is 0.48 to 0.68) where combo D's
	# delayed swing arrives behind it. A phase 5 selection like every combo.
	[
		{"type": "slash", "windup": 0.55, "gap": 0.25, "heavy": false},
		{"type": "slash", "windup": 0.40, "gap": 0.22, "heavy": false, "quickened": true},
		{"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true},
	],
]

const DUMMY_PATTERN_GAP := 0.8
const DUMMY_RECOVER_TIME := 1.1
const DUMMY_AGGRO_RANGE := 14.0
const DUMMY_STRIKE_ACTIVE := 0.12
const DUMMY_RESPAWN_TIME := 2.0

## -- Trash mobs: Saran, the Ford Guard (D47) --------------------------------
## The roster's standard enemy. Stats and book per the trash mob design;
## the tier tables are the roster tuning sheet's (PROPOSAL). Damage and
## HP never scale with tier; tempo and aggression dials do.
const SARAN_MAX_HP := 36.0            # three open hits (12 each) kill
const SARAN_MAX_POSTURE := 60.0       # blocked swings at 8/8/12 break on the seventh
## Base aggression dials; the tier factor composes on top (base x factor).
const SARAN_BLOCK_PUNISH_AGGRESSION := 1.0   # effective delay 1.00/0.75/0.60 s by tier
const SARAN_DASH_ATTACK_AGGRESSION := 1.0    # effective cooldown 5.0/4.0/3.1 s by tier
## Encounter tiers (index = tier - 1): 1 Road, 2 Approach, 3 Court.
const ENCOUNTER_TIER_PATTERN_GAP: Array[float] = [0.8, 0.6, 0.45]
const ENCOUNTER_TIER_PUNISH_FACTOR: Array[float] = [0.75, 1.0, 1.25]
const ENCOUNTER_TIER_DASH_FACTOR: Array[float] = [0.8, 1.0, 1.3]
## Saran's phrase weights per tier (a zero weight removes the phrase).
## The sweep joins at tiers 2 and 3 at the settled numbers.
const SARAN_SELECTION_WEIGHTS: Array[Dictionary] = [
	{"combo_a": 45, "combo_b": 35, "teach": 20, "sweep": 0},
	{"combo_a": 40, "combo_b": 35, "teach": 10, "sweep": 15},
	{"combo_a": 40, "combo_b": 35, "teach": 5, "sweep": 20},
]
## Feel pass v1: the dummy creeps toward the player during windup (tiles per s)
## so its strike reaches, but never drifts closer than WINDUP_DRIFT_MIN_DIST.
const DUMMY_WINDUP_DRIFT := 1.5
const WINDUP_DRIFT_MIN_DIST := 1.2

## Moveset v1 (D10). Stab swing (combo C's first two swings): active seconds,
## body-center reach in tiles and half-arc; light damage like a slash.
const DUMMY_STAB_ACTIVE := 0.10
const DUMMY_STAB_RANGE := 1.9
const DUMMY_STAB_ARC_RAD := deg_to_rad(12.0)

## Perilous sweep: 360 degrees around the dummy at the resolve point, damage
## SWEEP_DAMAGE, unblockable and undeflectable (the answer is dashing out).
## Feel pass v3 (D13): windup 0.65 (was 0.55) so the ring is readable.
## Tuning pass (D23): radius 1.45 (was 1.1), about a third wider, so the
## band just outside the old ring is caught instead of safe.
const SWEEP_WINDUP := 0.65
const SWEEP_ACTIVE := 0.16
const SWEEP_RADIUS := 1.45
const SWEEP_DAMAGE := 22.0

## Perilous lunge: a committed thrust along the facing locked at windup end.
## The hit test is a rectangle across the charge path (D42): anchored at
## the lunge start, LUNGE_HIT_LENGTH long (the dash plus LUNGE_HIT_RANGE
## of reach past its end) and LUNGE_HIT_HALF_WIDTH to either side, tested
## at dash end; guard does nothing at all (D25); the dash into it (the
## Mikiri) does - and the dash-in watch keeps LUNGE_HIT_RANGE as its
## blade-arrival proximity to the dummy's live position.
## Feel pass v3 (D13): windup 0.62 (was 0.50) so the draw-back reads.
const LUNGE_WINDUP := 0.62
const LUNGE_DASH_DIST := 2.2
const LUNGE_DASH_TIME := 0.22
const LUNGE_HIT_RANGE := 0.9
const LUNGE_HIT_HALF_WIDTH := 0.6
const LUNGE_HIT_LENGTH := LUNGE_DASH_DIST + LUNGE_HIT_RANGE
const LUNGE_DAMAGE := 30.0

## Mikiri counter (D25): a lunge thrust that resolves while the player is
## dashing INTO it. No damage or posture to the player; the dummy pays
## MIKIRI_POSTURE, is shoved MIKIRI_SHOVE tiles and recovers for
## DUMMY_RECOVER_TIME + MIKIRI_EXTRA_RECOVER. Guard never answers a thrust:
## a raised guard, timed or not, eats it whole.
const MIKIRI_POSTURE := 40.0
const MIKIRI_SHOVE := 0.3
const MIKIRI_EXTRA_RECOVER := 0.4
## The dash direction test: dash_dir . direction-to-attacker must exceed
## this dot. 0.5 means the dash runs within 60 degrees of straight at the
## attacker: a straight dash scores 1.0, the natural 45-degree diagonal
## 0.71, a perpendicular dash 0.0 and a dash away negative, so the boundary
## sits between the diagonal that must count and the perpendicular that
## must never.
const MIKIRI_DASH_DOT := 0.5

## Perilous AI: one cooldown shared by sweep and lunge; the sweep roll only
## inside the ring, the lunge roll only inside its separation band (tiles).
## Feel pass v3 (D13): cooldown 3.5 (was 4.0), sweep pick widened to under
## 1.2 tiles at 35%, lunge band widened 2.4-3.4 to 1.8-3.4 at 45% - the
## circle-and-poke orbit ring now sits inside lunge range, so spacing feeds
## the perilous answers instead of skipping them.
const PERIL_COOLDOWN := 3.5
const SWEEP_PICK_RANGE := 1.2
const SWEEP_PICK_CHANCE := 0.35
const LUNGE_PICK_MIN := 1.8
const LUNGE_PICK_MAX := 3.4
const LUNGE_PICK_CHANCE := 0.45

## Feel pass v6 (D16): staged teaching phases. The encounter's phase (1 to 5,
## owned by the dummy) gates move SELECTION only: no execution, damage,
## posture, or timing number changes per phase. Phase 1 throws only the
## teach slash below (combo A swing 1 alone, so the chained version the
## player meets in phase 2 is the same swing with follow-ups); phase 2 runs
## only combo A; phase 3 only the sweep; phase 4 only the lunge; phase 5 is
## the full mixed moveset above. Advancement is by demonstrated answer only:
## TEACH_DEFLECTS deflects end phase 1, a posture break followed by a
## deathblow ends phase 2, TEACH_SWEEPS sweeps resolved with no player
## damage end phase 3 (feel pass v7, D17: a sweep the player eats no longer
## counts - dashing through, dashing away or standing out of the ring are
## the answers the lesson teaches), TEACH_MIKIRIS Mikiri counters end
## phase 4. The phase 5 completion prompt fades after TEACH_COMPLETE_TIME.
const DUMMY_TEACH_SLASH: Array = [
	{"type": "slash", "windup": 0.55, "gap": 0.0, "heavy": false},
]
const TEACH_DEFLECTS := 3
const TEACH_SWEEPS := 2
const TEACH_MIKIRIS := 1
const TEACH_COMPLETE_TIME := 3.0

## -- Taksh, the Coiled Warden: the mid-boss (D48) ---------------------------
## The first multi-pip boss (the D46 framework consumed as data). Numbers
## per the Taksh tuning sheet; PROPOSAL flags are the sheet's own. His
## posture decay and pause are the dummy row (DUMMY_POSTURE_DECAY /
## DUMMY_POSTURE_PAUSE): a warden is a lesson, not a king.
const TAKSH_MAX_HP := 240.0           # one reservoir across both pips
const TAKSH_MAX_POSTURE := 100.0      # per pip
const TAKSH_MOVE_SPEED := 5.0         # advance, in and out of pressure
## Rests are counted in beats (2 beats at TRANSITION_BEAT); the tala
## scheduler does not exist yet, so the shipped form is the seconds value
## (the tuning sheet's Requirement 2 fallback). The beat count is the
## scheduler's migration target.
const TAKSH_REST_TIME := TRANSITION_BEAT * 2.0   # 1.0 s
## The book: two families on the shipped swing grammar (stab reach 1.9 x
## 12 degrees, slash 1.7 x 60, resolve at STRIKE_RESOLVE_FRAC, damage
## ENEMY_DAMAGE_LIGHT / HEAVY). Rows are {type, windup, gap, heavy}.
const TAKSH_SPEAR_FAMILY: Array = [
	{"type": "stab", "windup": 0.62, "gap": 0.20, "heavy": false},
	{"type": "stab", "windup": 0.62, "gap": 0.24, "heavy": false},
	{"type": "slash", "windup": 0.70, "gap": 0.0, "heavy": true},   # PROPOSAL windup
]
const TAKSH_LASH_FAMILY: Array = [
	{"type": "slash", "windup": 0.55, "gap": 0.30, "heavy": false},   # PROPOSAL (the sheet's cell; combo B's shipped first windup is 0.58)
	{"type": "slash", "windup": 0.60, "gap": 0.0, "heavy": true},     # PROPOSAL windup
]
const TAKSH_SPEAR_WEIGHT := 55        # PROPOSAL
const TAKSH_LASH_WEIGHT := 45         # PROPOSAL
const TAKSH_RECOVER_SPEAR := 1.1      # the shipped recover
const TAKSH_RECOVER_LASH := 1.2       # PROPOSAL
## The coil sweep: the settled sweep with the radius changed (PROPOSAL,
## the boss design's number); windup, active, damage and cooldown are
## the shipped sweep's (SWEEP_WINDUP / SWEEP_ACTIVE / SWEEP_DAMAGE /
## PERIL_COOLDOWN). The pick range is the shipped pick grammar's.
const TAKSH_SWEEP_RADIUS := 1.6       # PROPOSAL
const TAKSH_SWEEP_PICK_RANGE := 1.2
const TAKSH_SWEEP_PICK_CHANCE := 0.20   # PROPOSAL
const TAKSH_SWEEP_RECOVER := 1.1
## The deflect arm (the standing system, boss design 2.8): counted blocks
## in a sliding window, the arm on the third; the riposte is a spear stab
## at DUMMY_RIPOSTE_WINDUP inside DUMMY_STAB_RANGE.
const TAKSH_ARM_WINDOW := 2.5         # PROPOSAL as applied to him
const TAKSH_ARM_BLOCKS := 3
## His Kolam Ring records (game/data/move_kit.json): the teaching form,
## the tightened form, and the tightened form at teaching cast length.
## The payload is identical in all three; only shape and cast move.
const TAKSH_RING_ID := "kolam_ring_taksh"
const TAKSH_RING_TIGHTENED_ID := "kolam_ring_taksh_tightened"
const TAKSH_RING_TEACHING_ID := "kolam_ring_taksh_tightened_teaching"

## -- The korvai: the deflect-check phrase as data (D50) ----------------------
## The Mahish tuning sheet, section 4, as a record the tala scheduler
## composes: a count-in of konnakol beats, then repetitions of heavy
## contacts, one per beat, with a rest counted in beats after each
## repetition. The material is the sword family's heavy form; the
## variation swaps the last repetition's final contact and is read off
## the stance held through the count-in (high: the sweep; low: the
## thrust). Prices are not restated here: a repetition's block cost is
## KORVAI_CONTACTS_PER_REP x BLOCK_POSTURE_HEAVY (6 x 20 = 120, the
## sheet's governing floor, computed at full HP) and a contact's
## deflect pays DEFLECT_POSTURE_HEAVY at the standing scale.
const KORVAI_COUNT_IN_BEATS := 4
const KORVAI_CONTACTS_PER_REP := 6
const KORVAI_REPETITIONS := 3
const KORVAI_REST_BEATS := 2
const KORVAI_VARIATION_HIGH := "sweep"
const KORVAI_VARIATION_LOW := "thrust"


## -- Mahish, the Buffalo King (D51) -----------------------------------------
## The final boss: three pips as data over one reservoir, on the D46
## framework, the D50 scheduler and the D44 kit records. His tuning
## sheet's numbers; PROPOSAL flags ride the cells the sheet leaves
## open. Damage, guard and deflect prices are never restated here:
## his strikes price off ENEMY_DAMAGE_LIGHT / HEAVY, a blocker of his
## strikes pays BLOCK_POSTURE / BLOCK_POSTURE_HEAVY, a deflect of his
## strikes charges him DEFLECT_POSTURE / DEFLECT_POSTURE_HEAVY, and a
## block he takes charges him PLAYER_ATTACK_GUARD_POSTURE, all scaled
## per D20, in every phase where the system in question lives.
const MAHISH_MAX_HP := 300.0
const MAHISH_MAX_POSTURE := 100.0
## His decay row: slower than the dummy's 6 (a king holds his stance
## longer), after the shipped pause. Phase 3 pauses it permanently
## (the sheet's section 9.3 resolution, not the palette's triple rate).
const MAHISH_POSTURE_DECAY := 4.0     # pause is DUMMY_POSTURE_PAUSE (1.4)
## His tala: seven beats against the player's eight, realigning
## every 56 beats (D50's arithmetic).
const MAHISH_CYCLE_BEATS := 7
const MAHISH_MOVE_SPEED := 6.5        # in and out of pressure, all phases (D55: was 5.0)
## Rests counted in beats (x TALA_BEAT): 1 beat between phrases,
## 1 in desperation, and 2 extra beats before each of the fight's
## first two phrases (D55: was 2 beats and a full extra 7-beat cycle).
const MAHISH_REST_BEATS := 1
const MAHISH_REST_BEATS_PHASE3 := 1
const MAHISH_TEACHING_REST_BEATS := 2
## The dead-time budget (D55): at most this much DECIDE dwell,
## accumulated across interruptions and zeroed only by a counted
## phrase start, may pass between phrases once the player is in
## aggro range. A riposte chain therefore cannot hold his book
## shut past the budget, however often it interrupts the rest.
const MAHISH_DEADTIME_BUDGET := 1.5          # 3 beats, phases 1 and 2
const MAHISH_DEADTIME_BUDGET_PHASE3 := 1.0   # 2 beats
## Appointments (D55): the phase 2 opening charge and the
## introduction's steps may hold DECIDE for at most this long while
## their condition is unmet; on timeout the appointment defers to
## the ordinary book and re-arms only once the player has been seen
## beyond the re-arm range. His aggro is arena-wide (the field's
## diagonal is 19.8), read by DECIDE and the block-punish clock
## instead of DUMMY_AGGRO_RANGE.
const MAHISH_APPOINTMENT_TIMEOUT := 1.0      # 2 beats
const MAHISH_APPOINTMENT_REARM_RANGE := 4.5
const MAHISH_AGGRO_RANGE := 20.0
## The families, as rows on the shipped swing grammar (gaps ride the
## source combos' rows). Horn: combo A's silhouette with the sheet's
## cells (0.55 / 0.55 and the heavy hoof stamp at +0.05, PROPOSAL);
## sword: combo B's shape with the sheet's cells (0.55 and the heavy
## second at 0.60, PROPOSAL); delayed: combo D's rows verbatim, its
## second swing flagged "delayed" (the sheet: the family whole,
## nothing re-timed).
const MAHISH_HORN_FAMILY: Array = [
	{"type": "slash", "windup": 0.55, "gap": 0.25, "heavy": false},
	{"type": "slash", "windup": 0.55, "gap": 0.22, "heavy": false},
	{"type": "slash", "windup": 0.60, "gap": 0.0, "heavy": true},
]
const MAHISH_SWORD_FAMILY: Array = [
	{"type": "slash", "windup": 0.55, "gap": 0.30, "heavy": false},
	{"type": "slash", "windup": 0.60, "gap": 0.0, "heavy": true},
]
const MAHISH_DELAYED_FAMILY: Array = [
	{"type": "slash", "windup": 0.55, "gap": 0.25, "heavy": false},
	{"type": "slash", "windup": 0.95, "gap": 0.22, "heavy": false, "delayed": true},
	{"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true},
]
## Selection weights per phase (index = phase - 1): the families,
## then the charge entry. Phase 1's charge weight is the sheet's 15;
## phases 2 and 3 carry the pair as one entry at the table's
## arithmetic remainder (100 minus the family sum), PROPOSAL.
const MAHISH_WEIGHTS: Array[Dictionary] = [
	{"horn": 35, "sword": 35, "delayed": 15, "charge": 15},
	{"horn": 25, "sword": 30, "delayed": 15, "charge": 30},
	{"horn": 30, "sword": 30, "delayed": 25, "charge": 15},
]
## One recover after any phrase: exactly 2 beats (D55: was 1.1).
## The desperation recover is stated directly at 1 beat (D55: was
## the computed 1.1 x 0.75 = 0.825), so no future change to the base
## recover or the scale can move phase 3 off its dead-time budget.
## The phase 3 pattern gap keeps the scale's other use: the shipped
## gap 0.8 x 0.75 = 0.6, untouched.
const MAHISH_RECOVER := 1.0
const MAHISH_DESPERATION_SCALE := 0.75
const MAHISH_RECOVER_PHASE3 := 0.5
const MAHISH_PATTERN_GAP_PHASE3 := DUMMY_PATTERN_GAP * MAHISH_DESPERATION_SCALE
## The sweep: the settled form with one parameter changed (radius,
## PROPOSAL, the boss design's number); windup, active, damage and
## the shared perilous cooldown are the shipped sweep's. The pick
## range is the shipped pick grammar's.
const MAHISH_SWEEP_RADIUS := 1.8      # PROPOSAL
const MAHISH_SWEEP_PICK_RANGE := 1.2
const MAHISH_SWEEP_PICK_CHANCE := 0.20   # PROPOSAL
## The deflect arm (the standing system, phases 1 and 2): counted
## blocks in a sliding window, the arm on the third; the riposte is
## the shipped riposte windup in slash form. The range form steps up
## to MAHISH_RIPOSTE_STEP_MAX tiles (PROPOSAL) at the D33 closure
## speed before the same slash; its outer gate is the step plus the
## slash's reach (PROPOSAL).
const MAHISH_ARM_WINDOW := 2.5
const MAHISH_ARM_BLOCKS := 3
const MAHISH_RIPOSTE_RANGE := 4.9     # PROPOSAL
const MAHISH_RIPOSTE_STEP_MAX := 3.0  # PROPOSAL
## The charge pair (the sheet's Requirement 3: his own machinery,
## not the kit's charge). One rectangle (the D42 construction at
## boss width), one cast, one gate; the twins differ in class, tell
## and answer only. The band brackets the D33 dash band so his two
## closures partition distance.
const MAHISH_CHARGE_WIDTH := 2.2
const MAHISH_CHARGE_MIN_RANGE := 3.5  # PROPOSAL
const MAHISH_CHARGE_MAX_RANGE := 9.0  # PROPOSAL
const MAHISH_CHARGE_CAST := 0.85          # D55 (was 1.2)
const MAHISH_CHARGE_CAST_TEACHING := 1.15 # D55 (was 1.6)
const MAHISH_CHARGE_SPEED := 14.0         # D55 (was 11.0, PROPOSAL)
const MAHISH_DIP_DAMAGE := 30.0       # PROPOSAL (the boss design's number)
const MAHISH_CHARGE_GATE := 4.0           # D55 (was 5.0, PROPOSAL)
const MAHISH_CHARGE_STOPPED_RECOVER := 1.1
## The travel's terminus (D55): no longer the player's cast-end
## position. The charge runs the locked line to the arena bound,
## capped at this many tiles, steering toward the player's current
## bearing at the steer rate for the travel's first steer-time
## seconds only (a commitment curve, capped at about 0.28 rad).
const MAHISH_CHARGE_MAX_TRAVEL := 10.5
const MAHISH_CHARGE_STEER_RATE := 0.8     # rad/s
const MAHISH_CHARGE_STEER_TIME := 0.35    # s of travel
## The head-height tell as authored gather data (Requirement 11):
## the head's offset from his shoulder line, set by
## MAHISH_CHARGE_HEAD_SET_TIME into the cast and held to cast end.
## The two positions straddle the line, so the read is a sign test.
const MAHISH_CHARGE_HEAD_HIGH := 0.40    # PROPOSAL, tiles above the line
const MAHISH_CHARGE_HEAD_DIP := -0.10    # PROPOSAL, tiles below the line
const MAHISH_CHARGE_HEAD_SET_TIME := 0.20  # D55 (was 0.3)
## The dash-attack, Mahish's own overrides (D55): the shared
## DASH_ATTACK_* constants and the shared destination termination
## stay the dummy's and Saran's, bit-identical. His gather coils
## longer, his travel runs at the player's dash speed and ends on
## proximity to the player or on his travel cap only (the aim
## point, re-aimed once at the travel's midpoint, never ends it),
## and his follow-up winds up shorter behind a steering lunge.
const MAHISH_DASH_GATHER := 0.25
const MAHISH_DASH_SPEED := 16.0
const MAHISH_DASH_WINDUP := 0.30
const MAHISH_DASH_COOLDOWN := 3.0
const MAHISH_DASH_PROXIMITY := 1.2        # tiles: the travel ends at this gap
const MAHISH_DASH_MAX_TRAVEL := 10.5      # tiles: the travel never runs further
const MAHISH_DASH_LUNGE_SPEED := 14.0     # the follow-up windup's steering drift
## The korvai abandonment trigger (PROPOSAL): past this range, after
## at least one contact, he abandons the phrase to the scheduler's
## suspension terms.
const MAHISH_KORVAI_FLEE_RANGE := 3.4   # PROPOSAL
## The korvai step (D55): at each contact beat, before the contact
## resolves, a player beyond contact range is stepped to: he moves
## toward their current position by enough to land at the standoff,
## capped at the step maximum. The trigger is the contact range
## itself, so no parked band escapes it.
const MAHISH_KORVAI_STEP_MAX := 1.8
const MAHISH_KORVAI_STEP_STANDOFF := 1.5
## His kit records (game/data/move_kit.json): his own bloom and
## ring records and their teaching variants (D55: the generic
## ember_bloom / kolam_ring foundation records are no longer his;
## they stay bit-identical for the kit lab), and his pillar (the
## generic ford_pillar at radius 1.5, PROPOSAL; the generic
## record's 1.2 is untouched). His caster's cycle gap is his own
## (D55): 3.0 s against the global KIT_CYCLE_GAP 8.0.
const MAHISH_BLOOM_ID := "ember_bloom_mahish"
const MAHISH_BLOOM_TEACHING_ID := "ember_bloom_mahish_teaching"
const MAHISH_RING_ID := "kolam_ring_mahish"
const MAHISH_RING_TEACHING_ID := "kolam_ring_mahish_teaching"
const MAHISH_PILLAR_ID := "ford_pillar_mahish"
const MAHISH_KIT_GAP := 3.0
