class_name TalaLabOwner
extends Combatant
## D50: the tala-lab owner, a test-harness rig in the D38 kit-lab
## pattern and not an enemy archetype. It stands at its spawn,
## faces the player, and owns a TalaScheduler at an exported cycle
## length; it does nothing else - no body (the player can stand at
## its feet), no melee, no guard answer, no respawn. The beat is
## worn as a pip that steps along a row of cycle-length marks under
## its feet, so the count can be read in the harness. It exists
## only in the suite's fixtures; the shipped scene and every
## shipped enemy are untouched by the scheduler.

const FACE_TURN_RATE := 9.0  # the dummy's windup facing rate: a familiar turn

@export var spawn_plane := Vector2(8, 8)
@export var cycle_beats := 7

var tala: TalaScheduler
var body: Polygon2D
var facing_tick: Line2D
var beat_row: Line2D
var beat_pip: Polygon2D


func _ready() -> void:
	add_to_group("enemies")  # so the player's lock-on can track it, like the dummy
	body_radius = 0.0  # a lab post, not a body (see the header)
	max_hp = Cfg.DUMMY_MAX_HP
	hp = max_hp
	max_posture = Cfg.DUMMY_MAX_POSTURE
	posture = 0.0
	plane = spawn_plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	body = Polygon2D.new()
	body.name = "Body"
	body.color = Color(0.45, 0.38, 0.30)
	body.polygon = PackedVector2Array([Vector2(0, -14), Vector2(11, 0), Vector2(0, 14), Vector2(-11, 0)])
	add_child(body)
	facing_tick = Line2D.new()
	facing_tick.name = "FacingTick"
	facing_tick.width = 3.0
	facing_tick.default_color = Color(0.85, 0.75, 0.55)
	add_child(facing_tick)
	beat_row = Line2D.new()
	beat_row.name = "BeatRow"
	beat_row.width = 2.0
	beat_row.default_color = Color(0.55, 0.50, 0.42)
	var row_half := 3.5 * float(cycle_beats - 1)
	beat_row.points = PackedVector2Array([Vector2(-row_half, 22), Vector2(row_half, 22)])
	add_child(beat_row)
	beat_pip = Polygon2D.new()
	beat_pip.name = "BeatPip"
	beat_pip.color = Color(0.95, 0.85, 0.55)
	beat_pip.polygon = PackedVector2Array([Vector2(0, -4), Vector2(3.5, 0), Vector2(0, 4), Vector2(-3.5, 0)])
	add_child(beat_pip)
	tala = TalaScheduler.new()
	tala.name = "TalaScheduler"
	add_child(tala)
	tala.setup(self, cycle_beats)
	var player := _player()
	if player != null:
		facing_angle = angle_to(player)
	super._ready()


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return  # the beat freezes with every combat timer (the dummy's pattern)
	var target := _player()
	if target != null and not dead:
		facing_angle = lerp_angle(facing_angle, angle_to(target), clampf(FACE_TURN_RATE * delta, 0.0, 1.0))
	facing_tick.points = PackedVector2Array([Vector2.ZERO, Iso.project_dir(facing_angle) * 20.0])
	beat_pip.position = Vector2(7.0 * (float(tala.beat_in_cycle()) - float(cycle_beats - 1) * 0.5), 22.0)
	tala.tick(delta, target)
	super._physics_process(delta)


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


func _posture_decay_rate() -> float:
	return Cfg.DUMMY_POSTURE_DECAY


func _posture_pause_time() -> float:
	return Cfg.DUMMY_POSTURE_PAUSE
