class_name LadderSpace
extends Node2D
## D52: one space of the four-rung ladder: its level logic beside ArenaFloor
## (which owns the floor, the hitstop tick and the SFX). The space's Ladder
## node carries the sequence terms as exports (its id, its own scene path,
## its pack and boss node paths) and its LadderMarker children carry the
## exits, rest points and the far bank as data.
##
## Arming: the ladder acts (rest, travel, death return) only in an armed
## space, and a space arms when it is the tree's current scene, which is
## the real game's boot and every production scene swap. Spaces the test
## harness instantiates stay unarmed and perform only the state-driven
## placement of _ready (the arrival, the carry, recorded absences), so the
## suite's fixtures read exactly what a real arrival produces.
##
## travel_override is the test seam for the one production call that leaves
## the process (SceneTree.change_scene_to_file): when set, a travel calls
## it with the target scene path instead.

@export var space_id := ""
@export var own_scene := ""
@export var pack_paths: Array[NodePath] = []
@export var boss_path := NodePath("")
@export var boss_id := ""

var travel_override := Callable()

var _player: Player
var _armed := false
var _traveling := false
var _pack: Array = []
var _boss: Combatant
var _fade_layer: CanvasLayer
var _fade_rect: ColorRect
var _fade_dir := 0  # 1 = fading out, -1 = fading in, 0 = settled
var _fade_alpha := 0.0
var _travel_target := ""
var _death_timer := 0.0
var _rest_inside: Dictionary = {}
var _card: CanvasLayer
var _card_stats: Label


func _ready() -> void:
	_player = get_tree().get_first_node_in_group("player") as Player
	# State-driven placement (inert under a pristine LadderState).
	if LadderState.has_pending_spawn and _player != null:
		var p := LadderState.pending_spawn.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		_player.plane = p
		_player.spawn_plane = p
		_player.position = Iso.to_screen(p)
		_player.reset_physics_interpolation()
		LadderState.has_pending_spawn = false
	if LadderState.has_carry and _player != null:
		_player.hp = LadderState.carry_hp
		_player.flask_charges = LadderState.carry_flask
		_player.posture = 0.0
		_player.prana_charges = 0
		_player.hp_changed.emit(_player.hp, _player.max_hp)
		_player.posture_changed.emit(_player.posture, _player.max_posture, false)
		LadderState.has_carry = false
	for path in pack_paths:
		var member := get_node_or_null(path) as Combatant
		if member == null:
			continue
		if LadderState.is_cleared(space_id):
			member.queue_free()
		else:
			_pack.append(member)
			member.died.connect(_on_pack_member_died)
	if not boss_path.is_empty():
		var boss := get_node_or_null(boss_path) as Combatant
		if boss != null:
			if LadderState.boss_defeated(boss_id):
				boss.queue_free()
			else:
				_boss = boss
				boss.died.connect(_on_boss_died)
	if _player != null:
		_player.died.connect(_on_player_died)
	if _has_farbank():
		_build_card()
	if get_tree().current_scene == get_parent():
		arm()
	if LadderState.fade_in_pending:
		LadderState.fade_in_pending = false
		_ensure_fade()
		_fade_alpha = 1.0
		_fade_dir = -1
		_apply_fade()


## The production arming (see the header): the boot and every real swap
## land here with current_scene already naming this space.
func arm() -> void:
	if _armed:
		return
	_armed = true
	if LadderState.started_msec == 0:
		LadderState.started_msec = Time.get_ticks_msec()


func _physics_process(delta: float) -> void:
	if _fade_dir != 0:
		_fade_alpha = clampf(_fade_alpha + float(_fade_dir) * delta / Cfg.LADDER_FADE_TIME, 0.0, 1.0)
		_apply_fade()
		if _fade_dir > 0 and _fade_alpha >= 1.0:
			_fade_dir = 0
			_do_travel()
		elif _fade_dir < 0 and _fade_alpha <= 0.0:
			_fade_dir = 0
			_apply_fade()
	if not _armed or _traveling or _player == null:
		return
	if _death_timer > 0.0:
		_death_timer -= delta
		if _death_timer <= 0.0:
			_begin_return()
		return
	if _player.dead:
		return
	_check_markers()


func _check_markers() -> void:
	for child in get_children():
		var marker := child as LadderMarker
		if marker == null:
			continue
		var dist := _player.plane.distance_to(marker.tile)
		match marker.kind:
			"rest":
				var inside := dist <= Cfg.LADDER_REST_RADIUS
				var was := bool(_rest_inside.get(marker.get_instance_id(), false))
				if inside and not was:
					_activate_rest(marker)
				_rest_inside[marker.get_instance_id()] = inside
			"exit":
				if dist <= Cfg.LADDER_MARKER_RADIUS and is_exit_open(marker):
					_begin_travel(marker)
					return
			"farbank":
				if dist <= Cfg.LADDER_MARKER_RADIUS and LadderState.mahish_defeated \
						and not LadderState.complete:
					_show_card()
					return


func is_exit_open(marker: LadderMarker) -> bool:
	return marker.gate == "" or LadderState.boss_defeated(marker.gate)


func _activate_rest(marker: LadderMarker) -> void:
	_player.hp = _player.max_hp
	_player.hp_changed.emit(_player.hp, _player.max_hp)
	_player.flask_charges = Cfg.FLASK_CHARGES
	LadderState.record_rest(own_scene, marker.tile, marker.rest_id)


func _begin_travel(marker: LadderMarker) -> void:
	_traveling = true
	LadderState.record_carry(_player.hp, _player.flask_charges)
	LadderState.pending_spawn = marker.arrive_tile
	LadderState.has_pending_spawn = true
	_travel_target = marker.target_scene
	if marker.fade:
		LadderState.fade_in_pending = true
		_ensure_fade()
		_fade_alpha = 0.0
		_fade_dir = 1
		_apply_fade()
	else:
		_do_travel()


func _begin_return() -> void:
	_traveling = true
	_travel_target = LadderState.return_scene
	LadderState.pending_spawn = LadderState.return_spawn
	LadderState.has_pending_spawn = true
	LadderState.has_carry = false  # death is a full reset; nothing carries
	LadderState.fade_in_pending = true
	_ensure_fade()
	_fade_alpha = 0.0
	_fade_dir = 1
	_apply_fade()


func _do_travel() -> void:
	if travel_override.is_valid():
		travel_override.call(_travel_target)
	else:
		get_tree().change_scene_to_file(_travel_target)


func _on_player_died() -> void:
	if not _armed or _traveling:
		return
	LadderState.deaths += 1
	_death_timer = Cfg.LADDER_DEATH_DELAY


func _on_pack_member_died() -> void:
	for member in _pack:
		if not (member as Combatant).dead:
			return
	LadderState.set_cleared(space_id)


func _on_boss_died() -> void:
	LadderState.set_boss_defeated(boss_id)


# -- the fade -----------------------------------------------------------------

func _ensure_fade() -> void:
	if _fade_layer != null:
		return
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 20
	add_child(_fade_layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0, 0, 0, 0)
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_layer.add_child(_fade_rect)


func _apply_fade() -> void:
	if _fade_rect == null:
		return
	_fade_rect.visible = _fade_alpha > 0.0
	var c := _fade_rect.color
	c.a = _fade_alpha
	_fade_rect.color = c


# -- the completion card --------------------------------------------------------

func _has_farbank() -> bool:
	for child in get_children():
		var marker := child as LadderMarker
		if marker != null and marker.kind == "farbank":
			return true
	return false


func _build_card() -> void:
	_card = CanvasLayer.new()
	_card.layer = 10
	_card.visible = false
	add_child(_card)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var vbox := VBoxContainer.new()
	center.add_child(vbox)
	var title := Label.new()
	title.text = "The ford is open. The road runs through."
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var rungs := Label.new()
	rungs.text = "Katha, the Lesson Effigy\nThe road\nTaksh, the Coiled Warden\nMahish, the Buffalo King"
	rungs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(rungs)
	_card_stats = Label.new()
	_card_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_card_stats)
	var hint := Label.new()
	hint.text = "Attack to continue."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)


func _show_card() -> void:
	LadderState.complete = true
	var secs := 0
	if LadderState.started_msec > 0:
		secs = int((Time.get_ticks_msec() - LadderState.started_msec) / 1000)
	_card_stats.text = "Deaths: %d\nTime: %d:%02d" % [LadderState.deaths, secs / 60, secs % 60]
	_card.visible = true


func is_card_visible() -> bool:
	return _card != null and _card.visible


func dismiss_card() -> void:
	if _card != null:
		_card.visible = false


func _input(event: InputEvent) -> void:
	if is_card_visible() and event.is_action_pressed("attack"):
		get_viewport().set_input_as_handled()
		dismiss_card()
