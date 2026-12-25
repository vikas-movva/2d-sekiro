extends RefCounted

# Mix gait cycles at the same phase when movement changes under lock-on.
static func clip(key):
	var node = AnimationNodeAnimation.new()
	node.animation = key
	return node

static func stride(key):
	var space = AnimationNodeBlendSpace2D.new()
	space.sync = true
	space.add_blend_point(clip(key),Vector2.UP,-1,"forward")
	space.add_blend_point(clip(key+"_back"),Vector2.DOWN,-1,"back")
	space.add_blend_point(clip(key+"_left"),Vector2.LEFT,-1,"left")
	space.add_blend_point(clip(key+"_right"),Vector2.RIGHT,-1,"right")
	return space

static func guard():
	var graph = AnimationNodeBlendTree.new()
	graph.add_node("pose",clip("guard"))
	graph.add_node("steps",stride("walk"))
	var mix = AnimationNodeBlend2.new()
	mix.filter_enabled = true
	# Only legs follow movement. Guard posture and method keys run unscaled.
	for bone in ["pelvis","thigh_l","thigh_r","calf_l","calf_r","foot_l","foot_r","ball_l","ball_r"]:
		mix.set_filter_path(NodePath("Rig/Skeleton3D:"+bone),true)
	graph.add_node("legs",mix)
	graph.connect_node("legs",0,"pose")
	graph.connect_node("legs",1,"steps")
	graph.connect_node("output",0,"legs")
	return graph
