extends SceneTree
var saved = {}
func capture(key):
	if saved.has(key): return
	saved[key]=true
	await RenderingServer.frame_post_draw
	print(key," screenshot ",root.get_texture().get_image().save_png("evidence/"+key+".png"))

func _initialize():
	# Movie captures must still draw when the host display is asleep.
	process_frame.connect(func(): RenderingServer.force_draw(false,1.0/60))
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var w=current_scene.warden
	var h=current_scene.hero
	for frame in 700:
		await physics_frame
		if frame==12: capture("arena")
		var dodge=w.windup and w.state=="thrust"
		var keys={"move_right":frame>14 and not w.awake,"guard":w.committed and not dodge,"attack":w.stun>0,"move_down":dodge and not w.committed}
		for key in keys:
			if keys[key] and not Input.is_action_pressed(key):Input.action_press(key)
			if not keys[key] and Input.is_action_pressed(key):Input.action_release(key)
		if w.committed and dodge: capture("peril")
		if w.stun: capture("opening")
		if h.state=="deflect" and h.playback.get_current_play_position()>.045: capture("ring")
		if w.hp<=0:
			print("Live finish tick ",frame," ",h.state," health ",h.hp," enemy ",w.hp)
			await create_timer(1.8).timeout
			quit(0 if h.hp==100 else 1)
			return
	print("FAIL live")
	quit(1)
