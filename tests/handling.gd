extends SceneTree
const C = preload("res://scripts/combat/combat_config.gd")
const DT = 1.0/C.FPS
var failures := 0

func check(ok, label):
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures += 1

func grip(actor, clips):
	var pose=actor.pose_blend
	var rig=pose.skeleton
	for key in clips:
		actor.play(key)
		var peak=0.0
		var ticks=30 if key in ["walk","run"] else roundi(actor.player.get_animation(key).length*C.FPS)
		for n in ticks:
			actor.animate(DT)
			var right=rig.get_bone_global_pose(pose.hand)
			var left=rig.get_bone_global_pose(pose.rear)
			var target=right*pose.FRONT_PALM-(right.basis*pose.HILT_AXIS).normalized()*pose.GRIP_SPACING
			peak=maxf(peak,(left*pose.REAR_PALM).distance_to(target))
		check(peak<.005,"%s peak grip gap %.2f mm"%[key,peak*1000])

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var room=current_scene
	room.set_physics_process(false)
	var h=room.hero
	h.target=room.post
	grip(h,["idle","run","guard","deflect","attack1","attack2","attack3","dash","hurt","broken","mortal"])
	grip(room.warden,["idle","walk","combo","return_cut","heavy","single","thrust","hurt","broken"])
	for direction in ["right","left","up","down"]:
		change_scene_to_file("res://scenes/main.tscn")
		await scene_changed
		room=current_scene
		room.set_physics_process(false)
		h=room.hero
		h.position=Vector3.ZERO
		room.warden.position=Vector3.RIGHT*6
		room.locked=room.warden
		h.facing=Vector3.RIGHT
		h.model.rotation.y=PI/2
		await physics_frame
		await physics_frame
		await process_frame
		Input.action_press("move_"+direction)
		Input.action_press("dash")
		var distances=[]
		for tick in C.DASH_DURATION_FRAMES:
			var before=h.position
			h.control(DT)
			distances.append(before.distance_to(h.position))
		var clip=h.tree.tree_root.get_node("dash").animation
		var expected={"right":"dash","left":"dash_back","down":"dash_right","up":"dash_left"}[direction]
		check(clip==expected and abs(h.position.length()-C.DASH_DISTANCE)<.01,"%s distance %.3f"%[clip,h.position.length()])
		check(distances.min()>0 and distances.max()<.19 and distances[0]<.06 and distances[-1]<.05,"%s velocity ramps %.3f to %.3f to %.3f m/tick"%[direction,distances[0],distances.max(),distances[-1]])
		Input.action_release("dash")
		Input.action_release("move_"+direction)
	print("Handling failures ",failures)
	quit(1 if failures else 0)
