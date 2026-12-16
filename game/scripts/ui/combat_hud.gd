class_name CombatHud
extends CanvasLayer
## Duel HUD: player HP / posture bars (top-left), a LOCKED tag while the player
## has a lock-on target, a center feedback flash (DEFLECT / MIKIRI / POSTURE
## BREAK / DEATHBLOW), the controls line, and the D11 pause overlay (its own
## script, the one node here that keeps processing while paused). Binds at
## runtime to whatever combatants are in the tree, in any spawn order
## (re-checked whenever a node is added).
## Feel pass v2 (D12): the posture bar fills and drains over
## Cfg.POSTURE_TWEEN_TIME (ease-out) toward the true value instead of snapping
## (HP stays instant), flashes white on a posture break, and a small chain
## count under the feedback shows the live deflect chain from step 2 on.

const INSTRUCTIONS_TEXT := "WASD move, mouse aims | J/LMB attack | K/RMB deflect (press on the beat = deflect, a late press blocks) | L/Shift dash | Q/MMB lock-on | Esc/View pause | R/Start reset"
const FEEDBACK_TIME := 0.3
## A flash already on screen is only replaced by an equal or more important one,
## so a deflect that breaks the posture reads POSTURE BREAK, not DEFLECT.
const FEEDBACK_PRIORITY := {"DEFLECT": 0, "MIKIRI": 0, "POSTURE BREAK": 1, "DEATHBLOW": 2}
const BAR_WIDTH := 160.0
const POSTURE_WARN_FRAC := 0.8
const POSTURE_WARN_MODULATE := Color(1.0, 0.15, 0.1)
const POSTURE_BREAK_FLASH := 0.25  # seconds the posture bar flashes white on a break
const CHAIN_FADE := 0.3             # the chain count fades over the window's last stretch

@onready var hp_fill: ColorRect = %HpFill
@onready var posture_fill: ColorRect = %PostureFill
@onready var locked_label: Label = %Locked
@onready var feedback_label: Label = %Feedback
@onready var chain_label: Label = %Chain
@onready var instructions: Label = %Instructions

var player: Combatant = null
var bound_enemy_ids: Array[int] = []   # instance ids of enemies already wired
var feedback_time := 0.0
var feedback_priority := -1
## Feel pass v2: the posture bar's VISUAL fraction eases from posture_from toward
## the true fraction over posture_tween_t (0..1); posture_frac_true and
## posture_flash_time are the immediate, Cfg-accurate reads.
var posture_shown := 0.0
var posture_from := 0.0
var posture_tween_t := 1.0
var posture_frac_true := 0.0
var posture_flash_time := 0.0


func _ready() -> void:
	instructions.text = INSTRUCTIONS_TEXT
	feedback_label.visible = false
	chain_label.visible = false
	locked_label.visible = false
	get_tree().node_added.connect(_on_node_added)
	_bind_all.call_deferred()


func _process(delta: float) -> void:
	if feedback_time > 0.0:
		feedback_time = maxf(0.0, feedback_time - delta)
		feedback_label.self_modulate.a = clampf(feedback_time / FEEDBACK_TIME, 0.0, 1.0)
		feedback_label.visible = feedback_time > 0.0
		if feedback_time <= 0.0:
			feedback_priority = -1
	locked_label.visible = is_instance_valid(player) and player.get("lock_on_target") != null
	_tick_posture_bar(delta)
	_tick_chain_label()


func _on_node_added(_node: Node) -> void:
	_bind_all.call_deferred()


## Wires the first node in group "player" and every node in group "enemies".
func _bind_all() -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Combatant
		if player != null:
			player.hp_changed.connect(_on_player_hp_changed)
			player.posture_changed.connect(_on_player_posture_changed)
			player.posture_broken.connect(_on_player_posture_broken)
			player.strike_resolved.connect(_on_strike_resolved)
			_on_player_hp_changed(player.hp, player.max_hp)
			_on_player_posture_changed(player.posture, player.max_posture, player.broken)
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Combatant
		if enemy == null or bound_enemy_ids.has(enemy.get_instance_id()):
			continue
		bound_enemy_ids.append(enemy.get_instance_id())
		enemy.posture_broken.connect(_on_enemy_posture_broken)
		enemy.died.connect(_on_enemy_died)

# -- bars ---------------------------------------------------------------------

func _on_player_hp_changed(hp: float, max_hp: float) -> void:
	hp_fill.size.x = BAR_WIDTH * _frac(hp, max_hp)  # HP stays instant


## The true value lands at once (posture_frac_true, the warn colour); only the
## drawn length eases, from whatever is shown now toward it (feel pass v2).
func _on_player_posture_changed(posture: float, max_posture: float, _broken: bool) -> void:
	posture_frac_true = _frac(posture, max_posture)
	posture_from = posture_shown
	posture_tween_t = 0.0
	_refresh_posture_modulate()


## Feel pass v2: a posture break flashes the bar white for POSTURE_BREAK_FLASH.
func _on_player_posture_broken() -> void:
	posture_flash_time = POSTURE_BREAK_FLASH
	_refresh_posture_modulate()


func _tick_posture_bar(delta: float) -> void:
	if posture_flash_time > 0.0:
		posture_flash_time = maxf(0.0, posture_flash_time - delta)
		if posture_flash_time <= 0.0:
			_refresh_posture_modulate()  # back to the warn colour the moment the flash ends
	if posture_tween_t < 1.0:
		posture_tween_t = minf(1.0, posture_tween_t + delta / Cfg.POSTURE_TWEEN_TIME)
		var k := 1.0 - pow(1.0 - posture_tween_t, 2.0)  # ease-out
		posture_shown = lerpf(posture_from, posture_frac_true, k)
		posture_fill.size.x = BAR_WIDTH * posture_shown


## Flash white while a break flash runs, else the instant warn rule (unchanged).
func _refresh_posture_modulate() -> void:
	if posture_flash_time > 0.0:
		posture_fill.modulate = Color.WHITE
	else:
		posture_fill.modulate = POSTURE_WARN_MODULATE if posture_frac_true > POSTURE_WARN_FRAC else Color.WHITE


func _frac(value: float, maximum: float) -> float:
	return clampf(value / maximum, 0.0, 1.0) if maximum > 0.0 else 0.0


## Feel pass v2: the small deflect chain count ("DEFLECT x3") shows from the
## second deflect of a chain and fades as the chain window runs out.
func _tick_chain_label() -> void:
	# get(): the HUD binds whatever node is in group "player"; only the Player carries the chain.
	var chain_v: Variant = player.get("deflect_chain") if is_instance_valid(player) else null
	var chain: int = chain_v if chain_v is int else 0
	if chain < 2:
		chain_label.visible = false
		return
	chain_label.text = "DEFLECT x%d" % chain
	var since_v: Variant = player.get("deflect_chain_time")
	var since: float = since_v if since_v is float else 0.0
	chain_label.self_modulate.a = clampf((Cfg.DEFLECT_CHAIN_WINDOW - since) / CHAIN_FADE, 0.0, 1.0)
	chain_label.visible = true

# -- center feedback ----------------------------------------------------------

func _on_strike_resolved(kind: String, _attacker, defender) -> void:
	if defender != player:
		return
	if kind == "deflect":
		_show_feedback("DEFLECT", Color.WHITE)
	elif kind == "mikiri":
		_show_feedback("MIKIRI", Color.WHITE)  # moveset v1: the stomp earns its own callout


func _on_enemy_posture_broken() -> void:
	_show_feedback("POSTURE BREAK", Color.YELLOW)


func _on_enemy_died() -> void:
	_show_feedback("DEATHBLOW", Color.RED)


## Puts the text up at full alpha; _process fades it out over FEEDBACK_TIME.
func _show_feedback(text: String, color: Color) -> void:
	var priority: int = FEEDBACK_PRIORITY.get(text, 0)
	if feedback_time > 0.0 and priority < feedback_priority:
		return  # a more important flash is still showing
	feedback_priority = priority
	feedback_label.text = text
	feedback_label.modulate = color
	feedback_label.self_modulate = Color.WHITE
	feedback_label.visible = true
	feedback_time = FEEDBACK_TIME
