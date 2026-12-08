class_name Sfx
## コードで合成する効果音。


## 「ポン」：頭で少しだけ音程が落ちる短いサイン波。
static func make_pon(hz: float) -> AudioStreamWAV:
	var rate := 44100
	var n := int(rate * 0.22)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var f := hz * (1.0 + 0.25 * exp(-t * 60.0))
		var env := minf(t * 800.0, 1.0) * exp(-t * 22.0)
		var v := sin(TAU * f * t) * 0.8 + sin(TAU * f * 2.0 * t) * 0.15 * exp(-t * 50.0)
		data.encode_s16(i * 2, int(clampf(v * env, -1.0, 1.0) * 30000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	return s
