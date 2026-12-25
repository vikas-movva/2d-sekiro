extends "res://tests/controller.gd"

func tap(key):
	for down in [true,false]:
		var e = InputEventKey.new()
		e.physical_keycode = key
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	await frames(2)
	var game=current_scene
	var h=game.hero
	button(JOY_BUTTON_RIGHT_STICK,true)
	button(JOY_BUTTON_RIGHT_STICK,false)
	await frames(2)
	check(game.locked==game.post,"R3 selects closest training target")
	axis(JOY_AXIS_RIGHT_X,0.9)
	check(game.locked==game.warden,"right stick cycles to Warden")
	axis(JOY_AXIS_RIGHT_X,0.8)
	check(game.locked==game.warden,"held stick does not repeat")
	axis(JOY_AXIS_RIGHT_X,0)
	axis(JOY_AXIS_RIGHT_X,-1)
	check(game.locked==game.post,"left flick returns to post")
	tap(KEY_Q)
	check(game.locked==null,"Q unlock")
	tap(KEY_Q)
	tap(KEY_Z)
	check(game.locked==game.warden,"previous wraps")
	tap(KEY_C)
	check(game.locked==game.post,"next wraps")
	var wheel = InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	Input.parse_input_event(wheel)
	Input.flush_buffered_events()
	check(game.locked==game.warden,"wheel cycles")
	button(JOY_BUTTON_X,true)
	await frames(8)
	button(JOY_BUTTON_X,false)
	check(h.facing.x>0 and game.post.hp==100,"locked swing ignores closer post behind player")
	await frames(18)
	button(JOY_BUTTON_DPAD_DOWN,true)
	await frames(4)
	check(h.velocity.z>0 and h.facing.x>0,"strafe while tracking")
	var start=h.position
	button(JOY_BUTTON_A,true)
	await frames(h.C.DASH_DURATION_FRAMES+2)
	button(JOY_BUTTON_A,false)
	button(JOY_BUTTON_DPAD_DOWN,false)
	check(h.position.z-start.z>h.C.DASH_DISTANCE-.05 and h.facing.x>0,"side dash preserves target")
	tap(KEY_C)
	game.post.die()
	await frames(2)
	check(game.locked==null,"death clears lock")
	tap(KEY_Q)
	tap(KEY_C)
	check(game.locked==game.warden,"cycling skips dead targets")
	game.paused=true
	tap(KEY_Q)
	check(game.locked==game.warden,"pause prevents selection changes")
	print("Failures ",failures)
	quit(failures)
