class_name Sfx
extends Node
## Combat sound. Two sources, one interface (feel pass v1; hybrid since D27):
## cues without a CEO-approved sample are synthesized once at _ready into
## 16-bit mono AudioStreamWAVs (22050 Hz), while the approved sampled
## takes (SAMPLED below) load from assets/audio/samples/ and play from
## file. The ElevenLabs takes are free-plan generations: personal
## playtest use only (D27). D56: the deflect and block pools are the
## recorded Sonniss GDC takes the fresh-critic gate passed at 9.5 (the
## recorded pair); they replace the ElevenLabs deflect takes outright.
## D40: the mix lives here too - CUE_GAIN_DB sets each voice's volume_db
## as it plays, and a deflect or block play ducks the whoosh family so
## the contact sound never stacks with the swing at full volume.
## Combatants reach it through the "sfx" group via Sfx.play_from().
## The arena floor owns the instance, so it exists wherever a fight does.
## Feel pass v2 (D12): four attacker-side whooshes (one per swing weight) join
## the defender-side impact cues, and play() takes a pitch scale so the deflect
## chain can step the deflect cue up. `played` is emitted on every play.

## Emitted on every play (cue name, pitch scale): the suite's spy point.
signal played(cue: String, pitch: float)

const RATE := 22050
const PLAYERS_PER_CUE := 2
## Sampled cues (D27, remapped by D40): cue name -> variant pool in play
## order, dealt round-robin by play(). The file names are the Game Assets
## board's: the CEO remapped takes across cues twice (D27: stagger plays
## the perilous-warning take and the batch 2 block take is the hit pool's
## primary; D40: the warm deflect take C is the block, and the deflect
## pool is A and B alone), so the pool, not the file name, says what a
## cue is. stagger_b.wav (the block's D27 take) is played by no cue now;
## the file stays in the samples folder for the Audio department. D56:
## the deflect and block pools are the recorded takes (deflect_rec_a-e,
## block_rec_a-c); deflect_a.wav, deflect_b.wav and deflect_c.wav are
## played by no cue now and stay on disk the same way.
const SAMPLE_DIR := "res://assets/audio/samples/"
const SAMPLED := {
	"deflect": ["deflect_rec_a.wav", "deflect_rec_b.wav", "deflect_rec_c.wav", "deflect_rec_d.wav", "deflect_rec_e.wav"],
	"deathblow": ["deathblow.wav"],
	"stagger": ["perilous_warn.wav"],
	"block": ["block_rec_a.wav", "block_rec_b.wav", "block_rec_c.wav"],
	"hit": ["block.wav", "hit.wav"],
	"whoosh_light": ["whoosh_light.wav"],
	"whoosh_heavy": ["whoosh_heavy.wav"],
}
## Voices per sampled cue: deep enough that a rapid deflect chain never has
## to steal a voice that is still ringing; the hero cue gets the deepest
## pool. Synthesized cues keep PLAYERS_PER_CUE.
const SAMPLED_PLAYERS := 4
const DEFLECT_PLAYERS := 6
## Per-cue mix gains in dB (D40, PROPOSAL values): play() sets each
## voice's volume_db from this table, so the mix is one table instead of
## the files' accident of normalization (the Audio diagnostics measured
## every sampled file peaking 0.90-1.00 with the loudness order
## scrambled). Chosen against the measured file levels so the resulting
## order is the designed one, loudest first: deathblow, stagger, deflect,
## hit, block, then the whooshes and utilities. No gain is positive: the
## CEO's Dec 19 direction brings everything down a little. perilous_warn
## is the one exemption at 0 - the diagnostics measure it already too
## quiet for its job (a 0.31 code peak), so the trim passes it by.
const CUE_GAIN_DB := {
	"deathblow": -1.0,
	"stagger": -2.0,
	"deflect": -2.0,
	"hit": -6.0,
	"block": -1.0,
	"mikiri": -2.0,
	"whoosh_light": -8.0,
	"whoosh_heavy": -9.0,
	"whoosh_stab": -3.0,
	"whoosh_perilous": -3.0,
	"whoosh_dash": -3.0,
	"whoosh_quickened": -3.0,
	"perilous_warn": 0.0,
	"pressure_sting": -2.0,
	"delayed_hold": -2.0,
	"player_death": -4.0,
	"flask_raise": -1.0,
	"flask_done": -1.0,
}
## The whoosh family: the cues the duck acts on (D40).
const WHOOSH_CUES: Array = ["whoosh_light", "whoosh_heavy", "whoosh_stab", "whoosh_perilous", "whoosh_dash", "whoosh_quickened"]
## The duck (D40, PROPOSAL): when a strike deflects or blocks, the
## attacker's in-flight whoosh must not stack with the contact sound at
## full volume - the ring (or the thud) takes the stage. Every whoosh
## voice is cut by WHOOSH_DUCK_DB at once, the cut holds for
## WHOOSH_DUCK_SECONDS on the physics clock, and the gain restores over
## the duck's final WHOOSH_DUCK_RESTORE seconds.
const WHOOSH_DUCK_DB := -24.0
const WHOOSH_DUCK_SECONDS := 0.18
const WHOOSH_DUCK_RESTORE := 0.08
const CUES: Array = ["deflect", "hit", "block", "stagger", "deathblow", "mikiri", "whoosh_light", "whoosh_heavy", "whoosh_stab", "whoosh_perilous", "whoosh_dash", "perilous_warn", "player_death", "delayed_hold", "pressure_sting", "whoosh_quickened", "flask_raise", "flask_done"]
const TAIL_FADE := 0.005  # seconds; kills the end-of-clip click
## Attacker-side whoosh at active-phase entry, pitched and sized by weight:
## light = short and high (cutoff sweeps up), heavy = longer and lower (sweeps
## down, a bigger blade passing), stab = the shortest, highest zip, perilous =
## the longest, lowest rush that swells in. lo / hi = the low-pass sweep in Hz,
## hp = the high-pass that keeps it airy, pow shapes the envelope.
const WHOOSHES := {
	"whoosh_light": {"duration": 0.10, "volume": 0.22, "lo": 1200.0, "hi": 4200.0, "hp": 600.0, "pow": 0.75, "seed": 0x5E1C0},
	"whoosh_heavy": {"duration": 0.18, "volume": 0.32, "lo": 2200.0, "hi": 500.0, "hp": 250.0, "pow": 1.0, "seed": 0x5E1C6},
	"whoosh_stab": {"duration": 0.08, "volume": 0.26, "lo": 1800.0, "hi": 5200.0, "hp": 900.0, "pow": 0.5, "seed": 0x5E1C7},
	"whoosh_perilous": {"duration": 0.26, "volume": 0.38, "lo": 1600.0, "hi": 350.0, "hp": 180.0, "pow": 1.3, "seed": 0x5E1C8},
	# Feel pass v3 (D13): the dash, the answer to the sweep, sounds like motion
	# now instead of a teleport.
	"whoosh_dash": {"duration": 0.12, "volume": 0.2, "lo": 900.0, "hi": 300.0, "hp": 150.0, "pow": 1.0, "seed": 0x5E1C9},
	# Feel pass v9 (D19): combo E's quickened swing gets its own whoosh - the
	# shortest and highest of the set, so the quickened beat is heard as well
	# as seen (in v8 it shared the light swing's whoosh).
	"whoosh_quickened": {"duration": 0.06, "volume": 0.24, "lo": 2400.0, "hi": 6400.0, "hp": 1100.0, "pow": 0.5, "seed": 0x5E1CC},
}

## cue name -> Array[AudioStreamPlayer]; voices are stolen oldest-first.
var _voices := {}
## cue name -> Array[AudioStream] variant pool (sampled cues only).
var _variants := {}
## cue name -> index of the variant the next play deals (sampled cues only).
var _next_variant := {}
## cue name -> variant index of the most recent play (sampled cues only,
## -1 until the cue first plays); the suite reads it to prove pools cycle.
var _last_variant := {}
## Seconds of whoosh duck left (D40); 0 = no duck running. Ticked in
## _physics_process, so the suite steps it like every combat timer.
var _whoosh_duck_left := 0.0
## cue name -> the voice its most recent play used; the suite reads its
## live volume_db to prove the gains and the duck land (D40).
var _last_voice := {}


func _ready() -> void:
	add_to_group("sfx")
	_voices["deflect"] = _make_sampled_voices("deflect", DEFLECT_PLAYERS)
	_voices["hit"] = _make_sampled_voices("hit", SAMPLED_PLAYERS)
	_voices["block"] = _make_sampled_voices("block", SAMPLED_PLAYERS)
	_voices["stagger"] = _make_sampled_voices("stagger", SAMPLED_PLAYERS)
	_voices["deathblow"] = _make_sampled_voices("deathblow", SAMPLED_PLAYERS)
	_voices["mikiri"] = _make_voices("Mikiri", _build_mikiri())
	for cue: String in WHOOSHES:
		if SAMPLED.has(cue):
			_voices[cue] = _make_sampled_voices(cue, SAMPLED_PLAYERS)
		else:
			_voices[cue] = _make_voices(cue.capitalize(), _build_whoosh(WHOOSHES[cue]))
	_voices["perilous_warn"] = _make_voices("PerilousWarn", _build_perilous_warn())
	# Feel pass v4 (D14): the player's death beat.
	_voices["player_death"] = _make_voices("PlayerDeath", _build_player_death())
	# Feel pass v8 (D18): combo D's delayed hold accent.
	_voices["delayed_hold"] = _make_voices("DelayedHold", _build_delayed_hold())
	# Feel pass v9 (D19): the pressure sting and the flask cues.
	_voices["pressure_sting"] = _make_voices("PressureSting", _build_pressure_sting())
	_voices["flask_raise"] = _make_voices("FlaskRaise", _build_flask_raise())
	_voices["flask_done"] = _make_voices("FlaskDone", _build_flask_done())


## Plays a cue at `pitch` (1.0 = as built or recorded); a no-op for an
## unknown cue (never an error). A sampled cue deals its next variant
## round-robin onto the chosen voice before it fires.
func play(cue: String, pitch: float = 1.0) -> void:
	if not _voices.has(cue):
		return
	# D40: a deflect or a block ducks the whooshes first. play() is the
	# funnel every resolution's contact cue passes through (exactly one
	# per resolution, INV-42), so the duck lives here and fixtures and
	# free play agree. The contact cue itself is never ducked.
	if cue == "deflect" or cue == "block":
		duck_whooshes()
	var voices: Array = _voices[cue]
	var chosen: AudioStreamPlayer = null
	for voice in voices:
		if not voice.playing:
			chosen = voice
			break
	if chosen == null:
		chosen = voices[0]
		for voice in voices:
			if voice.get_playback_position() > chosen.get_playback_position():
				chosen = voice  # every voice busy: steal the one furthest along
	if _variants.has(cue):
		var idx: int = _next_variant[cue]
		chosen.stream = _variants[cue][idx]
		_last_variant[cue] = idx
		_next_variant[cue] = (idx + 1) % _variants[cue].size()
	chosen.pitch_scale = pitch
	chosen.volume_db = _voice_db(cue)
	_last_voice[cue] = chosen
	chosen.play()
	played.emit(cue, pitch)


## Entry point for combatants. Safe without a tree or before the arena exists.
static func play_from(tree: SceneTree, cue: String, pitch: float = 1.0) -> void:
	if tree == null:
		return
	var sfx := tree.get_first_node_in_group("sfx") as Sfx
	if sfx != null:
		sfx.play(cue, pitch)


func has_cue(cue: String) -> bool:
	return _voices.has(cue)


## The loaded variant pool for a sampled cue, in play order (empty for a
## synthesized cue).
func variants(cue: String) -> Array:
	return _variants.get(cue, [])


## Variant index dealt to the most recent play of a sampled cue (-1 if the
## cue is synthesized or has not played yet).
func last_variant(cue: String) -> int:
	return int(_last_variant.get(cue, -1))


## The mix table's gain for a cue in dB (0.0 for an unknown cue).
func cue_gain(cue: String) -> float:
	return float(CUE_GAIN_DB.get(cue, 0.0))


## The duck's current offset in dB (0.0 when no duck is running): the
## full WHOOSH_DUCK_DB until the restore tail, then easing back to 0 as
## the duck's last WHOOSH_DUCK_RESTORE seconds run out.
func whoosh_duck_offset() -> float:
	if _whoosh_duck_left <= 0.0:
		return 0.0
	return WHOOSH_DUCK_DB * clampf(_whoosh_duck_left / WHOOSH_DUCK_RESTORE, 0.0, 1.0)


## The live volume_db of the voice a cue's most recent play used (the
## cue's table gain if it has never played); the suite's mix spy point.
func voice_db(cue: String) -> float:
	if _last_voice.has(cue):
		return (_last_voice[cue] as AudioStreamPlayer).volume_db
	return cue_gain(cue)


## Cuts every whoosh voice by WHOOSH_DUCK_DB, effective at once (D40).
## Ducking again while a duck runs restarts its clock.
func duck_whooshes() -> void:
	_whoosh_duck_left = WHOOSH_DUCK_SECONDS
	_apply_whoosh_gains()


func _physics_process(delta: float) -> void:
	if _whoosh_duck_left > 0.0:
		_whoosh_duck_left = maxf(0.0, _whoosh_duck_left - delta)
		_apply_whoosh_gains()


## A voice's gain for a cue right now: the table gain, plus the duck
## offset while the cue is a whoosh and a duck is running - so a whoosh
## that starts mid-duck starts ducked.
func _voice_db(cue: String) -> float:
	var db := cue_gain(cue)
	if WHOOSH_CUES.has(cue):
		db += whoosh_duck_offset()
	return db


func _apply_whoosh_gains() -> void:
	for cue: String in WHOOSH_CUES:
		if _voices.has(cue):
			for voice: AudioStreamPlayer in _voices[cue]:
				voice.volume_db = _voice_db(cue)

## Stops every voice. The regression suite calls this before quitting: headless
## audio mixes on wall-clock, so a clip that is still "playing" at quit() is
## reported as a leaked AudioStreamPlaybackWAV. Stopping is not enough on its
## own: the audio thread reaps the stopped voices on its own clock, so the suite
## also waits ~200 ms of real time between stop_all() and quit().
func stop_all() -> void:
	for voices: Array in _voices.values():
		for voice: AudioStreamPlayer in voices:
			voice.stop()


func _make_voices(label: String, stream: AudioStreamWAV) -> Array:
	var voices: Array = []
	for i in PLAYERS_PER_CUE:
		var voice := AudioStreamPlayer.new()
		voice.name = "%s%d" % [label, i]
		voice.stream = stream
		add_child(voice)
		voices.append(voice)
	return voices


## Voices for a sampled cue (D27): loads the cue's variant pool and makes
## `count` players; play() deals each voice its variant as it fires, so the
## voices start out holding the pool's first take.
func _make_sampled_voices(cue: String, count: int) -> Array:
	var streams: Array = []
	for file: String in SAMPLED[cue]:
		streams.append(load(SAMPLE_DIR + file))
	_variants[cue] = streams
	_next_variant[cue] = 0
	_last_variant[cue] = -1
	var voices: Array = []
	for i in count:
		var voice := AudioStreamPlayer.new()
		voice.name = "%s%d" % [cue.capitalize(), i]
		voice.stream = streams[0]
		add_child(voice)
		voices.append(voice)
	return voices


# -- synthesis ----------------------------------------------------------------
# Each builder writes samples directly: local filter state, a seeded RNG for a
# deterministic clip, envelopes as exponential decays, volumes baked in.

func _sample_count(duration: float) -> int:
	return int(ceil(duration * RATE))


func _pcm16(v: float) -> int:
	return int(clampf(v, -1.0, 1.0) * 32767.0)


func _tail(t: float, duration: float) -> float:
	return clampf((duration - t) / TAIL_FADE, 0.0, 1.0)


func _wav(bytes: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = bytes
	return wav


## Band-limited noise whoosh for one swing weight (feel pass v2): the
## low-pass cutoff sweeps lo -> hi over the clip under a rise-then-fall
## envelope shaped by pow, a high-pass keeps it airy. Same recipe as every
## cue here: local filter state, a seeded RNG, volumes baked in.
func _build_whoosh(spec: Dictionary) -> AudioStreamWAV:
	var duration := float(spec["duration"])
	var volume := float(spec["volume"])
	var lo := float(spec["lo"])
	var hi := float(spec["hi"])
	var hp_hz := float(spec["hp"])
	var shape := float(spec["pow"])
	var bytes := PackedByteArray()
	var n := _sample_count(duration)
	bytes.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spec["seed"])
	var lp1 := 0.0
	var lp2 := 0.0
	var hp_in := 0.0
	var hp_out := 0.0
	var hp_a := 1.0 - exp(-TAU * hp_hz / RATE)
	for i in n:
		var t := float(i) / RATE
		var u := t / duration
		var cutoff := lerpf(lo, hi, u)
		var a := 1.0 - exp(-TAU * cutoff / RATE)
		lp1 += a * (rng.randf_range(-1.0, 1.0) - lp1)
		lp2 += a * (lp1 - lp2)
		hp_out = hp_a * (hp_out + lp2 - hp_in)
		hp_in = lp2
		var envelope := sin(PI * pow(u, shape))
		bytes.encode_s16(i * 2, _pcm16(hp_out * envelope * volume * _tail(t, duration)))
	return _wav(bytes)


## Mikiri (moveset v1): the stomp. A 95 -> 50 Hz thump under a bright metallic
## ping (the blade pinned to the ground) and a noise click, all short, so the
## 0.12 s hitstop reads as impact.
func _build_mikiri() -> AudioStreamWAV:
	const DURATION := 0.25
	const VOLUME := 0.55
	var bytes := PackedByteArray()
	var n := _sample_count(DURATION)
	bytes.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5E1C5
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / DURATION
		phase += TAU * lerpf(95.0, 50.0, u) / RATE
		var thump := sin(phase) * exp(-t / 0.07)
		var ping := (sin(TAU * 1480.0 * t) * 0.5 + sin(TAU * 2220.0 * t) * 0.25) * exp(-t / 0.05)
		var click := rng.randf_range(-1.0, 1.0) * 0.3 * exp(-t / 0.003)
		bytes.encode_s16(i * 2, _pcm16((thump + ping * 0.6 + click) * VOLUME * _tail(t, DURATION)))
	return _wav(bytes)


## Perilous warn (feel pass v3, D13): a short metallic tick sweeping 600 -> 900
## Hz, played at the windup entry of a sweep / lunge so the danger mark and the
## telegraph get a sound the instant the attack commits.
func _build_perilous_warn() -> AudioStreamWAV:
	const DURATION := 0.12
	const VOLUME := 0.3
	var bytes := PackedByteArray()
	var n := _sample_count(DURATION)
	bytes.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5E1CA
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / DURATION
		phase += TAU * lerpf(600.0, 900.0, u) / RATE
		var tick := sin(phase) + sin(2.0 * phase) * 0.3
		var click := rng.randf_range(-1.0, 1.0) * 0.2 * exp(-t / 0.004)
		bytes.encode_s16(i * 2, _pcm16((tick * exp(-t / 0.05) + click) * VOLUME * _tail(t, DURATION)))
	return _wav(bytes)


## Delayed hold (feel pass v8, D18): combo D's held beat gets a low accent at
## the moment the cocked pose settles into the hold - a soft-swelling sine
## sinking 150 -> 100 Hz under a faint fifth, 0.3 s. Low and slow against
## every other cue's attack, so the ear hears the tempo HOLD, not a hit.
func _build_delayed_hold() -> AudioStreamWAV:
	const DURATION := 0.3
	const VOLUME := 0.4
	var bytes := PackedByteArray()
	var n := _sample_count(DURATION)
	bytes.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / DURATION
		phase += TAU * lerpf(150.0, 100.0, u) / RATE
		var swell := sin(PI * clampf(u * 1.6, 0.0, 1.0))  # rises into the hold, then decays with the tail
		var tone := sin(phase) + sin(phase * 1.5) * 0.2
		bytes.encode_s16(i * 2, _pcm16(tone * swell * exp(-t / 0.25) * VOLUME * _tail(t, DURATION)))
	return _wav(bytes)


## Player death (feel pass v4, D14): a 220 -> 55 Hz tone falling under soft
## low-passed noise for 0.6 s - a drop, not a stop - so the defeat has its own
## low voice next to the deathblow's short boom. The HUD plays it on player.died.
func _build_player_death() -> AudioStreamWAV:
	const DURATION := 0.6
	const VOLUME := 0.5
	var bytes := PackedByteArray()
	var n := _sample_count(DURATION)
	bytes.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5E1CB
	var phase := 0.0
	var lp := 0.0
	var a := 1.0 - exp(-TAU * 400.0 / RATE)
	for i in n:
		var t := float(i) / RATE
		var u := t / DURATION
		phase += TAU * lerpf(220.0, 55.0, u) / RATE
		lp += a * (rng.randf_range(-1.0, 1.0) - lp)
		var v := sin(phase) * (1.0 - u) + lp * exp(-t / 0.2) * 0.25
		bytes.encode_s16(i * 2, _pcm16(v * VOLUME * _tail(t, DURATION)))
	return _wav(bytes)


## Pressure sting (feel pass v9, D19): a sine rising 220 -> 440 Hz over
## 0.25 s, played once as the pressure state flips on, so the ring's
## attack is heard even when the eye is on the bars.
func _build_pressure_sting() -> AudioStreamWAV:
	const DURATION := 0.25
	const VOLUME := 0.35
	var bytes := PackedByteArray()
	var n := _sample_count(DURATION)
	bytes.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / DURATION
		phase += TAU * lerpf(220.0, 440.0, u) / RATE
		var tone := sin(phase) + sin(2.0 * phase) * 0.15
		bytes.encode_s16(i * 2, _pcm16(tone * exp(-t / 0.18) * VOLUME * _tail(t, DURATION)))
	return _wav(bytes)


## Flask raise (feel pass v9, D19): a short soft tone rising 260 -> 340 Hz
## as the flask comes up at drink start.
func _build_flask_raise() -> AudioStreamWAV:
	const DURATION := 0.15
	const VOLUME := 0.35
	var bytes := PackedByteArray()
	var n := _sample_count(DURATION)
	bytes.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / DURATION
		phase += TAU * lerpf(260.0, 340.0, u) / RATE
		bytes.encode_s16(i * 2, _pcm16(sin(phase) * exp(-t / 0.1) * VOLUME * _tail(t, DURATION)))
	return _wav(bytes)


## Flask done (feel pass v9, D19): a bright short blip rising 660 -> 880 Hz,
## the completion tick only an uninterrupted drink earns.
func _build_flask_done() -> AudioStreamWAV:
	const DURATION := 0.08
	const VOLUME := 0.3
	var bytes := PackedByteArray()
	var n := _sample_count(DURATION)
	bytes.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / DURATION
		phase += TAU * lerpf(660.0, 880.0, u) / RATE
		bytes.encode_s16(i * 2, _pcm16(sin(phase) * exp(-t / 0.05) * VOLUME * _tail(t, DURATION)))
	return _wav(bytes)
