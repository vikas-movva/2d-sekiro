extends SceneTree
const C = preload("res://scripts/combat/combat_config.gd")
var failures = 0
var room
var w
var h

func check(ok, label):
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures+=1

func step(n):
	for i in n: room._physics_process(1.0/C.FPS)

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	room=current_scene
	room.set_physics_process(false)
	h=room.hero
	w=room.warden
	w.position=h.position+Vector3.RIGHT*1.65
	w.facing=Vector3.LEFT
	w.awake=true
	var decisions=[w.choose_attack(1.65),w.choose_attack(1.65,true),w.choose_attack(2.2)]
	w.guard_ticks=6
	decisions.append(w.choose_attack(1.65))
	w.guard_ticks=0
	check(decisions==["combo","single","thrust","heavy"],"approach, flank, range, block: "+str(decisions))
	w.previous_opener = "combo"
	check(w.choose_attack(1.65)!="combo","rematch changes the opener on the same approach")
	w.start_attack("heavy")
	step(6)
	w.receive(h)
	check(w.state=="hurt" and w.hp==92 and not w.windup,"interrupt early heavy")
	var initial=w.position
	step(C.HITSTOP_HIT_FRAMES+C.ENEMY_STAGGER)
	check(w.position.x>initial.x+.08 and not w.busy,"recoil %s"%w.position.distance_to(initial))
	w.receive(h)
	check(w.state=="hurt" and w.hp==84,"second consecutive hit staggers")
	w.receive(h)
	check(w.hp==84,"cannot chain stun indefinitely")
	step(2*C.HITSTOP_HIT_FRAMES+C.ENEMY_STAGGER+1)
	for i in 100:
		if w.committed: break
		step(1)
	w.receive(h)
	check(w.hp==84 and w.committed,"committed attack resists interruption")
	for i in 100:
		if w.recovering: break
		step(1)
	check(w.recovering and w.open_to_hit(),"defense drops in recovery")
	w.receive(h)
	check(w.state=="hurt" and w.hp==76 and not w.recovering,"recovery hit staggers")
	w.pressure(100)
	check(w.stun>0 and w.state=="broken","posture break takes priority over recoil")
	for key in ["return_cut","heavy","single","thrust"]:
		var anim=w.player.get_animation(key)
		var start={"return_cut":18,"heavy":28,"single":22,"thrust":30}[key]
		var window=roundi(anim.length*C.FPS)-start-C.ENEMY_ACTIVE
		check(window>=38,"%s recovery %d ticks"%[key,window])
	print("Exchange failures ",failures)
	quit(1 if failures else 0)
