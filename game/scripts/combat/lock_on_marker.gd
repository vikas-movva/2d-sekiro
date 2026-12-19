class_name LockOnMarker
extends Node2D
## D54: the in-world lock-on indicator. A code-drawn kolam ring (two
## concentric arcs, four petal dots at the diagonals, in the player's
## gold) seated on the locked enemy, so the held target reads at a
## glance in a multi-enemy fight. No art assets: like the guard arc and
## the placeholder glyphs it is drawn in _draw from constants alone.
## The player owns the one marker and drives it from _update_visuals:
## bound to the locked enemy on every tick a lock is held, cleared on
## the first tick the lock is gone, so it is present exactly while a
## lock is held. top_level keeps it in world space under the player.

## Screen-space ring radius: the enemy body radius plus a margin, so
## the ring circles the body instead of crossing it.
const RING_RADIUS := (Cfg.ENEMY_BODY_RADIUS + 0.16) * Cfg.TILE_PX
const INNER_RADIUS := RING_RADIUS * 0.76
const RING_COLOR := Color(1.0, 0.85, 0.2, 0.95)
const INNER_COLOR := Color(1.0, 0.85, 0.2, 0.5)
const DOT_COLOR := Color(1.0, 0.85, 0.2, 0.85)
const DOT_RADIUS := 3.0
const ARC_POINTS := 48

var target: Combatant = null


func _ready() -> void:
	visible = false
	z_as_relative = false
	z_index = 50  # above bodies and ground telegraphs, below nothing that matters


## Seat the ring on the enemy and show it. Called every visual tick
## while the lock holds, so the ring tracks a moving enemy.
func bind(enemy: Combatant) -> void:
	target = enemy
	global_position = enemy.global_position
	visible = true


## Hide the ring and forget the enemy. Called on the first visual tick
## after the lock ends, however it ended.
func clear() -> void:
	target = null
	visible = false


func _draw() -> void:
	draw_arc(Vector2.ZERO, RING_RADIUS, 0.0, TAU, ARC_POINTS, RING_COLOR, 2.5, true)
	draw_arc(Vector2.ZERO, INNER_RADIUS, 0.0, TAU, ARC_POINTS, INNER_COLOR, 1.5, true)
	for k in 4:
		var a := deg_to_rad(45.0 + 90.0 * float(k))
		draw_circle(Vector2(cos(a), sin(a)) * RING_RADIUS, DOT_RADIUS, DOT_COLOR)
