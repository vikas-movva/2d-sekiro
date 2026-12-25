extends RefCounted
const C = preload("res://scripts/combat/combat_config.gd")

# Blend only the displayed bones. AnimationTree still owns the playhead,
# method events and root motion, even when a reaction interrupts a transition.
var skeleton: Skeleton3D
var hips: int
var bones: Array[int] = []
var rotations: Array[Quaternion] = []
var start_position: Vector3
var hand: int
var rear: int
var elbow: int
var shoulder: int
var old_hand: Quaternion
var relative := false
var linear_weight := 0.0
var elapsed := 0.0
var duration := 0.0

func _init(rig: Skeleton3D):
	skeleton = rig
	hips = rig.find_bone("pelvis")
	hand = rig.find_bone("hand_r")
	rear = rig.find_bone("hand_l")
	elbow = rig.find_bone("lowerarm_l")
	shoulder = rig.find_bone("upperarm_l")
	for index in rig.get_bone_count():
		if rig.get_bone_name(index)!="root":
			bones.append(index)

func begin(seconds: float):
	relative = false
	linear_weight = 0.0
	duration = seconds
	elapsed = 0
	old_hand = skeleton.get_bone_global_pose(hand).basis.get_rotation_quaternion()
	start_position = skeleton.get_bone_pose_position(hips)
	rotations.clear()
	for index in bones:
		rotations.append(skeleton.get_bone_pose_rotation(index))

# Fade out only the difference at the handoff. A cut that already starts
# where its predecessor ended must not have its anticipation eased twice.
func match_cut_entry(startup):
	if duration<=0: return
	var angle = old_hand.angle_to(skeleton.get_bone_global_pose(hand).basis.get_rotation_quaternion())
	# A delayed tap from a stride or guard can put the weapon on the
	# opposite side. Spread the reposition over the available windup.
	if startup>duration and angle>deg_to_rad(C.CUT_EXTEND_ANGLE):
		duration = startup
		linear_weight = smoothstep(deg_to_rad(C.CUT_LINEAR_START),deg_to_rad(C.CUT_LINEAR_END),angle)
		return
	relative = true
	start_position -= skeleton.get_bone_pose_position(hips)
	for k in bones.size():
		rotations[k] = rotations[k] * skeleton.get_bone_pose_rotation(bones[k]).inverse()

func apply(dt: float):
	if elapsed>=duration: return
	elapsed += dt
	var t = smoothstep(0.0,duration,elapsed)
	t = lerpf(t,minf(elapsed/duration,1.0),linear_weight)
	var goal = skeleton.get_bone_pose_position(hips)
	skeleton.set_bone_pose_position(hips,goal + start_position*(1.0-t) if relative else start_position.lerp(goal,t))
	for k in bones.size():
		var index = bones[k]
		var end = skeleton.get_bone_pose_rotation(index)
		var start = rotations[k]*end if relative else rotations[k]
		skeleton.set_bone_pose_rotation(index,start.normalized().slerp(end.normalized(),t).normalized())

# Blender constrains both hands to the grip. Interpolating the shoulders
# independently can separate them between poses. Close that gap with a
# two-link solve, preserving the animated elbow plane and both arm lengths.
const FRONT_PALM = Vector3(-.028,.100,-.004)
const REAR_PALM = Vector3(.028,.100,-.004)
const HILT_AXIS = Vector3(0,.27,.963)
const GRIP_SPACING = .134

func set_rotation(index: int, global: Basis):
	var parent = skeleton.get_bone_parent(index)
	var basis = skeleton.get_bone_global_pose(parent).basis
	skeleton.set_bone_pose_rotation(index,(basis.inverse()*global).orthonormalized().get_rotation_quaternion())

func hold_hilt():
	var right := skeleton.get_bone_global_pose(hand)
	var left := skeleton.get_bone_global_pose(rear)
	var aim := (right.basis*HILT_AXIS).normalized()
	var grip := right*FRONT_PALM-aim*GRIP_SPACING
	if grip.distance_squared_to(left*REAR_PALM)<0.000001: return
	var goal := grip-left.basis*REAR_PALM
	var arm := skeleton.get_bone_global_pose(shoulder)
	var fore := skeleton.get_bone_global_pose(elbow)
	var upper := fore.origin-arm.origin
	var lower := left.origin-fore.origin
	var ray := arm.origin.direction_to(goal)
	var bend := upper.slide(ray).normalized()
	if bend.is_zero_approx(): return
	var dist := clampf(arm.origin.distance_to(goal),absf(upper.length()-lower.length())+.001,upper.length()+lower.length()-.001)
	var along := (dist*dist+upper.length_squared()-lower.length_squared())/(2*dist)
	var adjusted := ray*along + bend*sqrt(maxf(0,upper.length_squared()-along*along))
	var upper_turn := Basis(Quaternion(upper.normalized(),adjusted.normalized()))
	var lower_turn := Basis(Quaternion(lower.normalized(),(ray*dist-adjusted).normalized()))
	set_rotation(shoulder,upper_turn*arm.basis)
	set_rotation(elbow,lower_turn*fore.basis)
	set_rotation(rear,left.basis)
