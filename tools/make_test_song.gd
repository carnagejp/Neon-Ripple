extends SceneTree
## 曲モード確認用のテスト曲（WAV）を作る。BPM・最初の拍の時刻・小節の頭が分かっている曲。
## 使い方: godot --headless --path . --script tools/make_test_song.gd -- --out=C:/tmp/test.wav --bpm=128 --offset=0.37
## 構成: イントロ(静か 4小節) → 本編 16小節 → ブレイク(静か 4小節) → 本編 16小節 → 終わり

const RATE := 44100

var bpm := 128.0
var offset := 0.37
var syncopate := false   # --syncopate: キックをシンコペーション（裏拍）のリズムにする


func _init() -> void:
	var out := "user://test_song.wav"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		if a.begins_with("--bpm="):
			bpm = float(a.substr(6))
		if a.begins_with("--offset="):
			offset = float(a.substr(9))
		if a == "--syncopate":
			syncopate = true
	var beat := 60.0 / bpm
	var sections := [[4, false], [16, true], [4, false], [16, true]]
	var bars := 0
	for s in sections:
		bars += s[0]
	var length := offset + bars * 4 * beat + 2.0
	var n := int(length * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)

	var bar := 0
	for s in sections:
		for b in s[0]:
			var t0: float = offset + (bar + b) * 4 * beat
			var full: bool = s[1]
			# パッド（コード）: どの小節でも小さく鳴る
			_pad(buf, t0, 4 * beat, [220.0, 277.18, 329.63] if (bar + b) % 2 == 0 else [196.0, 246.94, 293.66], 0.05)
			if full:
				var kicks := [0.0, 1.5, 2.5, 3.25] if syncopate and (bar + b) % 2 == 1 else ([0.0, 0.75, 2.0, 2.75] if syncopate else [0.0, 1.0, 2.0, 3.0])
				for k in kicks:
					_kick(buf, t0 + k * beat, 0.9 if k == 0.0 else 0.7)
				for k in [1, 3]:
					_snare(buf, t0 + k * beat, 0.45)
				for k in 8:
					_hat(buf, t0 + k * beat * 0.5, 0.18 if k % 2 == 1 else 0.10)
				_bass(buf, t0, beat * 1.8, 55.0, 0.35)
			else:
				_hat(buf, t0, 0.05)
		bar += s[0]

	var data := PackedByteArray()
	data.resize(n * 4)
	for i in n:
		var v := clampf(buf[i], -1.0, 1.0)
		var s16 := int(v * 30000.0)
		data.encode_s16(i * 4, s16)
		data.encode_s16(i * 4 + 2, s16)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.stereo = true
	w.mix_rate = RATE
	w.data = data
	w.save_to_wav(out)
	print("TEST SONG saved: %s  bpm=%.2f offset=%.3f bars=%d length=%.1f" % [out, bpm, offset, bars, length])
	quit()


func _add(buf: PackedFloat32Array, t: float, dur: float, f: Callable) -> void:
	var i0 := int(t * RATE)
	var cnt := int(dur * RATE)
	for i in cnt:
		var j := i0 + i
		if j >= buf.size():
			return
		buf[j] += f.call(float(i) / RATE)


func _kick(buf: PackedFloat32Array, t: float, amp: float) -> void:
	_add(buf, t, 0.25, func(x: float) -> float:
		var freq := 50.0 + 120.0 * exp(-x * 30.0)
		return amp * sin(TAU * freq * x - 4.0 * exp(-x * 30.0)) * exp(-x * 12.0))


func _snare(buf: PackedFloat32Array, t: float, amp: float) -> void:
	_add(buf, t, 0.2, func(x: float) -> float:
		return amp * (randf_range(-1.0, 1.0) * 0.8 + sin(TAU * 190.0 * x) * 0.4) * exp(-x * 18.0))


func _hat(buf: PackedFloat32Array, t: float, amp: float) -> void:
	var prev := [0.0]
	_add(buf, t, 0.06, func(x: float) -> float:
		var r := randf_range(-1.0, 1.0)
		var hp: float = r - prev[0]
		prev[0] = r
		return amp * hp * exp(-x * 60.0))


func _bass(buf: PackedFloat32Array, t: float, dur: float, hz: float, amp: float) -> void:
	_add(buf, t, dur, func(x: float) -> float:
		return amp * sin(TAU * hz * x) * minf(1.0, (dur - x) * 20.0) * minf(1.0, x * 200.0))


func _pad(buf: PackedFloat32Array, t: float, dur: float, hz: Array, amp: float) -> void:
	_add(buf, t, dur, func(x: float) -> float:
		var v := 0.0
		for h in hz:
			v += sin(TAU * h * x)
		return amp * v * minf(1.0, x * 4.0) * minf(1.0, (dur - x) * 4.0))
