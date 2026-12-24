extends Node2D
const C = preload("res://scripts/combat/combat_config.gd")
const GOLD = Color("ffcc74")
const RED = Color("ff3838")
const INK = Color("171322")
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
	draw_rect(box,Color("50303a"))
	box.size.x *= clampf(ratio,0,1)
	draw_rect(box,color)

func _draw():
	var game = get_parent()
	var h = game.hero
	label(Vector2(91,564),"H E R O N",16,Color.WHITE)
	bar(Vector2(48,577),222,13,float(h.hp)/h.max_hp,Color("ec4540"))
	bar(Vector2(48,599),222,7,h.posture/C.POSTURE_MAX,GOLD)
	for foe in game.targets:
		if foe.hp<=0: continue
		var at = game.get_node("Camera3D").unproject_position(foe.position+Vector3.UP*2.7)
		at.y = maxf(54,at.y)
		bar(at-Vector2(49,0),98,6,foe.posture/C.POSTURE_MAX,GOLD)
		if foe.stun:
			draw_circle(at-Vector2(0,24),16,INK)
			draw_circle(at-Vector2(0,24),12,RED)
			draw_arc(at-Vector2(0,24),18,0,TAU,32,Color.WHITE,2)
		else:
			label(at-Vector2(0,10),"PRACTICE" if foe.dummy else "WARDEN",13)
	if game.paused or h.hp<=0 or not game.nearest():
		draw_rect(Rect2(0,251,1152,146),Color("151324db"))
		label(Vector2(576,316),"PAUSED" if game.paused else ("FALLEN" if h.hp<=0 else "COURT CLEARED"),33)
		label(Vector2(576,356),"ESC   Resume" if game.paused else "E   Try again",18,Color.WHITE)
