extends SceneTree
func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var h=current_scene.hero
	var start=h.position
	Input.action_press("move_right")
	for i in 10:
		await physics_frame
	print("Move ",start," -> ",h.position," clip=",h.playback.get_current_node())
	quit(0 if h.position.x>start.x and h.state=="run" else 1)
