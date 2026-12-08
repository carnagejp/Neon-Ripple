extends SceneTree
## 確認用: 曲を解析して結果を表示する。
## godot --headless --path . --script tools/analyze_cli.gd -- --file=C:/x/song.mp3


func _init() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--file="):
			path = a.substr(7)
	var an := MusicAnalyzer.new()
	var t0 := Time.get_ticks_msec()
	var r := an.run(path)
	var ms := Time.get_ticks_msec() - t0
	if not r.ok:
		print("ANALYZE FAILED: ", r.error)
	else:
		print("ANALYZE ok  bpm=%.3f offset=%.4f bar_phase=%d conf=%.3f duration=%.1f  time=%d ms" % [
			r.bpm, r.offset, r.bar_phase, r.confidence, r.duration, ms])
		var e: PackedFloat32Array = r.energy
		var line := ""
		for i in range(0, e.size(), int(r.energy_fps * 2)):
			line += "%d " % int(e[i] * 100)
		print("ENERGY(2s) ", line)
	quit()
