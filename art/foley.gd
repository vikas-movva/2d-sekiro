extends SceneTree
# Original noise and damped metal transients. Mono PCM for browser playback.
func _initialize():
	seed(175)
	for sound in ["swish","block","ring","break","mortal","danger","hit","step"]:
		var seconds = {"ring":0.83,"danger":0.49,"break":0.61,"mortal":0.79}.get(sound,0.24)
		var samples = PackedByteArray()
		samples.resize(int(24000*seconds)*2)
		var low = 0.0
		var peak = 0.0
		for i in samples.size()/2:
			var t = i/24000.0
			var n = randf_range(-1,1)
			low = lerpf(low,n,0.19)
			var y = low*exp(-t*19)*1.8
			match sound:
				"swish": y=low*pow(sin(PI*t/seconds),3)*1.55
				"step": y=low*exp(-24*t)
				"ring": y+=(sin(9151*t)+0.72*sin(14452*t)+0.48*sin(24528*t)+0.37*sin(27702*t))*exp(-6*t)*0.34
				"danger": y+=(sin(3830*t+5210*t*t)+sin(3951*t+5310*t*t))*sin(PI*t/seconds)*0.19
				"block": y+=sin(970*t+5*sin(104*t))*exp(-23*t)*0.57
				"hit": y+=n*exp(-53*t)+sin(780*t)*exp(-26*t)*0.51
				"break","mortal":
					y+=sin((319 if sound=="mortal" else 503)*t+17*(1-exp(-36*t)))*exp(-6*t)*0.75
					y+=sin(6725*t)*exp(-12*t)*0.22+low*exp(-6*t)
			y=tanh(y)*min(1.0,(seconds-t)*70)
			peak=max(peak,abs(y))
			samples.encode_s16(i*2,int(30000*y))
		var wav = AudioStreamWAV.new()
		wav.format=AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate=24000
		wav.data=samples
		print(sound," peak=",snapped(peak,0.001)," save=",wav.save_to_wav("res://assets/audio/"+sound+".wav"))
	quit()
