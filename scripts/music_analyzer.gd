class_name MusicAnalyzer
extends RefCounted
## 曲ファイル（WAV / MP3 / OGG）を読み込んで、BPM・拍の位置・小節の頭・小節ごとの音量を推定する。
## 別スレッドで run() を呼ぶ。進み具合は progress（0〜1）で見られる。
## 推定は「テンポが一定の 4 拍子の曲」を前提にしている（テンポが揺れる曲・変拍子は苦手）。

const SR := 11025.0          # 解析用のサンプリング周波数（4 倍速で読み出して間引く）
const HOP := 128             # 何サンプルごとに 1 コマにするか（約 11.6 ミリ秒）
const FPS := SR / HOP        # 1 秒あたりのコマ数（約 86）
const ENERGY_FPS := 20.0     # 保存する音量の細かさ（1 秒あたり）
const MIN_BPM := 70.0
const MAX_BPM := 190.0
const VERSION := 2             # 解析結果の形式（変えたら古い保存結果は解析し直す）

var progress := 0.0
var cancel := false


static func load_stream(path: String) -> AudioStream:
	var ext := path.get_extension().to_lower()
	match ext:
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
	return null


# 解析結果のキャッシュの名前（パス・大きさ・更新時刻から作る。曲が差し替わったら別物扱い）
static func cache_key(path: String) -> String:
	var size := 0
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null:
		size = f.get_length()
	return ("%s|%d|%d" % [path, size, FileAccess.get_modified_time(path)]).md5_text()


func run(path: String) -> Dictionary:
	var stream := load_stream(path)
	if stream == null:
		return {"ok": false, "error": "読み込めませんでした（WAV / MP3 / OGG のみ）"}
	var length := stream.get_length()
	if length < 10.0:
		return {"ok": false, "error": "曲が短すぎます（10 秒以上の曲を選んでください）"}

	# ---- 1. 音を波形に戻しながら、帯域ごとの音の強さをコマごとに集める ----
	var pb := stream.instantiate_playback()
	pb.start(0.0)
	var mix_rate := AudioServer.get_mix_rate()
	var scale := mix_rate / SR               # 4 倍速で読むと 44100→11025 相当
	var total_frames := int(length * SR)
	var n_hops := total_frames / HOP
	var low := PackedFloat32Array()          # 低音（キック・ベース）
	var mid := PackedFloat32Array()
	var high := PackedFloat32Array()         # 高音（ハイハット・スネア）
	var rms := PackedFloat32Array()
	low.resize(n_hops)
	mid.resize(n_hops)
	high.resize(n_hops)
	rms.resize(n_hops)
	var a1 := 1.0 - exp(-TAU * 150.0 / SR)
	var a2 := 1.0 - exp(-TAU * 1800.0 / SR)
	var lp1 := 0.0
	var lp2 := 0.0
	var hop_i := 0
	var in_hop := 0
	var el := 0.0
	var em := 0.0
	var eh := 0.0
	var et := 0.0
	var done := false
	while not done:
		if cancel:
			return {"ok": false, "error": "キャンセル"}
		var buf: PackedVector2Array = pb.mix_audio(scale, 4096)
		if buf.is_empty():
			break
		for v in buf:
			var m := (v.x + v.y) * 0.5
			lp1 += a1 * (m - lp1)
			lp2 += a2 * (m - lp2)
			var b_mid := lp2 - lp1
			var b_high := m - lp2
			el += lp1 * lp1
			em += b_mid * b_mid
			eh += b_high * b_high
			et += m * m
			in_hop += 1
			if in_hop == HOP:
				low[hop_i] = el
				mid[hop_i] = em
				high[hop_i] = eh
				rms[hop_i] = sqrt(et / HOP)
				el = 0.0
				em = 0.0
				eh = 0.0
				et = 0.0
				in_hop = 0
				hop_i += 1
				if hop_i >= n_hops:
					done = true
					break
		progress = 0.7 * float(hop_i) / n_hops
	n_hops = hop_i
	if n_hops < int(FPS * 10.0):
		return {"ok": false, "error": "音を取り出せませんでした"}

	# ---- 2. 音の立ち上がり（オンセット）の強さ ----
	var low_flux := _flux(low, n_hops)
	var mid_flux := _flux(mid, n_hops)
	var high_flux := _flux(high, n_hops)
	var env := PackedFloat32Array()
	env.resize(n_hops)
	for i in n_hops:
		env[i] = low_flux[i] + mid_flux[i] + high_flux[i]
	env = _subtract_local_mean(env, int(FPS * 0.4))
	progress = 0.75

	# ---- 3. テンポ（自己相関でおおよそ → 全体の拍に一番よく合う値に絞り込む） ----
	var bpm0 := _rough_tempo(env)
	progress = 0.82
	var peaks := _peaks(env)
	var best := _refine(peaks, bpm0 * 0.97, bpm0 * 1.03, 0.02)
	best = _refine(peaks, best.bpm - 0.03, best.bpm + 0.03, 0.002)
	var bpm: float = best.bpm
	var period := 60.0 / bpm
	var offset := fposmod(best.phase, period)
	progress = 0.92

	# ---- 3.5 音の粒（打音）を一つずつ: 時刻・強さ・どの帯域の音か（0=低音 1=中音 2=高音） ----
	var onsets := _onset_events(peaks, low_flux, mid_flux, high_flux)

	# ---- 4. 小節の頭（4 拍のうちどれか） ----
	# 低音の立ち上がりが強い拍と、音量がぐっと上がる拍を小節の頭とみなす
	var n_beats := int((n_hops / FPS - offset) / period)
	var score := [0.0, 0.0, 0.0, 0.0]
	for k in n_beats:
		var t := offset + k * period
		var i := int(t * FPS)
		var s := 0.0
		for j in range(i - 2, i + 3):
			if j >= 0 and j < n_hops:
				s = maxf(s, low_flux[j])
		var before := _mean(rms, i - int(period * 4 * FPS), i)
		var after := _mean(rms, i, i + int(period * 4 * FPS))
		score[k % 4] += s + 4.0 * maxf(0.0, after - before)
	var bar_phase := 0
	for k in 4:
		if score[k] > score[bar_phase]:
			bar_phase = k

	# ---- 5. 保存用に間引いた音量（小節ごとの盛り上がりを見るのに使う） ----
	var step := int(round(FPS / ENERGY_FPS))
	var energy := PackedFloat32Array()
	var onset := PackedFloat32Array()
	for i in range(0, n_hops - step + 1, step):
		energy.append(_mean(rms, i, i + step))
		var mx := 0.0
		for j in step:
			mx = maxf(mx, env[i + j])
		onset.append(mx)
	progress = 1.0
	return {
		"ok": true,
		"path": path,
		"duration": length,
		"bpm": bpm,
		"offset": offset,
		"bar_phase": bar_phase,
		"auto_bpm": bpm,
		"auto_offset": offset,
		"auto_bar_phase": bar_phase,
		"confidence": best.score,
		"energy": energy,
		"onset": onset,
		"onsets": onsets,
		"version": VERSION,
		"energy_fps": FPS / step,
	}


# 音の強さの増え方（対数で見て、増えた分だけ）。帯域ごとに大きさをそろえる。
func _flux(e: PackedFloat32Array, n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var prev := log(1.0 + 1000.0 * e[0])
	var sum := 0.0
	for i in range(1, n):
		var cur := log(1.0 + 1000.0 * e[i])
		var d := maxf(0.0, cur - prev)
		out[i] = d
		sum += d
		prev = cur
	var mean := sum / n
	if mean > 0.0:
		for i in n:
			out[i] /= mean
	return out


func _subtract_local_mean(e: PackedFloat32Array, w: int) -> PackedFloat32Array:
	var n := e.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var acc := 0.0
	var cnt := 0
	var lo := 0
	var hi := 0
	for i in n:
		while hi < mini(n, i + w + 1):
			acc += e[hi]
			hi += 1
			cnt += 1
		while lo < i - w:
			acc -= e[lo]
			lo += 1
			cnt -= 1
		out[i] = maxf(0.0, e[i] - acc / cnt)
	return out


func _mean(a: PackedFloat32Array, i0: int, i1: int) -> float:
	i0 = maxi(i0, 0)
	i1 = mini(i1, a.size())
	if i1 <= i0:
		return 0.0
	var s := 0.0
	for i in range(i0, i1):
		s += a[i]
	return s / (i1 - i0)


# 自己相関でおおよその BPM。120 前後を少しひいきする（倍・半分の取り違えを減らすため）。
func _rough_tempo(env: PackedFloat32Array) -> float:
	# 曲の真ん中あたり最大 90 秒だけ使う（時間の節約）
	var n := env.size()
	var w := mini(n, int(FPS * 90.0))
	var start := (n - w) / 2
	var seg := env.slice(start, start + w)
	var min_lag := int(floor(FPS * 60.0 / MAX_BPM))
	var max_lag := int(ceil(FPS * 60.0 / MIN_BPM))
	var ac := PackedFloat32Array()
	ac.resize(max_lag * 2 + 2)
	for lag in range(min_lag / 2, max_lag * 2 + 2):
		var s := 0.0
		for i in range(0, w - lag):
			s += seg[i] * seg[i + lag]
		ac[lag] = s / (w - lag)
	var best_lag := min_lag
	var best_score := -1.0
	for lag in range(min_lag, max_lag + 1):
		var sc := ac[lag] + 0.5 * ac[lag * 2] + 0.25 * ac[lag / 2]
		var bpm := FPS * 60.0 / lag
		var oct := log(bpm / 120.0) / log(2.0)
		sc *= exp(-0.5 * oct * oct / (0.9 * 0.9))
		if sc > best_score:
			best_score = sc
			best_lag = lag
	# 前後の値から、コマの間の細かい位置を補う
	var y0 := ac[best_lag - 1]
	var y1 := ac[best_lag]
	var y2 := ac[best_lag + 1]
	var den := y0 - 2.0 * y1 + y2
	var frac := 0.0
	if absf(den) > 1e-9:
		frac = clampf(0.5 * (y0 - y2) / den, -0.5, 0.5)
	return FPS * 60.0 / (best_lag + frac)


# 立ち上がりの山（時刻と強さ）
func _peaks(env: PackedFloat32Array) -> Array:
	var n := env.size()
	var sum := 0.0
	for v in env:
		sum += v
	var th := sum / n
	var out: Array = []
	for i in range(1, n - 1):
		var v := env[i]
		if v > th and v >= env[i - 1] and v > env[i + 1]:
			var den := env[i - 1] - 2.0 * v + env[i + 1]
			var frac := 0.0
			if absf(den) > 1e-9:
				frac = clampf(0.5 * (env[i - 1] - env[i + 1]) / den, -0.5, 0.5)
			out.append(Vector2((i + frac + 0.5) / FPS, v))   # コマの真ん中を時刻とする
	return out


# BPM を lo〜hi の範囲で step 刻みに試し、山が一番そろう BPM と拍の位置を返す
func _refine(peaks: Array, lo: float, hi: float, step: float) -> Dictionary:
	const BINS := 64
	var best := {"bpm": lo, "phase": 0.0, "score": -1.0}
	var bpm := lo
	while bpm <= hi + 1e-9:
		var period := 60.0 / bpm
		var hist := PackedFloat32Array()
		hist.resize(BINS)
		var total := 0.0
		for p in peaks:
			var ph: float = fposmod(p.x, period) / period
			hist[int(ph * BINS) % BINS] += p.y
			total += p.y
		for b in BINS:
			var s := hist[b] + 0.5 * (hist[(b + 1) % BINS] + hist[(b + BINS - 1) % BINS])
			if s > best.score:
				# その付近の山の重み付き平均で、拍の位置を細かく決める
				best = {"bpm": bpm, "phase": _phase_mean(peaks, period, (b + 0.5) / BINS * period), "score": s}
		if total > 0.0:
			pass
		bpm += step
	var tot := 0.0
	for p in peaks:
		tot += p.y
	if tot > 0.0:
		best.score = best.score / tot
	return best


func _phase_mean(peaks: Array, period: float, center: float) -> float:
	var win := minf(0.04, period * 0.15)
	var acc := 0.0
	var wsum := 0.0
	for p in peaks:
		var d: float = fposmod(p.x - center + period * 0.5, period) - period * 0.5
		if absf(d) < win:
			acc += d * p.y
			wsum += p.y
	if wsum > 0.0:
		return center + acc / wsum
	return center


# 山を 50 ミリ秒以内で間引き（強い方を残す）、強さを 0〜1 くらいにそろえ、帯域を決める。
# 返り値は [時刻, 強さ, 帯域] を 3 つずつ並べた配列。
func _onset_events(peaks: Array, lf: PackedFloat32Array, mf: PackedFloat32Array, hf: PackedFloat32Array) -> PackedFloat32Array:
	var kept: Array = []
	for p in peaks:
		if not kept.is_empty() and p.x - kept[-1].x < 0.05:
			if p.y > kept[-1].y:
				kept[-1] = p
			continue
		kept.append(p)
	var vals: Array = []
	for p in kept:
		vals.append(p.y)
	vals.sort()
	var ref: float = vals[int((vals.size() - 1) * 0.95)] if vals.size() > 0 else 1.0
	var out := PackedFloat32Array()
	var n := lf.size()
	for p in kept:
		var i := int(p.x * FPS)
		var b := [0.0, 0.0, 0.0]
		for j in range(i - 1, i + 2):
			if j >= 0 and j < n:
				b[0] = maxf(b[0], lf[j])
				b[1] = maxf(b[1], mf[j])
				b[2] = maxf(b[2], hf[j])
		var band := 0
		if b[1] > b[band]:
			band = 1
		if b[2] > b[band]:
			band = 2
		out.append(p.x)
		out.append(minf(p.y / ref, 1.5))
		out.append(band)
	return out
