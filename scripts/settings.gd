extends Node
## 設定（自動読み込み）。user://settings.cfg に保存し、起動時に反映する。

const PATH := "user://settings.cfg"
# ウィンドウの大きさの候補（面積の小さい順）。モニターに枠ごと収まるものだけメニューに出る。
# 16:9 以外を選ぶと、ゲーム画面は 16:9 のまま上下か左右に黒帯が付く。
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(960, 540), Vector2i(1024, 576), Vector2i(1152, 648), Vector2i(1280, 720),
	Vector2i(1280, 800), Vector2i(1366, 768), Vector2i(1440, 900), Vector2i(1600, 900),
	Vector2i(1680, 1050), Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2560, 1080),
	Vector2i(2560, 1440), Vector2i(2560, 1600), Vector2i(3440, 1440), Vector2i(3840, 2160),
]
const DEFAULT_SIZE := Vector2i(1280, 720)
const OLD_RESOLUTIONS: Array[Vector2i] = [   # 以前の保存形式（番号）を読むため
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440),
]

var resolution_index := RESOLUTIONS.find(DEFAULT_SIZE)
var fullscreen := false
var vsync := true
var flash := true            # 画面全体が光る演出（1分ごとの波紋・ゲームオーバーの赤）
var guide := false           # ガイド: パターンの先頭の玉を明るく目立たせる（既定はオフ）
var master_volume := 80      # 0〜100
var bgm_volume := 80
var se_volume := 80

# ---- 曲モード ----
const MUSIC_DIR := "user://music"     # 曲ごとの解析結果（.bin）
const BEST_PATH := "user://best.cfg"
var music_mode := false               # true なら選んだ曲に合わせて遊ぶ
var music: Dictionary = {}            # 選んでいる曲の解析結果（手直しした BPM なども含む）
var music_stream: AudioStream = null  # 読み込み済みの曲
var last_music_path := ""             # 前回選んだ曲（次に開いた時にすぐ使えるように）


var flow_stage := 0              # 確認用（--flow-test）の進み具合
var test_size := Vector2i.ZERO   # 確認用: -- --test-size=2560x1080 でウィンドウサイズを強制


func _ready() -> void:
	_make_buses()
	var args := OS.get_cmdline_user_args()
	if args.has("--reset-settings"):
		# 困ったとき用: 設定を消して既定値で起動
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	else:
		load_settings()
	for a in args:
		if a.begins_with("--test-size="):
			var p := a.substr(12).split("x")
			if p.size() == 2:
				test_size = Vector2i(int(p[0]), int(p[1]))
	apply_all()


# 今のモニターで、枠ごと作業領域（タスクバーを除いた範囲）に収まるか
func fits_screen(size: Vector2i) -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	return size.x <= area.size.x and size.y + 40 <= area.size.y   # 40 = タイトルバーのぶん


func best_fitting_index(wanted: int) -> int:
	for i in range(wanted, -1, -1):
		if fits_screen(RESOLUTIONS[i]):
			return i
	return 0


func _make_buses() -> void:
	for bus_name in ["BGM", "SE"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus_name)
			AudioServer.set_bus_send(i, "Master")


func apply_all() -> void:
	apply_display()
	apply_audio()


func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	# 垂直同期オフでもGPUを回しすぎないよう上限を付ける
	Engine.max_fps = 0 if vsync else 240
	if fullscreen:
		# 「ボーダーレス全画面」。モニターの解像度そのものは切り替えないので、
		# 横長モニターでも画面モード切替によるフリーズや真っ暗が起きにくい。
		# ゲーム画面は 16:9 のまま、余る左右（上下）は黒帯になる。
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		# 別のモニターで保存した大きすぎるサイズは、収まるサイズに下げる
		resolution_index = best_fitting_index(resolution_index)
		var size := RESOLUTIONS[resolution_index]
		if test_size != Vector2i.ZERO:
			size = test_size
		DisplayServer.window_set_size(size)
		# 画面の中央へ
		var screen := DisplayServer.window_get_current_screen()
		var area := DisplayServer.screen_get_usable_rect(screen)
		DisplayServer.window_set_position(area.position + ((area.size - size) / 2).max(Vector2i.ZERO))


func apply_audio() -> void:
	_set_bus("Master", master_volume)
	_set_bus("BGM", bgm_volume)
	_set_bus("SE", se_volume)


func _set_bus(bus_name: String, vol: int) -> void:
	var i := AudioServer.get_bus_index(bus_name)
	if i == -1:
		return
	AudioServer.set_bus_mute(i, vol <= 0)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(vol / 100.0, 0.0001)))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	var sz := RESOLUTIONS[resolution_index]
	cfg.set_value("display", "window_size", "%dx%d" % [sz.x, sz.y])
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "flash", flash)
	cfg.set_value("display", "guide", guide)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "bgm", bgm_volume)
	cfg.set_value("audio", "se", se_volume)
	cfg.set_value("music", "last_path", last_music_path)
	cfg.save(PATH)


func load_settings() -> void:
	# 壊れた値・変な型が入っていても、その項目だけ既定値に戻して起動する
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	# 大きさは "1600x900" の形で保存。候補に無い値なら既定に戻す
	var ws = cfg.get_value("display", "window_size", 0) if cfg.has_section_key("display", "window_size") else null
	var found := -1
	if ws is String:
		var p: PackedStringArray = ws.split("x")
		if p.size() == 2 and p[0].is_valid_int() and p[1].is_valid_int():
			found = RESOLUTIONS.find(Vector2i(int(p[0]), int(p[1])))
	elif cfg.has_section_key("display", "resolution_index"):   # 以前の形式
		var old := clampi(_get_int(cfg, "display", "resolution_index", 0), 0, OLD_RESOLUTIONS.size() - 1)
		found = RESOLUTIONS.find(OLD_RESOLUTIONS[old])
	resolution_index = found if found >= 0 else RESOLUTIONS.find(DEFAULT_SIZE)
	fullscreen = _get_bool(cfg, "display", "fullscreen", false)
	vsync = _get_bool(cfg, "display", "vsync", true)
	flash = _get_bool(cfg, "display", "flash", true)
	guide = _get_bool(cfg, "display", "guide", false)
	master_volume = clampi(_get_int(cfg, "audio", "master", 80), 0, 100)
	bgm_volume = clampi(_get_int(cfg, "audio", "bgm", 80), 0, 100)
	se_volume = clampi(_get_int(cfg, "audio", "se", 80), 0, 100)
	var lp = cfg.get_value("music", "last_path", "") if cfg.has_section_key("music", "last_path") else ""
	last_music_path = lp if lp is String else ""


func _get_int(cfg: ConfigFile, sec: String, key: String, def: int) -> int:
	var v = cfg.get_value(sec, key, def)
	if v is int or v is float:
		return int(v)
	return def


func _get_bool(cfg: ConfigFile, sec: String, key: String, def: bool) -> bool:
	var v = cfg.get_value(sec, key, def)
	if v is bool:
		return v
	return def


# ---------------- 曲モード: 解析結果の保存と、曲ごとの自己ベスト ----------------
func music_cache_file(path: String) -> String:
	return MUSIC_DIR + "/" + MusicAnalyzer.cache_key(path) + ".bin"


func load_music_cache(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(music_cache_file(path), FileAccess.READ)
	if f == null:
		return {}
	var d = f.get_var()
	if d is Dictionary and d.get("ok", false) and d.has("bpm") and d.has("energy") \
			and int(d.get("version", 1)) >= MusicAnalyzer.VERSION:
		d["path"] = path
		return d
	return {}


func save_music_cache(d: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(MUSIC_DIR)
	var f := FileAccess.open(music_cache_file(d.path), FileAccess.WRITE)
	if f != null:
		f.store_var(d)


func music_best(path: String) -> Dictionary:
	var cfg := ConfigFile.new()
	cfg.load(BEST_PATH)
	var key := MusicAnalyzer.cache_key(path)
	var t = cfg.get_value("music", key, 0.0) if cfg.has_section_key("music", key) else 0.0
	var c = cfg.get_value("music_clear", key, false) if cfg.has_section_key("music_clear", key) else false
	return {"time": float(t) if (t is float or t is int) else 0.0, "clear": c is bool and c}


func save_music_best(path: String, t: float, clear: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(BEST_PATH)
	var key := MusicAnalyzer.cache_key(path)
	cfg.set_value("music", key, t)
	if clear:
		cfg.set_value("music_clear", key, true)
	cfg.save(BEST_PATH)
