extends RefCounted

# Blend only the displayed bones. AnimationTree still owns the playhead,
# method events and root motion, even when a reaction interrupts a transition.
var skeleton: Skeleton3D
var hips: int
var bones: Array[int] = []
var rotations: Array[Quaternion] = []
var start_position: Vector3
var elapsed := 0.0
var duration := 0.0

func _init(rig: Skeleton3D):
	skeleton = rig
	hips = rig.find_bone("pelvis")
	for index in rig.get_bone_count():
		if rig.get_bone_name(index)!="root":
			bones.append(index)

func begin(seconds: float):
	duration = seconds
	elapsed = 0
	start_position = skeleton.get_bone_pose_position(hips)
	rotations.clear()
	for index in bones:
		rotations.append(skeleton.get_bone_pose_rotation(index))

func apply(dt: float):
	if elapsed>=duration: return
	elapsed += dt
	var t = smoothstep(0.0,duration,elapsed)
	var goal = skeleton.get_bone_pose_position(hips)
	skeleton.set_bone_pose_position(hips,start_position.lerp(goal,t))
	for k in bones.size():
		var index = bones[k]
		var end = skeleton.get_bone_pose_rotation(index)
		skeleton.set_bone_pose_rotation(index,rotations[k].slerp(end,t))
