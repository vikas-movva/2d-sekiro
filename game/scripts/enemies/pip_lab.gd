class_name PipLabOwner
extends MultiPipEnemy
## D46: the pip-lab owner, a test-harness rig in the D38 kit-lab
## pattern and not an enemy archetype. It stands at its spawn, faces
## the player, and carries a configurable pip count so the suite can
## drive the multi-pip framework end to end: breaks, deathblow
## windows, pip consumptions, transitions, the HP floor. It has no
## body (the player can stand at its feet), no melee, no guard
## answer and no respawn. Its one piece of presentation is the
## placeholder kolam disc under its feet, which consumes the
## framework's kolam hook (pattern state and ink level) until the
## TileMap layer the encounter design specifies exists, and a body
## tint per phase, which wears the phase signature state so it can
## be read in the harness. It exists only in the suite's fixtures;
## the shipped scene and the training dummy are untouched.

const FACE_TURN_RATE := 9.0  # the dummy's windup facing rate: a familiar turn
## The signature worn as a tint, one per phase (the base phase first):
## the signature is persistent state, and the rig makes it visible.
const PHASE_TINTS: Array[Color] = [
	Color(0.45, 0.38, 0.30), Color(0.56, 0.33, 0.26),
	Color(0.63, 0.24, 0.30), Color(0.70, 0.18, 0.34),
]

@export var spawn_plane := Vector2(8, 8)
@export var pips := 2

var body: Polygon2D
var facing_tick: Line2D
var kolam: KolamDisc


## The placeholder kolam: concentric rings on the floor at the rig's
## feet, one ring per pattern state plus the base ring, drawn at the
## framework's ink level. A stand-in for the TileMap layer's data
## swap, in the harness only.
class KolamDisc extends Node2D:
	var owner_enemy: MultiPipEnemy

	func _physics_process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if owner_enemy == null:
			return
		var ink := Color(0.92, 0.85, 0.62, owner_enemy.kolam_ink_alpha())
		for ring in owner_enemy.kolam_pattern_state + 1:
			draw_arc(Vector2.ZERO, 14.0 + 10.0 * float(ring), 0.0, TAU, 48, ink, 2.0)


func _ready() -> void:
	add_to_group("enemies")  # so the player's lock-on can track it, like the dummy
	body_radius = 0.0  # a lab post, not a body (see the header)
	max_hp = Cfg.DUMMY_MAX_HP
	hp = max_hp
	max_posture = Cfg.DUMMY_MAX_POSTURE
	posture = 0.0
	pip_count = pips
	plane = spawn_plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	kolam = KolamDisc.new()
	kolam.name = "KolamDisc"
	kolam.owner_enemy = self
	add_child(kolam)  # first, so the body draws over the disc
	body = Polygon2D.new()
	body.name = "Body"
	body.color = PHASE_TINTS[0]
	body.polygon = PackedVector2Array([Vector2(0, -14), Vector2(11, 0), Vector2(0, 14), Vector2(-11, 0)])
	add_child(body)
	facing_tick = Line2D.new()
	facing_tick.name = "FacingTick"
	facing_tick.width = 3.0
	facing_tick.default_color = Color(0.85, 0.75, 0.55)
	add_child(facing_tick)
	var player := _player()
	if player != null:
		facing_angle = angle_to(player)
	super._ready()


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return  # the framework's clock freezes with every combat timer
	var target := _player()
	if target != null and not dead:
		facing_angle = lerp_angle(facing_angle, angle_to(target), clampf(FACE_TURN_RATE * delta, 0.0, 1.0))
		facing_tick.points = PackedVector2Array([Vector2.ZERO, Iso.project_dir(facing_angle) * 20.0])
	super._physics_process(delta)


## The signature as the rig wears it: the incoming phase's tint,
## applied at the rise's start and held for the whole phase.
func _apply_phase_signature(phase: int) -> void:
	super._apply_phase_signature(phase)
	body.color = PHASE_TINTS[clampi(phase - 1, 0, PHASE_TINTS.size() - 1)]


func _posture_decay_rate() -> float:
	return Cfg.DUMMY_POSTURE_DECAY


func _posture_pause_time() -> float:
	return Cfg.DUMMY_POSTURE_PAUSE
