extends "res://scripts/fighter.gd"
var awake = false
var last_attack := ""
var previous_opener := ""
var opener := ""
var follow_up := false
var thrust_wait := 0
var pressure_ticks := 0
var guard_ticks := 0
var hesitating := 0
var stagger_hits := 0
var recoil := Vector3.ZERO
var exchange := 0
var windup = false
var committed = false
var recovering = false

func open_to_hit():
	return not stun and not committed and not active and stagger_hits<C.STAGGER_LIMIT

func summon():
	hostile = true
	max_hp = C.ENEMY_MAX_HEALTH
	hp = max_hp
	facing = Vector3.LEFT
	setup(C.ENEMY_START)

func configure_tracks():
	super()
	var lib = player.get_animation_library("")
	for key in C.ENEMY_RECOVERY:
		var anim = lib.get_animation(key)
		var start = C.ENEMY_COMBO_STARTUP_FRAMES
		if key=="single": start = C.ENEMY_SINGLE_STARTUP_FRAMES
		if key=="heavy": start = C.ENEMY_HEAVY_STARTUP_FRAMES
		if key=="thrust": start = C.ENEMY_PERILOUS_STARTUP_FRAMES
		swing(anim,start,C.ENEMY_ACTIVE,C.ENEMY_RECOVERY[key],key=="thrust")
		event(anim,start-C.FLASH_LEAD,"commit")

func signal_frame(key):
	super(key)
	match key:
		"commit":
			committed = true
			blade.emission_enabled = true
		"open":
			windup = false
			blade.emission_enabled = false
		"close":
			committed = false
			stagger_hits = 0
			recovering = not follow_up

func action(clip):
	if clip in ["hurt","broken","death"]:
		follow_up = false
		if clip=="broken": stagger_hits = 0
	windup = false
	committed = false
	recovering = false
	blade.emission_enabled = false
	super(clip)

func receive(source,perilous=false):
	if hp<=0 or stun: return
	if not open_to_hit():
		pressure(C.ENEMY_GUARD_COST)
		get_parent().fx.cue("block",position+Vector3.UP)
		get_parent().freeze = C.HITSTOP_HIT_FRAMES
	else:
		follow_up = false
		hesitating = 0
		stagger_hits += 1
		recoil = source.position.direction_to(position)*C.STAGGER_PUSH
		super(source,perilous)
		if stun: stagger_hits = 0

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

# Decide at the start of an exchange from observed behavior. Once the
# warning starts the move and its commitment frame cannot change.
func choose_attack(distance,flanking=false):
	var choice = preferred_attack(distance,flanking)
	if exchange==0 and choice==previous_opener:
		# Vary the first exchange on a room retry, even on the same approach.
		if choice=="combo": return "heavy" if not flanking else "single"
		if choice=="thrust": return "heavy"
		if choice=="heavy": return "single"
		return "combo"
	return choice

func preferred_attack(distance,flanking):
	if follow_up: return "return_cut"
	if not thrust_wait and (guard_ticks>=C.ENEMY_HESITATION or distance>C.STRIKE_DISTANCE or pressure_ticks>0 or posture>=2*C.DEFLECT_POSTURE_DAMAGE_TO_ATTACKER):
		return "thrust"
	if (flanking or pressure_ticks>0) and last_attack!="single": return "single"
	if guard_ticks and last_attack!="heavy": return "heavy"
	if last_attack=="combo": return "heavy" if exchange%2 else "single"
	if last_attack=="heavy" and exchange%3: return "single"
	if last_attack=="thrust" and exchange%2: return "heavy"
	return "combo"

func start_attack(key):
	if not follow_up:
		if exchange==0: opener = key
		exchange += 1
		last_attack = key
		thrust_wait = C.ENEMY_THRUST_COOLDOWN if key=="thrust" else maxi(thrust_wait-1,0)
	follow_up = key=="combo"
	action(key)
	windup = true
	if key=="thrust": get_parent().fx.cue("danger",position)

func think(hero,dt):
	tick(dt)
	var distance = position.distance_to(hero.position)
	awake = awake or distance<C.WAKE_DISTANCE
	if awake and hp>0 and hero.hp>0:
		guard_ticks = guard_ticks+1 if hero.blocking else 0
		pressure_ticks = C.ENEMY_PRESSURE_WINDOW if hero.active else maxi(pressure_ticks-1,0)
		if state=="hurt" and busy:
			var portion = recoil*C.STAGGER_DECELERATION
			move_and_collide(portion)
			recoil -= portion
		if not busy:
			if recovering:
				recovering = false
				if last_attack=="heavy" or (pressure_ticks and last_attack!="thrust"):
					hesitating = C.ENEMY_HESITATION
			facing = position.direction_to(hero.position)
			var can_thrust = not thrust_wait and distance<=C.ENEMY_THRUST_DISTANCE and exchange>0
			if follow_up and distance>C.ENEMY_RANGE: follow_up = false
			if hesitating>0:
				hesitating -= 1
				velocity = Vector3.ZERO
				play("idle")
			elif not follow_up and ((distance>C.STRIKE_DISTANCE and not can_thrust) or (distance<C.BACKSTEP_DISTANCE and not test_move(global_transform,-facing*C.ENEMY_SPEED*dt))):
				velocity = facing*C.ENEMY_SPEED*signf(distance-C.STRIKE_DISTANCE)
				play("walk")
				move_and_slide()
				if get_slide_collision_count() and distance>C.ENEMY_RANGE:
					velocity = facing.cross(Vector3.UP)*C.ENEMY_SPEED
					move_and_slide()
			else:
				velocity = Vector3.ZERO
				var lateral = absf(hero.velocity.dot(facing.cross(Vector3.UP)))
				start_attack(choose_attack(distance,lateral>C.SPEED*0.5))
		elif windup and not committed and state!="thrust":
			facing = position.direction_to(hero.position)
	animate(dt)
	if active and struck.is_empty() and reaches(hero):
		struck.append(hero)
		hero.receive(self,state=="thrust")
