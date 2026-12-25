extends SceneTree
var game
var failures = 0
var slow_ticks = 0
func check(ok,what):
	print("PASS " if ok else "FAIL ",what)
	if not ok: failures+=1

func input(key,on):
	if on and not Input.is_action_pressed(key): Input.action_press(key)
	elif not on and Input.is_action_pressed(key): Input.action_release(key)

func _initialize():
	for strategy in ["idle","hold","timed","poke","evade"]:
		change_scene_to_file("res://scenes/main.tscn")
		await scene_changed
		game=current_scene
		var h=game.hero
		var w=game.warden
		var broken=false
		var last=""
		var saw_thrust=false
		var poked=false
		var elapsed = 0
		print("Strategy ",strategy)
		for frame in 2700:
			elapsed = frame
			var dodge=w.windup and w.state=="thrust"
			var react=strategy in ["timed","evade"]
			input("move_right",not w.awake)
			if not w.recovering: poked=false
			var poke=strategy=="poke" and w.recovering and not poked and w.open_to_hit()
			if poke: poked=true
			input("guard",strategy=="hold" or (strategy=="poke" and not dodge and not poke) or (react and w.committed and not (strategy=="evade" and dodge)))
			input("attack",poke or (w.stun>0 and (react or strategy=="poke")))
			var sidestep=dodge and strategy in ["evade","poke"] and not w.committed
			input("move_down",sidestep and abs(w.facing.x)>0.6 and w.facing.x<0)
			input("move_up",sidestep and abs(w.facing.x)>0.6 and w.facing.x>0)
			input("move_left",sidestep and abs(w.facing.x)<=0.6 and w.facing.z<0)
			if sidestep and abs(w.facing.x)<=0.6 and w.facing.z>=0: input("move_right",true)
			await physics_frame
			if w.stun: broken=true
			if w.state=="thrust": saw_thrust=true
			if last!=w.state:
				last=w.state
				if strategy=="evade":print(frame," ",last," hp=",h.hp," posture=",snapped(w.posture,.01)," hero=",h.state)
			if strategy=="timed" and saw_thrust and h.hp<100: break
			if strategy=="hold" and saw_thrust and h.hp<100: break
			if h.hp<=0 or w.hp<=0: break
		match strategy:
			"poke":
				slow_ticks=elapsed
				check(w.hp==0 and h.hp>0,"block and poke, tick %s hero hp %s enemy %s"%[elapsed,h.hp,w.hp])
			"idle": check(h.hp<=0,"ignoring attacks lethal once engaged")
			"hold": check(h.hp==72 and w.hp==100,"thrust penetrates held guard hp %s"%h.hp)
			"timed": check(h.hp==72,"thrust penetrates timed guard hp %s"%h.hp)
			"evade": check(elapsed<slow_ticks and saw_thrust and broken and w.hp==0 and h.state=="mortal" and h.hp==100,"deflect, sidestep, break, Mortal Wound | hero %s enemy %s"%[h.hp,w.hp])
		for key in ["attack","guard","move_right","move_down","move_up","move_left"]:input(key,false)
	await create_timer(1).timeout
	print("Failures ",failures)
	quit(failures)
