extends "res://scripts/fighter.gd"

func plant():
	dummy = true
	max_hp = C.DUMMY_MAX_HEALTH
	hp = max_hp
	facing = Vector3.RIGHT
	setup(C.DUMMY_START)
