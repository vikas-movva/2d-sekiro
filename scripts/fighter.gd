extends CharacterBody3D
const C = preload("res://scripts/combat/combat_config.gd")
const Footwork = preload("res://scripts/footwork.gd")
var step_direction = Vector2.UP
var model
var blade = StandardMaterial3D.new()
var pose_blend
const SwordTrail = preload("res://scripts/sword_trail.gd")
var trail: SwordTrail
const PLAYER_CLIPS = ["idle","run","attack1","attack2","attack3","guard","block","deflect","dash","dash_back","dash_left","dash_right","hurt","broken","mortal","death"]
const ENEMY_CLIPS = ["idle","walk","combo","return_cut","single","heavy","thrust","hurt","broken","death"]
const DUMMY_CLIPS = ["idle","hurt","broken","death"]
var tree
var playback
var player
var state = ""
var facing = Vector3.RIGHT

func setup(start):
	position = start
	motion_mode = MOTION_MODE_FLOATING
	var body = CollisionShape3D.new()
	body.shape = SphereShape3D.new()
	body.shape.radius = C.BODY_RADIUS
	body.position.y = 0.8
	add_child(body)
	model = preload("res://assets/models/mannequin.glb").instantiate()
	add_child(model)
	var rig = model.get_node("Rig/Skeleton3D")
	pose_blend = preload("res://scripts/pose_blend.gd").new(rig)
	var surface = StandardMaterial3D.new()
	surface.albedo_color = Color("c2c6cc") if dummy else Color("ec6045" if hostile else "389af7")
	surface.roughness = 0.89
	rig.get_node("Mannequin").material_override = surface
	blade.albedo_color = Color("838fa1")
	blade.emission = Color.WHITE
	blade.emission_energy_multiplier = 2.0
	rig.get_node("Blade").material_override = blade
	rig.get_node("Blade").visible = not dummy
	if not dummy:
		trail = SwordTrail.new(rig)
		add_child(trail)
	player = model.get_node("AnimationPlayer")
	configure_tracks()
	var machine = AnimationNodeStateMachine.new()
	for clip in player.get_animation_list():
		if clip.begins_with("walk") or clip.begins_with("run"):
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			continue
		if clip in ["idle","broken"]:
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		machine.add_node(clip,Footwork.guard() if clip=="guard" else Footwork.clip(clip))
	if not dummy:
		var gait = "walk" if hostile else "run"
		machine.add_node(gait,Footwork.stride(gait))
	tree = AnimationTree.new()
	tree.tree_root = machine
	model.add_child(tree)
	tree.anim_player = tree.get_path_to(player)
	tree.root_motion_track = ^"Rig/Skeleton3D:root"
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.callback_mode_method = AnimationMixer.ANIMATION_CALLBACK_MODE_METHOD_IMMEDIATE
	tree.active = true
	playback = tree.get("parameters/playback")
	model.rotation.y = atan2(facing.x,facing.z)
	play("idle")
	tree.advance(0)

func play(clip):
	if state != clip:
		if trail: trail.drawing = false
		if playback.is_playing():
			pose_blend.begin(C.BLEND_FRAMES.get(clip,C.STRIKE_BLEND_FRAMES)/C.FPS)
		state = clip
		playback.start(clip,true)
		tree.advance(0)
		if clip.begins_with("attack") or clip in ["combo","return_cut","single","heavy"]:
			pose_blend.match_cut_entry(0.0 if hostile else C.ATTACK_STARTUP_FRAMES/C.FPS)
		pose_blend.apply(0)

func animate(dt):
	var target = atan2(facing.x,facing.z)
	var turn = angle_difference(model.rotation.y,target)
	model.rotation.y = lerp_angle(model.rotation.y,target,1-exp(-C.TURN_RATE*dt))
	model.rotation.z = lerpf(model.rotation.z,clampf(turn,-1,1)*0.13,0.2)
	var rate = 1.0
	if state in ["walk","run","guard"]:
		var local = velocity.rotated(Vector3.UP,-model.rotation.y)
		var next = Vector2(-local.x,-local.z).normalized()
		if next:
			step_direction = step_direction.lerp(next,1.0-exp(-C.TURN_RATE*dt))
		if state=="guard":
			tree.set("parameters/guard/steps/blend_position",step_direction)
			var amount = tree.get("parameters/guard/legs/blend_amount")
			tree.set("parameters/guard/legs/blend_amount",move_toward(amount,1.0 if next else 0.0,dt*C.TURN_RATE))
		else:
			tree.set("parameters/"+state+"/blend_position",step_direction)
	if state in ["run","walk"]:
		var stride_speed = C.ENEMY_SPEED if hostile else C.SPEED
		rate = clampf(velocity.length()/stride_speed,0.2,1.1)
	tree.advance(dt*rate)
	pose_blend.apply(dt)
	if not dummy and state!="death": pose_blend.hold_hilt()

var hp = C.PLAYER_MAX_HEALTH
var max_hp = hp
var posture = 0.0
var delay = 0.0
var stun = 0
var busy = false
var active = false
var parry = false
var blocking = false
var struck = []
var chain = 0
var grace = 0
var buffer = 0
var cooldown = 0
var invulnerable = false
var travel = 0.0
var dash_dir = Vector3.ZERO
var target
var dummy = false
var hostile = false

# Duplicate the imported clips before adding gameplay events to this rig.
func configure_tracks():
	var source = player.get_animation_library("")
	var library = AnimationLibrary.new()
	var roles = DUMMY_CLIPS if dummy else (ENEMY_CLIPS if hostile else PLAYER_CLIPS)
	var aliases = {"single":"attack1","combo":"attack1","return_cut":"attack2","heavy":"attack3"}
	if dummy: aliases["idle"] = "dummy"
	player.remove_animation_library("")
	player.add_animation_library("",library)
	if not dummy:
		for gait in (["walk"] if hostile else ["walk","run"]):
			for suffix in ["","_left","_right","_back"]:
				library.add_animation(gait+suffix,source.get_animation(gait+suffix).duplicate())
	for clip in roles:
		if clip in ["walk","run"]: continue
		var anim = source.get_animation(aliases.get(clip,clip)).duplicate()
		library.add_animation(clip,anim)
		if clip.begins_with("attack"):
			swing(anim,C.ATTACK_STARTUP_FRAMES,C.ATTACK_ACTIVE_FRAMES,C.ATTACK_RECOVERY_FRAMES)
		match clip:
			"guard":
				event(anim,0,"parry_on")
				event(anim,C.DEFLECT_WINDOW_FRAMES+1,"parry_off")
			"block","deflect": duration(anim,C.PARRY_ANIM_FRAMES)
			"hurt": duration(anim,C.ENEMY_STAGGER if hostile else C.HURT_FRAMES)
			"dash","dash_left","dash_right","dash_back":
				duration(anim,C.DASH_DURATION_FRAMES)
				event(anim,C.DASH_IFRAME_FRAMES+1,"vulnerable")
			"mortal":
				duration(anim,C.MORTAL_STARTUP+C.MORTAL_RECOVERY)
				event(anim,C.MORTAL_STARTUP*0.66,"brush")
				event(anim,C.MORTAL_STARTUP,"finish")
				event(anim,C.MORTAL_STARTUP+1,"lift")

func duration(anim,frames):
	var length = frames/C.FPS
	var ratio = length/anim.length
	for i in anim.get_track_count():
		var keys = range(anim.track_get_key_count(i))
		if ratio>1: keys.reverse()
		for k in keys:
			anim.track_set_key_time(i,k,anim.track_get_key_time(i,k)*ratio)
	anim.length = length
	event(anim,frames,"free")

func swing(anim,start,span,recover,straight=false):
	# Cuts are baked at two samples per original physics tick. Retiming
	# preserves contact and active frames for both roles and custom tuning.
	var wind = maxf(1,start-C.FLASH_LEAD) if hostile else start*0.5
	for track in anim.get_track_count():
		var samples = []
		for k in anim.track_get_key_count(track):
			samples.append([anim.track_get_key_time(track,k)*60,anim.track_get_key_value(track,k)])
		for k in range(samples.size()-1,-1,-1):
			anim.track_remove_key(track,k)
		for sample in samples:
			var frame = sample[0]
			var at = remap(frame,0,6,0,wind)
			if frame>=20:
				at = remap(frame,20,44,start+span,start+span+recover)
			elif frame>=12:
				at = remap(frame,12,20,start,start+span)
			elif frame>=6:
				at = remap(frame,6,12,wind,start)
			anim.track_insert_key(track,at/C.FPS,sample[1])
	anim.length = (start+span+recover)/C.FPS
	event(anim,start+span+recover,"free")
	event(anim,maxf(wind,start-3) if straight else wind,"brush")
	if straight: event(anim,start+1,"lift")
	event(anim,start,"open")
	event(anim,start+span,"close")

func event(anim,frame,key):
	var track = anim.add_track(Animation.TYPE_METHOD)
	anim.track_set_path(track,^"..")
	anim.track_insert_key(track,maxf(0.0001,(frame-0.01)/C.FPS),{"method":&"signal_frame","args":[key]})

func signal_frame(key):
	match key:
		"brush": trail.begin()
		"lift": trail.drawing = false
		"open":
			active = true
			get_parent().fx.cue("swish",position)
		"close":
			active = false
			trail.drawing = false
		"parry_on": parry = true
		"parry_off": parry = false
		"free":
			busy = false
			if state.begins_with("attack"):
				grace = C.COMBO_GRACE
		"vulnerable": invulnerable = false
		"finish": get_parent().execute(target)

func action(clip):
	active = false
	parry = false
	blocking = false
	invulnerable = false
	struck.clear()
	busy = true
	state = ""
	play(clip)

func tick(dt):
	cooldown = maxi(0,cooldown-1)
	grace = maxi(0,grace-1)
	delay -= dt
	if stun>0:
		stun -= 1
		if stun==0:
			posture = 0
			busy = false
			if model: play("idle")
	elif delay<=0:
		var rate = lerpf(C.POSTURE_RECOVERY_RATE_AT_LOW_HEALTH,C.POSTURE_RECOVERY_RATE_AT_FULL_HEALTH,float(hp)/max_hp)
		posture = maxf(0,posture-rate*dt)

func pressure(amount):
	delay = C.POSTURE_RECOVERY_DELAY
	posture = minf(posture+amount,C.POSTURE_MAX)
	if posture>=C.POSTURE_MAX and not stun:
		stun = C.BREAK_FRAMES if hostile or dummy else C.PLAYER_BREAK_FRAMES
		if model: action("broken")
		get_parent().fx.cue("break",position+Vector3.UP)

func die():
	hp = 0
	stun = 0
	collision_layer = 0
	collision_mask = 0
	if model: action("death")

func receive(source,perilous=false):
	if hp<=0 or invulnerable or state=="mortal": return
	var arena = get_parent()
	var point = position+Vector3.UP+position.direction_to(source.position)*C.BODY_RADIUS
	arena.freeze = C.HITSTOP_HIT_FRAMES
	if blocking and not perilous:
		if parry:
			action("deflect")
			arena.freeze = C.HITSTOP_DEFLECT_FRAMES
			source.pressure(C.DEFLECT_POSTURE_DAMAGE_TO_ATTACKER)
			arena.fx.cue("ring",point)
		else:
			action("block")
			pressure(C.BLOCK_POSTURE_COST)
			arena.fx.cue("block",point)
		blocking = not stun
		return
	arena.fx.cue("hit",point)
	hp -= C.ATTACK_DAMAGE if source==arena.hero else source.damage()
	if hp<=0:
		die()
		return
	pressure(C.ENEMY_HIT_COST if hostile else C.HIT_POSTURE_COST)
	if model and not stun:
		action("hurt")

func reaches(other):
	var delta_pos = other.position-position
	return delta_pos.length()<=C.ATTACK_RANGE and facing.dot(delta_pos.normalized())>=cos(deg_to_rad(C.ATTACK_HALF_ANGLE))

func control(dt):
	tick(dt)
	if state in ["block","deflect"] and not Input.is_action_pressed("guard"):
		blocking = false
	var stick = Input.get_vector("move_left","move_right","move_up","move_down")
	var dir = Vector3(stick.x,0,stick.y).normalized()
	if Input.is_action_just_pressed("attack"):
		buffer = C.INPUT_BUFFER
	if not busy and hp>0:
		if dir: facing = dir
		var lock = get_parent().locked
		var near = lock if lock else get_parent().nearest()
		if lock: facing = position.direction_to(lock.position)
		if Input.is_action_just_pressed("dash") and not cooldown:
			dash_dir = dir if dir else facing
			var local = dash_dir.rotated(Vector3.UP,-atan2(facing.x,facing.z))
			var dash_clip = "dash" if local.z>0 else "dash_back"
			if absf(local.x)>absf(local.z):
				dash_clip = "dash_left" if local.x>0 else "dash_right"
			tree.tree_root.get_node("dash").animation = dash_clip
			action("dash")
			travel = C.DASH_DISTANCE
			cooldown = C.DASH_COOLDOWN_FRAMES+C.DASH_DURATION_FRAMES
			invulnerable = true
			get_parent().fx.cue("step",position)
		elif buffer or Input.is_action_pressed("attack"):
			buffer = 0
			if near and near.stun and position.distance_to(near.position)<=C.MORTAL_RANGE:
				target = near
				facing = position.direction_to(target.position)
				travel = maxf(0,position.distance_to(target.position)-C.BODY_RADIUS*2)
				action("mortal")
			else:
				if near and position.distance_to(near.position)<=C.ATTACK_RANGE:
					facing = position.direction_to(near.position)
				chain = chain%C.ATTACK_COMBO_HITS+1 if grace else 1
				action("attack"+str(chain))
		else:
			var held = Input.is_action_pressed("guard")
			if held and not blocking:
				suppress_window = false
				play("guard")
			if not held:
				parry = false
				play("run" if dir else "idle")
			elif state in ["block","deflect"]:
				play("guard")
				# Returning from recoil must not create a fresh parry.
				suppress_window = true
			blocking = held
			if not held: suppress_window = false
			velocity = dir*stick.length()*C.SPEED*(C.GUARD_SPEED if held else 1.0)
			move_and_slide()
	buffer = maxi(0,buffer-1)
	animate(dt)
	if suppress_window: parry = false
	if state in ["dash","mortal"]:
		var travel_dir = dash_dir if state=="dash" else facing
		move_and_collide(travel_dir*tree.get_root_motion_position().z*travel)
	if active:
		for other in get_parent().targets:
			if other.hp>0 and not other in struck and reaches(other):
				struck.append(other)
				other.receive(self)

var suppress_window = false
