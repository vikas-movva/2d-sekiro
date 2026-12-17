class_name SpriteFx
extends Sprite2D
## D26: the Art department's VFX pass 1 sheets, driven the way the QA VFX
## timing investigation (2026-12-17) requires. The frame is a function of a
## physics-ticked age: age accumulates in _physics_process and the frame is
## looked up in the .ase duration table below. Never a free-running
## AnimatedSprite2D - that advances on the render clock and ignores this
## game's hitstop, which is a flag, not an engine state.
##
## Hitstop: the age does NOT advance while Hitstop.active(). This is the
## guard the code-drawn DeflectSpark lacked (it burned 18 percent of its
## life inside a deflect freeze, 24 percent inside a Mikiri freeze, while
## everything it annotated held still); the suite's D16 block pins it.
##
## Placement: positions are written only here (the tracking re-seat) or at
## the spawn site, always in physics code, spawn order add_child then set
## position in the same tick. physics_interpolation_mode stays INHERIT, so
## a tracked effect is glued to the rendered combatants by the linearity
## of interpolation, exactly as the old spark was.
##
## The table is contractual: cell size, anchor (the pixel the spawn point
## aligns to) and per-frame durations in seconds, all from the VFX pass 1
## notes (files/art-vfx-pass-1/notes.md in the goal workspace). Art is
## shown at authored scale with nearest-neighbour sampling, unretimed.

const SHEETS := {
	"deflect": {
		"path": "res://assets/sprites/vfx/deflect-sheet.png",
		"cell": 64, "anchor": Vector2(32, 32),
		"durations": [0.04, 0.05, 0.06, 0.07, 0.08, 0.09, 0.11],  # 0.50 s
	},
	"block": {
		"path": "res://assets/sprites/vfx/block-sheet.png",
		"cell": 48, "anchor": Vector2(24, 24),
		"durations": [0.04, 0.05, 0.06, 0.07, 0.08],  # 0.30 s
	},
	"hit": {
		"path": "res://assets/sprites/vfx/hit-sheet.png",
		"cell": 48, "anchor": Vector2(24, 24),
		"durations": [0.04, 0.05, 0.07, 0.09],  # 0.25 s
	},
	"posture_break": {
		"path": "res://assets/sprites/vfx/posture_break-sheet.png",
		"cell": 96, "anchor": Vector2(48, 48),
		"durations": [0.05, 0.05, 0.06, 0.07, 0.08, 0.09, 0.10, 0.10],  # 0.60 s
	},
	"deathblow": {
		"path": "res://assets/sprites/vfx/deathblow-sheet.png",
		"cell": 128, "anchor": Vector2(64, 64),
		"durations": [0.05, 0.05, 0.06, 0.07, 0.08, 0.09, 0.10, 0.10, 0.10, 0.10],  # 0.80 s
	},
	"mikiri": {
		"path": "res://assets/sprites/vfx/mikiri-sheet.png",
		"cell": 64, "anchor": Vector2(32, 46),  # the ground pin point
		"durations": [0.05, 0.06, 0.07, 0.08, 0.09, 0.10],  # 0.45 s
	},
	"perilous": {
		"path": "res://assets/sprites/vfx/perilous-sheet.png",
		"cell": 48, "anchor": Vector2(24, 42),  # bottom centre: sits above the head
		"durations": [0.09, 0.09, 0.09, 0.09, 0.12, 0.22],  # 0.70 s, last frame is a hold
	},
}

var effect := ""
var durations: PackedFloat32Array = PackedFloat32Array()
var total := 0.0
var age := 0.0
## The perilous indicator is state-driven, not a one-shot: with hold_last
## set it parks on its final frame instead of freeing (the owner drives
## visibility; restart() replays the draw-in on a fresh windup).
var hold_last := false
## The combatants this effect rides (the DeflectSpark pattern): with both
## set it re-seats at their live midpoint every tick, with only track_a it
## rides that one combatant. Either may be freed mid-life; the tick
## validity-checks both and stops tracking what is gone.
var track_a: Combatant = null
var track_b: Combatant = null


static func make(id: String) -> SpriteFx:
	var fx := SpriteFx.new()
	fx.effect = id
	var spec: Dictionary = SHEETS[id]
	fx.texture = load(spec["path"])
	fx.hframes = (spec["durations"] as Array).size()
	fx.centered = true
	# Sprite2D draws the frame centred on the node origin plus offset; put
	# the sheet's anchor pixel exactly on the origin.
	fx.offset = Vector2(spec["cell"], spec["cell"]) * 0.5 - (spec["anchor"] as Vector2)
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for d in spec["durations"]:
		fx.durations.append(float(d))
		fx.total += float(d)
	fx.frame = 0
	return fx


## Replays the timeline from frame 0 (the perilous indicator's draw-in on
## a new windup entry).
func restart() -> void:
	age = 0.0
	frame = 0


func _physics_process(delta: float) -> void:
	if not visible:
		return
	if track_a != null and is_instance_valid(track_a):
		var seat := track_a.global_position
		if track_b != null and is_instance_valid(track_b):
			seat = (seat + track_b.global_position) * 0.5
		global_position = seat
	if Hitstop.active():
		return  # the freeze holds the effect with everything it annotates
	age += delta
	if age >= total:
		if hold_last:
			age = total
			frame = durations.size() - 1
			return
		queue_free()
		return
	frame = _frame_at(age)


func _frame_at(t: float) -> int:
	var acc := 0.0
	for i in durations.size():
		acc += durations[i]
		if t < acc:
			return i
	return durations.size() - 1
