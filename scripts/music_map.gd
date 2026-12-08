class_name MusicMap
extends RefCounted
## 解析結果（＋手直し）から、拍・小節の頭・小節ごとの盛り上がりを引くための道具。

const QUIET_LEVEL := 0.32    # これより静かな小節には玉を出さない（一番盛り上がる所を 1 とした音量）

var bpm := 120.0
var offset := 0.0            # 最初の拍の時刻（秒）
var bar_phase := 0           # 何拍目が小節の頭か（0〜3）
var duration := 0.0
var bar_levels := PackedFloat32Array()   # 小節ごとの盛り上がり（0〜1 くらい）


func _init(d: Dictionary) -> void:
	bpm = float(d.bpm)
	offset = float(d.offset)
	bar_phase = int(d.bar_phase)
	duration = float(d.duration)
	var energy: PackedFloat32Array = d.energy
	var efps: float = d.energy_fps
	# 小節ごとの平均音量 → 上位 10% くらいを 1 として割る
	var bars := int(ceil((duration - bar_start(0)) / bar_len())) + 1
	var raw := PackedFloat32Array()
	for b in bars:
		var t0 := maxf(bar_start(b), 0.0)
		var t1 := bar_start(b + 1)
		var i0 := int(t0 * efps)
		var i1 := mini(int(t1 * efps), energy.size())
		var s := 0.0
		for i in range(i0, i1):
			s += energy[i]
		raw.append(s / (i1 - i0) if i1 > i0 else 0.0)
	var sorted := raw.duplicate()
	sorted.sort()
	var ref := sorted[int((sorted.size() - 1) * 0.9)] if sorted.size() > 0 else 1.0
	if ref <= 0.0:
		ref = 1.0
	for v in raw:
		bar_levels.append(clampf(v / ref, 0.0, 1.2))


func beat_len() -> float:
	return 60.0 / bpm


func bar_len() -> float:
	return beat_len() * 4.0


# 小節 b の頭の時刻（b = 0 は曲の最初の小節。少しだけマイナスになることもある）
func bar_start(b: int) -> float:
	var first := offset + bar_phase * beat_len()
	if first > bar_len() - 0.001:
		first -= bar_len()
	return first + b * bar_len()


func bar_at(t: float) -> int:
	return int(floor((t - bar_start(0)) / bar_len() + 1e-6))


func level(b: int) -> float:
	if b < 0 or b >= bar_levels.size():
		return 0.0
	return bar_levels[b]


func quiet(b: int) -> bool:
	return level(b) < QUIET_LEVEL or bar_start(b + 1) > duration


# t 以降で最初の、q 拍刻みの位置（拍の格子にそろえる）
func quantize_up(t: float, q_beats: float) -> float:
	var q := q_beats * beat_len()
	return offset + ceil((t - offset) / q - 1e-4) * q
