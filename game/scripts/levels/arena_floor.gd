extends Node2D
## The arena floor and the level-logic home (so main.tscn stays pure
## composition): ticks the global hitstop timer, resolves solid bodies
## after every physics frame's movement (D10) and owns the procedural
## combat SFX (feel pass v1).
##
## D57: the floor is no longer code-drawn. Two TileMapLayers (surfaces
## below, water above, plus a detail layer where a layout calls for
## plain tiles) are painted at ready from the space's terrain grid
## (FloorLayouts) over the arena TileSet (assets/tiles/), each cell's
## tile solved from the grid by the TileSet package's rules: binary
## peering per terrain set, corners canonicalised the way Match Corners
## and Sides does, fill variants scattered by a fixed hash of the cell
## (the demo solver's rule, so the painting is deterministic). The
## TileSet carries no collision, physics or navigation data: arena
## bounds stay Cfg's, as they were when the floor was drawn.

const TILES := 16
const TILESET_PATH := "res://assets/tiles/arena_tileset.tres"
const SOURCE_ID := 0

# Atlas coordinates of the named fills (tileset_map.json is append-only,
# so the coordinates are permanent): the stepping stones' plain stone,
# the tank court's wet stone, the ford bank's gravel, the ford's
# shallows.
const STONE_FILL := Vector2i(10, 0)
const STONE_FILL_WET := Vector2i(13, 0)
const BANK_FILL_GRAVEL := Vector2i(0, 1)
const WATER_FILL_SHALLOW := Vector2i(4, 1)

# Peering order, matching tileset_map.json: n, ne, e, se, s, sw, w, nw.
const DIR_OFFSETS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
		Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1)]
const DIR_NEIGHBORS: Array[int] = [TileSet.CELL_NEIGHBOR_TOP_SIDE, TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER,
		TileSet.CELL_NEIGHBOR_RIGHT_SIDE, TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER,
		TileSet.CELL_NEIGHBOR_BOTTOM_SIDE, TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER,
		TileSet.CELL_NEIGHBOR_LEFT_SIDE, TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER]
# The corners, as indices into the arrays above: ne, se, sw, nw. Each
# corner's adjacent sides are the two side indices beside it (ne: n and
# e, se: e and s, sw: s and w, nw: w and n).
const CORNERS := [1, 3, 5, 7]

# Grid character -> terrain id, per layer (FloorLayouts carries the key).
const SURF_TERRAIN := {".": 0, "p": 1, "g": 2, "s": 3, "w": 3}
const WATER_TERRAIN := {".": -1, "b": 0, "B": 0, "w": 1, "h": 1, "S": 1}

static var _fills: Dictionary = {}  # "set:terrain" -> [{coords, probability}], base fill first
static var _blobs: Dictionary = {}  # "set:terrain:peering signature" -> atlas coords
static var _solver_ready := false


func _ready() -> void:
	_build_floor()
	var sfx := Sfx.new()
	sfx.name = "Sfx"
	add_child(sfx)
	# D32 (GAP-3): per-tick invariant sweeps in debug runs of the real
	# game. Deferred because current_scene is only settled once the
	# scene has finished entering the tree. The headless suite runs
	# with no current_scene and never gets a monitor implicitly; its
	# D32 block attaches its own to the soak scenes.
	if OS.is_debug_build():
		_add_invariant_monitor.call_deferred()


func _add_invariant_monitor() -> void:
	if get_tree().current_scene != null:
		add_child(InvariantMonitor.new())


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


# -- the floor painting (D57) -------------------------------------------------

func _build_floor() -> void:
	var space_id := "yard"
	var ladder := get_parent().get_node_or_null("Ladder") as LadderSpace
	if ladder != null:
		space_id = ladder.space_id
	var layout := FloorLayouts.layout_for(space_id)
	var tileset := load(TILESET_PATH) as TileSet
	_ensure_solver(tileset)
	var surfaces := _make_layer("FloorSurfaces", tileset)
	_paint(surfaces, layout["surfaces"], 0, 0, SURF_TERRAIN)
	var water := _make_layer("FloorWater", tileset)
	var stones := _paint(water, layout["water"], 1, 0, WATER_TERRAIN)
	if not stones.is_empty():
		var detail := _make_layer("FloorDetail", tileset)
		for i in stones.size():
			var cell: Vector2i = stones[i]
			detail.set_cell(cell, SOURCE_ID, STONE_FILL)


func _make_layer(layer_name: String, tileset: TileSet) -> TileMapLayer:
	var layer := TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = tileset
	# The package's import term: the atlas reads through a Linear filter.
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(layer)
	return layer


## Paints one layer from its grid and returns the stepping-stone cells
## (water for peering, no tile of their own: the caller stamps them as
## plain stone on the detail layer, per the package recipe).
func _paint(layer: TileMapLayer, grid: Array, set_id: int, base: int, char_terrain: Dictionary) -> Array:
	var stones: Array = []
	for y in TILES:
		var row: String = grid[y]
		for x in TILES:
			var ch := row[x]
			var terrain: int = char_terrain[ch]
			if terrain < 0:
				continue
			var cell := Vector2i(x, y)
			if set_id == 1 and ch == "S":
				stones.append(cell)
				continue
			layer.set_cell(cell, SOURCE_ID, _solve(grid, char_terrain, set_id, base, cell, terrain, ch))
	return stones


static func _solve(grid: Array, char_terrain: Dictionary, set_id: int, base: int,
		cell: Vector2i, terrain: int, ch: String) -> Vector2i:
	var sig: Array[int] = []
	for d in 8:
		var n := cell + DIR_OFFSETS[d]
		var nt := base
		if n.x >= 0 and n.x < TILES and n.y >= 0 and n.y < TILES:
			nt = char_terrain[grid[n.y][n.x]]
			if nt < 0:
				nt = base
		sig.append(terrain if nt == terrain else base)
	for ci in CORNERS.size():
		var corner: int = CORNERS[ci]
		var side_a: int = (corner + 7) % 8
		var side_b: int = (corner + 1) % 8
		if sig[corner] == terrain and not (sig[side_a] == terrain and sig[side_b] == terrain):
			sig[corner] = base
	var is_fill := true
	for peer in sig:
		if peer != terrain:
			is_fill = false
	if is_fill:
		if ch == "w" and set_id == 0:
			return STONE_FILL_WET  # the tank court's interior
		if ch == "h":
			return WATER_FILL_SHALLOW  # the ford shallows
		if ch == "B":
			return _pick_gravel_bank(cell)
		return _pick_fill(set_id, terrain, cell)
	var key := _blob_key(set_id, terrain, sig)
	if _blobs.has(key):
		return _blobs[key]
	push_warning("ArenaFloor: no blob tile for ", key, "; painting the fill")
	return _pick_fill(set_id, terrain, cell)


static func _pick_fill(set_id: int, terrain: int, cell: Vector2i) -> Vector2i:
	var fills: Array = _fills["%d:%d" % [set_id, terrain]]
	if fills.size() == 1:
		return fills[0]["coords"]
	# The demo solver's scatter: the base fill most of the time, the
	# variants by the same fixed hash, so every run paints the same floor.
	var h := absi(("%d:%d:%d:%d" % [set_id, terrain, cell.x, cell.y]).hash())
	if h % 5 < 3:
		return fills[0]["coords"]
	return fills[1 + (h / 5) % (fills.size() - 1)]["coords"]


static func _pick_gravel_bank(cell: Vector2i) -> Vector2i:
	# The ford recipe: the bank's gravel alternative weighted up.
	var fills: Array = _fills["1:0"]
	var h := absi(("ford-bank:%d:%d" % [cell.x, cell.y]).hash())
	if h % 10 < 5:
		return BANK_FILL_GRAVEL
	if h % 10 < 8:
		return fills[0]["coords"]
	return fills[1]["coords"]


static func _blob_key(set_id: int, terrain: int, sig: Array) -> String:
	var parts: Array[String] = []
	for peer in sig:
		parts.append(str(peer))
	return "%d:%d:%s" % [set_id, terrain, ",".join(parts)]


static func _ensure_solver(tileset: TileSet) -> void:
	if _solver_ready:
		return
	_solver_ready = true
	var source := tileset.get_source(SOURCE_ID) as TileSetAtlasSource
	for i in source.get_tiles_count():
		var coords := source.get_tile_id(i)
		var data := source.get_tile_data(coords, 0)
		if data.terrain_set < 0 or data.terrain < 0:
			continue
		var sig: Array[int] = []
		for d in DIR_NEIGHBORS.size():
			var n: int = DIR_NEIGHBORS[d]
			sig.append(data.get_terrain_peering_bit(n))
		var is_fill := true
		for peer in sig:
			if peer != data.terrain:
				is_fill = false
		if is_fill:
			var key := "%d:%d" % [data.terrain_set, data.terrain]
			if not _fills.has(key):
				_fills[key] = []
			_fills[key].append({"coords": coords, "probability": data.probability})
		else:
			_blobs[_blob_key(data.terrain_set, data.terrain, sig)] = coords
	for key in _fills:
		_fills[key].sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if not is_equal_approx(a["probability"], b["probability"]):
				return a["probability"] > b["probability"]
			var ca: Vector2i = a["coords"]
			var cb: Vector2i = b["coords"]
			return ca.x < cb.x or (ca.x == cb.x and ca.y < cb.y))
