# Measure the rendered blade in rig space. Gameplay never uses this geometry.
extends SceneTree
var failures = 0
func check(ok, description):
	print("PASS " if ok else "FAIL ",description)
	if not ok: failures+=1

func sample(actor, clips, contacts):
	var rig=actor.pose_blend.skeleton
	var hand=rig.find_bone("hand_r")
	var foot=rig.find_bone("foot_l")
	var pelvis=rig.find_bone("pelvis")
	var toe=rig.find_bone("ball_r")
	var inverse=rig.get_bone_global_rest(hand).affine_inverse()
	var end=Vector3.ZERO
	var vertices=rig.get_node("Blade").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var span=0.0
	for vertex in vertices:
		for other in vertices: span=maxf(span,vertex.distance_to(other))
		var local=inverse*vertex
		if local.length()>end.length(): end=local
	var height=rig.get_node("Mannequin").mesh.get_aabb().size.y
	check(absf(span-1.13)<.01 and span/height<.65,"%s sword %.3f m, actor %.3f m"%[clips[0],span,height])
	var previous=rig.get_bone_global_pose(hand)*end
	var planted=rig.get_bone_global_pose(foot).origin
	var pivot=rig.get_bone_global_pose(toe).origin
	var hip=rig.get_bone_global_pose(pelvis).origin
	for clip in clips:
		actor.action(clip)
		var peak=0.0
		var drift=0.0
		var shift=0.0
		var contact=0
		var ticks=roundi(actor.player.get_animation(clip).length*60)
		for tick in range(1,ticks+1):
			actor.animate(1.0/60)
			var tip=rig.get_bone_global_pose(hand)*end
			peak=maxf(peak,previous.distance_to(tip))
			drift=maxf(drift,planted.distance_to(rig.get_bone_global_pose(foot).origin))
			drift=maxf(drift,pivot.distance_to(rig.get_bone_global_pose(toe).origin))
			shift=maxf(shift,hip.distance_to(rig.get_bone_global_pose(pelvis).origin))
			if actor.active and not contact:
				contact=tick
				# Check extension independently of sword length.
				var wrist=rig.get_bone_global_pose(hand).origin
				var extended=wrist.z>.45 and wrist.direction_to(tip).z>.95
				check(tick==contacts[clip] and absf(tip.x)<.35 and extended,"%s contact at tick %d, tip %s"%[clip,tick,tip.snapped(Vector3.ONE*.01)])
			previous=tip
		check(contact>0 and peak<1.0,"%s peak tip movement %.3f m/tick"%[clip,peak])
		check(drift<.01 and shift>.1,"%s foot drift %.4f m, hip travel %.3f m"%[clip,drift,shift])

	if actor.hostile: return
	# Delayed taps start from a different weapon orientation than held input.
	actor.velocity=Vector3.RIGHT*actor.C.SPEED
	for start in ["idle","run","guard","deflect"]:
		for clip in clips:
			actor.play(start)
			for tick in (7 if start=="deflect" else 14): actor.animate(1.0/60)
			previous=rig.get_bone_global_pose(hand)*end
			actor.action(clip)
			var peak=0.0
			for tick in contacts[clip]:
				actor.animate(1.0/60)
				var tip=rig.get_bone_global_pose(hand)*end
				peak=maxf(peak,previous.distance_to(tip))
				previous=tip
			check(actor.active and peak<1.0,"%s to %s startup peak %.3f m/tick"%[start,clip,peak])

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	current_scene.set_physics_process(false)
	sample(current_scene.hero,["attack1","attack2","attack3"],{"attack1":6,"attack2":6,"attack3":6})
	sample(current_scene.warden,["combo","return_cut","heavy"],{"combo":18,"return_cut":18,"heavy":28})
	print("Swing failures ",failures)
	quit(1 if failures else 0)
