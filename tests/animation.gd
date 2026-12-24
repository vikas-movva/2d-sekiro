# Exercise the actual AnimationTrees and sample world-space joint continuity.
extends SceneTree
var failures = 0
const DT = 1.0/60
func check(ok, description):
	if not ok: failures+=1
	print("PASS " if ok else "FAIL ",description)

func joints(skeleton):
	var result = PackedVector3Array()
	for i in skeleton.get_bone_count():
		result.append(skeleton.get_bone_global_pose(i).origin)
	return result

func change(a,b):
	var peak=0.0
	for i in a.size(): peak=maxf(peak,a[i].distance_to(b[i]))
	return peak

func test_role(actor, clips):
	var rig=actor.pose_blend.skeleton
	check(actor.tree.active and actor.tree.get_node(actor.tree.anim_player)==actor.player and rig.get_bone_count()==65,"live tree, player and 65 bones")
	var step=0.0
	var peak=0.0
	var states=[]
	actor.animate(DT)
	for key in clips:
		if not actor.player.has_animation(key) or not actor.tree.tree_root.has_node(key):
			check(false,"missing "+key)
			continue
		var outgoing=joints(rig)
		actor.play(key)
		var first=joints(rig)
		step=maxf(step,change(outgoing,first))
		for i in 8:
			actor.animate(DT)
			var next=joints(rig)
			peak=maxf(peak,change(first,next))
			first=next
		states.append(str(actor.playback.get_current_node()))
	check(states==clips,"states "+str(states))
	check(step<.001,"largest joint discontinuity at change %0.6f m"%step)
	print("Peak per-tick travel including weapon-hand attacks %0.3f m"%peak)

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var g=current_scene
	g.set_physics_process(false)
	var h=g.hero
	h.target=g.post
	h.velocity=Vector3.RIGHT*h.C.SPEED
	test_role(h,["idle","run","guard","block","guard","deflect","attack1","attack2","attack3","hurt","broken","dash","idle","mortal","death"])
	test_role(g.warden,["idle","walk","combo","return_cut","heavy","thrust","hurt","broken","death"])
	test_role(g.post,["idle","hurt","broken","death"])
	h.play("guard")
	h.velocity=Vector3.BACK*h.C.SPEED*h.C.GUARD_SPEED
	for i in 10: h.animate(DT)
	var rig=h.pose_blend.skeleton
	var foot=rig.find_bone("foot_r")
	var pos=rig.get_bone_global_pose(foot).origin
	for i in 10: h.animate(DT)
	var moved=pos.distance_to(rig.get_bone_global_pose(foot).origin)
	check(moved>.1,"steps while guarding %0.2f m"%moved)
	print("Animation failures ",failures)
	quit(1 if failures else 0)
