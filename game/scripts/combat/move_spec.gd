class_name MoveSpec
extends RefCounted
## D38: one FFXIV-kit move as data. A MoveSpec is built once from a record
## in game/data/move_kit.json (MoveKit loads them) and never changes at
## runtime: an enemy owns a move by listing its id, and a player skill is
## the same record with the owner flipped. The field set is the design's
## eleven groups (docs/decisions.md D38): id, name, shape, anchor, motion,
## cast_time, resolve_mode, parry_class, payload, telegraph, usage.

const SHAPES := ["circle", "donut", "cone", "line", "cross", "pillar"]
const ANCHORS := ["caster", "caster_facing", "target_at_cast_start", "target_tracked", "fixed_point"]
const MOTIONS := ["static", "caster_charges", "repeat", "lingering"]
const RESOLVE_MODES := ["snapshot", "contact", "presence"]
const PARRY_CLASSES := ["unparryable", "parryable", "hybrid"]
const TIERS := ["light", "heavy"]

var id := ""
var display_name := ""
var shape := ""
var radius := 0.0          # circle, pillar
var inner_radius := 0.0    # donut
var outer_radius := 0.0    # donut
var arc_deg := 0.0         # cone
var length := 0.0          # cone, line
var width := 0.0           # line; a cross's arm width
var arm_length := 0.0      # cross
var arm_count := 0         # cross
var anchor := ""
var motion := ""
var repeat_count := 1
var repeat_interval := 0.0
var lingering := false
var cast_time := 0.0
var resolve_mode := ""
var parry_class := ""
var tier := ""
var hp_damage := 0.0
var posture_on_caught := 0.0
var posture_on_deflect := 0.0
var knockback_tiles := 0.0
var posture_restore := 0.0  # presence only (D44): what a miss restores to the caster
var fill_mode := ""
var color_family := ""
var cooldown := 0.0
var weight := 0.0
var min_range := 0.0
var max_range := 0.0


## Builds a record from its JSON dictionary, or returns null (with the
## reason logged) when any field is missing or out of vocabulary: a
## malformed record is no move, never a partial one (INV-58).
static func from_dict(d: Dictionary) -> MoveSpec:
	var spec := MoveSpec.new()
	spec.id = String(d.get("id", ""))
	spec.display_name = String(d.get("name", ""))
	if spec.id.is_empty() or spec.display_name.is_empty():
		push_error("MoveSpec: a record needs a non-empty id and name")
		return null
	var shape_d: Dictionary = d.get("shape", {})
	spec.shape = String(shape_d.get("type", ""))
	if not SHAPES.has(spec.shape):
		push_error("MoveSpec %s: unknown shape %s" % [spec.id, spec.shape])
		return null
	spec.radius = float(shape_d.get("radius", 0.0))
	spec.inner_radius = float(shape_d.get("inner_radius", 0.0))
	spec.outer_radius = float(shape_d.get("outer_radius", 0.0))
	spec.arc_deg = float(shape_d.get("arc_deg", 0.0))
	spec.length = float(shape_d.get("length", 0.0))
	spec.width = float(shape_d.get("width", 0.0))
	spec.arm_length = float(shape_d.get("arm_length", 0.0))
	spec.arm_count = int(shape_d.get("arm_count", 0))
	match spec.shape:
		"circle", "pillar":
			if spec.radius <= 0.0:
				push_error("MoveSpec %s: %s needs a positive radius" % [spec.id, spec.shape])
				return null
		"donut":
			if spec.inner_radius <= 0.0 or spec.outer_radius <= spec.inner_radius:
				push_error("MoveSpec %s: a donut needs 0 < inner_radius < outer_radius" % spec.id)
				return null
		"cone":
			if spec.arc_deg <= 0.0 or spec.arc_deg > 360.0 or spec.length <= 0.0:
				push_error("MoveSpec %s: a cone needs an arc in (0, 360] and a positive length" % spec.id)
				return null
		"line":
			if spec.width <= 0.0 or spec.length <= 0.0:
				push_error("MoveSpec %s: a line needs a positive width and length" % spec.id)
				return null
		"cross":
			if spec.width <= 0.0 or spec.arm_length <= 0.0 or spec.arm_count < 2:
				push_error("MoveSpec %s: a cross needs a positive arm width and length and at least 2 arms" % spec.id)
				return null
	spec.anchor = String(d.get("anchor", ""))
	if not ANCHORS.has(spec.anchor):
		push_error("MoveSpec %s: unknown anchor %s" % [spec.id, spec.anchor])
		return null
	var motion_d: Dictionary = d.get("motion", {})
	spec.motion = String(motion_d.get("type", ""))
	if not MOTIONS.has(spec.motion):
		push_error("MoveSpec %s: unknown motion %s" % [spec.id, spec.motion])
		return null
	spec.repeat_count = int(motion_d.get("repeat_count", 1))
	spec.repeat_interval = float(motion_d.get("repeat_interval", 0.0))
	spec.lingering = bool(motion_d.get("lingering", false))
	spec.cast_time = float(d.get("cast_time", 0.0))
	if spec.cast_time <= 0.0:
		push_error("MoveSpec %s: cast_time must be positive" % spec.id)
		return null
	spec.resolve_mode = String(d.get("resolve_mode", ""))
	if not RESOLVE_MODES.has(spec.resolve_mode):
		push_error("MoveSpec %s: unknown resolve_mode %s" % [spec.id, spec.resolve_mode])
		return null
	spec.parry_class = String(d.get("parry_class", ""))
	if not PARRY_CLASSES.has(spec.parry_class):
		push_error("MoveSpec %s: unknown parry_class %s" % [spec.id, spec.parry_class])
		return null
	var payload: Dictionary = d.get("payload", {})
	spec.tier = String(payload.get("tier", ""))
	if not TIERS.has(spec.tier):
		push_error("MoveSpec %s: unknown payload tier %s" % [spec.id, spec.tier])
		return null
	spec.hp_damage = float(payload.get("hp_damage", 0.0))
	spec.posture_on_caught = float(payload.get("posture_on_caught", 0.0))
	spec.posture_on_deflect = float(payload.get("posture_on_deflect", 0.0))
	spec.knockback_tiles = float(payload.get("knockback_tiles", 0.0))
	spec.posture_restore = float(payload.get("posture_restore", 0.0))
	if spec.hp_damage < 0.0 or spec.posture_on_caught < 0.0 or spec.posture_on_deflect < 0.0 or spec.knockback_tiles < 0.0 or spec.posture_restore < 0.0:
		push_error("MoveSpec %s: payload prices must be non-negative" % spec.id)
		return null
	if spec.hp_damage <= 0.0 and spec.resolve_mode != "presence":
		push_error("MoveSpec %s: only a presence record may carry no hp_damage (its payload is the posture_restore)" % spec.id)
		return null
	# D44: the primitive pairings the caster implements, refused as data
	# rather than discovered at cast time.
	if (spec.resolve_mode == "contact") != (spec.motion == "caster_charges"):
		push_error("MoveSpec %s: the contact resolve and the caster_charges motion come as a pair" % spec.id)
		return null
	if spec.resolve_mode == "presence" and spec.shape != "pillar":
		push_error("MoveSpec %s: the presence resolve belongs to the pillar shape" % spec.id)
		return null
	var telegraph: Dictionary = d.get("telegraph", {})
	spec.fill_mode = String(telegraph.get("fill", ""))
	spec.color_family = String(telegraph.get("color_family", ""))
	var usage: Dictionary = d.get("usage", {})
	spec.cooldown = float(usage.get("cooldown", 0.0))
	spec.weight = float(usage.get("weight", 0.0))
	spec.min_range = float(usage.get("min_range", 0.0))
	spec.max_range = float(usage.get("max_range", 0.0))
	if spec.cooldown < 0.0 or spec.min_range < 0.0 or spec.max_range < spec.min_range:
		push_error("MoveSpec %s: usage needs a non-negative cooldown and 0 <= min_range <= max_range" % spec.id)
		return null
	return spec


func is_heavy() -> bool:
	return tier == "heavy"


## The radius the telegraph's fill starts from: a donut's fill grows out
## of its safe disc, every other shape grows from its centre.
func shape_inner() -> float:
	return inner_radius if shape == "donut" else 0.0


## The shape's full extent in tiles, what the fill grows toward.
func shape_outer() -> float:
	match shape:
		"circle", "pillar":
			return radius
		"donut":
			return outer_radius
		"cone", "line":
			return length
		"cross":
			return arm_length
	return 0.0


## The snapshot test (INV-60): is `point` (plane tiles) inside this shape
## seated at `origin` (plane tiles) facing `facing` (plane radians)? The
## ground telegraph draws exactly this test (INV-63).
func contains(point: Vector2, origin: Vector2, facing: float) -> bool:
	var rel := point - origin
	match shape:
		"circle", "pillar":
			return rel.length() <= radius
		"donut":
			var d := rel.length()
			return d >= inner_radius and d <= outer_radius
		"cone":
			if rel.length() > length:
				return false
			if rel.length() < 0.001:
				return true
			return absf(angle_difference(facing, rel.angle())) <= deg_to_rad(arc_deg) * 0.5
		"line":
			var dir := Vector2.from_angle(facing)
			var along := rel.dot(dir)
			var across := rel.dot(Vector2(dir.y, -dir.x))
			return along >= 0.0 and along <= length and absf(across) <= width * 0.5
		"cross":
			for k in arm_count:
				var dir := Vector2.from_angle(facing + TAU * float(k) / float(arm_count))
				var along := rel.dot(dir)
				var across := rel.dot(Vector2(dir.y, -dir.x))
				if along >= 0.0 and along <= arm_length and absf(across) <= width * 0.5:
					return true
			return false
	return false
