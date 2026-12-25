extends SceneTree
var game
var h
var post
var failures = 0

func check(ok,what):
	print("PASS " if ok else "FAIL ",what)
	if not ok: failures+=1

func steps(n):
	for i in n:
		game._physics_process(1.0/60)

func fresh():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	game=current_scene
	game.set_physics_process(false)
	h=game.hero
	post=game.post

func _initialize():
	for count in [1,11,12,13,17]:
		await fresh()
		Input.action_press("guard")
		steps(count)
		h.receive(post)
		check(h.hp==100 and h.posture==(0 if count<=12 else 18) and post.posture==(30 if count<=12 else 0) and game.freeze==(3 if count<=12 else 2),"guard after %s ticks | hp %s posture %s attacker %s stop %s"%[count,h.hp,h.posture,post.posture,game.freeze])
		Input.action_release("guard")
	await fresh()
	Input.action_press("attack")
	steps(5)
	check(not h.active and post.hp==100,"startup")
	steps(1)
	check(h.active and post.hp==92,"frame 6 active, dummy hp %s"%post.hp)
	steps(6)
	check(not h.active and post.hp==92,"frame 10 closed, no double hit")
	for i in 145:
		steps(1)
		if post.stun or post.hp==0: break
	check(post.stun>0,"dummy broken at %s posture"%post.posture)
	steps(36)
	check(post.hp==0 and game.shake>0,"mortal wound dummy hp %s player %s"%[post.hp,h.position])
	Input.action_release("attack")
	await fresh()
	var start=h.position
	Input.action_press("move_right")
	Input.action_press("dash")
	steps(10)
	check(h.invulnerable,"dash protected")
	steps(1)
	check(not h.invulnerable,"dash exposed")
	steps(h.C.DASH_DURATION_FRAMES-11)
	check(abs(h.position.x-start.x-h.C.DASH_DISTANCE)<.05,"root motion dash %s"%[h.position-start])
	Input.action_release("dash")
	Input.action_release("move_right")
	await fresh()
	h.receive(game.warden)
	Input.action_press("guard")
	steps(1)
	check(h.hp==90 and h.posture==25,"guard after impact cannot reverse hit, hp %s posture %s"%[h.hp,h.posture])
	Input.action_release("guard")
	await fresh()
	h.pressure(50)
	post.pressure(50)
	post.hp=20
	steps(120)
	check(h.posture==50 and post.posture==50,"posture held for two seconds")
	steps(75)
	check(h.posture<post.posture,"high health recovers faster %s vs %s"%[snapped(h.posture,.01),snapped(post.posture,.01)])
	await fresh()
	Input.action_press("guard")
	steps(17)
	h.receive(game.warden)
	steps(12)
	h.receive(game.warden)
	check(h.hp==100 and h.posture==36 and game.warden.posture==0,"holding guard after recoil stays a block")
	Input.action_release("guard")
	await create_timer(0.4).timeout
	print("Failures ",failures)
	quit(failures)
