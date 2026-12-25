extends SceneTree
func _initialize():
	# Movie captures must still draw when the host display is asleep.
	process_frame.connect(func(): RenderingServer.force_draw(false,1.0/60))
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var room=current_scene
	var h=room.hero
	h.position=Vector3(-2,0,3)
	h.facing=Vector3.RIGHT
	h.model.rotation.y=PI/2
	room.warden.hide()
	room.post.hide()
	for child in room.get_children():
		if child is Node2D: child.hide()
	var camera=room.get_node("Camera3D")
	camera.position+=h.position+Vector3.UP+Vector3.RIGHT*1.25
	camera.size=3.7
	for tick in 120:
		await physics_frame
		if tick==18: Input.action_press("dash")
		if tick==21: Input.action_release("dash")
		if tick==54: Input.action_press("guard")
		if tick==77: Input.action_release("guard")
		if tick==82: Input.action_press("attack")
		if tick==86: Input.action_release("attack")
	quit()
