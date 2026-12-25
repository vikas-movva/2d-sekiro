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
var old_hand: Quaternion
var relative := false
var linear_weight := 0.0
var elapsed := 0.0
var duration := 0.0

func _init(rig: Skeleton3D):
	skeleton = rig
	hips = rig.find_bone("pelvis")
	hand = rig.find_bone("hand_r")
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
