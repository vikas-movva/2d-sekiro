extends Node3D

const Fighter = preload("res://scripts/fighter.gd")
var hero = Fighter.new()
var post = preload("res://scripts/post.gd").new()
var warden = preload("res://scripts/warden.gd").new()
var fx = preload("res://scripts/effects.gd").new()
var targets = [post,warden]
var freeze = 0
var shake = 0.0
var paused = false
const C = preload("res://scripts/combat/combat_config.gd")
# Remember the last input across room resets, including a reset from the pad.
static var pad_id := -1
static var rematch_opener := ""
var disconnected := false

var locked
var stick_armed := true

func cycle_target(direction):
	if not locked: return
	var living = targets.filter(func(foe): return foe.hp>0)
	if not living.has(locked):
		locked = null
		return
	# Fixed camera, so world X is screen left-to-right.
	living.sort_custom(func(a,b): return a.position.x < b.position.x)
	locked = living[posmod(living.find(locked)+direction,living.size())]

func _input(event):
	if event is InputEventJoypadMotion and event.axis==JOY_AXIS_RIGHT_X:
		if absf(event.axis_value)<=C.CYCLE_RELEASE:
			stick_armed = true
		elif stick_armed and absf(event.axis_value)>=C.CYCLE_FLICK:
			stick_armed = false
			if not paused and locked:
				pad_id = event.device
				cycle_target(1 if event.axis_value>0 else -1)
		return
	if not paused and hero.hp>0 and warden.hp>0:
		if event.is_action_pressed("lock_on"):
			locked = null if locked else (warden if warden.awake else nearest())
		elif event.is_action_pressed("cycle_left"):
			cycle_target(-1)
		elif event.is_action_pressed("cycle_right"):
			cycle_target(1)
	if event is InputEventJoypadMotion:
		if event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			if absf(event.axis_value) < InputMap.action_get_deadzone("move_left"):
				return
		elif not event.is_action_pressed("guard"):
			return
	elif event is InputEventJoypadButton:
		if not event.pressed: return
	elif event is InputEventKey or event is InputEventMouseButton:
		if event.pressed: pad_id = -1
		return
	else:
		return
	pad_id = event.device
	disconnected = false

func connection_changed(device, connected):
	if not connected and device==pad_id:
		pad_id = -1
		stick_armed = true
		if hero.hp>0 and warden.hp>0:
			paused = true
			disconnected = true

func _ready():
	Input.joy_connection_changed.connect(connection_changed)
	add_child(fx)
	add_child(post)
	post.plant()
	add_child(warden)
	warden.summon()
	warden.previous_opener = rematch_opener
	add_child(preload("res://scripts/hud.gd").new())
	add_child(hero)
	hero.facing = C.PLAYER_START.direction_to(C.DUMMY_START)
	hero.setup(C.PLAYER_START)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--snap="):
			snapshot(arg.trim_prefix("--snap="))
	for side in [-1, 1]:
		wall(8.8 * side, 0, 1, 18)
		wall(0, 8.1 * side, 18, 1)
	print("Arena ready | 4 walls, 3 rigs | ", ProjectSettings.get_setting("rendering/renderer/rendering_method"))

func wall(x, z, width, depth):
	var collider = CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = Vector3(width, 3, depth)
	collider.position = Vector3(x, 1, z)
	$GroundBody.add_child(collider)

func snapshot(path):
	for i in 12: await get_tree().process_frame
	RenderingServer.force_draw(false)
	print("Capture ",path," result ",get_viewport().get_texture().get_image().save_png(path))

func nearest():
	var best
	for other in targets:
		if other.hp>0 and (not best or hero.position.distance_to(other.position)<hero.position.distance_to(best.position)):
			best = other
	return best

func execute(target):
	target.hp -= C.MORTAL_WOUND_DAMAGE
	target.die()
	fx.cue("mortal",target.position+Vector3.UP)
	freeze = C.HITSTOP_MORTAL_WOUND_FRAMES
	shake = C.MORTAL_SHAKE

func _physics_process(dt):
	if Input.is_action_just_pressed("interact"):
		if warden.opener: rematch_opener = warden.opener
		get_tree().reload_current_scene()
		return
	if Input.is_action_just_pressed("pause"):
		paused = not paused
		disconnected = false
	if paused: return
	$Camera3D.h_offset = randf_range(-shake,shake)
	shake = move_toward(shake,0,C.MORTAL_SHAKE/C.HITSTOP_MORTAL_WOUND_FRAMES)
	if freeze:
		freeze -= 1
		return
	post.tick(dt)
	if post.state=="hurt" and not post.busy: post.play("idle")
	post.animate(dt)
	hero.control(dt)
	warden.think(hero,dt)
	hero.trail.advance(hero.state=="mortal")
	warden.trail.advance(warden.state=="thrust")
	if locked and (locked.hp<=0 or hero.hp<=0 or warden.hp<=0):
		locked = null
