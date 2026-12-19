class_name CharacterVisual
extends Node2D
## D56: sprite presentation for one combatant, built entirely on Godot's
## built-in animation systems (CEO direction recorded in D56): each
## combatant's visual state machine is an AnimationTree carrying an
## AnimationNodeStateMachine whose states and transitions mirror the combat
## states, and the clips are AnimationPlayer animations built at load from
## the art package's frames, with the manifest's per-frame durations as the
## value-track timing and its event frames as AnimationPlayer method-call
## tracks that call _on_anim_event here. The manifests (carried into
## visual_data.json beside the frames) remain the timing contract; the
## runtime mechanism is the engine's. No hand-rolled timer or index ever
## advances a frame: this node only travels the state machine from the
## combatant's own state, mirrors the body flash onto the sprite, and
## re-points clips when the facing octant changes.
##
## The host combatant implements _visual_state() -> String (its combat state
## mapped to a visual state name in the data). Reactions (deflect, block,
## hit) ride the host's own strike_resolved signal, gated by the data's
## reaction_states so a committed swing is never interrupted visually.

signal visual_event(event_name: String)

const OCTANTS := ["e", "se", "s", "sw", "w", "nw", "n", "ne"]


static func octant_of(angle: float) -> String:
	return OCTANTS[int(round(rad_to_deg(wrapf(angle, 0.0, TAU)) / 45.0)) % 8]


var _host: Node2D
var _data: Dictionary
var _base_dir := ""
var _scale := 1.0
var _sprite: Sprite2D
var _anim_player: AnimationPlayer
var _tree: AnimationTree
var _sm: AnimationNodeStateMachine
var _playback: AnimationNodeStateMachinePlayback
var _current := ""
var _base_state := ""
var _octant := "s"
var _pending_octant := ""
var _reaction := ""
var _reaction_left := 0.0
var _clip_left := 0.0  # seconds left in the current once clip; INF for loops
var _fx_live: Array = []  # [{node: Sprite2D, left: float}]


static func attach(host: Node2D, data_path: String) -> CharacterVisual:
	var v := CharacterVisual.new()
	v.name = "Visual"
	host.add_child(v)
	v._build(host, data_path)
	return v


func _build(host: Node2D, data_path: String) -> void:
	_host = host
	_base_dir = data_path.get_base_dir()
	var f := FileAccess.open(data_path, FileAccess.READ)
	_data = JSON.parse_string(f.get_as_text())
	_scale = float(_data.get("scale", 1.0))
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite"
	_sprite.scale = Vector2.ONE * _scale
	add_child(_sprite)
	_anim_player = AnimationPlayer.new()
	_anim_player.name = "AnimationPlayer"
	_anim_player.root_node = NodePath("..")
	add_child(_anim_player)
	_build_library()
	_sm = AnimationNodeStateMachine.new()
	var states: Array = _data["clips"].keys()
	for i in states.size():
		var node := AnimationNodeAnimation.new()
		node.animation = _clip_name(states[i], _resolve(states[i], _octant)["facing"])
		_sm.add_node(states[i], node, Vector2((i % 8) * 140.0, (i / 8) * 100.0))
	for a in states:
		for b in states:
			if a != b:
				var tr := AnimationNodeStateMachineTransition.new()
				tr.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_DISABLED
				_sm.add_transition(a, b, tr)
	_tree = AnimationTree.new()
	_tree.name = "AnimationTree"
	_tree.tree_root = _sm
	_tree.anim_player = NodePath("../AnimationPlayer")
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	add_child(_tree)
	_playback = _tree.get("parameters/playback")
	_tree.active = true
	_base_state = _host_visual_state()
	_travel(_base_state, true)
	if _host.has_signal("strike_resolved"):
		_host.strike_resolved.connect(_on_host_resolution)


func _build_library() -> void:
	var lib := AnimationLibrary.new()
	for state in _data["clips"]:
		for facing in _data["clips"][state]:
			var c: Dictionary = _data["clips"][state][facing]
			var anim := Animation.new()
			var total := 0.0
			for d in c["durations_ms"]:
				total += float(d) / 1000.0
			anim.length = total
			anim.loop_mode = Animation.LOOP_LINEAR if c["loop"] == "loop" else Animation.LOOP_NONE
			var tex_track := anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(tex_track, NodePath("Sprite:texture"))
			anim.track_set_interpolation_type(tex_track, Animation.INTERPOLATION_NEAREST)
			anim.value_track_set_update_mode(tex_track, Animation.UPDATE_DISCRETE)
			var off_track := anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(off_track, NodePath("Sprite:offset"))
			anim.track_set_interpolation_type(off_track, Animation.INTERPOLATION_NEAREST)
			anim.value_track_set_update_mode(off_track, Animation.UPDATE_DISCRETE)
			var t := 0.0
			for i in c["frames"].size():
				var fr: Dictionary = c["frames"][i]
				var tex := load(_base_dir + "/" + fr["file"]) as Texture2D
				anim.track_insert_key(tex_track, t, tex)
				anim.track_insert_key(off_track, t, Vector2(0.0, float(fr["h"]) * 0.5 - float(fr["baseline_y"])))
				t += float(c["durations_ms"][i]) / 1000.0
			if not (c["events"] as Dictionary).is_empty():
				var mt := anim.add_track(Animation.TYPE_METHOD)
				anim.track_set_path(mt, NodePath("."))
				for ev in c["events"]:
					for time_ms in c["events"][ev]:
						anim.track_insert_key(mt, float(time_ms) / 1000.0, {"method": &"_on_anim_event", "args": [ev]})
			lib.add_animation(_clip_name(state, facing), anim)
	_anim_player.add_animation_library("", lib)


func _clip_name(state: String, facing: String) -> String:
	return state + "__" + facing


## The clip data a visual state resolves to at a facing: the exact octant
## first, then south (the authored action facing), then any authored facing.
func _resolve(state: String, octant: String) -> Dictionary:
	var facings: Dictionary = _data["clips"].get(state, {})
	if facings.has(octant):
		return {"facing": octant, "clip": facings[octant]}
	if facings.has("s"):
		return {"facing": "s", "clip": facings["s"]}
	for f in facings:
		return {"facing": f, "clip": facings[f]}
	return {"facing": "", "clip": {}}


## Test-facing resolver: true when the state resolves to a real clip with at
## least one frame whose texture loads.
func resolves(state: String, octant: String) -> bool:
	var r := _resolve(state, octant)
	if (r["clip"] as Dictionary).is_empty():
		return false
	for fr in r["clip"]["frames"]:
		if load(_base_dir + "/" + fr["file"]) == null:
			return false
	return true


func current_state() -> String:
	return _current


func current_base_state() -> String:
	return _base_state


func _host_visual_state() -> String:
	if _host != null and _host.has_method("_visual_state"):
		return _host._visual_state()
	return ""


func _travel(state: String, start := false) -> void:
	if state == "" or not _data["clips"].has(state):
		return
	_point(state)
	if start:
		_playback.start(state)
	else:
		_playback.travel(state)
	_current = state
	var r := _resolve(state, _octant)
	var total := 0.0
	for d in r["clip"].get("durations_ms", []):
		total += float(d) / 1000.0
	_clip_left = total if r["clip"].get("loop", "once") != "loop" else INF


func _point(state: String) -> void:
	var node := _sm.get_node(state) as AnimationNodeAnimation
	var want := _clip_name(state, _resolve(state, _octant)["facing"])
	if node != null and node.animation != want:
		node.animation = want


func _repoint_all() -> void:
	for state in _data["clips"]:
		_point(state)


func _physics_process(delta: float) -> void:
	if _host == null or not is_instance_valid(_host):
		return
	# The placeholder nodes retire: the sprite carries the body now. Forced
	# every tick because respawn code re-shows them.
	_suppress("Body")
	_suppress("Sword")
	for n in _data.get("suppress_nodes", []):
		_suppress(n)
	for vname in _data.get("suppress_vars", []):
		var n = _host.get(vname)
		if n is CanvasItem:
			n.visible = false
	var body = _host.get("body")
	if body is CanvasItem:
		_sprite.modulate = body.modulate
	if Hitstop.active():
		_tree.active = false
		return
	_tree.active = true
	_tick_fx(delta)
	var oct := octant_of(_host.facing_angle)
	if oct != _octant:
		if _reaction == "" and _clip_left == INF:
			_octant = oct
			_repoint_all()
			if _current != "":
				_playback.start(_current)
				_clip_left = INF
		else:
			_pending_octant = oct
	var base := _host_visual_state()
	_base_state = base
	if _reaction != "":
		_reaction_left -= delta
		if _reaction_left <= 0.0:
			_reaction = ""
			_apply_pending_octant()
			_travel(base)
		return
	if base != _current:
		_apply_pending_octant()
		_travel(base)
		return
	if _clip_left != INF:
		_clip_left -= delta
		if _clip_left <= 0.0:
			_apply_pending_octant()


func _apply_pending_octant() -> void:
	if _pending_octant != "" and _pending_octant != _octant:
		_octant = _pending_octant
		_pending_octant = ""
		_repoint_all()


func _suppress(node_name: String) -> void:
	var n := _host.get_node_or_null(node_name)
	if n is CanvasItem:
		n.visible = false


func _on_host_resolution(kind: String, _attacker: Combatant, _defender: Combatant) -> void:
	if _reaction != "":
		return
	var reactions: Dictionary = _data.get("reactions", {})
	if not reactions.has(kind):
		return
	if not (_data.get("reaction_states", []) as Array).has(_base_state):
		return
	play_once(reactions[kind])


## Plays a one-shot clip over the base state (a strike reaction, the break
## recovery) and returns to whatever the combat state asks for when it ends.
func play_once(state: String) -> void:
	if not _data["clips"].has(state):
		return
	_travel(state)
	_reaction = state
	var r := _resolve(state, _octant)
	_reaction_left = 0.0
	for d in r["clip"].get("durations_ms", []):
		_reaction_left += float(d) / 1000.0


func _on_anim_event(event_name: String) -> void:
	visual_event.emit(event_name)
	var fx: Dictionary = _data.get("event_fx", {})
	if fx.has(event_name):
		for rel in fx[event_name]:
			var tex := load(_base_dir + "/" + rel) as Texture2D
			if tex == null:
				continue
			var s := Sprite2D.new()
			s.texture = tex
			s.scale = Vector2.ONE * _scale
			s.offset = Vector2(0.0, tex.get_height() * 0.5 - (tex.get_height() - float(_data.get("margin", 34))))
			add_child(s)
			_fx_live.append({"node": s, "left": 0.4})


func _tick_fx(delta: float) -> void:
	for i in range(_fx_live.size() - 1, -1, -1):
		var e: Dictionary = _fx_live[i]
		e["left"] = float(e["left"]) - delta
		var n := e["node"] as Sprite2D
		n.modulate.a = clampf(float(e["left"]) / 0.4, 0.0, 1.0)
		if float(e["left"]) <= 0.0:
			n.queue_free()
			_fx_live.remove_at(i)
