extends MeshInstance3D

# Record the final blended poses in world space. The court advances these
# samples on combat ticks, so hitstop and pause also hold the brush stroke.
const C = preload("res://scripts/combat/combat_config.gd")
const BRUSH = preload("res://scripts/sword_trail.gdshader")
const SUBDIVISIONS = 4
var drawing := false
var rig: Skeleton3D
var hand: int
var tip := Vector3.ZERO
var outer: Array[Vector3] = []
var inner: Array[Vector3] = []
var stroke := ImmediateMesh.new()
var brush := ShaderMaterial.new()
var ticks := 0
var idle_ticks := 0
var thrust_start := Vector3.ZERO

func _init(skeleton: Skeleton3D):
	rig = skeleton
	hand = rig.find_bone("hand_r")
	top_level = true
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	visible = false
	mesh = stroke
	brush.shader = BRUSH
	brush.set_shader_parameter("opacity",C.TRAIL_OPACITY)
	# Average the corners of the flat tip in hand-local coordinates.
	var inverse := rig.get_bone_global_rest(hand).affine_inverse()
	var vertices = rig.get_node("Blade").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var far := Vector3.ZERO
	for v in vertices:
		var local: Vector3 = inverse*v
		if local.length_squared()>far.length_squared(): far = local
	var count := 0
	for v in vertices:
		var local: Vector3 = inverse*v
		if local.distance_to(far)<0.1:
			tip += local
			count += 1
	tip /= count

func begin():
	drawing = true
	ticks = 0
	idle_ticks = 0
	inner.clear()
	outer.clear()

func advance(straight: bool):
	if not drawing and outer.is_empty(): return
	if drawing:
		var wrist := rig.global_transform * rig.get_bone_global_pose(hand)
		var point := wrist*tip
		if straight:
			# The tip arcs as the wrist rolls into a thrust. Draw one narrow
			# line from release to impact so it reads as a straight stab.
			if ticks==0: thrust_start = point
			var view := get_viewport().get_camera_3d().global_basis.z
			var across := view.cross(point-thrust_start).normalized()*0.10
			outer.append(point)
			inner.append(point)
			for i in range(outer.size()):
				var center := thrust_start.lerp(point,float(i)/maxi(1,outer.size()-1))
				outer[i] = center+across
				inner[i] = center-across
		else:
			outer.append(point)
			inner.append(point.lerp(wrist.origin,0.72))
		ticks += 1
	else:
		idle_ticks += 1
	while not outer.is_empty() and outer.size()+idle_ticks>C.TRAIL_FRAMES+1:
		outer.pop_front()
		inner.pop_front()
	stroke.clear_surfaces()
	visible = outer.size()>1
	if not visible: return
	stroke.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,brush)
	var last := outer.size()-1
	for step in range(last*SUBDIVISIONS+1):
		var u := float(step)/SUBDIVISIONS
		var i := mini(floori(u),last-1)
		var age := (last-u+idle_ticks)/C.TRAIL_FRAMES
		# Anchor the grain to the original sample even when the tail expires.
		var along := ticks-1-last+u
		for edge in 2:
			var points := inner if edge else outer
			var pos := points[i].cubic_interpolate(points[i+1],points[maxi(i-1,0)],points[mini(i+2,last)],u-i)
			stroke.surface_set_uv(Vector2(age,edge))
			stroke.surface_set_uv2(Vector2(along,2.0 if drawing else last-u))
			stroke.surface_add_vertex(pos)
	stroke.surface_end()
