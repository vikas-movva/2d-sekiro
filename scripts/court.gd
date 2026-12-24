extends Node3D

const Fighter = preload("res://scripts/fighter.gd")
var hero = Fighter.new()
func _ready():
	add_child(hero)
	hero.setup(preload("res://assets/models/heron.glb"),CombatConfig.PLAYER_START)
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

func _physics_process(dt):
	hero.control(dt)
