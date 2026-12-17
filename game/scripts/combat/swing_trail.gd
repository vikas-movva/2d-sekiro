class_name SwingTrail
extends Sprite2D
## The swing trail. Through feel pass v10 this was a Polygon2D ribbon drawn
## from the swing's own range / arc constants. D26: it renders the Art
## department's authored crescent sheets instead (VFX pass 1: player and
## dummy sets, white and perilous-red, 96x96 cells, anchor the character
## ground origin at (48, 47)).
##
## The reveal contract is unchanged, and it is the QA timing
## investigation's rule for trails: NOT time-driven. The owner calls
## reveal_arc() / reveal_thrust() every physics frame of the active phase
## with the swing's progress t, and the frame is derived from t, so the
## trail cannot outlive or underlive the swing it annotates; tick() then
## fades it over Cfg.SWING_TRAIL_FADE once the reveals stop. The node
## rotates to the swing's centre angle (the sheets are drawn for the south
## facing; the anchor sits on the node origin, so rotation keeps the
## crescent registered on the fighter's ground point at any facing).
##
## D28 (playtest audit, measured on the shipped sheets): the crescents'
## outer radii are 45.7 px (player sheet) and 48.6 px (dummy sheet) from
## the anchor, against hitbox reaches of 76.8 / 81.6 px - at authored
## scale the trail read at roughly 60 percent of the true reach, the
## mismatch the playtest reported. The node now scales per swing so the
## crescent's outer edge lands on the swing's outer radius (the reveal
## API's outer argument, which D26's wiring ignored). The owners pass
## the blade's EASED progress, so the reveal front tracks the blade
## (both fighters sweep ease-out; a linear t left the trail a frame
## band behind the blade at the resolve). What code cannot fix is the
## drawn span (about 156 / 168 degrees against the 120-degree slash arc
## and the stab's 24-degree cone) and the sweep's missing ring art:
## those are Art's, recorded in D28.
##
## D28 variety: `mirrored` flips the sheet around its anchor column
## (scale.x sign), so consecutive swings sweep in opposite directions.
## The anchor column is the cell's horizontal centre, so the flip keeps
## the crescent registered on the ground point.

const RIBBON_INNER_FRAC := 0.55  # kept: owners still pass band radii from the old API
const NORMAL_COLOR := Color(1.0, 1.0, 1.0, 0.35)     # player and dummy swings
const PERILOUS_COLOR := Color(1.0, 0.2, 0.2, 0.4)    # sweep ring sweep, lunge thrust
const FRAME_COUNT := 5
## D28: each sheet's crescent outer radius in px, measured from the
## anchor (48, 47) over the shipped PNGs (max over the 5 frames).
const SHEET_OUTER_PX := {"player": 45.7, "dummy": 48.6}

## Seconds of fade left; the trail is visible while this is above zero.
var time_left := 0.0
var base_color := NORMAL_COLOR
## Which authored set this trail draws: "player" or "dummy". The owner
## sets it right after construction, before the node enters the tree.
var sheet_kind := "player"
## D28: the owner alternates this per swing (see the header).
var mirrored := false

var _reveal_frame := -1
var _white: Texture2D
var _red: Texture2D


func _ready() -> void:
	_white = load("res://assets/sprites/vfx/swing_%s-swing_white.png" % sheet_kind)
	_red = load("res://assets/sprites/vfx/swing_%s-swing_red.png" % sheet_kind)
	texture = _white
	hframes = FRAME_COUNT
	centered = true
	offset = Vector2(0, 1)  # cell centre (48, 48) minus the (48, 47) anchor
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Angular reveal: the crescent rotates to the swing's centre and its frame
## follows the swing's (eased) progress t (0 -> 1 over the active phase).
## The arc arguments are the old polygon API's; the authored sheet carries
## its own span, so they no longer shape the drawing - but the outer
## radius now sets the node's scale (D28, see the header).
func reveal_arc(center: float, _half_span: float, _inner_px: float, outer_px: float, t: float, tint: Color) -> void:
	_show(center, t, tint, outer_px)


## Radial reveal for a thrust: same treatment - the frame follows the
## thrust's extension progress along its locked direction.
func reveal_thrust(center: float, _half_span: float, _inner_px: float, outer_px: float, t: float, tint: Color) -> void:
	_show(center, t, tint, outer_px)


## Owner calls this once per physics frame. A frame that revealed holds at
## full alpha; afterwards the trail fades linearly over Cfg.SWING_TRAIL_FADE
## and hides.
func tick(delta: float) -> void:
	if _reveal_frame == Engine.get_physics_frames():
		return
	if time_left <= 0.0:
		visible = false
		return
	time_left = maxf(0.0, time_left - delta)
	modulate.a = time_left / Cfg.SWING_TRAIL_FADE
	visible = time_left > 0.0


func _show(center: float, t: float, tint: Color, outer_px: float) -> void:
	texture = _red if tint == PERILOUS_COLOR else _white
	rotation = center - PI * 0.5  # the sheet's crescent is centred on south (+y)
	frame = clampi(int(clampf(t, 0.0, 1.0) * float(FRAME_COUNT)), 0, FRAME_COUNT - 1)
	# D28: land the crescent's outer edge on the swing's real reach, and
	# let the mirror flip sweep the crescent the other way (header).
	var k := outer_px / float(SHEET_OUTER_PX[sheet_kind])
	scale = Vector2(k * (-1.0 if mirrored else 1.0), k)
	base_color = tint
	modulate.a = 1.0
	time_left = Cfg.SWING_TRAIL_FADE
	_reveal_frame = Engine.get_physics_frames()
	visible = true
