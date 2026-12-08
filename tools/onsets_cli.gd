extends SceneTree
## 確認用: 解析で拾った音の粒を、指定した時間の範囲だけ表示する。
## godot --headless --path . --script tools/onsets_cli.gd -- --file=曲 --from=7.5 --to=9


func _init() -> void:
	var path := ""
	var from := 0.0
	var to := 10.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--file="):
			path = a.substr(7)
		if a.begins_with("--from="):
			from = float(a.substr(7))
		if a.begins_with("--to="):
			to = float(a.substr(5))
	var r := MusicAnalyzer.new().run(path)
	var ev: PackedFloat32Array = r.onsets
	var bl: float = 60.0 / r.bpm
	for i in ev.size() / 3:
		var t := ev[i * 3]
		if t >= from and t <= to:
			print("ONSET t=%.3f beat=%.3f s=%.2f band=%d" % [t, (t - r.offset) / bl, ev[i * 3 + 1], int(ev[i * 3 + 2])])
	quit()
