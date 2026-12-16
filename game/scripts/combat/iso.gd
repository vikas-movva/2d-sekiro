class_name Iso
## Top-down projection helper (D9). Combat logic runs on a flat plane in tile
## units; rendering projects plane (x, y) to screen (x * T, y * T) with square
## T = Cfg.TILE_PX tiles (A/D = plane x = screen x, W/S = plane y = screen y).
## The class keeps its historical name Iso so the D7 -> D9 projection swap
## touched no call site.

static func to_screen(plane: Vector2) -> Vector2:
	return plane * Cfg.TILE_PX


static func to_plane(screen: Vector2) -> Vector2:
	return screen / Cfg.TILE_PX


## Unit screen direction of a plane angle. A uniform scale bends nothing, so
## plane and screen angles coincide; callers multiply it by a px radius.
static func project_dir(angle: float) -> Vector2:
	return Vector2(cos(angle), sin(angle))
