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
func _ready():
	add_child(fx)
	add_child(post)
	post.plant()
	add_child(warden)
	warden.summon()
	add_child(preload("res://scripts/hud.gd").new())
	add_child(hero)
	hero.setup(preload("res://assets/models/heron.glb"),C.PLAYER_START)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--snap="):
			snapshot(arg.trim_prefix("--snap="))
	for side in [-1, 1]:
		wall(8.8 * side, 0, 1, 18)
		wall(0, 8.1 * side, 18, 1)
		for end in [-1, 1]:
			wall(7 * side, 5.6 * end, 1.45, 1.45)
	print("Court ready | 4 walls, 4 lanterns | ", ProjectSettings.get_setting("rendering/renderer/rendering_method"))

func wall(x, z, width, depth):
	var collider = CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = Vector3(width, 3, depth)
	collider.position = Vector3(x, 1, z)
	$GroundBody.add_child(collider)

func snapshot(path):
	for i in 12:
		await RenderingServer.frame_post_draw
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
		get_tree().reload_current_scene()
		return
	if Input.is_action_just_pressed("pause"):
		paused = not paused
	if paused: return
	$Camera3D.h_offset = randf_range(-shake,shake)
	shake = move_toward(shake,0,C.MORTAL_SHAKE/C.HITSTOP_MORTAL_WOUND_FRAMES)
	if freeze:
		freeze -= 1
		return
	post.tick(dt)
	hero.control(dt)
	warden.think(hero,dt)
