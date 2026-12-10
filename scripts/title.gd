extends Control
## タイトル画面とスタートメニュー（Start / Option / Quit）、オプション画面。

const CYAN := Color("00f0ff")
const PINK := Color("ff2bd6")
const TITLE_SIZE := Vector2(860, 484)

var title_rect: TextureRect
var menu_box: VBoxContainer
var option_panel: PanelContainer
var best_label: Label
var hint_label: Label
var start_button: Button
var res_option: OptionButton
var lang_option: OptionButton
var bgm: AudioStreamPlayer
var se_player: AudioStreamPlayer
var time := 0.0
var rings: Array = []
var ring_timer := 0.0

# 曲モードの画面
var music_panel: PanelContainer
var license_panel: PanelContainer
var license_back: Button
var song_label: Label
var status_label: Label
var progress_bar: ProgressBar
var adjust_grid: GridContainer
var bpm_label: Label
var offset_label: Label
var bar_label: Label
var beat_dots: Label
var music_best_label: Label
var choose_button: Button
var play_button: Button
var preview_button: Button
var file_dialog: FileDialog
var analyzer: MusicAnalyzer = null
var thread: Thread = null
var analyzing_path := ""
var queued_path := ""
var preview_player: AudioStreamPlayer
var click_hi: AudioStreamPlayer
var click_lo: AudioStreamPlayer
var last_beat := -999999


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_title()
	_build_menu()
	_build_options()
	_build_music()
	_build_license()
	_build_audio()
	_show_menu()
	# 曲をウィンドウにドラッグ＆ドロップしても選べる
	get_window().files_dropped.connect(func(files: PackedStringArray):
		if files.size() > 0 and files[0].get_extension().to_lower() in ["mp3", "wav", "ogg"]:
			_show_music()
			_select_song(files[0]))
	if Settings.reopen_options:   # 言語を変えた直後はオプションを開き直す
		Settings.reopen_options = false
		_show_options()
		lang_option.grab_focus()
	elif Settings.music_mode:   # 曲モードから戻ってきたら曲の画面を開く
		_show_music()

	# 確認用: -- --options でオプション画面を開く / --shot=秒:パス で画面を保存して終了
	for a in OS.get_cmdline_user_args():
		if a == "--flow-test":
			if Settings.flow_stage == 0:
				Settings.flow_stage = 1
				print("FLOW title shown, focus=", get_viewport().gui_get_focus_owner().text)
				await get_tree().create_timer(1.0).timeout
				for down in [true, false]:   # Enter を押して離す
					var e := InputEventKey.new()
					e.keycode = KEY_ENTER
					e.physical_keycode = KEY_ENTER
					e.pressed = down
					Input.parse_input_event(e)
					await get_tree().process_frame
			elif Settings.flow_stage == 2:
				print("FLOW back at title, best=", best_label.text, "  bgm_playing=", bgm.playing)
				await get_tree().create_timer(0.5).timeout
				get_tree().quit()
		if a == "--cycle-test":   # 確認用: 解像度・全画面・垂直同期を次々に切り替えて固まらないか見る
			_show_options()
			var steps: Array = []
			for i in res_option.item_count:   # メニューに出る大きさを全部
				steps.append([res_option.get_item_id(i), false, i % 2 == 0])
			steps += [[3, true, true], [7, false, false], [3, true, false], [3, false, true]]
			for step in steps:
				Settings.resolution_index = step[0]
				Settings.fullscreen = step[1]
				Settings.vsync = step[2]
				Settings.apply_display()
				await get_tree().create_timer(0.8).timeout
				print("CYCLE ", step, " -> window=", DisplayServer.window_get_size(),
					" mode=", DisplayServer.window_get_mode(), " fps=", Engine.get_frames_per_second())
			get_tree().quit()
		if a == "--license":   # 確認用
			_show_license()
		if a == "--options":
			_show_options()
		if a.begins_with("--select-lang=") and Settings.flow_stage == 0:   # 確認用: 言語の切り替えを操作として試す
			Settings.flow_stage = 9
			await get_tree().create_timer(0.5).timeout
			var li := int(a.substr(14))
			lang_option.select(li)
			lang_option.item_selected.emit(li)
			return
		if a.begins_with("--pick="):   # 確認用: 曲の画面を開いてこの曲を選ぶ
			_show_music()
			_select_song(a.substr(7))
		if a == "--preview":           # 確認用: 解析が終わったら試聴を始める
			while thread != null:
				await get_tree().process_frame
			_toggle_preview()
		if a == "--play":              # 確認用: 解析が終わったら PLAY を押す
			while thread != null:
				await get_tree().process_frame
			_on_play_music()
			return
		if a.begins_with("--shot="):
			var parts := a.substr(7).split(":", true, 1)
			await get_tree().create_timer(float(parts[0])).timeout
			get_viewport().get_texture().get_image().save_png(parts[1])
			print("SHOT saved: ", parts[1], "  window=", DisplayServer.window_get_size(),
				" mode=", DisplayServer.window_get_mode(), " fps=", Engine.get_frames_per_second(),
				" res_index=", Settings.resolution_index, " fullscreen=", Settings.fullscreen,
				" master=", Settings.master_volume)
			get_tree().quit()


# ---------------- 見た目 ----------------
func _build_title() -> void:
	title_rect = TextureRect.new()
	title_rect.texture = load("res://assets/title.png")
	title_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title_rect.size = TITLE_SIZE
	title_rect.position = Vector2((1280 - TITLE_SIZE.x) * 0.5, 4)
	title_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title_rect)

	# 自己ベスト（右下）
	var best_head := _label("PERSONAL BEST", 16, Color(PINK, 0.85))
	best_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	best_head.position = Vector2(880, 628)
	best_head.size = Vector2(376, 22)
	add_child(best_head)
	best_label = _label("", 34, CYAN)
	best_label.add_theme_font_override("font", Settings.big_font)
	best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	best_label.position = Vector2(880, 646)
	best_label.size = Vector2(376, 44)
	best_label.add_theme_color_override("font_shadow_color", Color(CYAN, 0.5))
	best_label.add_theme_constant_override("shadow_outline_size", 6)
	add_child(best_label)
	var best := _load_best()
	best_label.text = _fmt(best) if best > 0.0 else "--:--.--"

	hint_label = _label("A / D : ROTATE      SPACE : RETRY      ESC : TITLE", 16, Color(1, 1, 1, 0.4))
	hint_label.position = Vector2(0, 700)
	hint_label.size = Vector2(1280, 20)
	add_child(hint_label)


func _build_menu() -> void:
	menu_box = VBoxContainer.new()
	menu_box.position = Vector2(1280 * 0.5 - 150, 486)
	menu_box.size = Vector2(300, 200)
	menu_box.add_theme_constant_override("separation", 4)
	add_child(menu_box)
	start_button = _menu_button("START", _on_start)
	_menu_button("MUSIC", _show_music)
	_menu_button("OPTION", _show_options)
	_menu_button("QUIT", func(): get_tree().quit())


func _menu_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 46)
	b.add_theme_font_size_override("font_size", 30)
	b.add_theme_font_override("font", Settings.big_font)
	_style_button(b)
	b.pressed.connect(func():
		_click()
		cb.call())
	b.mouse_entered.connect(func(): b.grab_focus())
	menu_box.add_child(b)
	return b


func _style_button(b: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(CYAN, 0.10)
	focus.border_color = CYAN
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(24)
	focus.shadow_color = Color(CYAN, 0.35)
	focus.shadow_size = 10
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, normal)
	for st in ["hover", "pressed", "focus", "hover_pressed"]:
		b.add_theme_stylebox_override(st, focus)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", PINK)


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


# ---------------- オプション ----------------
func _build_options() -> void:
	option_panel = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.02, 0.06, 0.92)
	bg.border_color = Color(PINK, 0.8)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(16)
	bg.shadow_color = Color(PINK, 0.3)
	bg.shadow_size = 16
	bg.set_content_margin_all(28)
	option_panel.add_theme_stylebox_override("panel", bg)
	option_panel.custom_minimum_size = Vector2(640, 0)
	add_child(option_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	option_panel.add_child(vb)

	var head := _label("OPTION", 36, CYAN)
	head.add_theme_font_override("font", Settings.big_font)
	vb.add_child(head)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 12)
	vb.add_child(grid)

	# 言語（自動 = OS の言語に合わせる）。変えたら画面を作り直す
	lang_option = OptionButton.new()
	lang_option.add_item(Settings.t("自動（OSに合わせる）"), 0)
	lang_option.add_item("日本語", 1)
	lang_option.add_item("English", 2)
	lang_option.select(["", "ja", "en"].find(Settings.language))
	lang_option.item_selected.connect(func(idx):
		Settings.language = ["", "ja", "en"][idx]
		_changed(false)
		Settings.reopen_options = true
		get_tree().change_scene_to_file.call_deferred("res://title.tscn"))
	_row(grid, "言語 / Language", lang_option)

	# 解像度（ウィンドウ枠ごとモニターに収まるものだけ）
	res_option = OptionButton.new()
	for i in Settings.RESOLUTIONS.size():
		var r: Vector2i = Settings.RESOLUTIONS[i]
		if Settings.fits_screen(r) or i == 0:
			res_option.add_item("%d × %d%s" % [r.x, r.y, _aspect_note(r)], i)
	res_option.select(maxi(res_option.get_item_index(Settings.resolution_index), 0))
	res_option.item_selected.connect(func(idx):
		Settings.resolution_index = res_option.get_item_id(idx)
		_changed(true))
	_row(grid, Settings.t("解像度"), res_option)

	var fs := _check(Settings.fullscreen, func(on):
		Settings.fullscreen = on
		res_option.disabled = on
		_changed(true))
	res_option.disabled = Settings.fullscreen
	_row(grid, Settings.t("フルスクリーン"), fs)

	_row(grid, Settings.t("垂直同期"), _check(Settings.vsync, func(on):
		Settings.vsync = on
		_changed(true)))

	_row(grid, Settings.t("画面フラッシュ"), _check(Settings.flash, func(on):
		Settings.flash = on
		_changed(false)))

	_row(grid, Settings.t("ガイド（近い玉を強調）"), _check(Settings.guide, func(on):
		Settings.guide = on
		_changed(false)))

	_row(grid, Settings.t("全体音量"), _slider(Settings.master_volume, func(v):
		Settings.master_volume = v
		_changed(false)))
	_row(grid, Settings.t("BGM音量"), _slider(Settings.bgm_volume, func(v):
		Settings.bgm_volume = v
		_changed(false)))
	_row(grid, Settings.t("効果音音量"), _slider(Settings.se_volume, func(v):
		Settings.se_volume = v
		_changed(false)))

	var back := Button.new()
	back.text = "BACK"
	back.custom_minimum_size = Vector2(200, 46)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.add_theme_font_size_override("font_size", 26)
	_style_button(back)
	back.pressed.connect(func():
		_click()
		_show_menu())
	vb.add_child(back)


func _aspect_note(r: Vector2i) -> String:
	var a := float(r.x) / r.y
	if absf(a - 16.0 / 9.0) < 0.02:
		return ""
	if absf(a - 1.6) < 0.02:
		return "   (16:10)"
	if a > 2.0:
		return "   (21:9)"
	return "   (≒16:9)"


func _row(grid: GridContainer, text: String, ctrl: Control) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 22)
	l.custom_minimum_size = Vector2(200, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	grid.add_child(l)
	ctrl.custom_minimum_size.x = maxf(ctrl.custom_minimum_size.x, 340)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(ctrl)


func _check(on: bool, cb: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.button_pressed = on
	c.text = "ON" if on else "OFF"
	c.add_theme_font_size_override("font_size", 20)
	c.toggled.connect(func(v):
		c.text = "ON" if v else "OFF"
		cb.call(v))
	return c


func _slider(value: int, cb: Callable) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = 0
	s.max_value = 100
	s.step = 5
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := Label.new()
	l.text = str(value)
	l.custom_minimum_size = Vector2(50, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", 20)
	s.value_changed.connect(func(v):
		l.text = str(int(v))
		cb.call(int(v)))
	hb.add_child(s)
	hb.add_child(l)
	return hb


func _changed(display: bool) -> void:
	if display:
		Settings.apply_display()
	Settings.apply_audio()
	Settings.save_settings()
	_click()   # 項目を変えたら、玉を防いだ時と同じ「ポン」を鳴らす（効果音の音量の確認にもなる）


func _show_menu() -> void:
	_stop_preview()
	license_panel.visible = false
	option_panel.visible = false
	music_panel.visible = false
	menu_box.visible = true
	title_rect.modulate.a = 1.0
	start_button.grab_focus()


func _show_options() -> void:
	menu_box.visible = false
	music_panel.visible = false
	option_panel.visible = true
	title_rect.modulate.a = 0.25
	option_panel.reset_size()
	option_panel.position = (Vector2(1280, 720) - option_panel.size) * 0.5
	res_option.grab_focus()


func _on_start() -> void:
	Settings.music_mode = false
	get_tree().change_scene_to_file("res://main.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and (option_panel.visible or music_panel.visible or license_panel.visible):
		_show_menu()
		get_viewport().set_input_as_handled()


# ---------------- 曲モード ----------------
func _build_music() -> void:
	music_panel = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.02, 0.06, 0.94)
	bg.border_color = Color(CYAN, 0.8)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(16)
	bg.shadow_color = Color(CYAN, 0.3)
	bg.shadow_size = 16
	bg.set_content_margin_all(24)
	music_panel.add_theme_stylebox_override("panel", bg)
	music_panel.custom_minimum_size = Vector2(820, 0)
	add_child(music_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	music_panel.add_child(vb)
	var mhead := _label("MUSIC MODE", 34, PINK)
	mhead.add_theme_font_override("font", Settings.big_font)
	vb.add_child(mhead)

	var song_row := HBoxContainer.new()
	song_row.add_theme_constant_override("separation", 16)
	vb.add_child(song_row)
	song_label = _label(Settings.t("曲が選ばれていません"), 22, Color.WHITE)
	song_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	song_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	song_label.clip_text = true
	song_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	song_row.add_child(song_label)
	choose_button = _small_button(Settings.t("曲を選ぶ…"), _open_file_dialog, 200)
	song_row.add_child(choose_button)

	var hint := _label(Settings.t("WAV / MP3 / OGG。ウィンドウに曲をドラッグ＆ドロップしても選べます"), 15, Color(1, 1, 1, 0.45))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(hint)

	status_label = _label("", 18, Color(1, 1, 1, 0.75))
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size = Vector2(770, 0)
	vb.add_child(status_label)
	progress_bar = ProgressBar.new()
	progress_bar.min_value = 0.0
	progress_bar.max_value = 1.0
	progress_bar.step = 0.0
	progress_bar.show_percentage = false
	progress_bar.custom_minimum_size = Vector2(0, 10)
	vb.add_child(progress_bar)

	# BPM・タイミング・小節の頭の手直し
	adjust_grid = GridContainer.new()
	adjust_grid.columns = 2
	adjust_grid.add_theme_constant_override("h_separation", 20)
	adjust_grid.add_theme_constant_override("v_separation", 8)
	vb.add_child(adjust_grid)
	bpm_label = _value_label()
	_adjust_row("BPM", bpm_label, [
		["-1", func(): _set_bpm(Settings.music.bpm - 1.0)],
		["-0.1", func(): _set_bpm(Settings.music.bpm - 0.1)],
		["+0.1", func(): _set_bpm(Settings.music.bpm + 0.1)],
		["+1", func(): _set_bpm(Settings.music.bpm + 1.0)],
		["×½", func(): _set_bpm(Settings.music.bpm * 0.5)],
		["×2", func(): _set_bpm(Settings.music.bpm * 2.0)],
	])
	offset_label = _value_label()
	_adjust_row(Settings.t("タイミング"), offset_label, [
		["-50", func(): _shift_offset(-0.05)],
		["-10", func(): _shift_offset(-0.01)],
		["+10", func(): _shift_offset(0.01)],
		["+50", func(): _shift_offset(0.05)],
	])
	bar_label = _value_label()
	_adjust_row(Settings.t("小節の頭"), bar_label, [
		[Settings.t("◀ 1拍"), func(): _shift_bar(-1)],
		[Settings.t("1拍 ▶"), func(): _shift_bar(1)],
	])

	beat_dots = _label("○  ○  ○  ○", 30, CYAN)
	vb.add_child(beat_dots)
	var help := _label(Settings.t("試聴するとクリック音が鳴ります。曲の拍とずれていたら上で直してください（大きい音が小節の頭）"),
		15, Color(1, 1, 1, 0.45))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(770, 0)
	vb.add_child(help)

	music_best_label = _label("", 20, Color(PINK, 0.9))
	vb.add_child(music_best_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 14)
	vb.add_child(buttons)
	play_button = _small_button("PLAY", _on_play_music, 160)
	play_button.add_theme_font_size_override("font_size", 28)
	buttons.add_child(play_button)
	preview_button = _small_button(Settings.t("試聴"), _toggle_preview, 140)
	buttons.add_child(preview_button)
	buttons.add_child(_small_button(Settings.t("自動に戻す"), _reset_adjust, 160))
	buttons.add_child(_small_button("BACK", _show_menu, 140))

	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.title = Settings.t("曲を選ぶ")
	file_dialog.filters = PackedStringArray(["*.mp3, *.wav, *.ogg ; " + Settings.t("音楽ファイル")])
	file_dialog.file_selected.connect(_select_song)
	add_child(file_dialog)

	preview_player = AudioStreamPlayer.new()
	preview_player.bus = "BGM"
	preview_player.volume_db = -4.0
	add_child(preview_player)
	click_hi = AudioStreamPlayer.new()
	click_hi.stream = Sfx.make_pon(1567.98)
	click_hi.bus = "SE"
	add_child(click_hi)
	click_lo = AudioStreamPlayer.new()
	click_lo.stream = Sfx.make_pon(1046.5)
	click_lo.bus = "SE"
	click_lo.volume_db = -6.0
	add_child(click_lo)
	_update_music_ui()


func _small_button(text: String, cb: Callable, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 40)
	b.add_theme_font_size_override("font_size", 20)
	_style_button(b)
	var normal := StyleBoxFlat.new()   # 小さいボタンは、ボタンだと分かるよう薄い枠を付ける
	normal.bg_color = Color(0, 0, 0, 0)
	normal.border_color = Color(CYAN, 0.25)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(20)
	b.add_theme_stylebox_override("normal", normal)
	b.pressed.connect(func():
		_click()
		cb.call())
	return b


func _value_label() -> Label:
	var l := _label("", 22, CYAN)
	l.custom_minimum_size = Vector2(150, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return l


func _adjust_row(title: String, value: Label, buttons: Array) -> void:
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 22)
	l.custom_minimum_size = Vector2(130, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	adjust_grid.add_child(l)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.add_child(value)
	for b in buttons:
		hb.add_child(_small_button(b[0], b[1], 76 if b[0].length() <= 4 else 100))
	adjust_grid.add_child(hb)


func _show_music() -> void:
	menu_box.visible = false
	option_panel.visible = false
	music_panel.visible = true
	title_rect.modulate.a = 0.2
	if Settings.music.is_empty() and Settings.last_music_path != "" and thread == null:
		_select_song(Settings.last_music_path)
	_update_music_ui()
	music_panel.reset_size()
	music_panel.position = (Vector2(1280, 720) - music_panel.size) * 0.5
	if play_button.disabled:
		choose_button.grab_focus()
	else:
		play_button.grab_focus()


func _open_file_dialog() -> void:
	if Settings.last_music_path != "":
		file_dialog.current_dir = Settings.last_music_path.get_base_dir()
	file_dialog.popup_centered_ratio(0.7)


func _select_song(path: String) -> void:
	if thread != null:   # 解析中に別の曲が選ばれたら、今の解析をやめてから次へ
		queued_path = path
		analyzer.cancel = true
		return
	_stop_preview()
	if not FileAccess.file_exists(path):
		status_label.text = Settings.t("曲が見つかりません: ") + path
		return
	var d := Settings.load_music_cache(path)
	if not d.is_empty():   # 前に解析した曲はすぐ使える
		_on_analyzed(d)
		return
	Settings.music = {}
	Settings.music_stream = null
	analyzing_path = path
	analyzer = MusicAnalyzer.new()
	thread = Thread.new()
	thread.start(analyzer.run.bind(path))
	song_label.text = path.get_file()
	_update_music_ui()


func _poll_analysis() -> void:
	if thread == null:
		return
	progress_bar.value = analyzer.progress
	if thread.is_alive():
		return
	var r: Dictionary = thread.wait_to_finish()
	thread = null
	if queued_path != "":
		var next := queued_path
		queued_path = ""
		_select_song(next)
		return
	if r.get("ok", false):
		r["path"] = analyzing_path
		Settings.save_music_cache(r)
		_on_analyzed(r)
	else:
		status_label.text = Settings.t("解析できませんでした: ") + Settings.t(str(r.get("error", "?")))
		_update_music_ui()


func _on_analyzed(d: Dictionary) -> void:
	var stream := MusicAnalyzer.load_stream(d.path)
	if stream == null:
		status_label.text = Settings.t("曲を読み込めませんでした")
		return
	Settings.music = d
	Settings.music_stream = stream
	Settings.last_music_path = d.path
	Settings.save_settings()
	_update_music_ui()


func _update_music_ui() -> void:
	var has := not Settings.music.is_empty()
	var busy := thread != null
	play_button.disabled = not has or busy
	preview_button.disabled = not has or busy
	choose_button.disabled = busy
	adjust_grid.modulate.a = 1.0 if has else 0.35
	for row in adjust_grid.get_children():
		for c in row.get_children():
			if c is Button:
				c.disabled = not has or busy
	progress_bar.visible = busy
	if busy:
		status_label.text = Settings.t("解析中…（BPM・拍・小節の頭・盛り上がりを調べています）")
		return
	if not has:
		bpm_label.text = "---"
		offset_label.text = "---"
		bar_label.text = "---"
		music_best_label.text = ""
		if status_label.text == "" or status_label.text == Settings.t("解析中…（BPM・拍・小節の頭・盛り上がりを調べています）"):
			status_label.text = Settings.t("「曲を選ぶ」から曲を選んでください")
		return
	var m := Settings.music
	song_label.text = m.path.get_file()
	bpm_label.text = "%.2f" % m.bpm
	var bl: float = 60.0 / m.bpm
	var diff: float = fposmod(m.offset - m.auto_offset + bl * 0.5, bl) - bl * 0.5
	offset_label.text = "%+d ms" % int(round(diff * 1000.0))
	var shift := posmod(m.bar_phase - m.auto_bar_phase, 4)
	bar_label.text = Settings.t("自動") if shift == 0 else Settings.t("%+d 拍") % (shift if shift <= 2 else shift - 4)
	status_label.text = Settings.t("長さ %s   推定 BPM %.2f（自動で調べた値。ずれていたら直せます）") % [
		_fmt(m.duration), m.auto_bpm]
	if float(m.get("confidence", 1.0)) < 0.2:
		status_label.text += Settings.t("\n※ 拍がはっきりしない曲のようです。試聴して合っているか確かめてください")
	var b := Settings.music_best(m.path)
	music_best_label.text = ("BEST  %s%s" % [_fmt(b.time), "   CLEAR!" if b.clear else ""]) if b.time > 0.0 else ""


func _set_bpm(v: float) -> void:
	Settings.music.bpm = clampf(snappedf(v, 0.01), 40.0, 300.0)
	_fix_offset()
	_adjusted()


func _shift_offset(sec: float) -> void:
	Settings.music.offset += sec
	_fix_offset()
	_adjusted()


# 最初の拍の時刻を 0〜1拍の間に収める（はみ出したら、小節の頭の数え方もずらす）
func _fix_offset() -> void:
	var m := Settings.music
	var bl: float = 60.0 / m.bpm
	while m.offset >= bl:
		m.offset -= bl
		m.bar_phase = posmod(m.bar_phase + 1, 4)
	while m.offset < 0.0:
		m.offset += bl
		m.bar_phase = posmod(m.bar_phase - 1, 4)


func _shift_bar(n: int) -> void:
	Settings.music.bar_phase = posmod(Settings.music.bar_phase + n, 4)
	_adjusted()


func _reset_adjust() -> void:
	var m := Settings.music
	if m.is_empty():
		return
	m.bpm = m.auto_bpm
	m.offset = m.auto_offset
	m.bar_phase = m.auto_bar_phase
	_adjusted()


func _adjusted() -> void:
	Settings.save_music_cache(Settings.music)   # 手直しも曲ごとに覚えておく
	last_beat = -999999
	_update_music_ui()


func _toggle_preview() -> void:
	if preview_player.playing:
		_stop_preview()
		return
	if Settings.music_stream == null:
		return
	if bgm != null:
		bgm.stream_paused = true
	preview_player.stream = Settings.music_stream
	# 曲が鳴り始める所（静かでない最初の小節）の少し前から
	var mm := MusicMap.new(Settings.music)
	var from := 0.0
	for b in mm.bar_levels.size():
		if not mm.quiet(b):
			from = maxf(mm.bar_start(b) - 1.0, 0.0)
			break
	preview_player.play(from)
	preview_button.text = Settings.t("停止")
	last_beat = -999999


func _stop_preview() -> void:
	if preview_player != null and preview_player.playing:
		preview_player.stop()
	if preview_button != null:
		preview_button.text = Settings.t("試聴")
	if beat_dots != null:
		beat_dots.text = "○  ○  ○  ○"
	if bgm != null:
		bgm.stream_paused = false


# 試聴中: 聞こえている位置の拍でクリックを鳴らし、何拍目かを表示
func _preview_tick() -> void:
	if not preview_player.playing:
		if preview_button.text != Settings.t("試聴"):
			_stop_preview()
		return
	var m := Settings.music
	var heard := preview_player.get_playback_position() + AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency()
	var bl: float = 60.0 / m.bpm
	var bi := int(floor((heard - m.offset) / bl))
	if bi != last_beat and bi >= 0:
		var first := last_beat == -999999
		last_beat = bi
		var pos := posmod(bi - m.bar_phase, 4)
		if not first:
			(click_hi if pos == 0 else click_lo).play()
		var dots := ""
		for k in 4:
			dots += ("●" if k == pos else "○") + ("" if k == 3 else "  ")
		beat_dots.text = dots


func _on_play_music() -> void:
	if Settings.music.is_empty() or Settings.music_stream == null:
		return
	_stop_preview()
	Settings.music_mode = true
	get_tree().change_scene_to_file("res://main.tscn")


func _exit_tree() -> void:
	if thread != null:
		analyzer.cancel = true
		thread.wait_to_finish()
		thread = null


# ---------------- 音 ----------------
func _build_audio() -> void:
	var s: AudioStreamWAV = load("res://assets/bgm/layer0.wav")
	if s != null:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = int(round(s.get_length() * s.mix_rate))
		bgm = AudioStreamPlayer.new()
		bgm.stream = s
		bgm.bus = "BGM"
		bgm.volume_db = -11.0
		add_child(bgm)
		bgm.play()
	se_player = AudioStreamPlayer.new()
	se_player.stream = Sfx.make_pon(783.99)
	se_player.bus = "SE"
	se_player.volume_db = -8.0
	add_child(se_player)


func _click() -> void:
	se_player.play()


# ---------------- 背景の波紋 ----------------
func _process(delta: float) -> void:
	time += delta
	ring_timer -= delta
	if ring_timer <= 0.0:
		ring_timer = 2.0   # BGM の 1 小節ごと
		rings.append(0.0)
	for i in rings.size():
		rings[i] += delta
	rings = rings.filter(func(a): return a < 6.0)
	if not option_panel.visible and not music_panel.visible and not license_panel.visible:
		title_rect.modulate.a = 0.9 + 0.1 * sin(time * 2.0)
	_poll_analysis()
	_preview_tick()
	queue_redraw()


func _draw() -> void:
	var c := Vector2(640, 360)
	for a in rings:
		var k: float = a / 6.0
		draw_arc(c, 60.0 + 700.0 * k, 0.0, TAU, 128, Color(CYAN, 0.12 * (1.0 - k)), 2.0, true)


# ---------------- その他 ----------------
func _load_best() -> float:
	var cfg := ConfigFile.new()
	if cfg.load("user://best.cfg") == OK:
		return float(cfg.get_value("score", "best", 0.0))
	return 0.0


func _fmt(t: float) -> String:
	var cs := int(t * 100.0)
	return "%02d:%02d.%02d" % [cs / 6000, (cs / 100) % 60, cs % 100]


# ---------------- ライセンス表示 ----------------
# Godot（MIT）と、Godot に組み込まれている部品・フォントのライセンス全文。exe 1つで配るので画面の中で読めるようにしている
func _build_license() -> void:
	var link := Button.new()
	link.text = "Godot Engine (MIT License) · Fonts (OFL) — LICENSES"
	link.flat = true
	link.focus_mode = Control.FOCUS_NONE
	link.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	link.position = Vector2(780, 682)
	link.size = Vector2(476, 16)
	link.add_theme_font_size_override("font_size", 11)
	link.add_theme_color_override("font_color", Color(1, 1, 1, 0.35))
	link.add_theme_color_override("font_hover_color", Color(1, 1, 1, 0.8))
	link.add_theme_color_override("font_pressed_color", CYAN)
	link.add_theme_constant_override("content_margin_top", 0)
	link.pressed.connect(func():
		_click()
		_show_license())
	add_child(link)
	var made := _label("Made with Claude", 11, Color(1, 1, 1, 0.35))
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	made.position = Vector2(780, 704)
	made.size = Vector2(471, 14)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(made)

	license_panel = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.02, 0.06, 0.96)
	bg.border_color = Color(1, 1, 1, 0.5)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(18)
	bg.set_content_margin_all(24)
	license_panel.add_theme_stylebox_override("panel", bg)
	license_panel.position = Vector2(140, 50)
	license_panel.size = Vector2(1000, 620)
	license_panel.visible = false
	add_child(license_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	license_panel.add_child(vb)
	var head := _label("LICENSES", 30, CYAN)
	head.add_theme_font_override("font", Settings.big_font)
	vb.add_child(head)
	var text := TextEdit.new()
	text.editable = false
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("font_size", 13)
	text.text = _license_text()
	vb.add_child(text)
	license_back = Button.new()
	license_back.text = "BACK"
	license_back.custom_minimum_size = Vector2(200, 40)
	license_back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	license_back.add_theme_font_size_override("font_size", 24)
	_style_button(license_back)
	license_back.pressed.connect(func():
		_click()
		_show_menu())
	vb.add_child(license_back)


func _license_text() -> String:
	var s := "Neon Ripple is made with Godot Engine (https://godotengine.org/license).\n\n"
	s += "===== Godot Engine =====\n" + Engine.get_license_text() + "\n\n"
	s += "===== Fonts =====\n"
	s += "Dela Gothic One — Copyright 2020 The Dela Gothic Project Authors\n"
	s += "Fredoka — Copyright 2016 The Fredoka Project Authors\n"
	s += "M PLUS Rounded 1c — Copyright 2016 The Rounded M+ Project Authors\n"
	s += "These fonts are licensed under the SIL Open Font License, Version 1.1 (https://openfontlicense.org).\n\n"
	s += "===== Third-party components in Godot Engine =====\n"
	for info in Engine.get_copyright_info():
		var lic := ""
		for part in info["parts"]:
			lic = part["license"]
			s += "%s — %s (%s)\n" % [info["name"], ", ".join(part["copyright"]), lic]
	s += "\n===== License texts =====\n"
	var texts: Dictionary = Engine.get_license_info()
	for k in texts:
		s += "\n--- %s ---\n%s\n" % [k, texts[k]]
	return s


func _show_license() -> void:
	menu_box.visible = false
	option_panel.visible = false
	music_panel.visible = false
	license_panel.visible = true
	title_rect.modulate.a = 0.15
	license_back.grab_focus()
