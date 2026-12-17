extends Node2D
## Renders the 16 x 16 tile arena floor as top-down square tiles (D9: T x T
## px each, 768 x 768 px total; checkerboard of dark grays with lighter grid
## lines), ticks the global hitstop timer, resolves solid bodies after every
## physics frame's movement (D10) and owns the procedural combat SFX (feel pass
## v1) and the floor slash decals (feel pass v2): the level-logic home, so
## main.tscn stays pure composition).

const TILES := 16
const COLOR_A := Color(0.16, 0.16, 0.19)
const COLOR_B := Color(0.12, 0.12, 0.14)
const LINE_COLOR := Color(0.29, 0.29, 0.34)


func _ready() -> void:
	var sfx := Sfx.new()
	sfx.name = "Sfx"
	add_child(sfx)
	# Feel pass v2: the floor also owns the slash decals, beneath everything
	# that fights above it (Main y-sorts its children; Arena draws first).
	var marks := FloorMarks.new()
	marks.name = "FloorMarks"
	add_child(marks)


func _draw() -> void:
	for i in TILES:
		for j in TILES:
			var tile := Rect2(Iso.to_screen(Vector2(i, j)), Iso.to_screen(Vector2.ONE))
			draw_rect(tile, COLOR_A if (i + j) % 2 == 0 else COLOR_B)
			draw_rect(tile, LINE_COLOR, false, 1.0)

func _physics_process(delta: float) -> void:
	# Frame-rate decoupling (D22): the hitstop countdown ticks on the physics
	# clock, not in _process. It used to tick per rendered frame, so a freeze
	# lasted half as many physics ticks at 120 Hz as at 60 Hz and twice as
	# many at 30 Hz. The tick is DEFERRED, the BodyCollision slot: it lands at
	# the end of the physics step, after every combatant has read
	# Hitstop.active() for that tick, which reproduces the old render-clock
	# freeze lengths tick for tick (a countdown started mid-tick or between
	# ticks is first decremented at that tick's end, never before it is read).
	Hitstop.tick.call_deferred(delta)
	# Solid bodies (D10): resolved AFTER every node integrated this frame. The
	# engine flushes deferred calls at the end of SceneTree.physics_process, so
	# this lands same-frame behind both combatants even though the Arena is the
	# first child (_physics_process itself runs in tree order: Arena first).
	BodyCollision.resolve.call_deferred(get_tree())
