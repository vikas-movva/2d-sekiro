extends SceneTree

var failures := 0
const C = preload("res://scripts/combat/combat_config.gd")
const DT = 1.0 / C.FPS

func check(ok, label):
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ",label)

func sample(actor, clip, contact):
	var trail = actor.trail
	var straight = clip in ["thrust","mortal"]
	actor.action(clip)
	var first = 0
	var peak = 0
	for tick in range(1,contact+1):
		actor.animate(DT)
		trail.advance(straight)
		if trail.visible and not first: first = tick
		peak = maxi(peak,trail.outer.size())
	check(first>0 and first<contact and trail.visible and trail.stroke.get_surface_count()==1,
		"%s visible from tick %d through contact %d"%[clip,first,contact])
	var wrist = trail.rig.global_transform*trail.rig.get_bone_global_pose(trail.hand)
	var point = wrist*trail.tip
	check(peak<=C.TRAIL_FRAMES+1 and trail.outer.back().distance_to(point)<0.11,
		"%s follows tip in world space"%clip)
	for i in C.TRAIL_FRAMES+6:
		actor.animate(DT)
		trail.advance(straight)
	check(not trail.visible and trail.stroke.get_surface_count()==0,"%s fades completely"%clip)

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var room=current_scene
	room.set_physics_process(false)
	var h=room.hero
	var trail=h.trail
	check(not room.post.trail and not trail.visible and not room.warden.trail.visible,"no dummy or idle trail")
	for clip in ["run","dash","guard","deflect"]:
		h.play(clip)
		for i in 8:
			h.animate(DT)
			trail.advance(false)
		check(not trail.visible,"no stroke during "+clip)
	for clip in ["attack1","attack2","attack3"]:
		sample(h,clip,C.ATTACK_STARTUP_FRAMES)
	for clip in ["combo","return_cut","single","heavy","thrust"]:
		sample(room.warden,clip,{"combo":18,"return_cut":18,"single":22,"heavy":28,"thrust":30}[clip])
	h.target=room.post
	sample(h,"mortal",C.MORTAL_STARTUP)
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	room=current_scene
	room.set_physics_process(false)
	h=room.hero
	trail=h.trail
	h.action("attack1")
	for i in C.ATTACK_STARTUP_FRAMES: room._physics_process(DT)
	var at_hit=trail.outer.duplicate()
	check(trail.visible and room.freeze>0,"opening hit draws a stroke")
	room._physics_process(DT)
	room.paused=true
	room._physics_process(DT)
	check(trail.outer==at_hit and trail.idle_ticks==0,"hitstop and pause preserve stroke")
	h.action("hurt")
	h.position+=Vector3.RIGHT
	trail.advance(false)
	check(not trail.drawing and trail.outer==at_hit,"interrupt leaves stroke behind")
	print("Trail failures ",failures)
	quit(1 if failures else 0)
