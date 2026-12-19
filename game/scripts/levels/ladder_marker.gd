class_name LadderMarker
extends Node2D
## D52: one ladder feature as scene data: an exit, a rest point, or the
## ford's far bank. A child of its space's LadderSpace node, which reads the
## exports; the marker itself only seats its node on its tile and draws a
## plain placeholder glyph (the art pass owns real dressing). An exit's
## terms: target_scene and arrive_tile (where the player appears there),
## fade (cover the swap; set at rung boundaries), gate (a boss id whose
## recorded defeat the exit waits on; "" = always open).

@export var kind := "exit"  # "exit" | "rest" | "farbank"
@export var tile := Vector2.ZERO
@export var rest_id := ""
@export var target_scene := ""
@export var arrive_tile := Vector2(2, 8)
@export var fade := false
@export var gate := ""

const REST_COLOR := Color(0.95, 0.8, 0.35)
const EXIT_COLOR := Color(0.75, 0.78, 0.85)
const FARBANK_COLOR := Color(0.55, 0.85, 0.7)


func _ready() -> void:
	position = Iso.to_screen(tile)
	queue_redraw()


func _draw() -> void:
	match kind:
		"rest":
			draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 32, REST_COLOR, 2.0)
			draw_circle(Vector2.ZERO, 3.0, REST_COLOR)
		"farbank":
			draw_colored_polygon(PackedVector2Array(
				[Vector2(0, -14), Vector2(12, 10), Vector2(-12, 10)]), FARBANK_COLOR)
		_:
			# a gate glyph: two posts and a lintel
			draw_line(Vector2(-10, 12), Vector2(-10, -10), EXIT_COLOR, 3.0)
			draw_line(Vector2(10, 12), Vector2(10, -10), EXIT_COLOR, 3.0)
			draw_line(Vector2(-13, -10), Vector2(13, -10), EXIT_COLOR, 3.0)
