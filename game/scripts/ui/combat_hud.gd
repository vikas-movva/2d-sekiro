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
## Feel pass v3 (D13): the HP bar gains a dark-red damage-lag ghost (holds
## Cfg.HUD_GHOST_HOLD, then eases to the true value over Cfg.HUD_GHOST_EASE),
## and the deathblow fires a full-screen flash through flash_screen().
## Feel pass v4 (D14): the player's death beat lives here - player.died fires a
## "DEFEAT" callout, the "death" shake tier, the "player_death" cue and a red
## screen flash (flash_screen takes a tint now, white by default). The bar /
## ghost / feedback / flash ticks run in _physics_process so --fixed-fps makes
## them deterministic.
## Feel pass v6 (D16): a teaching prompt label (top center, built in _ready
## like the screen flash) shows the dummy's phase_prompt() for the live
## teaching phase and retires as the phases advance; phase 5's completion
## line fades after Cfg.TEACH_COMPLETE_TIME. The DEATHBLOW feedback callout
## moves from red to the white-hot payoff tone (DEATHBLOW_FEEDBACK_COLOR):
## red is enemy danger only (D15), and the payoff no longer borrows it.
## Feel pass v7 (D17): the DEFEAT callout names the missed answer for the
## killing strike's kind (defeat_text): the failure itself teaches.

const INSTRUCTIONS_TEXT := "WASD move, mouse aims | J/LMB attack | K/RMB deflect (press on the beat = deflect, a late press blocks) | L/Shift dash | Tab/MMB lock-on | Q / D-pad up flask | Esc/View pause | R/Start reset"
const FEEDBACK_TIME := 0.3
## A flash already on screen is only replaced by an equal or more important one,
## so a deflect that breaks the posture reads POSTURE BREAK, not DEFLECT.
## Feel pass v4: DEFEAT outranks everything - nothing replaces the player's death.
const FEEDBACK_PRIORITY := {"DEFLECT": 0, "MIKIRI": 0, "POSTURE BREAK": 1, "DEATHBLOW": 2, "DEFEAT": 3}
const BAR_WIDTH := 160.0
const POSTURE_WARN_FRAC := 0.8
const POSTURE_WARN_MODULATE := Color(1.0, 0.15, 0.1)
const POSTURE_BREAK_FLASH := 0.25  # seconds the posture bar flashes white on a break
const CHAIN_FADE := 0.3             # the chain count fades over the window's last stretch
## Feel pass v3 (D13): the HP damage ghost and the deathblow screen flash.
const HP_GHOST_COLOR := Color(0.45, 0.08, 0.08)
## Feel pass v6 (D16): the deathblow callout's white-hot payoff tone (the
## DeathblowArc's 1.0 / 0.98 / 0.95), and the teaching prompt's guidance
## yellow (the chain count's color: instruction, not danger, not payoff).
const DEATHBLOW_FEEDBACK_COLOR := Color(1.0, 0.98, 0.95)
const TEACH_PROMPT_COLOR := Color(1.0, 0.85, 0.2)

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
## Feel pass v3: the HP damage ghost's own state (same ease pattern as the
## posture bar: from / t / true), the ghost node, and the screen flash.
var hp_ghost: ColorRect
var hp_frac_true := 1.0
var ghost_frac := 1.0
var ghost_from := 1.0
var ghost_t := 1.0
var ghost_hold := 0.0
var screen_flash: ColorRect
var screen_flash_time := 0.0
var screen_flash_alpha := 0.0
var screen_flash_duration := 0.001
## Feel pass v4 (D14): the live flash's tint (white unless a caller passes one).
var screen_flash_tint := Color.WHITE
## Feel pass v6 (D16): the teaching prompt - the label (built in _ready), the
## dummy it reads, and the phase 5 completion line's remaining show time.
var teach_label: Label
var teach_dummy: TrainingDummy = null
var teach_complete_time := 0.0
## Feel pass v9 (D19): the phase 5 lesson currently on the prompt ("" when
## none); a change of lesson restarts the prompt window, and the id stays
## set past the lesson's retirement so the completion line that follows
## gets its own fresh window.
var teach_lesson_id := ""
## Feel pass v8 (D18): the run labels under the player bars (built in _ready
## like the teaching prompt): the flask's remaining charges and the kill
## streak. Both read live state every physics tick, one source each.
var flask_label: Label
var streak_label: Label
## D37: the Prana charges as paper-tag pips under the run labels (built in
## _ready like the labels): one small tag-shaped rect per charge slot,
## paper-lit while the charge is held and dark while it is empty. Read
## from the player's live count every physics tick, like the labels.
var prana_pips: Array[ColorRect] = []
const PRANA_PIP_COLOR := Color(0.93, 0.88, 0.74)
const PRANA_PIP_EMPTY_COLOR := Color(0.30, 0.28, 0.25)
## D46: the boss pip row (the pip presentation design, section 6):
## one kolam-dot mark per pip the bound multi-pip enemy started
## with, built on bind (the count is the enemy's data), full while
## the pip remains and hollow from the resolve tick that consumes
## it, the last remaining mark carrying the perilous red edge. The
## row stands at top center: the shipped enemy posture readout is
## the floating bar on the enemy itself, so this is the readout's
## HUD seat until a boss pass builds the cluster it sits under.
## One-pip enemies never build a row.
var boss_pips: Array[ColorRect] = []
var boss_pip_edges: Array[ColorRect] = []
var boss_enemy: MultiPipEnemy = null
const BOSS_PIP_COLOR := Color(0.92, 0.85, 0.62)
const BOSS_PIP_EMPTY_COLOR := Color(0.30, 0.28, 0.25, 0.55)
const BOSS_PIP_LAST_COLOR := Color(0.85, 0.16, 0.10)
## Feel pass v8 (D18): the run labels' tones - the flask is the sustain
## resource (a soft green), the streak is the run's score (the guidance gold).
const FLASK_LABEL_COLOR := Color(0.55, 0.95, 0.55)
const STREAK_LABEL_COLOR := Color(1.0, 0.85, 0.2)


func _ready() -> void:
	add_to_group("combat_hud")
	instructions.text = INSTRUCTIONS_TEXT
	feedback_label.visible = false
	chain_label.visible = false
	locked_label.visible = false
	# Feel pass v3: the screen flash sits at the back of the layer (a white
	# veil over the 3D-ish field, under every bar and label).
	screen_flash = ColorRect.new()
	screen_flash.name = "ScreenFlash"
	screen_flash.color = Color(1.0, 1.0, 1.0, 0.0)
	screen_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen_flash.visible = false
	add_child(screen_flash)
	move_child(screen_flash, 0)
	# Feel pass v3: the damage ghost rides the same bar box as the fill, just
	# behind it (a dark-red tail that lingers where the HP was).
	hp_ghost = ColorRect.new()
	hp_ghost.name = "HpGhost"
	hp_ghost.color = HP_GHOST_COLOR
	hp_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := hp_fill.get_parent()
	bar.add_child(hp_ghost)
	hp_ghost.position = hp_fill.position
	hp_ghost.size = hp_fill.size
	bar.move_child(hp_ghost, hp_fill.get_index())
	# Feel pass v6 (D16): the teaching prompt - top center, clear of the bars
	# (top-left) and the feedback flash (centered at 30% height). Built in
	# code like the screen flash so the scene file stays untouched.
	teach_label = Label.new()
	teach_label.name = "TeachPrompt"
	teach_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	teach_label.offset_left = -420.0
	teach_label.offset_right = 420.0
	teach_label.offset_top = 76.0
	teach_label.offset_bottom = 104.0
	teach_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	teach_label.add_theme_font_size_override("font_size", 17)
	teach_label.add_theme_color_override("font_color", TEACH_PROMPT_COLOR)
	teach_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	teach_label.add_theme_constant_override("outline_size", 4)
	teach_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	teach_label.visible = false
	add_child(teach_label)
	# Feel pass v8 (D18): the run labels, top-left under the player bars
	# (the bars occupy y 16 to 42), built in code like the teaching prompt.
	flask_label = _make_run_label("FlaskCharges", 48.0, FLASK_LABEL_COLOR)
	streak_label = _make_run_label("KillStreak", 72.0, STREAK_LABEL_COLOR)
	# D37: the Prana pips, a row of tag-shaped rects under the run labels
	# (the labels occupy y 48 to 94), one per charge slot in Cfg.PRANA_MAX.
	for i in Cfg.PRANA_MAX:
		var pip := ColorRect.new()
		pip.name = "PranaPip%d" % i
		pip.set_anchors_preset(Control.PRESET_TOP_LEFT)
		pip.offset_left = 16.0 + float(i) * 15.0
		pip.offset_right = pip.offset_left + 10.0
		pip.offset_top = 98.0
		pip.offset_bottom = 112.0
		pip.color = PRANA_PIP_EMPTY_COLOR
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pip.visible = false
		add_child(pip)
		prana_pips.append(pip)
	get_tree().node_added.connect(_on_node_added)
	_bind_all.call_deferred()


## Feel pass v4 (D14): ticks in _physics_process, not _process - the ghost,
## feedback and screen-flash decays are asserted by the fixed-fps suite, and a
## wall-clock delta ran them on a different clock than the combat logic.
func _physics_process(delta: float) -> void:
	if feedback_time > 0.0:
		feedback_time = maxf(0.0, feedback_time - delta)
		feedback_label.self_modulate.a = clampf(feedback_time / FEEDBACK_TIME, 0.0, 1.0)
		feedback_label.visible = feedback_time > 0.0
		if feedback_time <= 0.0:
			feedback_priority = -1
	locked_label.visible = is_instance_valid(player) and player.get("lock_on_target") != null
	_tick_posture_bar(delta)
	_tick_chain_label()
	_tick_hp_ghost(delta)
	_tick_screen_flash(delta)
	_tick_teach_prompt(delta)
	_tick_run_labels()


func _on_node_added(_node: Node) -> void:
	_bind_all.call_deferred()


## Wires the first node in group "player" and every node in group "enemies".
func _bind_all() -> void:
	# D26: _bind_all is deferred off every node_added, and the sprite
	# effects raised the spawn traffic enough that a deferred bind now
	# reliably lands after this HUD's scene has been freed (the suite's
	# main-scene teardowns). A departed HUD has nothing to bind; the
	# get_tree() calls below would error on it.
	if not is_inside_tree():
		return
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Combatant
		if player != null:
			player.hp_changed.connect(_on_player_hp_changed)
			player.posture_changed.connect(_on_player_posture_changed)
			player.posture_broken.connect(_on_player_posture_broken)
			player.strike_resolved.connect(_on_strike_resolved)
			player.died.connect(_on_player_died)  # feel pass v4: the death beat
			_on_player_hp_changed(player.hp, player.max_hp)
			_on_player_posture_changed(player.posture, player.max_posture, player.broken)
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Combatant
		if enemy == null or bound_enemy_ids.has(enemy.get_instance_id()):
			continue
		bound_enemy_ids.append(enemy.get_instance_id())
		enemy.posture_broken.connect(_on_enemy_posture_broken)
		enemy.died.connect(_on_enemy_died)
		var mpe := node as MultiPipEnemy
		if mpe != null and mpe.pip_count > 1 \
				and (boss_enemy == null or not is_instance_valid(boss_enemy)):
			_bind_boss_pips(mpe)
	# Feel pass v6 (D16): the teaching prompt reads the first live training
	# dummy (the stub enemies of the test suites are not TrainingDummies and
	# never bind). D47: only a teaching dummy binds (td.teaches); a trash
	# mob earlier in the group is skipped, never taught off. Rebinds when
	# a bound dummy has been freed and a new one spawns, like the player
	# binding above.
	if teach_dummy == null or not is_instance_valid(teach_dummy):
		teach_dummy = null
		for node in get_tree().get_nodes_in_group("enemies"):
			var td := node as TrainingDummy
			if td != null and td.teaches:
				teach_dummy = td
				td.phase_changed.connect(_on_teach_phase_changed)
				break

# -- boss pips (D46) ------------------------------------------------------------

## Builds the row for a multi-pip enemy: one mark per starting pip,
## centered at top center, each mark a dot rect over a slightly
## larger edge rect (the edge shows only around the last remaining
## pip). A rebind after a freed boss starts from an empty row.
func _bind_boss_pips(mpe: MultiPipEnemy) -> void:
	boss_enemy = mpe
	for edge in boss_pip_edges:
		edge.queue_free()
	for pip in boss_pips:
		pip.queue_free()
	boss_pip_edges.clear()
	boss_pips.clear()
	var total := float(mpe.pip_count) * 15.0 - 5.0
	for i in mpe.pip_count:
		var edge := ColorRect.new()
		edge.name = "BossPipEdge%d" % i
		edge.set_anchors_preset(Control.PRESET_CENTER_TOP)
		edge.offset_left = -total * 0.5 + float(i) * 15.0 - 2.0
		edge.offset_right = edge.offset_left + 14.0
		edge.offset_top = 46.0
		edge.offset_bottom = 60.0
		edge.color = BOSS_PIP_LAST_COLOR
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.visible = false
		add_child(edge)
		boss_pip_edges.append(edge)
		var pip := ColorRect.new()
		pip.name = "BossPip%d" % i
		pip.set_anchors_preset(Control.PRESET_CENTER_TOP)
		pip.offset_left = -total * 0.5 + float(i) * 15.0
		pip.offset_right = pip.offset_left + 10.0
		pip.offset_top = 48.0
		pip.offset_bottom = 58.0
		pip.color = BOSS_PIP_COLOR
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pip.visible = true
		add_child(pip)
		boss_pips.append(pip)
	mpe.pip_consumed.connect(_on_boss_pip_consumed)
	mpe.died.connect(_on_boss_died)
	_refresh_boss_pips()


## The consumption lands on the resolve tick itself (pip_consumed is
## synchronous), so the row never lags the mechanics it reports.
func _on_boss_pip_consumed(_pips_left: int) -> void:
	_refresh_boss_pips()


## The row leaves with the fight's end, like the rest of the enemy
## readout (the pip presentation design, section 6.3).
func _on_boss_died() -> void:
	for edge in boss_pip_edges:
		edge.visible = false
	for pip in boss_pips:
		pip.visible = false


## Full marks for the pips remaining, hollow for the consumed (the
## rightmost full mark hollows first); the last remaining mark takes
## its red edge while exactly one pip remains.
func _refresh_boss_pips() -> void:
	if boss_enemy == null or not is_instance_valid(boss_enemy):
		return
	for i in boss_pips.size():
		var full := i < boss_enemy.pips_left
		boss_pips[i].color = BOSS_PIP_COLOR if full else BOSS_PIP_EMPTY_COLOR
		boss_pips[i].visible = not boss_enemy.dead
		boss_pip_edges[i].visible = not boss_enemy.dead \
			and boss_enemy.pips_left == 1 and i == boss_enemy.pips_left - 1


# -- bars ---------------------------------------------------------------------

func _on_player_hp_changed(hp: float, max_hp: float) -> void:
	var frac := _frac(hp, max_hp)
	hp_frac_true = frac
	hp_fill.size.x = BAR_WIDTH * frac  # HP stays instant
	# Feel pass v3 (D13): the damage ghost. A hit drops the true value; the
	# ghost HOLDS the old value for HUD_GHOST_HOLD, then eases down to it. A
	# heal (or a reset) snaps the ghost up at once - lag is for damage only.
	if frac > ghost_frac:
		ghost_frac = frac
		ghost_t = 1.0
		ghost_hold = 0.0
	elif frac < ghost_frac:
		ghost_hold = Cfg.HUD_GHOST_HOLD
		ghost_from = ghost_frac
		ghost_t = 0.0


## Feel pass v3 (D13): the ghost bar tick - hold, ease, then draw it only
## while it trails the true value.
func _tick_hp_ghost(delta: float) -> void:
	if ghost_hold > 0.0:
		ghost_hold = maxf(0.0, ghost_hold - delta)
	elif ghost_t < 1.0:
		ghost_t = minf(1.0, ghost_t + delta / Cfg.HUD_GHOST_EASE)
		var k := 1.0 - pow(1.0 - ghost_t, 2.0)  # ease-out
		ghost_frac = lerpf(ghost_from, hp_frac_true, k)
	ghost_frac = maxf(ghost_frac, hp_frac_true)  # never below the instant fill
	hp_ghost.size.x = BAR_WIDTH * ghost_frac
	hp_ghost.visible = ghost_frac > hp_frac_true + 0.001


## Feel pass v3 (D13): the screen flash - 2 frames at 0.6 alpha for the
## deathblow; feel pass v4 (D14): any tint, fading linearly over its duration
## (the player's death flashes red for PLAYER_DEATH_FLASH_TIME).
func _tick_screen_flash(delta: float) -> void:
	if screen_flash_time <= 0.0:
		return
	screen_flash_time = maxf(0.0, screen_flash_time - delta)
	if screen_flash_time <= 0.0:
		screen_flash.visible = false
		screen_flash.color = Color(screen_flash_tint.r, screen_flash_tint.g, screen_flash_tint.b, 0.0)
		return
	screen_flash.color = Color(screen_flash_tint.r, screen_flash_tint.g, screen_flash_tint.b, screen_flash_alpha * screen_flash_time / screen_flash_duration)


## Entry point for combat code. Safe without a tree or before any HUD exists.
## `tint` (feel pass v4) colours the veil; white by default, so the deathblow
## flash is unchanged.
static func flash_screen(tree: SceneTree, alpha: float, time_s: float, tint := Color.WHITE) -> void:
	if tree == null:
		return
	var hud := tree.get_first_node_in_group("combat_hud") as CombatHud
	if hud != null:
		hud.screen_flash_alpha = alpha
		hud.screen_flash_duration = maxf(time_s, 0.001)
		hud.screen_flash_time = hud.screen_flash_duration
		hud.screen_flash_tint = tint
		hud.screen_flash.color = Color(tint.r, tint.g, tint.b, alpha)
		hud.screen_flash.visible = true


## Feel pass v7 (D17): the death beat names the missed answer. The killing
## strike's kind (Combatant.death_kind) picks the lesson: a normal strike
## means the deflect was late or missing, a sweep needed a dash, a lunge
## needed a Mikiri. One source for the screen and the suite.
static func defeat_text(kind: String) -> String:
	match kind:
		"sweep":
			return "DEFEAT - THE SWEEP CANNOT BE GUARDED: DASH OUT OF THE RING"
		"thrust":
			return "DEFEAT - THE LUNGE IGNORES GUARD: DASH INTO IT FOR THE MIKIRI COUNTER"
		# Feel pass v9 (D19): the stab has its own silhouette and timing
		# (a straight thrust, deflectable like a slash), so it names its
		# own lesson instead of the generic deflect line.
		"stab":
			return "DEFEAT - THE STAB COMES STRAIGHT ON: TIME THE DEFLECT TO THE THRUST"
		# D38: a kit ground move killed the player. The generic deflect
		# line would teach a lie against an unparryable shape, so the
		# floor names its own answer: be somewhere else at the snapshot.
		"ground":
			return "DEFEAT - THE FLOOR ITSELF WAS THE ATTACK: BE SOMEWHERE ELSE WHEN THE FILL COMPLETES"
		_:
			return "DEFEAT - TIME THE DEFLECT AS THE BLADE LANDS"


## Feel pass v4 (D14): the player's death beat - the callout, the death shake
## tier, its own cue and the red flash, fired once on player.died. The dummy's
## deathblow already reads as DEATHBLOW; the player's death now answers it.
## Feel pass v7 (D17): the callout carries the missed answer (defeat_text).
func _on_player_died() -> void:
	_show_feedback(defeat_text(player.death_kind if player != null else ""), Color.RED)
	CameraShake.shake(get_tree(), "death")
	Sfx.play_from(get_tree(), "player_death")
	flash_screen(get_tree(), Cfg.PLAYER_DEATH_FLASH_ALPHA, Cfg.PLAYER_DEATH_FLASH_TIME, Cfg.PLAYER_DEATH_FLASH_COLOR)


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

# -- run labels (feel pass v8, D18) ---------------------------------------------

## One top-left run label in the HUD's label style (the teaching prompt's
## outline and weight, left-aligned under the bars).
func _make_run_label(label_name: String, top: float, color: Color) -> Label:
	var label := Label.new()
	label.name = label_name
	label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	label.offset_left = 16.0
	label.offset_right = 316.0
	label.offset_top = top
	label.offset_bottom = top + 22.0
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.visible = false
	add_child(label)
	return label


## The streak's one text: the live count, with the run's best appended once
## a death has left the best ahead of the live count. One source for the
## screen and the suite.
static func streak_text() -> String:
	if Player.best_streak > Player.kill_streak and Player.best_streak > 0:
		return "STREAK x%d  BEST x%d" % [Player.kill_streak, Player.best_streak]
	return "STREAK x%d" % Player.kill_streak


## The flask label always shows (zero charges is exactly when the count
## matters); the streak label joins once the run has a best to show.
func _tick_run_labels() -> void:
	var charges_v: Variant = player.get("flask_charges") if is_instance_valid(player) else null
	var charges: int = charges_v if charges_v is int else 0
	flask_label.text = "FLASK x%d" % charges
	flask_label.visible = is_instance_valid(player)
	streak_label.text = streak_text()
	streak_label.visible = Player.best_streak > 0
	# D37: the Prana pips mirror the live charge count, one lit pip per
	# charge held; the row hides with the player binding, like the labels.
	var prana_v: Variant = player.get("prana_charges") if is_instance_valid(player) else null
	var prana: int = prana_v if prana_v is int else 0
	for i in prana_pips.size():
		prana_pips[i].color = PRANA_PIP_COLOR if i < prana else PRANA_PIP_EMPTY_COLOR
		prana_pips[i].visible = is_instance_valid(player)

# -- teaching prompt (feel pass v6, D16) ---------------------------------------

## The phase 5 entry starts the completion line's clock; phases 1 to 4 show
## their prompt for as long as the phase lasts (they retire on the advance,
## never on a timer).
func _on_teach_phase_changed(new_phase: int) -> void:
	if new_phase >= 5:
		teach_complete_time = Cfg.TEACH_COMPLETE_TIME


## The prompt text is the dummy's own phase_prompt() - one source, so what
## the player reads is what the suite asserts. Ticks in _physics_process
## with the rest of the HUD's asserted presentation (D14).
func _tick_teach_prompt(delta: float) -> void:
	if teach_dummy == null or not is_instance_valid(teach_dummy):
		teach_label.visible = false
		return
	if teach_dummy.phase >= 5:
		# Feel pass v9 (D19): while a phase 5 lesson is owed it holds the
		# prompt for a full TEACH_COMPLETE_TIME window and retires as the
		# window expires (the dummy's latches make each lesson once per
		# run); a new lesson restarts the window.
		var lesson := teach_dummy.phase5_lesson_id()
		if lesson != "":
			if lesson != teach_lesson_id:
				teach_lesson_id = lesson
				teach_complete_time = Cfg.TEACH_COMPLETE_TIME
			teach_complete_time = maxf(0.0, teach_complete_time - delta)
			teach_label.text = teach_dummy.phase_prompt()
			teach_label.visible = true
			if teach_complete_time <= 0.0:
				teach_dummy.mark_phase5_lesson(lesson)
			return
		# No lesson owed: the completion line shows for its window and
		# fades (D16); a lesson that just retired leaves teach_lesson_id
		# set, which grants the completion line a fresh window here.
		if teach_lesson_id != "":
			teach_lesson_id = ""
			teach_complete_time = Cfg.TEACH_COMPLETE_TIME
		if teach_complete_time <= 0.0:
			teach_label.visible = false
			return
		teach_complete_time = maxf(0.0, teach_complete_time - delta)
		teach_label.text = teach_dummy.phase_prompt()
		teach_label.visible = teach_complete_time > 0.0
		return
	teach_label.text = teach_dummy.phase_prompt()
	teach_label.visible = teach_label.text != ""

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
	# Feel pass v6 (D16): white-hot, not red - the deathblow is the player's
	# payoff, and red is reserved for enemy danger (D15). DEFEAT above stays
	# red: that one IS the danger, the player's own death (D14).
	_show_feedback("DEATHBLOW", DEATHBLOW_FEEDBACK_COLOR)


## Puts the text up at full alpha; _process fades it out over FEEDBACK_TIME.
func _show_feedback(text: String, color: Color) -> void:
	# Feel pass v7: the DEFEAT callout carries its lesson suffix now, so any
	# text opening with DEFEAT keeps the top priority the bare word had.
	var priority: int = FEEDBACK_PRIORITY.get(text, 3 if text.begins_with("DEFEAT") else 0)
	if feedback_time > 0.0 and priority < feedback_priority:
		return  # a more important flash is still showing
	feedback_priority = priority
	feedback_label.text = text
	feedback_label.modulate = color
	feedback_label.self_modulate = Color.WHITE
	feedback_label.visible = true
	feedback_time = FEEDBACK_TIME
