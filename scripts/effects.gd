extends Node3D
var sounds = {}
var spark = Vector3.ZERO
var flare = 0.0

func _process(dt):
	flare = maxf(0,flare-dt*5)
func _ready():
	for key in ["swish","block","ring","hit","danger","mortal","break","step"]:
		sounds[key] = load("res://assets/audio/"+key+".wav")

func cue(key, point):
	if DisplayServer.get_name()=="headless": return
	var audio = AudioStreamPlayer.new()
	audio.stream = sounds[key]
	audio.volume_db = -5 if key in ["ring","mortal","break"] else -10
	add_child(audio)
	audio.finished.connect(audio.queue_free)
	audio.play()
	if key in ["swish","danger"]:
		return
	var dust = key=="step"
	var burst = GPUParticles3D.new()
	var mat = ParticleProcessMaterial.new()
	mat.direction = Vector3.UP
	mat.spread = 145 if not dust else 82
	mat.initial_velocity_min = 1
	mat.initial_velocity_max = 3 if dust else 8
	mat.gravity = Vector3.DOWN*8
	mat.scale_min = 0.36
	mat.scale_max = 1.4
	mat.particle_flag_align_y = true
	burst.process_material = mat
	burst.amount = 46 if key in ["ring","break","mortal"] else 16
	burst.lifetime = 0.32
	burst.explosiveness = 1
	burst.one_shot = true
	var shard = BoxMesh.new()
	shard.size = Vector3.ONE*0.082 if dust else Vector3(.04,.31,.04)
	var glow = StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color("baa684") if dust else Color("ffb642")
	if key in ["mortal","break"]:
		glow.albedo_color = Color("ff3324")
	if key=="ring":
		spark = point
		flare = 1.0
		glow.emission_enabled = true
		glow.emission = Color("ffdc8c")
		glow.emission_energy_multiplier = 4
	shard.material = glow
	burst.draw_pass_1 = shard
	add_child(burst)
	burst.global_position = point
	burst.finished.connect(burst.queue_free)
	burst.restart()
