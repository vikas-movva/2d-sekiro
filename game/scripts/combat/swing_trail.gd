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
## Trade, recorded in D26: the sprite arc is authored geometry, not the
## literal hitbox polygon the ribbon drew. The hitbox's visual-truth role
## belongs to the StrikeFlash wedge now. The sweep's full ring and the
## thrust cone have no authored trail art yet; both show the red / white
## crescent rotated to the swing direction until Art draws them.

const RIBBON_INNER_FRAC := 0.55  # kept: owners still pass band radii from the old API
const NORMAL_COLOR := Color(1.0, 1.0, 1.0, 0.35)     # player and dummy swings
const PERILOUS_COLOR := Color(1.0, 0.2, 0.2, 0.4)    # sweep ring sweep, lunge thrust
const FRAME_COUNT := 5

## Seconds of fade left; the trail is visible while this is above zero.
var time_left := 0.0
var base_color := NORMAL_COLOR
## Which authored set this trail draws: "player" or "dummy". The owner
## sets it right after construction, before the node enters the tree.
var sheet_kind := "player"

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
## follows the swing's progress t (0 -> 1 over the active phase). The
## range / arc arguments are the old polygon API's; the authored sheet
## carries its own geometry, so they no longer shape the drawing.
func reveal_arc(center: float, _half_span: float, _inner_px: float, _outer_px: float, t: float, tint: Color) -> void:
	_show(center, t, tint)


## Radial reveal for a thrust: same treatment - the frame follows the
## thrust's extension progress along its locked direction.
func reveal_thrust(center: float, _half_span: float, _inner_px: float, _outer_px: float, t: float, tint: Color) -> void:
	_show(center, t, tint)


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


func _show(center: float, t: float, tint: Color) -> void:
	texture = _red if tint == PERILOUS_COLOR else _white
	rotation = center - PI * 0.5  # the sheet's crescent is centred on south (+y)
	frame = clampi(int(clampf(t, 0.0, 1.0) * float(FRAME_COUNT)), 0, FRAME_COUNT - 1)
	base_color = tint
	modulate.a = 1.0
	time_left = Cfg.SWING_TRAIL_FADE
	_reveal_frame = Engine.get_physics_frames()
	visible = true
