class_name LadderState
## D52: the ladder's run state, held in class statics on the D17/D18 pattern
## (TrainingDummy.retry_phase, Player.kill_streak), so it survives the scene
## swaps the ladder is built from: a travel or a death return replaces the
## whole scene, and only statics carry the run across. A cold start reads
## the pristine defaults below; the suite resets through reset_run().

## The death return point: the last rest point used (its scene and tile),
## or the shipped yard spawn before any rest.
static var return_scene := "res://scenes/main/main.tscn"
static var return_spawn := Vector2(8, 8)
static var return_rest_id := ""
## Spaces whose pack has been cleared, by LadderSpace.space_id.
static var cleared_spaces: Dictionary = {}
static var taksh_defeated := false
static var mahish_defeated := false
## The completion card has been shown; the ladder is complete.
static var complete := false
static var deaths := 0
## Time.get_ticks_msec() at the run's first armed space; 0 = not started.
static var started_msec := 0
## The one-shot carry a travel records and the arriving space applies:
## the player's exact HP and flask charges (posture and Prana never carry).
static var has_carry := false
static var carry_hp := 0.0
static var carry_flask := 0
## The one-shot arrival tile a travel or death return records.
static var has_pending_spawn := false
static var pending_spawn := Vector2.ZERO
## The arriving space opens under a fade-in.
static var fade_in_pending := false


static func reset_run() -> void:
	return_scene = "res://scenes/main/main.tscn"
	return_spawn = Vector2(8, 8)
	return_rest_id = ""
	cleared_spaces = {}
	taksh_defeated = false
	mahish_defeated = false
	complete = false
	deaths = 0
	started_msec = 0
	has_carry = false
	carry_hp = 0.0
	carry_flask = 0
	has_pending_spawn = false
	pending_spawn = Vector2.ZERO
	fade_in_pending = false


static func record_rest(scene: String, tile: Vector2, rest_id: String) -> void:
	return_scene = scene
	return_spawn = tile
	return_rest_id = rest_id


static func is_cleared(space_id: String) -> bool:
	return space_id != "" and bool(cleared_spaces.get(space_id, false))


static func set_cleared(space_id: String) -> void:
	if space_id != "":
		cleared_spaces[space_id] = true


static func boss_defeated(boss_id: String) -> bool:
	match boss_id:
		"taksh":
			return taksh_defeated
		"mahish":
			return mahish_defeated
		_:
			return true


static func set_boss_defeated(boss_id: String) -> void:
	match boss_id:
		"taksh":
			taksh_defeated = true
		"mahish":
			mahish_defeated = true


static func record_carry(hp: float, flask: int) -> void:
	has_carry = true
	carry_hp = hp
	carry_flask = flask
