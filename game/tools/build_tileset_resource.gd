## Build the TileSet resource from atlas_tileset.png + tileset_map.json.
##
## How to run: this is the TileSet package's EditorScript, carried in
## the repo's tools convention (game/AGENTS.md): it extends SceneTree
## and is run from the repo root with
##   godot --headless --path game --script res://tools/build_tileset_resource.gd
## The build body is the package script's _run(), unchanged apart from
## the adaptations noted below.
## The JSON is the single source of truth: atlas coordinates, terrain
## sets, peering bits and probabilities all come from it, so regenerating
## the art never requires hand-editing the resource.
##
## Repo adaptations (D57): the three path constants point into
## assets/tiles/; the script extends SceneTree instead of EditorScript
## so it runs headless as a repo tool; and the terrain-set/-terrain
## indices are read back from the TileSet's counts, because this
## engine's add_terrain_set / add_terrain return void. The build body
## itself is the package script's, unchanged.
extends SceneTree

const ATLAS_PATH := "res://assets/tiles/atlas_tileset.png"
const JSON_PATH := "res://assets/tiles/tileset_map.json"
const OUT_PATH := "res://assets/tiles/arena_tileset.tres"

const NEIGHBOR := {
	"n": TileSet.CELL_NEIGHBOR_TOP_SIDE,
	"ne": TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER,
	"e": TileSet.CELL_NEIGHBOR_RIGHT_SIDE,
	"se": TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER,
	"s": TileSet.CELL_NEIGHBOR_BOTTOM_SIDE,
	"sw": TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER,
	"w": TileSet.CELL_NEIGHBOR_LEFT_SIDE,
	"nw": TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER,
}

func _init() -> void:
	_run()
	quit()


func _run() -> void:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(JSON_PATH))
	var texture: Texture2D = load(ATLAS_PATH)

	var ts := TileSet.new()
	ts.tile_size = Vector2i(48, 48)  # logical tile; atlas regions are 96 px (2 texels per unit)
	ts.tile_shape = TileSet.TILE_SHAPE_SQUARE

	# Terrain sets first: indices in the JSON are append-only and stable.
	var terrain_index: Array = []  # per set: {terrain name -> terrain id in set}
	for set_def in parsed["terrain_sets"]:
		ts.add_terrain_set()
		var set_id: int = ts.get_terrain_sets_count() - 1
		ts.set_terrain_set_mode(set_id, TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES)
		var lookup := {}
		for terrain_name in set_def["terrains"]:
			ts.add_terrain(set_id)
			var tid: int = ts.get_terrains_count(set_id) - 1
			ts.set_terrain_name(set_id, tid, terrain_name)
			lookup[terrain_name] = tid
		terrain_index.append(lookup)

	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(96, 96)
	ts.add_source(source)

	for tile in parsed["tiles"]:
		if tile["terrain_set"] == null:
			continue  # reserved cell: leave empty, coordinates stay reserved
		var coords := Vector2i(tile["atlas"][0], tile["atlas"][1])
		source.create_tile(coords)
		var data: TileData = source.get_tile_data(coords, 0)
		var set_id: int = tile["terrain_set"]
		data.terrain_set = set_id
		data.terrain = terrain_index[set_id][tile["terrain"]]
		data.probability = tile["probability"]
		for dir in tile["peering"]:
			var peer_terrain: int = terrain_index[set_id][tile["peering"][dir]]
			data.set_terrain_peering_bit(NEIGHBOR[dir], peer_terrain)

	var err := ResourceSaver.save(ts, OUT_PATH)
	print("TileSet saved to ", OUT_PATH, " (error ", err, ")")
