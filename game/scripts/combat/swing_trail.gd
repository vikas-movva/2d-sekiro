class_name SwingTrail
extends Polygon2D
## Feel pass v2 (D12): a fading ribbon along the swing arc, shown for the
## active phase so the eye can track the blade. One node per combatant, reused
## every swing. The owner calls reveal_arc() / reveal_thrust() every physics
## frame of the active phase with the SAME range / arc constants its hit test
## uses (visual truth), then tick() every frame: the ribbon holds at full alpha
## while revealed and fades over Cfg.SWING_TRAIL_FADE once the active phase ends.
##
## This is a motion trail, not a hitbox telegraph: a thin band along the blade
## tip's path (the outer RIBBON_INNER_FRAC..100% of the reach), distinct from
## the dummy's red strike-flash wedge that marks the hitbox at the resolve.

const RIBBON_INNER_FRAC := 0.55  # band from 55% of the reach out to the tip
const ARC_STEPS := 16
const NORMAL_COLOR := Color(1.0, 1.0, 1.0, 0.35)     # player and dummy swings
const PERILOUS_COLOR := Color(1.0, 0.2, 0.2, 0.4)    # sweep ring sweep, lunge thrust

## Seconds of fade left; the ribbon is visible while this is above zero.
var time_left := 0.0
var base_color := NORMAL_COLOR

var _reveal_frame := -1


## Angular reveal: the band grows from the swing's start edge (center -
## half_span) toward its end edge as t goes 0 -> 1. A full t is exactly the
## hitbox arc, inner_px..outer_px. `tint` is the ribbon colour (named so it does
## not shadow Polygon2D.color - feel pass v4).
func reveal_arc(center: float, half_span: float, inner_px: float, outer_px: float, t: float, tint: Color) -> void:
	var from := center - half_span
	var to := from + 2.0 * half_span * clampf(t, 0.0, 1.0)
	var pts := _arc(from, to, outer_px)
	pts.append_array(_arc(to, from, inner_px))
	_show(pts, tint)


## Radial reveal for a thrust: the narrow cone (center +- half_span) extends
## from inner_px out to lerp(inner_px, outer_px, t) as the blade shoots out.
func reveal_thrust(center: float, half_span: float, inner_px: float, outer_px: float, t: float, tint: Color) -> void:
	var reach := lerpf(inner_px, outer_px, clampf(t, 0.0, 1.0))
	var pts := _arc(center - half_span, center + half_span, reach)
	pts.append_array(_arc(center + half_span, center - half_span, inner_px))
	_show(pts, tint)


## Owner calls this once per physics frame. A frame that revealed holds at full
## alpha; afterwards the ribbon fades linearly over Cfg.SWING_TRAIL_FADE and hides.
func tick(delta: float) -> void:
	if _reveal_frame == Engine.get_physics_frames():
		return
	if time_left <= 0.0:
		visible = false
		return
	time_left = maxf(0.0, time_left - delta)
	var fade := base_color
	fade.a = base_color.a * time_left / Cfg.SWING_TRAIL_FADE
	color = fade
	visible = time_left > 0.0


func _show(pts: PackedVector2Array, tint: Color) -> void:
	polygon = pts
	base_color = tint
	color = tint
	time_left = Cfg.SWING_TRAIL_FADE
	_reveal_frame = Engine.get_physics_frames()
	visible = true


## Outer arc out, inner arc back: a ring-sector polygon in local (screen) space.
func _arc(a_from: float, a_to: float, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in ARC_STEPS + 1:
		var a := lerpf(a_from, a_to, float(k) / float(ARC_STEPS))
		pts.append(Iso.project_dir(a) * radius)
	return pts
