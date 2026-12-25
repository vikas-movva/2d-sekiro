extends Node2D
const C = preload("res://scripts/combat/combat_config.gd")
const GOLD = Color("ffcc74")
const RED = Color("ff3838")
const INK = Color("171b21")
func _process(_dt):
	queue_redraw()

func label(at,words,size,color=GOLD):
	var font = ThemeDB.fallback_font
	var origin = at-Vector2(font.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x/2,0)
	draw_string_outline(font,origin,words,HORIZONTAL_ALIGNMENT_LEFT,-1,size,5,INK)
	draw_string(font,origin,words,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func bar(at,length,height,ratio,color):
	var box = Rect2(at,Vector2(length,height))
	draw_rect(box.grow(3),INK)
	draw_rect(box,Color("303742"))
	box.size.x *= clampf(ratio,0,1)
	draw_rect(box,color)

func prompts():
	var device = get_parent().pad_id
	if device<0:
		return ["J   Strike      K   Guard      SPACE   Dash      E   Reset","ESC   Resume","E   Try again"]
	var pad = Input.get_joy_name(device).to_lower()
	for brand in ["playstation","dualshock","dualsense","sony","ps4","ps5"]:
		if brand in pad:
			return ["Square   Strike     L1   Guard     Cross   Dash     Triangle   Reset","OPTIONS   Resume","Triangle   Try again"]
	return ["X   Strike      LB   Guard      A   Dash      Y   Reset","START   Resume","Y   Try again"]

func _draw():
	var game = get_parent()
	var h = game.hero
	if game.fx.flare>0:
		var f = game.fx.flare
		var center = game.get_node("Camera3D").unproject_position(game.fx.spark)
		draw_arc(center,68-52*f,0,TAU,64,Color(1,.68,.19,f),5*f,true)
		for i in 8:
			var ray = Vector2.RIGHT.rotated(i*PI/4-.24)
			var side = ray.orthogonal()*5*f
			draw_colored_polygon([center+side,center+ray*f*(96 if i%2==0 else 45),center-side],Color(1,.95,.77,f))
	draw_rect(Rect2(31,540,210,33),Color("171b21cd"))
	label(Vector2(136,564),"PLAYER    HP  %d" % maxi(0,h.hp),16,Color.WHITE)
	bar(Vector2(48,577),222,13,float(h.hp)/h.max_hp,Color("ec4540"))
	bar(Vector2(48,599),222,9,h.posture/C.POSTURE_MAX,GOLD)
	for foe in game.targets:
		if foe.hp<=0: continue
		var at = game.get_node("Camera3D").unproject_position(foe.position+Vector3.UP*2.25)
		at.y = maxf(68,at.y)
		if foe.hostile:
			bar(at-Vector2(49,12),98,8,float(foe.hp)/foe.max_hp,Color("ec4540"))
		bar(at-Vector2(49,0),98,6,foe.posture/C.POSTURE_MAX,GOLD)
		if foe==game.locked:
			var cyan = Color("75fff3")
			var feet = game.get_node("Camera3D").unproject_position(foe.position)
			for side in [-1,1]:
				var edge = at+Vector2(65*side,3)
				var wedge = [edge+Vector2(0,-8),edge+Vector2(-11*side,0),edge+Vector2(0,8)]
				draw_colored_polygon(wedge,cyan)
				draw_polyline([wedge[0],wedge[1],wedge[2],wedge[0]],INK,1.5,true)
				var arc = PackedVector2Array()
				for i in 25:
					var angle = lerpf(-1.18,1.18,i/24.0)
					arc.append(feet+Vector2(47*side*cos(angle),23*sin(angle)))
				draw_polyline(arc,INK,5,true)
				draw_polyline(arc,cyan,2.5,true)
		if foe.hostile and foe.windup and foe.state=="thrust":
			var camera = game.get_node("Camera3D")
			var start = camera.unproject_position(foe.position)
			var end = camera.unproject_position(foe.position+foe.facing*C.THRUST_LENGTH)
			draw_line(start,end,Color("fa143c55"),32,true)
			draw_line(start,end,RED,3,true)
			var center = at-Vector2(0,41)
			draw_colored_polygon([center+Vector2.UP*25,center+Vector2.RIGHT*21,center+Vector2.DOWN*25,center+Vector2.LEFT*21],RED)
			label(center+Vector2(0,11),"!",31,Color.WHITE)
		elif foe.stun:
			draw_circle(at-Vector2(0,36),16,INK)
			draw_circle(at-Vector2(0,36),12,RED)
			draw_arc(at-Vector2(0,36),18,0,TAU,32,Color.WHITE,2)
		else:
			if foe.dummy:
				label(at-Vector2(0,10),"DUMMY",13)
			else:
				var opening = foe.open_to_hit() and (foe.recovering or foe.hesitating or foe.state=="hurt")
				label(at-Vector2(0,20),"OPEN" if opening else "ENEMY   %d"%foe.hp,14,Color("a1ffdc") if opening else Color.WHITE)
	if game.paused or h.hp<=0 or game.warden.hp<=0:
		if game.warden.hp<=0 and game.warden.playback.get_current_play_position()<0.9: return
		draw_rect(Rect2(0,251,1152,146),Color("171b21db"))
		label(Vector2(576,316),"PAUSED" if game.paused else ("DEFEAT" if h.hp<=0 else "WIN"),33)
		label(Vector2(576,356),prompts()[1] if game.paused else prompts()[2],18,Color.WHITE)
		if game.disconnected:
			label(Vector2(576,278),"Controller disconnected",15)
	elif not game.warden.awake:
		draw_rect(Rect2(514,565,502,66),Color("171b21d9"))
		draw_line(Vector2(515,566),Vector2(1015,566),GOLD,1)
		label(Vector2(765,594),prompts()[0],16,Color.WHITE)
		var toggle = "R3" if game.pad_id>=0 else "Q"
		var cycle = "Flick right stick" if game.pad_id>=0 else "Z / C or wheel"
		var hint = toggle+"   Lock on     ·     Approach the enemy to begin"
		if game.locked: hint = toggle+"   Unlock     ·     "+cycle+" to cycle"
		label(Vector2(765,620),hint,15)
