extends SceneTree
## BGM の 5 レイヤーを合成して assets/bgm/layer0〜4.wav に書き出すツール。
## 実行: Godot_..._console.exe --headless --path D:\Claude\FocusGame --script res://tools/make_bgm.gd
##
## 曲: 120 BPM、4/4 拍子 × 4 小節 = 8 秒ループ。コード Am → F → C → G。
## 全レイヤー同じ長さ・同じテンポ。音の尻尾はループの頭へ折り返して書くので、つなぎ目で途切れない。
##  layer0（0分〜）: パッド（やわらかい和音）
##  layer1（1分〜）: キック（4つ打ち）＋ベース
##  layer2（2分〜）: ハイハット（裏拍）＋クラップ（2・4拍）
##  layer3（3分〜）: アルペジオ（16分音符）
##  layer4（4分〜）: メロディ

const RATE := 32000
const BPM := 120.0
const BARS := 4
const STEP := 60.0 / BPM / 4.0          # 16分音符の長さ（秒）
const BAR_LEN := STEP * 16.0
const CHORDS := [[57, 60, 64], [53, 57, 60], [55, 60, 64], [55, 59, 62]]   # Am F C G
const ROOTS := [45, 41, 48, 43]

var n: int
var buf: PackedFloat32Array


func _init() -> void:
	n = int(round(BAR_LEN * BARS * RATE))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/bgm"))
	var makers := [_pad, _drums_bass, _hats, _arp, _lead]
	var layers: Array = []
	for i in makers.size():
		buf = PackedFloat32Array()
		buf.resize(n)
		makers[i].call()
		layers.append(_save("res://assets/bgm/layer%d.wav" % i))
	print("BGM layers written: %d samples each (%.2f s)" % [n, float(n) / RATE])
	# 試聴用: --preview=パス で、1 ループ(8秒)ごとにレイヤーが 1 つずつ増える短縮版を書き出す
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--preview="):
			_write_preview(layers, a.substr(10))
	quit()


func _write_preview(layers: Array, path: String) -> void:
	var db := [-11.0, -8.0, -15.0, -14.0, -13.0]   # main.gd の BGM_DB と同じ
	var loops := 7
	buf = PackedFloat32Array()
	buf.resize(n * loops)
	for L in loops:
		for i in layers.size():
			if L < i:
				continue
			var g := db_to_linear(db[i])
			var src: PackedFloat32Array = layers[i]
			for k in n:
				buf[L * n + k] += src[k] * g
	var keep_n := n
	n = buf.size()
	_save(path)
	n = keep_n


func _hz(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


# start 秒から len 秒、f(t) の値を足し込む（ループ長を超えた分は頭へ折り返す）
func _add(start: float, length: float, f: Callable) -> void:
	var s := int(round(start * RATE))
	var cnt := int(length * RATE)
	for i in cnt:
		var idx := (s + i) % n
		buf[idx] += f.call(float(i) / RATE)


func _env(t: float, attack: float, decay: float) -> float:
	return minf(t / attack, 1.0) * exp(-t / decay)


# ---- layer0: パッド ----
func _pad() -> void:
	for bar in BARS:
		for note in CHORDS[bar]:
			var hz := _hz(note)
			var length := BAR_LEN + 0.6
			_add(bar * BAR_LEN, length, func(t: float) -> float:
				var a := minf(t / 0.35, 1.0) * clampf((length - t) / 0.6, 0.0, 1.0)
				var v := sin(TAU * hz * t) + 0.6 * sin(TAU * hz * 1.003 * t) + 0.25 * sin(TAU * hz * 2.0 * t)
				return v * a * 0.09)


# ---- layer1: キック＋ベース ----
func _drums_bass() -> void:
	for bar in BARS:
		for beat in 4:
			var t0 := bar * BAR_LEN + beat * STEP * 4.0
			_add(t0, 0.35, func(t: float) -> float:
				var f := 45.0 + 85.0 * exp(-t / 0.03)
				return sin(TAU * f * t + 0.0) * exp(-t / 0.12) * 0.8)
		var root: int = ROOTS[bar]
		for e in 8:   # 8分音符でオクターブを行き来
			var hz := _hz(root + (12 if e % 2 == 1 else 0) - 12)
			_add(bar * BAR_LEN + e * STEP * 2.0, 0.24, func(t: float) -> float:
				var v := sin(TAU * hz * t) + 0.5 * sin(TAU * hz * 2.0 * t) + 0.25 * sin(TAU * hz * 3.0 * t)
				return v * _env(t, 0.005, 0.11) * 0.28)


# ---- layer2: ハイハット＋クラップ ----
func _hats() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var noise := PackedFloat32Array()
	noise.resize(int(0.3 * RATE))
	var prev := 0.0
	for i in noise.size():
		var w := rng.randf_range(-1.0, 1.0)
		noise[i] = w - prev   # 差分で高い音寄りに
		prev = w
	for bar in BARS:
		for e in 8:
			if e % 2 == 1:   # 裏拍
				_add(bar * BAR_LEN + e * STEP * 2.0, 0.06, func(t: float) -> float:
					return noise[int(t * RATE)] * exp(-t / 0.015) * 0.22)
		for beat in [1, 3]:
			_add(bar * BAR_LEN + beat * STEP * 4.0, 0.25, func(t: float) -> float:
				var v := noise[int(t * RATE)] * 0.7 + sin(TAU * 190.0 * t) * 0.3
				return v * exp(-t / 0.06) * 0.35)


# ---- layer3: アルペジオ ----
func _arp() -> void:
	var order := [0, 1, 2, 1]
	for bar in BARS:
		var ch: Array = CHORDS[bar]
		for s in 16:
			var note: int = ch[order[s % 4]] + 12 + (12 if s >= 8 and s % 4 == 2 else 0)
			var hz := _hz(note)
			_add(bar * BAR_LEN + s * STEP, 0.2, func(t: float) -> float:
				var v := tanh(2.5 * sin(TAU * hz * t))
				return v * _env(t, 0.003, 0.06) * 0.10)


# ---- layer4: メロディ ----
func _lead() -> void:
	# [小節, 開始16分, 長さ16分, MIDI]
	var mel := [
		[0, 0, 4, 76], [0, 4, 2, 74], [0, 6, 2, 72], [0, 8, 6, 69],
		[1, 0, 2, 69], [1, 2, 2, 72], [1, 4, 4, 74], [1, 8, 4, 72], [1, 12, 4, 69],
		[2, 0, 4, 67], [2, 4, 2, 69], [2, 6, 2, 72], [2, 8, 6, 76],
		[3, 0, 4, 74], [3, 4, 4, 71], [3, 8, 4, 67], [3, 12, 4, 71],
	]
	for m in mel:
		var hz := _hz(m[3])
		var length: float = m[2] * STEP
		_add(m[0] * BAR_LEN + m[1] * STEP, length + 0.15, func(t: float) -> float:
			var vib := 1.0 + 0.004 * sin(TAU * 5.5 * t) * minf(t / 0.3, 1.0)
			var ph := TAU * hz * vib * t
			var v := sin(ph) + 0.45 * sin(2.0 * ph) + 0.25 * sin(3.0 * ph) + 0.12 * sin(4.0 * ph)
			var a := minf(t / 0.015, 1.0) * (0.75 + 0.25 * exp(-t / 0.1))
			if t > length:
				a *= exp(-(t - length) / 0.04)
			return v * a * 0.10)


func _save(path: String) -> PackedFloat32Array:
	var peak := 0.0
	for v in buf:
		peak = maxf(peak, absf(v))
	var g := 0.85 / peak if peak > 0.0 else 1.0
	var normalized := PackedFloat32Array()
	normalized.resize(n)
	for i in n:
		normalized[i] = buf[i] * g
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	s.save_to_wav(ProjectSettings.globalize_path(path))
	print("saved ", path, "  peak=", peak)
	return normalized
