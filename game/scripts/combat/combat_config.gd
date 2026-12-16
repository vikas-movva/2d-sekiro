class_name Cfg
## Single in-code source of truth for combat tunables (D4). Names and values are
## a contract for every other combat script; they mirror docs/combat-system.md.

## Top-down projection (D9): screen px per plane tile. Plane (x, y) renders at
## (x * TILE_PX, y * TILE_PX); square tiles; the inverse is screen / TILE_PX.
const TILE_PX := 48.0

const DEFLECT_WINDOW := 0.16
## Moveset v1 (D10): the guard is a FIXED-duration state. A press holds GUARD for
## GUARD_TOTAL seconds; its first DEFLECT_WINDOW is the deflect window, the rest
## blocks. Exit is by this timer only (the release edge is ignored), so a
## release that lands inside a deflect's hitstop can no longer leave the player
## stuck guarding. A new press restarts window and timer once the current
## press's window has expired.
const GUARD_TOTAL := 0.34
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
const HITSTUN := 0.25

const PLAYER_BREAK_STAGGER := 1.0
const POSTURE_BREAK_RESET_FRAC := 0.4
const DEATHBLOW_RANGE := 2.5

const DUMMY_MAX_HP := 120.0
const DUMMY_MAX_POSTURE := 100.0
const DUMMY_POSTURE_DECAY := 6.0
const DUMMY_POSTURE_PAUSE := 1.4
const DUMMY_BREAK_STAGGER := 2.5
const DUMMY_MOVE_SPEED := 3.75

const EXECUTE_HP_FRAC := 0.30

const HITSTOP_DEFLECT := 0.09
const HITSTOP_HIT := 0.05
## Mikiri counter (moveset v1): the stomp freezes longer than a deflect.
const HITSTOP_MIKIRI := 0.12
## Deathblow beat. NOT a global Hitstop: it is the length of the player's
## DEATHBLOW_EXEC lock (player.gd) and of the dummy's death-flash hold. A
## global freeze on top would stall that state timer (Combatants skip
## _physics_process while Hitstop is active) and double the beat.
const HITSTOP_DEATHBLOW := 0.45

const ARENA_MIN := Vector2(1, 1)
const ARENA_MAX := Vector2(15, 15)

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
const SHAKE_BREAK_PX := 8.0
const SHAKE_BREAK_TIME := 0.25
const SHAKE_DEATHBLOW_PX := 10.0
const SHAKE_DEATHBLOW_TIME := 0.40
## Deathblow zoom punch: the camera's resting zoom and the peak it reaches
## across the deathblow beat (owned by the player's DEATHBLOW_EXEC timer),
## easing back after. The player's Camera2D carries CAMERA_ZOOM in the scene
## file too; _ready re-applies it from here so Cfg stays the one truth.
const CAMERA_ZOOM := 1.5
const CAMERA_ZOOM_DEATHBLOW := 1.62
## Victim hit flash (white body tint) on HP damage, and the red guard-arc flash
## when posture lands through a block.
const HIT_FLASH_TIME := 0.08
const GUARD_FLASH_TIME := 0.10
## Swing trail: a ribbon along the swing arc for the active phase, then this
## many seconds of fade (white; perilous swings red).
const SWING_TRAIL_FADE := 0.15
## Input buffer: attack and deflect presses landing inside the final 0.18 s of
## an attack / guard / dash recovery buffer into the next action. Forgiveness
## only: no committed state gets longer, presses are just not dropped.
const INPUT_BUFFER := 0.18
## Posture bars fill and drain over this many seconds (ease-out) instead of
## snapping; the true value stays readable at once.
const POSTURE_TWEEN_TIME := 0.12
## Floor marks: one slash decal per open-hit resolve point, at most this many
## live, each fading over this many seconds.
const FLOOR_MARK_CAP := 32
const FLOOR_MARK_FADE := 6.0
## Deflect chain: consecutive deflects (Mikiri counts) within this many seconds
## step the spark scale and the cue pitch up by CHAIN_STEP per step, capped at
## CHAIN_CAP steps. The counter resets once the gap passes.
const DEFLECT_CHAIN_WINDOW := 1.2
const DEFLECT_CHAIN_STEP := 0.15
const DEFLECT_CHAIN_CAP := 5

## Dummy combo patterns, one dict per swing: type ("slash" or "stab", moveset
## v1), windup seconds before the active frames, gap seconds before the next
## swing, heavy swings deal heavy damage.
const DUMMY_COMBOS: Array = [
	[
		{"type": "slash", "windup": 0.42, "gap": 0.25, "heavy": false},
		{"type": "slash", "windup": 0.36, "gap": 0.22, "heavy": false},
		{"type": "slash", "windup": 0.50, "gap": 0.0, "heavy": true},
	],
	[
		{"type": "slash", "windup": 0.45, "gap": 0.30, "heavy": false},
		{"type": "slash", "windup": 0.55, "gap": 0.0, "heavy": true},
	],
	# Moveset v1 (D10): combo C, the stab chain. Longest reach, fastest windup,
	# narrowest arc; its telegraph is the sword pointing at the player.
	[
		{"type": "stab", "windup": 0.30, "gap": 0.20, "heavy": false},
		{"type": "stab", "windup": 0.34, "gap": 0.24, "heavy": false},
		{"type": "slash", "windup": 0.50, "gap": 0.0, "heavy": true},
	],
]

const DUMMY_PATTERN_GAP := 0.8
const DUMMY_RECOVER_TIME := 1.1
const DUMMY_AGGRO_RANGE := 14.0
const DUMMY_STRIKE_ACTIVE := 0.12
const DUMMY_RESPAWN_TIME := 2.0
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
const SWEEP_WINDUP := 0.55
const SWEEP_ACTIVE := 0.16
const SWEEP_RADIUS := 1.1
const SWEEP_DAMAGE := 22.0

## Perilous lunge: a committed thrust along the facing locked at windup end.
## The hit test runs at dash end (within LUNGE_HIT_RANGE tiles and
## LUNGE_HIT_ARC_RAD of the lunge direction); guard does nothing, Mikiri does.
const LUNGE_WINDUP := 0.50
const LUNGE_DASH_DIST := 2.2
const LUNGE_DASH_TIME := 0.22
const LUNGE_HIT_RANGE := 0.9
const LUNGE_HIT_ARC_RAD := deg_to_rad(30.0)
const LUNGE_DAMAGE := 30.0

## Mikiri counter: a lunge thrust that lands inside the player's deflect window.
## No damage or posture to the player; the dummy pays MIKIRI_POSTURE, is shoved
## MIKIRI_SHOVE tiles and recovers for DUMMY_RECOVER_TIME + MIKIRI_EXTRA_RECOVER.
const MIKIRI_POSTURE := 40.0
const MIKIRI_SHOVE := 0.3
const MIKIRI_EXTRA_RECOVER := 0.4

## Perilous AI: one cooldown shared by sweep and lunge; the sweep roll only
## inside the ring, the lunge roll only inside its separation band (tiles).
const PERIL_COOLDOWN := 4.0
const SWEEP_PICK_RANGE := 1.0
const SWEEP_PICK_CHANCE := 0.30
const LUNGE_PICK_MIN := 2.4
const LUNGE_PICK_MAX := 3.4
const LUNGE_PICK_CHANCE := 0.35
