class_name KitLabOwner
extends Combatant
## D38: the kit-lab owner, a test-harness rig and not an enemy
## archetype. It stands at its spawn, faces the player, and owns the
## three foundation moves through a KitCaster; it does nothing else -
## no body (the player can stand at its feet, inside the Kolam Ring's
## safe disc), no melee, no guard answer, no respawn. It exists only in
## the suite's fixtures; the shipped scene and the training dummy are
## untouched by the kit.

const FACE_TURN_RATE := 9.0  # the dummy's windup facing rate: a familiar turn

@export var spawn_plane := Vector2(8, 8)
@export var kit_ids: Array[String] = ["ember_bloom", "kolam_ring", "firebrand_arc"]

var kit: KitCaster
var body: Polygon2D
var facing_tick: Line2D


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
	kit = KitCaster.new()
	kit.name = "KitCaster"
	add_child(kit)
	kit.setup(self, kit_ids)
	var player := _player()
	if player != null:
		facing_angle = angle_to(player)
	super._ready()


func _physics_process(delta: float) -> void:
	if Hitstop.active():
		return  # kit timers freeze with every combat timer (the dummy's pattern)
	var target := _player()
	if target != null and not dead:
		facing_angle = lerp_angle(facing_angle, angle_to(target), clampf(FACE_TURN_RATE * delta, 0.0, 1.0))
	facing_tick.points = PackedVector2Array([Vector2.ZERO, Iso.project_dir(facing_angle) * 20.0])
	kit.tick(delta, target)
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
