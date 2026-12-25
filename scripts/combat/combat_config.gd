class_name CombatConfig
extends RefCounted

## Single source of truth for every combat tuning number in the prototype.
##
## All frame counts assume 60 physics ticks per second (project.godot pins
## physics/common/physics_ticks_per_second=60), matching the frame-data
## language of the design: startup / active / recovery.
## Tune the game by editing constants here, never by hunting through code.

# ---------------------------------------------------------------------------
# Player attack frame data (light attack; the 3-hit combo shares these values
# until per-swing overrides are needed).
# ---------------------------------------------------------------------------
const ATTACK_STARTUP_FRAMES: int = 6
const ATTACK_ACTIVE_FRAMES: int = 4
const ATTACK_RECOVERY_FRAMES: int = 12
const ATTACK_COMBO_HITS: int = 3
const ATTACK_DAMAGE: int = 8 ## Health damage per landed light hit.

# ---------------------------------------------------------------------------
# Guard and deflect.
# ---------------------------------------------------------------------------
## Pressing guard this many frames before an enemy hit lands turns the block
## into a deflect. 12 frames = 0.2 s at 60 fps.
const DEFLECT_WINDOW_FRAMES: int = 12
## Deflects cost the defender nothing and deal this much posture damage back
## to the attacker. Deflecting is the core skill, so this is deliberately the
## largest posture number in the game.
const DEFLECT_POSTURE_DAMAGE_TO_ATTACKER: float = 30.0
## Blocking a hit deals ZERO health damage (no chip damage, by design) ...
const BLOCKED_HEALTH_DAMAGE: int = 0
## ... but costs the blocker this much posture.
const BLOCK_POSTURE_COST: float = 18.0

# ---------------------------------------------------------------------------
# Dash.
# ---------------------------------------------------------------------------
const DASH_DURATION_FRAMES: int = 22
const DASH_IFRAME_FRAMES: int = 10 ## Invulnerable for the first 10 of 22.
const DASH_COOLDOWN_FRAMES: int = 20

# ---------------------------------------------------------------------------
# Posture.
# ---------------------------------------------------------------------------
const POSTURE_MAX: float = 100.0
## Posture damage taken when a clean (unguarded) hit lands.
const HIT_POSTURE_COST: float = 25.0
## Seconds with no incoming pressure before posture starts recovering.
const POSTURE_RECOVERY_DELAY: float = 2.25
## Posture recovered per second. The live rate scales with the owner's health
## fraction between these two rates: posture recovers faster at high health,
## slower when hurt (Sekiro's rule).
const POSTURE_RECOVERY_RATE_AT_FULL_HEALTH: float = 5.0
const POSTURE_RECOVERY_RATE_AT_LOW_HEALTH: float = 1.5

# ---------------------------------------------------------------------------
# Health (posture is the primary kill path; health is the slow path).
# ---------------------------------------------------------------------------
const PLAYER_MAX_HEALTH: int = 100
const ENEMY_MAX_HEALTH: int = 100
const DUMMY_MAX_HEALTH: int = 100

# ---------------------------------------------------------------------------
# Enemy attack timing.
# ---------------------------------------------------------------------------
const ENEMY_ATTACK_DAMAGE: int = 10
const ENEMY_COMBO_STARTUP_FRAMES: int = 18
const ENEMY_HEAVY_STARTUP_FRAMES: int = 28
const ENEMY_PERILOUS_STARTUP_FRAMES: int = 30

# ---------------------------------------------------------------------------
# Hitstop (game freeze frames on impact) and the mortal wound.
# ---------------------------------------------------------------------------
const HITSTOP_HIT_FRAMES: int = 2
const HITSTOP_DEFLECT_FRAMES: int = 3
const HITSTOP_MORTAL_WOUND_FRAMES: int = 10
## Attacking a posture-broken enemy performs the mortal wound: a lunging
## finisher that kills outright, so its damage is effectively unbounded.
const MORTAL_WOUND_DAMAGE: int = 9999

const SPEED = 5.8
const TURN_RATE = 18.0
const BODY_RADIUS = 0.42
const PLAYER_START = Vector3(-2,0,1)
const FPS = 60.0
const DUMMY_START = Vector3(-3.5,0,0.25)
const DASH_DISTANCE = 2.55
const ATTACK_RANGE = 2.45
const ATTACK_HALF_ANGLE = 69.0
const COMBO_GRACE = 16
const INPUT_BUFFER = 9
const GUARD_SPEED = 0.42
const BREAK_FRAMES = 150
const PLAYER_BREAK_FRAMES = 60
const MORTAL_RANGE = 3.65
const MORTAL_STARTUP = 9
const MORTAL_RECOVERY = 12
const MORTAL_SHAKE = 0.12
const HURT_FRAMES = 13
const PARRY_ANIM_FRAMES = 8

const ENEMY_START = Vector3(4,0,-1)
const WAKE_DISTANCE = 4.5
const ENEMY_SPEED = 3.35
const STRIKE_DISTANCE = 1.88
const BACKSTEP_DISTANCE = 1.22
const ENEMY_RANGE = 2.64
const ENEMY_HALF_ANGLE = 65.0
const THRUST_LENGTH = 3.48
const THRUST_RADIUS = 0.55
const ENEMY_SINGLE_STARTUP_FRAMES = 22
const ENEMY_STAGGER = 18
const STAGGER_LIMIT = 2
const STAGGER_DECELERATION = 0.28
const STAGGER_PUSH = 0.10
const ENEMY_THRUST_DISTANCE = 2.35
const ENEMY_HESITATION = 14
const ENEMY_PRESSURE_WINDOW = 45
const ENEMY_THRUST_COOLDOWN = 2
const ENEMY_ACTIVE = 5
const ENEMY_RECOVERY = {"combo":6,"return_cut":46,"single":38,"heavy":56,"thrust":60}
const FLASH_LEAD = 7
const ENEMY_GUARD_COST = 4.0
const ENEMY_HIT_COST = 10.0
const HEAVY_DAMAGE = 23
const THRUST_DAMAGE = 28

const CYCLE_FLICK = 0.65
const CYCLE_RELEASE = 0.3

# Pose crossfades in physics ticks. The action clock starts immediately.
const BLEND_FRAMES = {
	"idle": 9, "walk": 7, "run": 6, "guard": 5,
	"block": 4, "deflect": 3, "hurt": 4, "dash": 4,
	"combo": 6, "return_cut": 6, "heavy": 6, "thrust": 6,
	"broken": 7, "death": 8, "mortal": 4
}
const STRIKE_BLEND_FRAMES = 3
# Hand orientation differences for blending back into a cut after a pause.
const CUT_EXTEND_ANGLE = 35.0
const CUT_LINEAR_START = 65.0
const CUT_LINEAR_END = 155.0

# Translucent brush trail lifetime in combat ticks and maximum alpha.
const TRAIL_FRAMES = 8
const TRAIL_OPACITY = 0.82
