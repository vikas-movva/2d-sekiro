extends "res://scripts/fighter.gd"
var wood = Node3D.new()
func plant():
	dummy = true
	position = C.DUMMY_START
	max_hp = C.DUMMY_MAX_HEALTH
	hp = max_hp
	add_child(wood)
	var col = CollisionShape3D.new()
	col.shape = CylinderShape3D.new()
	col.shape.radius = C.BODY_RADIUS
	col.position.y = 1
	add_child(col)
	pole(.57,.23,.12,"30202a")
	pole(.26,1.86,.98,"924632")
	pole(.36,.87,1.34,"efb95c")
	for y in [.95,1.12,1.43,1.72,1.96]:
		pole(.375,.07,y,"4a2630")
	pole(.13,1.75,1.31,"693132").rotation.z = PI/2
	pole(.38,.18,1.53,"c42b24")
	pole(.42,.13,2.02,"262336")

func pole(radius,height,y,color):
	var m = MeshInstance3D.new()
	m.mesh = CylinderMesh.new()
	m.mesh.top_radius = radius
	m.mesh.bottom_radius = radius
	m.mesh.height = height
	m.mesh.radial_segments = 10
	m.material_override = StandardMaterial3D.new()
	m.material_override.albedo_color = Color(color)
	m.position.y = y
	wood.add_child(m)
	return m

func die():
	super()
	create_tween().tween_property(wood,"rotation:z",-PI/2,0.26)
