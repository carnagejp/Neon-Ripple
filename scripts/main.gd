extends Node2D
## 集中力ゲーム本体。
## 中央のキャラクターを A / D で回し、左右の壁で全方向から飛んでくる玉を受ける。
## 1 回でも顔に当たったらゲームオーバー。SPACE でリトライ。

# ---------------- 調整用パラメータ ----------------
const ROT_SPEED_DEG := 330.0      # 回転の速さ（度/秒）
const WALL_HALF_DEG := 36.0       # 開始時の、壁 1 枚が受けられる角度の半分
const SAFE_RATIO := 0.72          # 公平さチェックでは盾を少し小さめに見積もる
const SYMMETRIC_CHANCE := 0.4     # パターンが 180 度対称版になる確率
const REACT_MARGIN := 0.10        # 公平さチェックで足す反応時間（秒）
const FIRST_ARRIVAL := 4.0       # 最初の玉が壁に届く時刻（秒）

const WALL_RADIUS := 95.0         # 中心から壁までの距離（px）
const FACE_RADIUS := 56.0         # 顔の半径（px）
const LINE_W := 3.5               # キャラクターの線の太さ
# キャラのやわらかさ（スライムのような弾み）
const EYE_SAG := 0.07           # 傾けた時に、目が下（画面の下）へ寄る量（顔の半径に対する割合）
const EYE_LAG := 0.16           # 回している間、目が回転と逆へ遅れる量（同上）
const JELLY_K := 170.0          # ばねの強さ（大きいほど速く戻る）
const JELLY_DAMP := 8.0         # 揺れの収まりやすさ（小さいほどよく弾む）
const SQUASH := 0.07            # 回し始め・止めた時に顔がつぶれる量
const SPAWN_RADIUS := 345.0       # 玉が現れる距離（画面上 px）
const BALL_RADIUS := 7.0

const NEON: Array[Color] = [
	Color("ff2bd6"), Color("00f0ff"), Color("39ff14"),
	Color("fff01f"), Color("ff6b1a"), Color("b026ff"),
]
const SAVE_PATH := "user://best.cfg"
# BGM: 5 レイヤー（tools/make_bgm.gd で作成）。layer i は i 分から重なる。各レイヤーの音量(dB)
const BGM_DB := [-11.0, -8.0, -15.0, -14.0, -13.0]
const BGM_FADE := 1.5             # レイヤーが入ってくるときのフェード秒数
const TURN_SEPARATION_PX := 45.0  # 向きを変える必要がある玉どうしの、最低限の距離の差（px）
const SPEED_START := 57.5       # 開始時の玉の速さ（px/秒）
const SPEED_STEP := 20.4          # 1 分ごとに上がる速さ（以前 25.5。以前の4分の速さに5分で届く）
const SPEED_MAX := 210.0
const STREAM_SHIFT_DEG := 14.0    # 連打で 1 発ごとにずらす角度
const ZIG_DRIFT_DEG := 8.0        # 行ったり来たりのパターンで、1発ごとにずらす角度
const BIG_RIPPLE_CHANCE := 0.1   # 玉を受けた時に、大きく広がる波紋になる確率
const PATTERN_GAP_BEATS := 2.5   # パターンとパターンの間の休み（拍）。以前は 2.0
const PHASE2_AT := 360.0         # この時刻（秒）で第2モードへ（通常モードのみ）
const PHASE2_DIFF_START := 120.0  # 第2モードの開始時の難しさ（何秒目相当か）
const TRAIL_POINTS := 12          # 第2モードの玉の軌跡の長さ（1/60秒ごとの点の数）
const TRAIL_ALPHA := 0.18         # 軌跡の濃さ
const TRAIL_WIDTH := 7.4          # 軌跡の芯の太さ（px）。以前は 4.9
# 受けた時の音（ペンタトニック。パターンの何発目かで音が上がっていく）
const NOTE_HZ := [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66, 1318.51]


# ---------------- 難易度カーブ（t = 経過秒） ----------------
# 第2モード（6分〜）では、第2モードを始めた時を「2分」として難しさを数え直す
func _diff_time(t: float) -> float:
	if phase == 4 and t >= p2_start:
		return PHASE2_DIFF_START + (t - p2_start)
	return t

func base_speed(t: float) -> float:
	t = _diff_time(t)
	# 玉の速さは 1 分ごとに段階的に上がる（px/秒）。
	# 0分: 57 / 1分: 78 / 2分: 98 / 3分: 119 / 4分: 139 / 5分: 159 / 6分: 180 / 7分: 200 / 8分以降: 210
	var level := floorf(t / 60.0)
	return minf(SPEED_START + SPEED_STEP * level, SPEED_MAX)

func beat(t: float) -> float:
	t = _diff_time(t)
	# パターン内の玉と玉の間隔（拍）。量を倍にするため以前の半分。
	# 0秒: 0.39s / 60秒: 0.29s / 120秒: 0.22s / 180秒: 0.19s / 300秒: 0.16s
	# （大きく回る必要がある所は、公平さチェックで自動的に間隔が少し延びる）
	return (0.28 + 0.5 * exp(-t / 110.0)) * 0.5

func pattern_extra(t: float) -> int:      # 時間とともにパターンが長くなる
	return int(t / 60.0)


# ---------------- パターン ----------------
# 各ステップ: [角度(度), 前の玉からの拍数, 左右同時か]
# 基準角度はランダム、左右反転もランダム。中身の並びは毎回同じ規則。
func _make_pattern(t: float) -> Array:
	t = _diff_time(t)
	var pool := ["spiral", "zigzag", "stream"]
	if t >= 30.0:
		pool += ["wave"]
	if t >= 60.0:
		pool += ["triplet", "zigzag90"]
	if t >= 120.0:
		pool += ["spiral_fast"]
	var kind: String = pool[randi() % pool.size()]
	if debug_pattern != "":   # 確認用: --pattern=zigzag90 などで固定
		kind = debug_pattern
	var n := 0
	var steps: Array = []
	match kind:
		"spiral":       # 一方向にぐるぐる回り続ける
			n = 6 + pattern_extra(t)
			for i in n:
				steps.append([i * 30.0, 1.0, false])
		"spiral_fast":  # 大きめの角度で回る
			n = 8 + pattern_extra(t)
			for i in n:
				steps.append([i * 45.0, 1.0, false])
		# 行ったり来たりは、1発ごとに ZIG_DRIFT_DEG ずつずらす（同じ所に並んで一直線にならないように。
		# 90度の行き来は右回りと左回りが同じ距離で迷うので、ずらしてどちら回りか決まるようにする）
		"zigzag":       # 60度の間を行ったり来たり
			n = 6 + pattern_extra(t)
			for i in n:
				steps.append([60.0 * (i % 2) + i * ZIG_DRIFT_DEG, 1.0, false])
		"zigzag90":     # 90度の間を行ったり来たり
			n = 6 + pattern_extra(t)
			for i in n:
				steps.append([90.0 * (i % 2) + i * ZIG_DRIFT_DEG, 1.0, false])
		"stream":       # 少しずつズレながらの速い連打 → 90度先へ → また連打
			var groups := 2 + pattern_extra(t) / 2
			for g in groups:
				for k in 4:
					steps.append([g * 90.0 + k * STREAM_SHIFT_DEG, 1.0 if k == 0 else 0.5, false])
		"wave":         # 0→30→60→90→60→30→0 と揺れる
			var seq := [0.0, 30.0, 60.0, 90.0, 60.0, 30.0]
			n = 7 + pattern_extra(t)
			for i in n:
				steps.append([seq[i % seq.size()], 1.0, false])
		"triplet":      # 3連 → 90度先で3連 → …（タタタ・タタタ）
			var groups := 3 + pattern_extra(t) / 2
			for g in groups:
				for k in 3:
					steps.append([(g % 2) * 90.0 + k * STREAM_SHIFT_DEG, 1.5 if k == 0 else 0.5, false])
	# どのパターンにも 180 度対称版がある（反対側からも同時に来る。左右の盾で同時に受ける）
	if randf() < SYMMETRIC_CHANCE or debug_symmetric:
		for s in steps:
			s[2] = true
	return steps


# その時刻での盾の角度の半分（度）。盾の大きさはずっと同じ（縮小は廃止）。
func wall_half_at(_t: float) -> float:
	return WALL_HALF_DEG


# ---------------- 状態 ----------------
var wall_r: float
var face_r: float
var eye_off := Vector2.ZERO     # 目のずれ（キャラの向きでの座標）
var eye_vel := Vector2.ZERO
var squash := 0.0               # 顔のつぶれ（+ で横長）
var squash_vel := 0.0
var spin := 0.0                 # なめらかにした回転の速さ（-1..1）
var prev_rot := 0.0
var playing := false
var elapsed := 0.0
var over_time := 0.0
var char_rot := 0.0
var field_rot := 0.0           # 第2モード: フィールドと玉の回転
var phase := 1                 # 1 = 通常 / 2 = 第2モードへの切り替え中 / 3 = Ready? 待ち / 4 = 第2モード
var p2_start := 0.0            # 第2モードを始めた時刻
var intro_time := 0.0
var debug_start := 0.0         # 確認用: --start-at=秒 でその時刻から始める
var ready_label: Label
var ready_sub: Label
var balls: Array = []
var pending: Array = []
var last_arrive := 0.0
var last_angle := 0.0
var last_color_idx := -1
var sparks: Array = []
var ripples: Array = []
var wall_half := WALL_HALF_DEG    # 今の盾の角度の半分（度）。縮むときは少しかけて縮める
var ring_flash := 0.0             # 外周の円の光り具合
var next_minute := 60.0
var sfx_streams: Array = []
var sfx_players: Array = []
var sfx_next := 0
var bgm_players: Array = []
var bgm_gain: Array = []          # 各レイヤーの今の音量（0〜1）
var flash := 0.0
var paused := false
var flow_test := false
var killer = null
var best := 0.0
var new_best := false
var autoplay := false
var autoplay_limit := 400.0
var next_report := 30.0
var debug_pattern := ""
var debug_symmetric := false
var shot_at := -1.0
var shot_path := ""

# 曲モード
var music_mode := false
var mmap: MusicMap = null
var music_player: AudioStreamPlayer
var plan_done := false            # 曲の最後まで予定を入れ終わった
var cleared := false
var minute_count := 0
var free_clock := false           # 確認用: 曲の再生位置に合わせず、フレームの時間だけで進める
var dump_plan := false

var timer_label: Label
var over_label: Label
var sub_label: Label
var pause_label: Label


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	autoplay = args.has("--autoplay")
	flow_test = args.has("--flow-test")
	for a in args:
		if a.begins_with("--pattern="):
			debug_pattern = a.substr(10)
		if a == "--symmetric":
			debug_symmetric = true
		if a.begins_with("--limit="):
			autoplay_limit = float(a.substr(8))
		if a.begins_with("--shot="):   # 例: --shot=20:C:/tmp/a.png（20秒時点の画面を保存）
			var parts := a.substr(7).split(":", true, 1)
			shot_at = float(parts[0])
			shot_path = parts[1]
		if a.begins_with("--music="):  # 確認用: 曲を直接指定して曲モードで始める
			_debug_load_music(a.substr(8))
		if a == "--guide":   # 確認用: 設定を保存せずにガイドをオンにする
			Settings.guide = true
		if a == "--dump-plan":
			dump_plan = true
		if a.begins_with("--strip="):   # 確認用: その時刻から、キャラの周りを 4 フレームごとに 10 枚並べた画像を保存
			var sp := a.substr(8).split(":", true, 1)
			_strip(float(sp[0]), sp[1])
		if a.begins_with("--start-at="):
			debug_start = float(a.substr(11))
		if a == "--free-clock":
			free_clock = true
	wall_r = WALL_RADIUS
	face_r = FACE_RADIUS
	music_mode = Settings.music_mode and not Settings.music.is_empty() and Settings.music_stream != null
	if music_mode:
		mmap = MusicMap.new(Settings.music)
	_build_ui()
	_build_sfx()
	_build_bgm()
	_build_music()
	_load_best()
	_start()
	if flow_test:
		_run_flow_test()


# キャラクター（手描き案 assets/character_src.png を清書したもの）をコードで描く。
# 丸い顔・縦線の目・左右の弧の壁。壁の弧の角度は当たり判定（wall_half）と同じ。
func _draw_character(c: Vector2, rot: float, tint: Color) -> void:
	var half := deg_to_rad(wall_half)
	# 外側のぼんやりした光 → 本体の線、の順に重ねる
	for pass_i in 3:
		var w: float = [12.0, 7.0, LINE_W][pass_i]
		var col := Color(tint, [0.06, 0.12, 1.0][pass_i])
		# 顔（やわらかくつぶれる。線の太さは変えない）
		draw_set_transform(c, rot, Vector2.ONE)
		var face := PackedVector2Array()
		for i in 97:
			var a := TAU * i / 96.0
			face.append(Vector2(cos(a) * face_r * (1.0 + squash), sin(a) * face_r * (1.0 - squash)))
		draw_polyline(face, col, w, true)
		# 目（縦線）。傾きと回転の勢いで、ばねのように少しずれる
		for ex in [-0.30, 0.30]:
			var top := Vector2(ex * face_r * (1.0 + squash), -0.48 * face_r * (1.0 - squash)) + eye_off
			var bottom := Vector2(ex * face_r * (1.0 + squash), 0.06 * face_r * (1.0 - squash)) + eye_off
			draw_line(top, bottom, col, w, true)
			_cap(top, w, col)
			_cap(bottom, w, col)
		# 左右の壁
		for base in [0.0, PI]:
			draw_arc(Vector2.ZERO, wall_r, base - half, base + half, 48, col, w, true)
			_cap(Vector2.from_angle(base - half) * wall_r, w, col)
			_cap(Vector2.from_angle(base + half) * wall_r, w, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _cap(p: Vector2, w: float, col: Color) -> void:
	draw_circle(p, w * 0.5, col, true, -1.0, true)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var vp := Vector2(1280, 720)

	timer_label = Label.new()
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.position = Vector2(0, 12)
	timer_label.size = Vector2(vp.x, 60)
	timer_label.add_theme_font_size_override("font_size", 44)
	timer_label.add_theme_font_override("font", Settings.big_font)
	layer.add_child(timer_label)

	over_label = Label.new()
	over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	over_label.position = Vector2(0, vp.y * 0.5 - 150)
	over_label.size = Vector2(vp.x, 80)
	over_label.add_theme_font_size_override("font_size", 64)
	over_label.add_theme_font_override("font", Settings.big_font)
	over_label.add_theme_color_override("font_color", Color("ff2b4a"))
	over_label.text = "GAME OVER"
	layer.add_child(over_label)

	sub_label = Label.new()
	sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_label.position = Vector2(0, vp.y * 0.5 + 70)
	sub_label.size = Vector2(vp.x, 160)
	sub_label.add_theme_font_size_override("font_size", 30)
	layer.add_child(sub_label)

	pause_label = Label.new()
	pause_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_label.position = Vector2(0, vp.y * 0.5 + 110)
	pause_label.size = Vector2(vp.x, 120)
	pause_label.add_theme_font_size_override("font_size", 34)
	pause_label.add_theme_color_override("font_color", Color("00f0ff"))
	pause_label.text = "PAUSED\nSPACE : RESUME      ESC : TITLE"
	pause_label.visible = false
	layer.add_child(pause_label)

	# 第2モードの前の「Ready?」
	ready_label = Label.new()
	ready_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ready_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ready_label.position = Vector2(0, vp.y * 0.5 - 60)
	ready_label.size = Vector2(vp.x, 120)
	ready_label.add_theme_font_size_override("font_size", 84)
	ready_label.add_theme_font_override("font", Settings.big_font)
	ready_label.add_theme_color_override("font_color", Color("00f0ff"))
	ready_label.add_theme_color_override("font_shadow_color", Color(0, 0.94, 1, 0.5))
	ready_label.add_theme_constant_override("shadow_outline_size", 10)
	ready_label.text = "Ready?"
	ready_label.visible = false
	layer.add_child(ready_label)
	ready_sub = Label.new()
	ready_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ready_sub.position = Vector2(0, vp.y * 0.5 + 150)
	ready_sub.size = Vector2(vp.x, 100)
	ready_sub.add_theme_font_size_override("font_size", 28)
	ready_sub.text = "A / D : ROTATE THE FIELD\nSPACE : START"
	ready_sub.visible = false
	layer.add_child(ready_sub)


func _start() -> void:
	playing = true
	elapsed = 0.0
	char_rot = 0.0
	field_rot = 0.0
	phase = 1
	ready_label.visible = false
	ready_sub.visible = false
	balls.clear()
	pending.clear()
	sparks.clear()
	ripples.clear()
	next_minute = 60.0
	minute_count = 0
	wall_half = WALL_HALF_DEG
	ring_flash = 0.0
	killer = null
	flash = 0.0
	new_best = false
	plan_done = false
	cleared = false
	last_arrive = FIRST_ARRIVAL - 2.0 * beat(0.0)
	last_angle = randf() * TAU
	if debug_start > 0.0 and not music_mode:
		elapsed = debug_start
		last_arrive = debug_start + FIRST_ARRIVAL - 2.0 * beat(debug_start)
		minute_count = int(debug_start / 60.0)
		next_report = ceilf(debug_start / 30.0) * 30.0
		next_minute = 60.0 * (minute_count + 1)
	over_label.visible = false
	sub_label.visible = false
	if music_mode:
		next_minute = _music_minute(60.0)
		_build_chart()
		music_player.play(0.0)
	else:
		_bgm_start()


func _stop_audio() -> void:
	for p in bgm_players:
		p.stop()
	if music_player != null:
		music_player.stop()


func _game_over(b) -> void:
	playing = false
	_stop_audio()
	over_time = 0.0
	killer = b
	flash = 1.0 if Settings.flash else 0.0
	_finish(false)
	if autoplay:
		print("AUTOPLAY GAME OVER at %.2f s" % elapsed)
		get_tree().quit()


# 曲の最後まで生き残った
func _clear() -> void:
	playing = false
	cleared = true
	over_time = 0.0
	_finish(true)
	if autoplay:
		print("AUTOPLAY CLEAR at %.2f s (song %.2f s)" % [elapsed, mmap.duration])
		get_tree().quit()


func _finish(clear: bool) -> void:
	if elapsed > best or (clear and music_mode and not Settings.music_best(Settings.music.path).clear):
		best = maxf(best, elapsed)
		new_best = true
		_save_best(clear)
	over_label.text = "CLEAR!" if clear else "GAME OVER"
	over_label.add_theme_color_override("font_color", Color("00f0ff") if clear else Color("ff2b4a"))
	over_label.visible = true
	sub_label.visible = true
	var song := ""
	if music_mode:
		song = "%s\n" % Settings.music.path.get_file().get_basename()
	sub_label.text = "%sTIME  %s%s\nBEST  %s\n\nSPACE : RETRY      ESC : TITLE" % [
		song, _fmt(elapsed), "   NEW!" if new_best else "", _fmt(best)]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_SPACE and paused:
			_set_paused(false)
		elif event.physical_keycode == KEY_SPACE and playing and phase == 3:
			_begin_phase2()
		elif event.physical_keycode == KEY_SPACE and not playing and over_time > 0.4:
			_start()
		elif event.physical_keycode == KEY_ESCAPE:
			get_tree().change_scene_to_file("res://title.tscn")


# 別のウィンドウに切り替えた（Alt+Tab など）ら一時停止。知らないうちにやられないように。
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and playing and not paused and not autoplay:
		_set_paused(true)


# 確認用: タイトル→ゲーム→ゲームオーバー→SPACEでリトライ→一時停止→再開→ESCでタイトル を本物のキー入力で通す
func _run_flow_test() -> void:
	while playing:
		await get_tree().process_frame
	print("FLOW game over at %.2f s, sub_label visible=%s" % [elapsed, sub_label.visible])
	await get_tree().create_timer(0.6).timeout
	_press(KEY_SPACE)
	await get_tree().create_timer(0.5).timeout
	print("FLOW after SPACE: playing=%s elapsed=%.2f balls=%d bgm_playing=%s" % [
		playing, elapsed, balls.size(), bgm_players[0].playing])
	notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	var t0 := elapsed
	await get_tree().create_timer(0.5).timeout
	print("FLOW focus out: paused=%s elapsed_frozen=%s" % [paused, is_equal_approx(t0, elapsed)])
	_press(KEY_SPACE)
	await get_tree().create_timer(0.3).timeout
	print("FLOW resume: paused=%s elapsed_moving=%s" % [paused, elapsed > t0])
	Settings.flow_stage = 2
	_press(KEY_ESCAPE)


func _press(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)


func _set_paused(p: bool) -> void:
	paused = p
	for pl in bgm_players:
		pl.stream_paused = p
	if music_player != null:
		music_player.stream_paused = p
	pause_label.visible = p


func _process(delta: float) -> void:
	if paused:
		return
	if playing and (phase == 2 or phase == 3):
		_phase2_intro(delta)
	elif playing:
		elapsed += delta
		if music_mode:
			_sync_music_clock(delta)
		var dir := 0.0
		if autoplay:
			dir = _autoplay_dir(delta)
		else:
			if Input.is_physical_key_pressed(KEY_A):
				dir -= 1.0   # 左回転（反時計回り）
			if Input.is_physical_key_pressed(KEY_D):
				dir += 1.0   # 右回転（時計回り）
		if phase == 4:   # 第2モード: キャラは動かず、フィールドと玉が回る
			field_rot = wrapf(field_rot + deg_to_rad(ROT_SPEED_DEG) * dir * delta, -PI, PI)
		else:
			char_rot = wrapf(char_rot + deg_to_rad(ROT_SPEED_DEG) * dir * delta, -PI, PI)
		wall_half = move_toward(wall_half, wall_half_at(elapsed), 12.0 * delta)
		if not music_mode:
			_bgm_update(delta)
		_plan()
		_spawn_pending()
		_move_balls(delta)
		_update_guide(delta)
		if playing and elapsed >= next_minute:
			minute_count += 1
			next_minute = _music_minute(60.0 * (minute_count + 1)) if music_mode else next_minute + 60.0
			_minute_ripple()
		if playing and phase == 1 and not music_mode and elapsed >= PHASE2_AT \
				and balls.is_empty() and pending.is_empty():
			_enter_phase2()
		if playing and music_mode and plan_done and balls.is_empty() and pending.is_empty() \
				and elapsed >= mmap.duration - 0.05:
			_clear()
		if autoplay:
			if shot_at > 0.0 and elapsed >= shot_at:
				shot_at = -1.0
				get_viewport().get_texture().get_image().save_png(shot_path)
				print("SHOT saved: ", shot_path)
			if elapsed >= next_report:
				print("AUTOPLAY t=%.0f s  balls=%d%s" % [elapsed, balls.size(),
					("  audio_pos=%.3f" % music_player.get_playback_position()) if music_mode else ""])
				next_report += 10.0 if music_mode else 30.0
			if elapsed >= autoplay_limit:
				print("AUTOPLAY SURVIVED %.2f s" % elapsed)
				get_tree().quit()
	else:
		over_time += delta

	for s in sparks:
		s.pos += s.vel * delta
		s.vel *= pow(0.90, delta * 60.0)   # フレームレートに関係なく同じ減り方
		s.life -= delta * 2.2
	sparks = sparks.filter(func(s): return s.life > 0.0)
	for rp in ripples:
		rp.delay -= delta
		if rp.delay <= 0.0:
			rp.age += delta
	ripples = ripples.filter(func(rp): return rp.age < rp.dur)
	flash = maxf(flash - delta * 2.0, 0.0)
	ring_flash = maxf(ring_flash - delta * 0.8, 0.0)

	_update_jelly(delta)
	timer_label.text = _fmt(maxf(elapsed, 0.0))
	queue_redraw()


# ---------------- 第2モード ----------------
# 6分で玉を止め、キャラを開始の向きに戻して「Ready?」。SPACE で、キャラは動かずフィールドと玉が回るモードを始める。
func _enter_phase2() -> void:
	phase = 2
	intro_time = 0.0
	_minute_ripple()
	if autoplay:
		print("AUTOPLAY PHASE2 intro at %.2f s" % elapsed)


func _phase2_intro(delta: float) -> void:
	intro_time += delta
	# 操作は受け付けず、キャラを開始の向き（0度）へゆっくり戻す
	char_rot = rotate_toward(char_rot, 0.0, deg_to_rad(200.0) * delta)
	if phase == 2 and intro_time >= 1.2 and is_zero_approx(char_rot):
		phase = 3
		ready_label.visible = true
		ready_sub.visible = true
	if phase == 3 and autoplay and shot_at > 99000.0 and intro_time >= 2.0:   # 確認用（--shot=99999:… で Ready? を撮る）
		shot_at = -1.0
		get_viewport().get_texture().get_image().save_png(shot_path)
		print("SHOT saved: ", shot_path)
	if phase == 3 and autoplay and intro_time >= 3.0:
		_begin_phase2()


func _begin_phase2() -> void:
	phase = 4
	ready_label.visible = false
	ready_sub.visible = false
	p2_start = elapsed
	field_rot = 0.0
	last_arrive = elapsed + FIRST_ARRIVAL - PATTERN_GAP_BEATS * beat(elapsed)
	next_minute = elapsed + 60.0
	if autoplay:
		print("AUTOPLAY PHASE2 start at %.2f s (speed %.0f)" % [elapsed, base_speed(elapsed)])


# ---------------- 出題 ----------------
func _travel() -> float:
	return SPAWN_RADIUS - wall_r


func _plan() -> void:
	var horizon := elapsed + _travel() / base_speed(elapsed) + 0.3
	while last_arrive < horizon and not plan_done:
		if phase == 1 and not music_mode and last_arrive >= PHASE2_AT - 2.0:
			break   # 6分が近づいたら新しいパターンは出さない（第2モードへ）
		if music_mode:
			_plan_event_music()
		else:
			_plan_event()


# 壁は左右対称なので、角度の差は 180 度周期で見る。
func _d180(a: float, b: float) -> float:
	var d := fposmod(a - b, PI)
	return minf(d, PI - d)


func _fair_time(a: float, desired: float, spd: float) -> float:
	var safe := wall_half_at(desired) * SAFE_RATIO
	var need_deg := maxf(0.0, rad_to_deg(_d180(a, last_angle)) - 2.0 * safe)
	var at := maxf(desired, last_arrive + need_deg / ROT_SPEED_DEG + REACT_MARGIN)
	# 向きを変えないと受けられない玉は、前の玉と見た目の距離ではっきり差をつける
	# （X 状に来た時に、どちらが先か一目で分かるように）
	if need_deg > 0.0:
		at = maxf(at, last_arrive + TURN_SEPARATION_PX / spd)
	return at


# パターンを 1 つ丸ごと予定に入れる。パターン内は同じ速さ・同じ色・一定の拍。
func _plan_event() -> void:
	var t := last_arrive
	var b := beat(t)
	var spd := base_speed(t)
	var col := _next_color()
	var base := randf() * TAU
	var mirror := 1.0 if randf() < 0.5 else -1.0
	var steps := _make_pattern(t)
	for i in steps.size():
		var s: Array = steps[i]
		var a: float = base + mirror * deg_to_rad(s[0])
		# パターンの最初は PATTERN_GAP_BEATS 拍休んでから
		var wait: float = (PATTERN_GAP_BEATS if i == 0 else s[1]) * b
		var at := _fair_time(a, last_arrive + wait, spd)
		_add_ball(a, at, spd, col, i)
		if s[2]:
			_add_ball(a + PI, at, spd, col, i)
		_commit(a, at)


# 色は直前のパターンと同じにならないように選ぶ
func _next_color() -> Color:
	var ci := randi() % (NEON.size() - 1)
	if last_color_idx >= 0 and ci >= last_color_idx:
		ci += 1
	last_color_idx = ci
	return NEON[ci]


# ---------------- 曲モードの出題 ----------------
# パターンは使わない。解析で拾った「音の粒（打音）」1 つ 1 つに玉を 1 つ対応させ、その音が鳴る瞬間に盾に届かせる。
# - 強い音から優先して選び、今の難しさで決まる最小間隔より詰まる音は間引く
# - 小節の頭・拍の上の音はひいきする。拍の格子に近い音は格子ぴったりにそろえる
# - 向きは音の種類で決める: 高音(ハイハット等)=同じ向きに小さく / 中音(スネア等)=逆向きに中くらい / 低音(キック等)=大きく
#   強い低音が小節の頭に来たら左右同時（180度対称）
# - どの玉も、回転の速さで間に合う角度しか動かさない（無理な配置にしない）
const MUSIC_REL_MIN := 0.1       # 周り(±3秒)で一番強い音に比べて、これより弱い音は使わない
const MUSIC_SNAP := 0.03          # 拍の格子(1/4拍)からこれ以内の音は格子にそろえる（秒）

var chart: Array = []             # [{t, angle, pair, color, step}]
var chart_i := 0


func _music_min_gap(t: float) -> float:
	return beat(t) * 0.9


func _build_chart() -> void:
	chart.clear()
	chart_i = 0
	var m: Dictionary = Settings.music
	var ev: PackedFloat32Array = m.get("onsets", PackedFloat32Array())
	var bl := mmap.beat_len()
	# 手直しした「タイミング」の分だけ、音の時刻もずらす
	var shift: float = fposmod(m.offset - m.auto_offset + bl * 0.5, bl) - bl * 0.5
	var n := ev.size() / 3
	var times := PackedFloat32Array()
	var strengths := PackedFloat32Array()
	var bands := PackedInt32Array()
	for i in n:
		times.append(ev[i * 3] + shift)
		strengths.append(ev[i * 3 + 1])
		bands.append(int(ev[i * 3 + 2]))

	# 1. 候補: 静かな小節・曲の頭と終わりを除き、周りに比べて弱すぎる音も除く
	var cand: Array = []
	var lo := 0
	var hi := 0
	for i in n:
		var t := times[i]
		if t < FIRST_ARRIVAL or t > mmap.duration - 0.3 or mmap.quiet(mmap.bar_at(t + 0.06)):
			continue
		# 強い音の直後（0.15秒以内）の弱い音は、その音の余韻とみなして使わない
		var masked := false
		var j0 := i - 1
		while j0 >= 0 and times[j0] > t - 0.15:
			if strengths[j0] > strengths[i] * 2.5:
				masked = true
			j0 -= 1
		if masked:
			continue
		while lo < n and times[lo] < t - 3.0:
			lo += 1
		hi = maxi(hi, i)
		while hi + 1 < n and times[hi + 1] <= t + 3.0:
			hi += 1
		var local := 0.0
		for j in range(lo, hi + 1):
			local = maxf(local, strengths[j])
		if strengths[i] < MUSIC_REL_MIN * local:
			continue
		var pos := (t - mmap.offset) / bl                 # 何拍目か
		var on_beat := absf(pos - round(pos)) * bl < 0.05
		var bar_pos := (t - mmap.bar_start(0)) / mmap.bar_len()
		var on_bar := absf(bar_pos - round(bar_pos)) * mmap.bar_len() < 0.06
		var pri := strengths[i] * (1.6 if on_bar else (1.25 if on_beat else 1.0))
		cand.append({"t": t, "s": strengths[i], "band": bands[i], "pri": pri, "on_bar": on_bar})

	# 2. 強い（優先度の高い）音から順に、詰まりすぎない物だけ採用
	cand.sort_custom(func(a, b): return a.pri > b.pri)
	var taken: Array = []          # 時刻順に並べて持つ
	var taken_t := PackedFloat32Array()
	for c in cand:
		var gap := _music_min_gap(c.t)
		var k := taken_t.bsearch(c.t)
		if k > 0 and c.t - taken_t[k - 1] < gap:
			continue
		if k < taken_t.size() and taken_t[k] - c.t < gap:
			continue
		taken_t.insert(k, c.t)
		taken.insert(k, c)

	# 3. 拍の格子に近い音は格子ぴったりに
	var q := bl * 0.25
	for c in taken:
		var g: float = mmap.offset + round((c.t - mmap.offset) / q) * q
		if absf(g - c.t) <= MUSIC_SNAP:
			c.t = g

	# 4. 向きを決める（間に合う範囲で）
	var angle := randf() * TAU
	var dir := 1.0 if randf() < 0.5 else -1.0
	var prev_t := -10.0
	var bar := -999
	var col := _next_color()
	var step := 0
	var safe := deg_to_rad(WALL_HALF_DEG * SAFE_RATIO)
	for c in taken:
		var t: float = c.t
		if t - prev_t < 0.05:
			continue
		var b := mmap.bar_at(t)
		if b != bar:   # 小節が変わったら色を変え、音階を頭から
			if bar != -999:
				col = _next_color()
			bar = b
			step = 0
		var dt := t - prev_t
		var spd := base_speed(t)
		var strength := clampf(c.s, 0.0, 1.0)
		var move := 0.0
		match int(c.band):
			2:   # 高音: 同じ向きに小さく
				move = deg_to_rad(lerpf(10.0, 20.0, strength))
			1:   # 中音: 向きを反転して中くらい
				dir = -dir
				move = deg_to_rad(lerpf(30.0, 60.0, strength))
			_:   # 低音: 大きく
				move = deg_to_rad(lerpf(45.0, 90.0, strength))
				if randf() < 0.3:
					dir = -dir
		if prev_t < 0.0:
			move = 0.0
		# 回して間に合う角度に収める
		var can_turn := dt >= TURN_SEPARATION_PX / spd and dt > REACT_MARGIN
		var limit := 2.0 * safe * 0.9
		if can_turn:
			limit = maxf(limit, deg_to_rad(ROT_SPEED_DEG) * (dt - REACT_MARGIN) * 0.85 + 2.0 * safe)
		move = minf(move, minf(limit, PI * 0.5))
		angle = wrapf(angle + dir * move, -PI, PI)
		var pair: bool = c.band == 0 and c.on_bar and strength >= 0.6
		chart.append({"t": t, "angle": angle, "pair": pair, "color": col, "step": step})
		step += 1
		prev_t = t
	if dump_plan:
		print("CHART onsets=%d candidates=%d balls=%d" % [n, cand.size(), chart.size()])


func _plan_event_music() -> void:
	if chart_i >= chart.size():
		plan_done = true
		return
	var c: Dictionary = chart[chart_i]
	chart_i += 1
	var spd := base_speed(c.t)
	_add_ball(c.angle, c.t, spd, c.color, c.step)
	if c.pair:
		_add_ball(c.angle + PI, c.t, spd, c.color, c.step)
	_commit(c.angle, c.t)


# m 秒を過ぎて最初の小節の頭（1 分ごとの波紋を小節にそろえる）
func _music_minute(m: float) -> float:
	return mmap.bar_start(mmap.bar_at(m - 0.001) + 1)


# ゲームの時計を、実際に聞こえている曲の位置に合わせる（少しずつ寄せて、ガクッと飛ばないように）
func _sync_music_clock(delta: float) -> void:
	if free_clock or not music_player.playing:
		return
	var heard := music_player.get_playback_position() + AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency()
	var diff := heard - elapsed
	if absf(diff) > 0.1:
		elapsed = heard
	else:
		elapsed += diff * minf(1.0, delta * 8.0)


func _build_music() -> void:
	music_player = AudioStreamPlayer.new()
	music_player.bus = "BGM"
	music_player.volume_db = -4.0
	if music_mode:
		music_player.stream = Settings.music_stream
	add_child(music_player)


func _debug_load_music(path: String) -> void:
	var d := Settings.load_music_cache(path)
	if d.is_empty():
		d = MusicAnalyzer.new().run(path)
		if not d.ok:
			push_error("music analyze failed: " + str(d.get("error")))
			return
	Settings.music = d
	Settings.music_stream = MusicAnalyzer.load_stream(path)
	Settings.music_mode = true
	print("MUSIC bpm=%.3f offset=%.3f bar_phase=%d duration=%.1f" % [d.bpm, d.offset, d.bar_phase, d.duration])


func _commit(a: float, at: float) -> void:
	last_angle = wrapf(a, -PI, PI)
	last_arrive = at


func _add_ball(a: float, arrive: float, spd: float, col: Color, step: int) -> void:
	if music_mode and dump_plan:   # 確認用: 玉が何拍目に届くかを表示
		var bi := (arrive - mmap.offset) / mmap.beat_len()
		print("BALL t=%.3f beat=%.3f bar=%d lvl=%.2f step=%d" % [arrive, bi, mmap.bar_at(arrive + 0.001), mmap.level(mmap.bar_at(arrive + 0.001)), step])
	# 出現時刻が過去にならないよう、必要なら少し速くする
	var remain := arrive - elapsed
	if remain > 0.05:
		spd = maxf(spd, _travel() / remain)
	pending.append({
		"angle": wrapf(a, -PI, PI),
		"speed": spd,
		"spawn": arrive - _travel() / spd,
		"arrive": arrive,
		"color": col,
		"step": step,
	})


func _spawn_pending() -> void:
	var keep: Array = []
	for p in pending:
		if p.spawn <= elapsed:
			balls.append({
				"angle": p.angle,
				"speed": p.speed,
				"r": SPAWN_RADIUS - p.speed * (elapsed - p.spawn),
				"born": p.spawn,
				"arrive": p.arrive,
				"color": p.color,
				"step": p.step,
				"passed": false,
				"glow": 0.0,
				# ちらつき用: 玉ごとにばらばらな速さと位相（2 つの波を混ぜて不規則にする）
				"tw": Vector4(randf_range(5.0, 11.0), randf_range(13.0, 23.0), randf() * TAU, randf() * TAU),
			})
		else:
			keep.append(p)
	pending = keep


const GUIDE_FADE := 0.3         # ガイドの強調が切り替わる時のフェード秒数
const FLICKER := 0.18           # 玉の周りの光の明滅の強さ（0 で明滅なし）

# ガイド: 盾に一番早く届く玉を強く、二番目をその半分くらい強調する（左右同時の玉は同じ順位）。
# 順位が変わった時はパッと変えず、少しずつ明るさを移す。
func _update_guide(delta: float) -> void:
	var times: Array = []
	for b in balls:
		if not b.passed:
			times.append(b.arrive)
	times.sort()
	var first: float = times[0] if times.size() > 0 else INF
	var second := INF
	for t in times:
		if t > first + 0.005:
			second = t
			break
	for b in balls:
		var target := 0.0
		if not b.passed:
			if absf(b.arrive - first) <= 0.005:
				target = 1.0
			elif absf(b.arrive - second) <= 0.005:
				target = 0.5
		b.glow = move_toward(b.glow, target, delta / GUIDE_FADE)


func _move_balls(delta: float) -> void:
	var remove: Array = []
	for b in balls:
		b.r -= b.speed * delta
		if phase == 4 and elapsed - b.get("tr_t", -1.0) >= 1.0 / 60.0:   # 第2モード: 画面上の位置を覚えておく（軌跡用、1/60秒ごと）
			b["tr_t"] = elapsed
			var tr: Array = b.get("trail", [])
			tr.append(_center() + Vector2.from_angle(b.angle + field_rot) * b.r)
			if tr.size() > TRAIL_POINTS:
				tr.pop_front()
			b["trail"] = tr
		if not b.passed and b.r <= wall_r + BALL_RADIUS * 0.5:
			if _d180(b.angle + field_rot, char_rot) <= deg_to_rad(wall_half):
				_burst(b)
				remove.append(b)
				continue
			b.passed = true
		if b.passed and b.r <= face_r + BALL_RADIUS:
			b.r = face_r + BALL_RADIUS
			_game_over(b)
			return
	for b in remove:
		balls.erase(b)


func _burst(b) -> void:
	var c := _center()
	var p: Vector2 = c + Vector2.from_angle(b.angle + field_rot) * wall_r
	for i in 12:
		var dir := Vector2.from_angle(b.angle + randf_range(-1.3, 1.3))
		sparks.append({"pos": p, "vel": dir * randf_range(80.0, 260.0),
			"life": randf_range(0.6, 1.0), "color": b.color})
	# 受けた所に小さな光の波紋
	if randf() < BIG_RIPPLE_CHANCE:
		# ときどき: フィールドの半分くらいまで、ゆっくり広がる大きな波紋（盾の内側には描かない）
		_add_ripple(p, 0.0, SPAWN_RADIUS * 0.5, 4.3, b.color, 6.0, 0.0)
		ripples[-1]["outside"] = true
	else:
		# ふだん: 受けた所に小さな光の波紋
		_add_ripple(p, 0.0, 36.0, 0.45, b.color, 3.0, 0.0)
	_play_note(b.step)


# 1 分ごとに外周の円が光り、そこから外側へ大きな波紋（3 重）。プレイ範囲の内側には入らない。
func _minute_ripple() -> void:
	var c := _center()
	var start := SPAWN_RADIUS + 8.0
	ring_flash = 1.0 if Settings.flash else 0.0
	for i in 3:
		_add_ripple(c, start, 820.0, 1.6, Color(1, 1, 1), 6.0 - i * 1.5, i * 0.18)
	_add_ripple(c, start, 820.0, 1.6, NEON[randi() % NEON.size()], 14.0, 0.0)


func _add_ripple(pos: Vector2, start_r: float, max_r: float, dur: float, col: Color, width: float, delay: float) -> void:
	ripples.append({"pos": pos, "start_r": start_r, "max_r": max_r, "dur": dur, "age": 0.0,
		"color": col, "width": width, "delay": delay})


# ---------------- 効果音（コードで合成した「ポン」） ----------------
func _build_sfx() -> void:
	for hz in NOTE_HZ:
		sfx_streams.append(Sfx.make_pon(hz))
	for i in 10:
		var pl := AudioStreamPlayer.new()
		pl.bus = "SE"
		pl.volume_db = -8.0
		add_child(pl)
		sfx_players.append(pl)


# ---------------- BGM（1 分ごとにレイヤーが 1 つずつ重なる） ----------------
func _build_bgm() -> void:
	for i in BGM_DB.size():
		var s: AudioStreamWAV = load("res://assets/bgm/layer%d.wav" % i)
		if s == null:
			continue
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(round(s.get_length() * s.mix_rate))
		var pl := AudioStreamPlayer.new()
		pl.stream = s
		pl.bus = "BGM"
		pl.volume_db = -80.0
		add_child(pl)
		bgm_players.append(pl)
		bgm_gain.append(0.0)


func _bgm_start() -> void:
	# 全レイヤーを同じフレームで頭から鳴らし、聞かせるのは layer0 だけ（ずれないように常に全部再生）
	for i in bgm_players.size():
		bgm_gain[i] = 1.0 if i == 0 else 0.0
		_bgm_apply(i)
		bgm_players[i].play()


func _bgm_update(delta: float) -> void:
	for i in bgm_players.size():
		var target := 1.0 if elapsed >= i * 60.0 else 0.0
		bgm_gain[i] = move_toward(bgm_gain[i], target, delta / BGM_FADE)
		_bgm_apply(i)


func _bgm_apply(i: int) -> void:
	var g: float = bgm_gain[i]
	bgm_players[i].volume_db = BGM_DB[i] + linear_to_db(maxf(g, 0.0001))


func _play_note(step: int) -> void:
	if sfx_players.is_empty():
		return
	var pl: AudioStreamPlayer = sfx_players[sfx_next]
	sfx_next = (sfx_next + 1) % sfx_players.size()
	pl.stream = sfx_streams[step % sfx_streams.size()]
	pl.play()


# 自動プレイ（動作確認用）：一番早く届く玉に、壁が掛かるまで回す。
func _autoplay_dir(_delta: float) -> float:
	if OS.get_cmdline_user_args().has("--lazy"):   # わざと動かない（ゲームオーバー処理の確認用）
		return 0.0
	var target = null
	for b in balls:
		if b.passed:
			continue
		if target == null or b.arrive < target.arrive:
			target = b
	if target == null:
		return 0.0
	var rel: float = target.angle + field_rot
	var d := _d180(rel, char_rot)
	if d < deg_to_rad(wall_half * 0.75):
		return 0.0
	var diff := fposmod(rel - char_rot, PI)   # 0..PI
	var want := 1.0 if diff < PI * 0.5 else -1.0
	return -want if phase == 4 else want   # 第2モードはフィールドを回すので向きが逆


# ---------------- 描画 ----------------
func _center() -> Vector2:
	return Vector2(640, 360)


func _draw() -> void:
	var c := _center()
	draw_arc(c, SPAWN_RADIUS + 8.0, 0.0, TAU, 160, Color(1, 1, 1, 0.07 + 0.9 * ring_flash), 2.0 + 3.0 * ring_flash, true)
	if ring_flash > 0.0:
		draw_arc(c, SPAWN_RADIUS + 8.0, 0.0, TAU, 160, Color(1, 1, 1, 0.25 * ring_flash), 14.0 * ring_flash, true)

	for b in balls:
		var dir := Vector2.from_angle(b.angle + field_rot)
		var alpha := clampf((elapsed - b.born) / 0.2, 0.0, 1.0)
		var col: Color = b.color
		# 第2モード: 画面上で通った跡をわずかに残す（フィールドを回すと弧を描く）
		var tr: Array = b.get("trail", [])
		if tr.size() >= 2:
			var pts := PackedVector2Array(tr)
			pts.append(c + dir * b.r)
			# 幅を変えた薄い線を重ねて、ふちをぼかす（[幅の倍率, 濃さの倍率]）
			for layer in [[2.6, 0.22], [1.8, 0.38], [1.0, 0.6]]:
				var cols := PackedColorArray()
				for i in pts.size():
					cols.append(Color(col, TRAIL_ALPHA * layer[1] * float(i) / (pts.size() - 1) * alpha))
				draw_polyline_colors(pts, cols, TRAIL_WIDTH * layer[0], true)
		for k in range(5, 0, -1):
			var tp: Vector2 = c + dir * (b.r + k * b.speed * 0.014)
			draw_circle(tp, BALL_RADIUS * (1.0 - k * 0.13), Color(col, 0.16 * (1.0 - k / 6.0) * alpha))
		var p: Vector2 = c + dir * b.r
		# ガイド: 強調の度合い g（一番近い玉 1、二番目 0.5、ほかは 0。順位が変わるとフェード）
		var g: float = b.get("glow", 0.0) if Settings.guide else 0.0
		# ごくわずかな不揃いの明滅（周りの光だけ。芯は変えないのでガイドの強調と混ざらない）
		var tw: Vector4 = b.get("tw", Vector4(7, 17, 0, 0))
		var flick := 1.0 + FLICKER * (0.6 * sin(elapsed * tw.x + tw.z) + 0.4 * sin(elapsed * tw.y + tw.w))
		var lead := col.lightened(0.35 * g)
		draw_circle(p, BALL_RADIUS * lerpf(2.8, 3.6, g) * (0.97 + 0.03 * flick), Color(lead, lerpf(0.10, 0.14, g) * alpha * flick))
		draw_circle(p, BALL_RADIUS * lerpf(1.8, 2.2, g), Color(lead, lerpf(0.25, 0.32, g) * alpha * flick))
		if g > 0.01:
			draw_arc(p, BALL_RADIUS * 1.9, 0.0, TAU, 32, Color(1, 1, 1, 0.75 * g * alpha), 1.5, true)
		draw_circle(p, BALL_RADIUS * lerpf(1.0, 1.2, g), Color(lead, alpha))
		draw_circle(p, BALL_RADIUS * lerpf(0.45, 0.7, g), Color(1, 1, 1, alpha))

	if music_mode:   # 曲の進み具合（タイマーの下の細い線）
		var k := clampf(elapsed / mmap.duration, 0.0, 1.0)
		draw_line(Vector2(490, 74), Vector2(790, 74), Color(1, 1, 1, 0.15), 2.0)
		draw_line(Vector2(490, 74), Vector2(490 + 300 * k, 74), Color("00f0ff"), 2.0)

	var tint := Color(1, 1, 1)
	if not playing and not cleared:
		tint = Color(1, 0.35, 0.4)
	_draw_character(c, char_rot, tint)

	for s in sparks:
		draw_circle(s.pos, 2.5 * s.life + 0.5, Color(s.color, s.life))

	for rp in ripples:
		if rp.delay > 0.0:
			continue
		var k: float = rp.age / rp.dur
		var r: float = lerpf(rp.start_r, rp.max_r, 1.0 - pow(1.0 - k, 3.0))   # 最初速く、だんだんゆっくり広がる
		var a: float = (1.0 - k) * (1.0 - k)
		var w: float = rp.width * (1.0 - k * 0.6)
		if rp.get("outside", false):
			_draw_ripple_outside(rp.pos, r, Color(rp.color, a), w)
			continue
		draw_arc(rp.pos, r, 0.0, TAU, 96, Color(rp.color, a * 0.25), w * 3.0, true)
		draw_arc(rp.pos, r, 0.0, TAU, 96, Color(rp.color, a), w, true)

	if not playing:
		draw_rect(Rect2(Vector2.ZERO, Vector2(1280, 720)), Color(0, 0, 0, 0.45))
		if killer != null:
			var kp: Vector2 = c + Vector2.from_angle(killer.angle + field_rot) * killer.r
			draw_circle(kp, BALL_RADIUS * 2.5, Color(1, 0.2, 0.3, 0.5))
			draw_circle(kp, BALL_RADIUS, Color(1, 1, 1))
	if phase == 3:   # Ready? の間は少し暗く
		draw_rect(Rect2(Vector2.ZERO, Vector2(1280, 720)), Color(0, 0, 0, 0.35))
	if flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, Vector2(1280, 720)), Color(1, 0.1, 0.2, flash * 0.35))


# ---------------- その他 ----------------
func _fmt(t: float) -> String:
	var cs := int(t * 100.0)   # 1/100秒単位に切り捨ててから分ける（59.999→60.00 表示を防ぐ）
	return "%02d:%02d.%02d" % [cs / 6000, (cs / 100) % 60, cs % 100]


func _load_best() -> void:
	if music_mode:   # 曲モードは曲ごとの自己ベスト
		best = Settings.music_best(Settings.music.path).time
		return
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best = float(cfg.get_value("score", "best", 0.0))


func _save_best(clear := false) -> void:
	if autoplay or flow_test:
		return
	if music_mode:
		Settings.save_music_best(Settings.music.path, best, clear)
		return
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)   # 曲ごとの記録も同じファイルにあるので、読んでから書き換える
	cfg.set_value("score", "best", best)
	cfg.save(SAVE_PATH)


# 受けた所の波紋: 盾の円より外側の部分だけ描く（中央のキャラに重ならないように）。
# 盾に近づくほど少しずつ消えるようにして、切れ目が目立たないようにする。
func _draw_ripple_outside(pos: Vector2, r: float, col: Color, w: float) -> void:
	var c := _center()
	var inner := wall_r + LINE_W * 2.0
	var seg := 96
	var pts := PackedVector2Array()
	var fade := PackedFloat32Array()
	for i in seg + 1:
		var p := pos + Vector2.from_angle(TAU * i / seg) * r
		pts.append(p)
		fade.append(smoothstep(inner, inner + 45.0, p.distance_to(c)))
	# 外側ほど薄くなる光を何層か重ねて、縁を柔らかくぼかす。全体はやや薄め
	for layer in [[5.0, 0.03], [3.2, 0.05], [2.0, 0.08], [1.0, 0.22]]:
		var cols := PackedColorArray()
		for f in fade:
			cols.append(Color(col, col.a * layer[1] * f))
		draw_polyline_colors(pts, cols, w * layer[0], true)


# ---------------- キャラのやわらかさ ----------------
# 目と顔の形を、ばね（行き過ぎてから戻る）で動かして、スライムのような弾みを出す。
#  - 傾けると、目が画面の下の方へ少し寄る
#  - 回している間は目が回転と逆へ遅れ、回し始めと止めた時にぷるんと揺れる（慣性）
func _update_jelly(delta: float) -> void:
	if paused or delta <= 0.0:
		return
	var max_w := deg_to_rad(ROT_SPEED_DEG)
	var w := clampf(wrapf(char_rot - prev_rot, -PI, PI) / delta / max_w, -1.0, 1.0)
	prev_rot = char_rot
	spin = lerpf(spin, w, 1.0 - exp(-delta * 25.0))
	# 目の行き先: 画面の下（キャラの向きから見た向き）へ寄る ＋ 回転と逆へ遅れる
	var down := Vector2.DOWN.rotated(-char_rot)
	var target := (down - Vector2.DOWN) * EYE_SAG * face_r + Vector2(-spin * EYE_LAG * face_r, 0.0)
	# ばね（行き過ぎて戻る）。1 フレームを細かく分けて、フレームレートが違っても同じ動きにする
	var steps := maxi(1, ceili(delta / (1.0 / 240.0)))
	var h := delta / steps
	for i in steps:
		eye_vel += ((target - eye_off) * JELLY_K - eye_vel * JELLY_DAMP) * h
		eye_off += eye_vel * h
		squash_vel += ((absf(spin) * SQUASH - squash) * JELLY_K - squash_vel * JELLY_DAMP) * h
		squash += squash_vel * h
	squash = clampf(squash, -0.12, 0.12)


func _strip(at: float, path: String) -> void:
	while elapsed < at:
		await get_tree().process_frame
	var vp := get_viewport()
	var out: Image = null
	for i in 10:
		for f in 4:
			await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		var s := img.get_width() / 1280.0
		var r := Rect2i(int((640 - 110) * s), int((360 - 110) * s), int(220 * s), int(220 * s))
		var part := img.get_region(r)
		if out == null:
			out = Image.create(r.size.x * 10, r.size.y, false, part.get_format())
		out.blit_rect(part, Rect2i(Vector2i.ZERO, r.size), Vector2i(r.size.x * i, 0))
	out.save_png(path)
	print("STRIP saved: ", path)
