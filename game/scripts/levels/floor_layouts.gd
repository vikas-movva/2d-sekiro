class_name FloorLayouts
## D57: the six ladder spaces' floor layouts, as terrain grids over the
## arena TileSet (assets/tiles/arena_tileset.tres). One string per row,
## north row first, one character per cell of the 16 x 16 arena; the
## ArenaFloor painter solves each cell's tile from the grid with the demo
## solver's rules (binary peering per terrain set, corners canonicalised
## the way Match Corners and Sides does), so a grid here is the whole
## layout: no tile is ever placed by hand.
##
## Surfaces layer (terrain set 0, base dirt): "." dirt, "p" worn_path,
## "g" grass, "s" stone, "w" stone wearing the wet fill (the tank court's
## interior). Water layer (terrain set 1, base bank): "." no tile,
## "b" bank, "B" bank with the gravel fill weighted up (the ford aprons
## at the crossing), "w" water, "h" water wearing the shallow fill (the
## ford shallows), "S" a stepping stone: water for peering, with a plain
## stone fill stamped over it on the detail layer (the package recipe:
## the stones are plain tiles, not a terrain).
##
## The recipes are the TileSet package notes' per-space recipes, held to
## the set's binary-transition rule: two overlay terrains never share an
## edge, and grass is held at least one dirt cell clear of the path. The
## kolam and the large dressing are not tiles and are not here; they stay
## placed pieces, as the art direction specifies.

const SIZE := 16

static func layout_for(space_id: String) -> Dictionary:
	match space_id:
		"road_a":
			return {"surfaces": _ROAD_A, "water": _NO_WATER}
		"road_b":
			return {"surfaces": _ROAD_B, "water": _NO_WATER}
		"gatehouse":
			return {"surfaces": _GATEHOUSE, "water": _NO_WATER}
		"tank_court":
			return {"surfaces": _TANK_COURT, "water": _TANK_WATER}
		"ford":
			return {"surfaces": _FORD, "water": _FORD_WATER}
		_:
			# "yard", and the standalone arena fixtures: Katha's yard.
			return {"surfaces": _YARD, "water": _NO_WATER}


# -- Katha's yard: dirt; a worn_path band in at the east gate; grass and
# scrub along the walls. The rest porch (5, 8) stands on dirt.
const _YARD := [
	"gg..........gg..",
	"ggg........ggg..",
	".gg..........gg.",
	"................",
	".g..............",
	"................",
	"................",
	"...........pppp.",
	"........pppppppp",
	"...........pppp.",
	"................",
	"..g.............",
	"................",
	".gg..........g..",
	"ggg.........gg..",
	".gg..........gg.",
]

# -- road_a: the road runs west to east two tiles wide, dipping one row
# south mid-way; grass patches clear of it; a stone outcrop on the north
# edge.
const _ROAD_A := [
	".............ss.",
	".gg..........ss.",
	".ggg.....ggg....",
	"..gg............",
	"................",
	"................",
	"................",
	"pppppp.....ppppp",
	"pppppppppppppppp",
	".....ppppppp....",
	"................",
	"..........ggg...",
	"..ggg......ggg..",
	"...gg...........",
	"................",
	"................",
]

# -- road_b: the pair stretch; the road dips south around the pair's
# ground and the road post rest (13, 12) stands on dirt; a stone outcrop
# in the south-west corner.
const _ROAD_B := [
	"................",
	".....ggg........",
	".gg...ggg.......",
	"..g.............",
	"................",
	"................",
	"................",
	"ppppppppp.....pp",
	"pppppppppppppppp",
	".........pppppp.",
	"................",
	"................",
	"..ggg...........",
	"...gg...........",
	"ss..............",
	"ss..............",
]

# -- the gatehouse: a stone court over a dirt apron; the path stops one
# dirt threshold row short of the stone on both sides; the rest (8, 8)
# stands at the court's centre.
const _GATEHOUSE := [
	".gg..........gg.",
	"ggg..........ggg",
	"..g..........g..",
	"................",
	"....sssssssss...",
	"....sssssssss...",
	"....sssssssss...",
	"ppp.sssssssss.pp",
	"ppp.sssssssss.pp",
	"....sssssssss...",
	"....sssssssss...",
	"....sssssssss...",
	"....sssssssss...",
	"................",
	".gg..........gg.",
	"ggg..........ggg",
]

# -- Taksh's tank court: a stone court, its interior wearing the wet
# fill (the drier rim reads above the waterline); the path stubs stop a
# dirt row short of the stone.
const _TANK_COURT := [
	"gg............gg",
	".g............g.",
	"................",
	"...sssssssssss..",
	"...sssssssssss..",
	"...sswwwwwwwss..",
	"...sswwwwwwwss..",
	"pp.sswwwwwwwss.p",
	"pp.sswwwwwwwss.p",
	"...sswwwwwwwss..",
	"...sswwwwwwwss..",
	"...sswwwwwwwss..",
	"...sssssssssss..",
	"...sssssssssss..",
	".g.............g",
	"gg............gg",
]

# -- the tank itself, on the water layer: a bank apron around open
# water, in the court's north-east.
const _TANK_WATER := [
	"................",
	"................",
	"................",
	"........bbbbbb..",
	"........bwwwwb..",
	"........bwwwwb..",
	"........bwwwwb..",
	"........bbbbbb..",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
]

# -- Mahish's ford, surfaces: dirt under the river; the road ends at the
# near bank and resumes on the far bank; the toll shelter rest (3, 11)
# stands on dirt.
const _FORD := [
	"................",
	"................",
	".ggg........ggg.",
	"..gg.........gg.",
	"................",
	"................",
	"................",
	".ppppp......pppp",
	"pppppp......pppp",
	".ppppp......pppp",
	"................",
	"................",
	"..ggg.......gg..",
	".ggg.........g..",
	"................",
	"................",
]

# -- the ford, water layer: the river runs north to south across the
# road; bank aprons both sides, gravel weighted up at the crossing; the
# shallows and the stepping stones on the crossing rows.
const _FORD_WATER := [
	"......bwwwwb....",
	"......bwwwwb....",
	"......bwwwwb....",
	"......bwwwwb....",
	"......bwwwwb....",
	"......bwwwwb....",
	"......BwwwwB....",
	"......BhShhB....",
	"......BhhShB....",
	"......BhShhB....",
	"......BwwwwB....",
	"......bwwwwb....",
	"......bwwwwb....",
	"......bwwwwb....",
	"......bwwwwb....",
	"......bwwwwb....",
]

const _NO_WATER := [
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
	"................",
]
