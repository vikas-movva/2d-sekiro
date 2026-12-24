extends "res://scripts/fighter.gd"
var awake = false
var beat = 0
var windup = false
var committed = false
var recovering = false

func summon():
	hostile = true
	max_hp = C.ENEMY_MAX_HEALTH
	hp = max_hp
	facing = Vector3.LEFT
	setup(preload("res://assets/models/warden.glb"),C.ENEMY_START)

func configure_tracks():
	super()
	var lib = player.get_animation_library("")
	lib.add_animation("return_cut",lib.get_animation("combo").duplicate())
	for i in C.ENEMY_PATTERN.size():
		var key = C.ENEMY_PATTERN[i]
		if i==1: key="return_cut"
		var anim = lib.get_animation(key)
		var start = C.ENEMY_COMBO_STARTUP_FRAMES
		if key=="heavy": start = C.ENEMY_HEAVY_STARTUP_FRAMES
		if key=="thrust": start = C.ENEMY_PERILOUS_STARTUP_FRAMES
		swing(anim,start,C.ENEMY_ACTIVE,C.ENEMY_RECOVERY[i])
		event(anim,start-C.FLASH_LEAD,"commit")

func signal_frame(key):
	super(key)
	match key:
		"commit":
			committed = true
			ink.set_shader_parameter("flash",4.0)
		"open":
			windup = false
			ink.set_shader_parameter("flash",0.0)
		"close":
			committed = false
			recovering = true
		"free":
			recovering = false

func action(clip):
	windup = false
	committed = false
	recovering = false
	ink.set_shader_parameter("flash",0.0)
	super(clip)

func receive(source,perilous=false):
	if windup or active:
		pressure(C.ENEMY_GUARD_COST)
		get_parent().fx.cue("block",position+Vector3.UP)
		get_parent().freeze = C.HITSTOP_HIT_FRAMES
	else:
		super(source,perilous)

func damage():
	match state:
		"heavy": return C.HEAVY_DAMAGE
		"thrust": return C.THRUST_DAMAGE
	return C.ENEMY_ATTACK_DAMAGE

func reaches(other):
	var diff = other.position-position
	if state=="thrust":
		var along = clampf(diff.dot(facing),0,C.THRUST_LENGTH)
		return (diff-facing*along).length()<=C.THRUST_RADIUS
	return diff.length()<=C.ENEMY_RANGE and facing.dot(diff.normalized())>=cos(deg_to_rad(C.ENEMY_HALF_ANGLE))

func think(hero,dt):
	tick(dt)
	var distance = position.distance_to(hero.position)
	awake = awake or distance<C.WAKE_DISTANCE
	if awake and hp>0 and hero.hp>0:
		if not busy:
			facing = position.direction_to(hero.position)
			if distance>C.STRIKE_DISTANCE or (distance<C.BACKSTEP_DISTANCE and not test_move(global_transform,-facing*C.ENEMY_SPEED*dt)):
				velocity = facing*C.ENEMY_SPEED*signf(distance-C.STRIKE_DISTANCE)
				play("walk")
				move_and_slide()
				if get_slide_collision_count() and distance>C.ENEMY_RANGE:
					velocity = facing.cross(Vector3.UP)*C.ENEMY_SPEED
					move_and_slide()
			else:
				var strike = C.ENEMY_PATTERN[beat]
				action("return_cut" if beat==1 else strike)
				beat = (beat+1)%C.ENEMY_PATTERN.size()
				windup = true
				if strike=="thrust": get_parent().fx.cue("danger",position)
		elif windup and not committed and state!="thrust":
			facing = position.direction_to(hero.position)
	animate(dt)
	if active and struck.is_empty() and reaches(hero):
		struck.append(hero)
		hero.receive(self,state=="thrust")
