class_name DeflectSpark
extends Node2D
## Contact spark for a deflect (feel pass v1): a small white ring that expands
## plus radial ticks, spawned at the screen-space midpoint between the two
## combatants and freed after LIFE seconds. One node per deflect (rare), no
## per-frame allocation in _draw.

const LIFE := 0.2
const RING_INNER := 7.0
const RING_OUTER := 20.0
const RING_SEGMENTS := 24
const TICKS := 6
const TICK_GAP := 2.0
const TICK_LEN := 8.0

var age := 0.0


func _process(delta: float) -> void:
	age += delta
	if age >= LIFE:
		queue_free()
		return
	modulate.a = 1.0 - age / LIFE
	queue_redraw()


func _draw() -> void:
	var t := clampf(age / LIFE, 0.0, 1.0)
	var radius := lerpf(RING_INNER, RING_OUTER, t)
	var color := Color.WHITE
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, RING_SEGMENTS, color, 2.0, true)
	var tick_len := TICK_LEN * (1.0 - t * 0.5)
	for k in TICKS:
		var dir := Vector2.from_angle(TAU * float(k) / float(TICKS) + PI / float(TICKS))
		draw_line(dir * (radius + TICK_GAP), dir * (radius + TICK_GAP + tick_len), color, 2.0)
