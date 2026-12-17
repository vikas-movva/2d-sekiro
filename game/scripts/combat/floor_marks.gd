class_name FloorMarks
extends Node2D
## Feel pass v2 (D12): slash decals on the arena floor, one at every open-hit
## contact point, so consequence stays perceivable on the arena after the
## knockback has carried the victim away. At most Cfg.FLOOR_MARK_CAP live marks
## (the oldest goes first), each fading over Cfg.FLOOR_MARK_FADE seconds.
##
## The arena floor owns the instance (like Sfx), so the marks draw beneath the
## combatants and persist through a pause: they are scenery, and being frozen
## with the tree is exactly right. Combatant.take_strike's open branch calls
## FloorMarks.spawn() with the contact point at the resolve (feel pass v5,
## D15: the victim's edge toward the attacker, not its center; the alpha
## dropped 0.55 -> 0.35 the same pass, when center-spawned bright marks that
## lived 6 s read as ghosting bars floating between the fighters).

const LENGTH_PX := 26.0  # a short slash: about half a tile
const WIDTH_PX := 3.0
const COLOR := Color(0.92, 0.9, 0.84, 0.35)
## Each mark tilts randomly this far around the cut axis (the line across the
## hit direction), so a floor full of them reads as scratches, not a pattern.
const SPREAD_RAD := deg_to_rad(25.0)

class Mark:
	var plane: Vector2
	var angle: float
	var age := 0.0

	func _init(at: Vector2, facing: float) -> void:
		plane = at
		angle = facing

## Oldest first; live marks only.
var marks: Array[Mark] = []

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("floor_marks")
	_rng.seed = 0xF100


## Feel pass v4 (D14): ticks in _physics_process, not _process - the 6 s fade
## is asserted by the fixed-fps suite (live_count after the fade), and a
## wall-clock delta let the expiry frame drift run to run.
func _physics_process(delta: float) -> void:
	if marks.is_empty():
		return
	for mark in marks:
		mark.age += delta
	while not marks.is_empty() and marks[0].age >= Cfg.FLOOR_MARK_FADE:
		marks.pop_front()
	queue_redraw()


func _draw() -> void:
	for mark in marks:
		var color := COLOR
		color.a = COLOR.a * (1.0 - mark.age / Cfg.FLOOR_MARK_FADE)
		var center := Iso.to_screen(mark.plane)
		var half := Iso.project_dir(mark.angle) * LENGTH_PX * 0.5
		draw_line(center - half, center + half, color, WIDTH_PX)


func live_count() -> int:
	return marks.size()


## Entry point for combat code: the cut runs ACROSS the hit direction (the
## blade sweeps through the victim), jittered by SPREAD_RAD.
static func spawn(tree: SceneTree, plane: Vector2, hit_direction: float) -> void:
	if tree == null:
		return
	var node := tree.get_first_node_in_group("floor_marks") as FloorMarks
	if node != null:
		node.add_mark(plane, hit_direction + PI * 0.5 + node._rng.randf_range(-SPREAD_RAD, SPREAD_RAD))


func add_mark(at: Vector2, angle: float) -> void:
	if marks.size() >= Cfg.FLOOR_MARK_CAP:
		marks.pop_front()  # the cap: the oldest mark goes first
	marks.append(Mark.new(at, angle))
	queue_redraw()
