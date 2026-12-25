# Close-up of the real input-driven combo, clear of hitstop and auto-aim.
extends SceneTree

func _initialize():
	# Movie captures must still draw when the host display is asleep.
	process_frame.connect(func(): RenderingServer.force_draw(false,1.0/60))
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var room=current_scene
	var h=room.hero
	h.position=Vector3(-1,0,1)
	h.facing=Vector3(.8,0,.6)
	h.model.rotation.y=atan2(h.facing.x,h.facing.z)
	room.warden.hide()
	room.post.hide()
	for child in room.get_children():
		if child is Node2D: child.hide()
	var camera=room.get_node("Camera3D")
	camera.position+=h.position+Vector3.UP
	camera.size=4.6
	for tick in 130:
		await physics_frame
		if tick==24: Input.action_press("attack")
		if tick==82: Input.action_release("attack")
		if h.active: print(tick," ",h.state)
	quit()
