extends SceneTree
func _initialize():
	# Movie captures must still draw when the host display is asleep.
	process_frame.connect(func(): RenderingServer.force_draw(false,1.0/60))
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var room=current_scene
	var h=room.hero
	var w=room.warden
	for frame in 210:
		await physics_frame
		if frame==12: Input.action_press("move_right")
		if w.awake: Input.action_release("move_right")
		if w.committed: Input.action_press("guard")
		if w.recovering:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("evidence/punish.png")
			Input.action_release("guard")
			Input.action_press("attack")
			for i in 14: await physics_frame
			Input.action_release("attack")
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("evidence/stagger.png")
			print("Punish ",w.state," hp ",w.hp)
			var ok=w.state=="hurt" and w.hp==92
			room.set_physics_process(false)
			for node in room.fx.get_children():
				if node is AudioStreamPlayer: node.stop()
				node.queue_free()
			await create_timer(1.2).timeout
			quit(0 if ok else 1)
			return
	quit(1)
