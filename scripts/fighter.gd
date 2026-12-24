extends CharacterBody3D
const C = preload("res://scripts/combat/combat_config.gd")
var model
var ink = ShaderMaterial.new()
var tree = AnimationTree.new()
var playback
var player
var state = ""
var facing = Vector3.RIGHT

func setup(source, start):
	position = start
	motion_mode = MOTION_MODE_FLOATING
	var body = CollisionShape3D.new()
	body.shape = SphereShape3D.new()
	body.shape.radius = C.BODY_RADIUS
	body.position.y = 0.8
	add_child(body)
	model = source.instantiate()
	add_child(model)
	ink.shader = preload("res://scripts/ink.gdshader")
	ink.set_shader_parameter("lacquer",preload("res://assets/textures/lacquer.png"))
	for m in model.find_children("*","MeshInstance3D",true,false):
		m.material_override = ink
	player = model.get_node("AnimationPlayer")
	var machine = AnimationNodeStateMachine.new()
	for clip in player.get_animation_list():
		if clip in ["idle","run","walk","guard","broken"]:
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		var node = AnimationNodeAnimation.new()
		node.animation = clip
		machine.add_node(clip,node)
	tree.tree_root = machine
	model.add_child(tree)
	tree.anim_player = tree.get_path_to(player)
	tree.root_motion_track = ^"Rig/Skeleton3D:Root"
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.callback_mode_method = AnimationMixer.ANIMATION_CALLBACK_MODE_METHOD_IMMEDIATE
	tree.active = true
	playback = tree.get("parameters/playback")
	model.rotation.y = atan2(facing.x,facing.z)
	play("idle")
	tree.advance(0)

func play(clip):
	if state != clip:
		state = clip
		playback.start(clip,true)

func animate(dt):
	var target = atan2(facing.x,facing.z)
	var turn = angle_difference(model.rotation.y,target)
	model.rotation.y = lerp_angle(model.rotation.y,target,1-exp(-C.TURN_RATE*dt))
	model.rotation.z = lerpf(model.rotation.z,clampf(turn,-1,1)*0.13,0.2)
	tree.advance(dt)

func control(dt):
	var stick = Input.get_vector("move_left","move_right","move_up","move_down")
	var dir = Vector3(stick.x,0,stick.y).normalized()
	if dir:
		facing = dir
	play("run" if dir else "idle")
	velocity = dir*C.SPEED
	move_and_slide()
	animate(dt)
