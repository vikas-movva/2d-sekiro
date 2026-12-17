class_name DeflectSpark
extends Node2D
## Contact spark for a deflect (feel pass v1): a small white ring that expands
## plus radial ticks, spawned at the screen-space midpoint between the two
## combatants and freed after LIFE seconds. One node per deflect (rare), no
## per-frame allocation in _draw. Feel pass v3 (D13): `tint` lets a blocked
## strike reuse it as the smaller, warm-white contact spark.
## Feel pass v6 (D16): the aging ticks in _physics_process, not _process -
## the last presentation holdout on the wall clock joins the D14 pattern
## (bars, shake, HUD ticks), so under --fixed-fps the LIFE is a frame count
## and the fade the suite reads is the fade the logic runs on.
## Feel pass v10 (D20): the spark TRACKS. Spawn sites hand it the two
## combatants (track_a / track_b) and every physics tick it re-seats itself
## on their live screen-space midpoint, so the deflect shove and the
## defender's knockback carry it with the contact instead of stranding it
## at the frozen spawn point. With only track_a set it rides that one
## combatant (the Mikiri stomp ring at the player's feet). LIFE 0.2 -> 0.5:
## the longer life Vikas asked for is only honest once the spark moves.

const LIFE := 0.5
## The ring and ticks draw in this color; WHITE is the deflect default.
var tint := Color.WHITE
const RING_INNER := 7.0
const RING_OUTER := 20.0
const RING_SEGMENTS := 24
const TICKS := 6
const TICK_GAP := 2.0
const TICK_LEN := 8.0

var age := 0.0
## Feel pass v10 (D20): the combatants this spark rides (see the header).
## Either may be freed mid-life (a deathblow corpse, a respawn); the tick
## below validity-checks both and simply stops tracking what is gone.
var track_a: Combatant = null
var track_b: Combatant = null


func _physics_process(delta: float) -> void:
	if track_a != null and is_instance_valid(track_a):
		var seat := track_a.global_position
		if track_b != null and is_instance_valid(track_b):
			seat = (seat + track_b.global_position) * 0.5
		global_position = seat
	age += delta
	if age >= LIFE:
		queue_free()
		return
	modulate.a = 1.0 - age / LIFE
	queue_redraw()


func _draw() -> void:
	var t := clampf(age / LIFE, 0.0, 1.0)
	var radius := lerpf(RING_INNER, RING_OUTER, t)
	var color := tint
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, RING_SEGMENTS, color, 2.0, true)
	var tick_len := TICK_LEN * (1.0 - t * 0.5)
	for k in TICKS:
		var dir := Vector2.from_angle(TAU * float(k) / float(TICKS) + PI / float(TICKS))
		draw_line(dir * (radius + TICK_GAP), dir * (radius + TICK_GAP + tick_len), color, 2.0)
