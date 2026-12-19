class_name GroundTelegraph
extends Node2D
## D38: the kit's ground telegraph, the settled grammar made drawable.
## One node per owner, seated at the owner's position (a child of the
## owner at local origin, beneath the fighters). The drawn shape is the
## tested shape (INV-63): it is built from the same MoveSpec the caster
## resolves with, and its fill grows radially from the shape's inner
## radius with the cast's progress, completing exactly at the snapshot
## (INV-59). Unparryable shapes render flat in the danger red family -
## no rim, no origin mark: the floor is the attack. Parryable shapes
## (hybrid included, per the design) add the white-hot rim on the
## shape's boundary and the origin mark at the caster: a strike is
## coming through this shape. A color shift in the fill's last quarter
## (deepening red, brightening rim) is emphasis only.

const SEGMENTS := 48

var _spec: MoveSpec = null
var _facing := 0.0
var _fill := 0.0
var showing := false
var _puddle := false  # D44: a lingering move's residue, drawn as a held shape


func show_shape(spec: MoveSpec, facing: float) -> void:
	_spec = spec
	_facing = facing
	_fill = 0.0
	_puddle = false
	showing = true
	visible = true
	queue_redraw()


## D44: a lingering move's puddle - the resolved shape, held at a low
## residue alpha for its lifetime. No rim, no origin, no fill sweep:
## the puddle is ground that already happened, not a cast in progress.
func show_puddle(spec: MoveSpec, facing: float) -> void:
	_spec = spec
	_facing = facing
	_fill = 1.0
	_puddle = true
	showing = true
	visible = true
	queue_redraw()


func set_fill(f: float) -> void:
	_fill = clampf(f, 0.0, 1.0)
	queue_redraw()


## Hides the shape. The last fill fraction stays readable afterwards:
## the suite pins that a resolution's fill had reached exactly 1.
func hide_shape() -> void:
	showing = false
	visible = false
	_spec = null
	queue_redraw()


func fill_fraction() -> float:
	return _fill


## The grammar's glance test: parryable shapes carry the rim and the
## origin mark, unparryable shapes carry neither.
func has_rim() -> bool:
	return _spec != null and _spec.parry_class != "unparryable"


func has_origin_mark() -> bool:
	return has_rim()


## The hybrid's second read (D44): the shove is shown by chevrons
## inside the fill, layered on the parryable rim and origin.
func has_chevrons() -> bool:
	return _spec != null and _spec.parry_class == "hybrid"


## The fill's inner radius in tiles: a donut's safe disc, never filled.
func drawn_inner_radius() -> float:
	return _spec.shape_inner() if _spec != null else 0.0


## The fill's outer radius in tiles at the current fraction: the shape's
## inner radius plus the fraction of its remaining span (INV-63).
func drawn_outer_radius() -> float:
	if _spec == null:
		return 0.0
	return lerpf(_spec.shape_inner(), _spec.shape_outer(), _fill)


func _draw() -> void:
	if _spec == null or not showing:
		return
	if _puddle:
		_draw_shape(_spec.shape_outer(), Cfg.KIT_PUDDLE_COLOR)
		return
	var deep := _fill >= 0.75
	# The ghost: the full shape, faint, from the cast's first tick. The
	# pillar family (D44) speaks pale gold instead of the danger red:
	# its drain is a demand on position, not a danger zone, and its
	# "fill" is the fraction of the drain REMAINING, so the disc shrinks
	# as the timer runs out.
	var ghost_color := Cfg.KIT_GHOST_COLOR
	var fill_color := Cfg.KIT_FILL_COLOR
	if _spec.color_family == "pillar":
		ghost_color = Cfg.KIT_PILLAR_GHOST_COLOR
		fill_color = Cfg.KIT_PILLAR_FILL_COLOR
	_draw_shape(_spec.shape_outer(), ghost_color)
	# The fill: the same shape grown to the fill fraction. Unparryable
	# danger fills deepen in the last quarter; parryable fills keep
	# their red and let the rim brighten instead.
	if deep and _spec.parry_class == "unparryable" and _spec.color_family == "danger":
		fill_color = Cfg.KIT_FILL_COLOR_DEEP
	_draw_shape(drawn_outer_radius(), fill_color)
	if has_rim():
		var rim_color := Cfg.KIT_RIM_COLOR_HOT if deep else Cfg.KIT_RIM_COLOR
		_draw_rim(rim_color)
		draw_circle(Vector2.ZERO, Cfg.KIT_ORIGIN_RADIUS, rim_color)
	if has_chevrons():
		_draw_chevrons()


## Draws the shape with its outer extent at `outer_tiles` (the inner
## radius is the shape's own, so a donut's band keeps its safe disc).
func _draw_shape(outer_tiles: float, color: Color) -> void:
	if outer_tiles <= 0.001:
		return
	match _spec.shape:
		"circle", "pillar":
			draw_colored_polygon(_disc_points(outer_tiles * Cfg.TILE_PX), color)
		"donut":
			_draw_band(_spec.inner_radius * Cfg.TILE_PX, outer_tiles * Cfg.TILE_PX, color)
		"cone":
			draw_colored_polygon(_sector_points(outer_tiles * Cfg.TILE_PX), color)
		"line":
			draw_colored_polygon(_rect_points(_facing, outer_tiles, _spec.width * 0.5), color)
		"cross":
			for k in _spec.arm_count:
				var dir_angle := _facing + TAU * float(k) / float(_spec.arm_count)
				draw_colored_polygon(_rect_points(dir_angle, outer_tiles, _spec.width * 0.5), color)


## The white-hot boundary of the full shape (fill 1 geometry), the
## parryable grammar's rim.
func _draw_rim(color: Color) -> void:
	match _spec.shape:
		"circle", "pillar":
			_draw_circle_outline(_spec.radius * Cfg.TILE_PX, color)
		"donut":
			_draw_circle_outline(_spec.outer_radius * Cfg.TILE_PX, color)
			_draw_circle_outline(_spec.inner_radius * Cfg.TILE_PX, color)
		"cone":
			var pts := _sector_points(_spec.length * Cfg.TILE_PX)
			pts.append(pts[0])
			draw_polyline(pts, color, Cfg.KIT_RIM_WIDTH)
		"line":
			var pts := _rect_points(_facing, _spec.length, _spec.width * 0.5)
			pts.append(pts[0])
			draw_polyline(pts, color, Cfg.KIT_RIM_WIDTH)
		"cross":
			for k in _spec.arm_count:
				var dir_angle := _facing + TAU * float(k) / float(_spec.arm_count)
				var pts := _rect_points(dir_angle, _spec.arm_length, _spec.width * 0.5)
				pts.append(pts[0])
				draw_polyline(pts, color, Cfg.KIT_RIM_WIDTH)


## The hybrid's chevrons (D44): four outward marks at the fill's
## mid-radius, read as "the ground pushes this way" - away from the
## caster in every direction, because the slam's shove is radial.
func _draw_chevrons() -> void:
	var r := drawn_outer_radius() * Cfg.TILE_PX * 0.62
	if r < 8.0:
		return
	var s := 7.0
	for k in 4:
		var d := Vector2.from_angle(TAU * float(k) / 4.0)
		var p := Vector2(-d.y, d.x)
		var base := d * r
		draw_polyline(PackedVector2Array([
			base - d * s * 0.5 + p * s * 0.7, base + d * s * 0.5,
			base - d * s * 0.5 - p * s * 0.7]), Cfg.KIT_CHEVRON_COLOR, 2.0)


func _disc_points(radius_px: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in SEGMENTS:
		pts.append(Vector2.from_angle(TAU * float(i) / float(SEGMENTS)) * radius_px)
	return pts


func _draw_circle_outline(radius_px: float, color: Color) -> void:
	var pts := _disc_points(radius_px)
	pts.append(pts[0])
	draw_polyline(pts, color, Cfg.KIT_RIM_WIDTH)


## A ring band as segment quads between the two radii: exact geometry,
## no triangulation tricks, and the disc inside the inner radius is
## never touched.
func _draw_band(inner_px: float, outer_px: float, color: Color) -> void:
	if outer_px <= inner_px:
		return
	for i in SEGMENTS:
		var a0 := TAU * float(i) / float(SEGMENTS)
		var a1 := TAU * float(i + 1) / float(SEGMENTS)
		draw_colored_polygon(PackedVector2Array([
			Vector2.from_angle(a0) * inner_px, Vector2.from_angle(a0) * outer_px,
			Vector2.from_angle(a1) * outer_px, Vector2.from_angle(a1) * inner_px]), color)


## The cone's sector: the centre point, then the arc at the radius
## around the locked facing (the dummy's _sector_points construction).
func _sector_points(radius_px: float) -> PackedVector2Array:
	var half_span := deg_to_rad(_spec.arc_deg) * 0.5
	var pts := PackedVector2Array()
	pts.append(Vector2.ZERO)
	var steps := 16
	for i in range(steps + 1):
		var a := _facing - half_span + 2.0 * half_span * float(i) / float(steps)
		pts.append(Iso.project_dir(a) * radius_px)
	return pts


## A rectangle from the origin along `angle`, `length_tiles` long and
## `half_width_tiles` to each side (the line shape; a cross's arms).
func _rect_points(angle: float, length_tiles: float, half_width_tiles: float) -> PackedVector2Array:
	var dir := Iso.project_dir(angle)
	var perp := Vector2(dir.y, -dir.x)
	var hw := half_width_tiles * Cfg.TILE_PX
	var len_px := length_tiles * Cfg.TILE_PX
	return PackedVector2Array([
		-perp * hw, dir * len_px - perp * hw,
		dir * len_px + perp * hw, perp * hw])
