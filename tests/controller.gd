extends SceneTree
var failures = 0

func check(ok, what):
	print("PASS " if ok else "FAIL ",what)
	if not ok: failures+=1

func button(index,down):
	var event = InputEventJoypadButton.new()
	event.device = 1
	event.button_index = index
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func axis(index,value):
	var event = InputEventJoypadMotion.new()
	event.device = 1
	event.axis = index
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func frames(n):
	for i in n: await physics_frame

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	await frames(2)
	var game=current_scene
	var h=game.hero
	var start=h.position
	axis(JOY_AXIS_LEFT_X,0.12)
	await frames(3)
	check(h.position==start and game.pad_id<0,"ignore drift")
	axis(JOY_AXIS_LEFT_X,0.55)
	await frames(5)
	var slow=h.velocity.length()
	axis(JOY_AXIS_LEFT_X,1)
	await frames(3)
	check(slow>0 and slow<h.velocity.length() and game.pad_id==1,"analog speed %s to %s on pad 1"%[slow,h.velocity.length()])
	axis(JOY_AXIS_LEFT_X,0)
	button(JOY_BUTTON_DPAD_LEFT,true)
	await frames(6)
	check(h.velocity.x<0,"D-pad left")
	button(JOY_BUTTON_DPAD_LEFT,false)
	button(JOY_BUTTON_LEFT_SHOULDER,true)
	await frames(3)
	h.receive(game.post)
	check(game.post.posture==30 and h.hp==100,"LB deflection")
	button(JOY_BUTTON_LEFT_SHOULDER,false)
	await frames(14)
	axis(JOY_AXIS_TRIGGER_RIGHT,1)
	await frames(16)
	h.receive(game.post)
	check(h.posture==18 and h.hp==100,"RT held guard")
	axis(JOY_AXIS_TRIGGER_RIGHT,0)
	await frames(14)
	button(JOY_BUTTON_B,true)
	await frames(2)
	check(h.state=="dash" and h.invulnerable,"B dash")
	button(JOY_BUTTON_B,false)
	button(JOY_BUTTON_START,true)
	await frames(3)
	check(game.paused,"Start pause")
	button(JOY_BUTTON_START,false)
	await frames(2)
	button(JOY_BUTTON_START,true)
	await frames(2)
	check(not game.paused,"Start resume")
	button(JOY_BUTTON_START,false)
	game.connection_changed(1,false)
	check(game.paused and game.disconnected,"pause on disconnect")
	button(JOY_BUTTON_Y,true)
	await frames(5)
	button(JOY_BUTTON_Y,false)
	check(current_scene.hero.position==start and not current_scene.paused,"Y restart")
	button(JOY_BUTTON_X,true)
	await frames(140)
	button(JOY_BUTTON_X,false)
	check(current_scene.post.hp==0,"X combo and Mortal Wound")
	print("Failures ",failures)
	quit(failures)
