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
var bgm: AudioStreamPlayer
var se_player: AudioStreamPlayer
var time := 0.0
var rings: Array = []
var ring_timer := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_title()
	_build_menu()
	_build_options()
	_build_audio()
	_show_menu()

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
		if a == "--options":
			_show_options()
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
	menu_box.position = Vector2(1280 * 0.5 - 150, 492)
	menu_box.size = Vector2(300, 170)
	menu_box.add_theme_constant_override("separation", 6)
	add_child(menu_box)
	start_button = _menu_button("START", _on_start)
	_menu_button("OPTION", _show_options)
	_menu_button("QUIT", func(): get_tree().quit())


func _menu_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 50)
	b.add_theme_font_size_override("font_size", 32)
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
	vb.add_child(head)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 12)
	vb.add_child(grid)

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
	_row(grid, "解像度", res_option)

	var fs := _check(Settings.fullscreen, func(on):
		Settings.fullscreen = on
		res_option.disabled = on
		_changed(true))
	res_option.disabled = Settings.fullscreen
	_row(grid, "フルスクリーン", fs)

	_row(grid, "垂直同期", _check(Settings.vsync, func(on):
		Settings.vsync = on
		_changed(true)))

	_row(grid, "画面フラッシュ", _check(Settings.flash, func(on):
		Settings.flash = on
		_changed(false)))

	_row(grid, "全体音量", _slider(Settings.master_volume, func(v):
		Settings.master_volume = v
		_changed(false)))
	_row(grid, "BGM音量", _slider(Settings.bgm_volume, func(v):
		Settings.bgm_volume = v
		_changed(false)))
	_row(grid, "効果音音量", _slider(Settings.se_volume, func(v):
		Settings.se_volume = v
		_changed(false)
		_click()))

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


func _show_menu() -> void:
	option_panel.visible = false
	menu_box.visible = true
	title_rect.modulate.a = 1.0
	start_button.grab_focus()


func _show_options() -> void:
	menu_box.visible = false
	option_panel.visible = true
	title_rect.modulate.a = 0.25
	option_panel.reset_size()
	option_panel.position = (Vector2(1280, 720) - option_panel.size) * 0.5
	res_option.grab_focus()


func _on_start() -> void:
	get_tree().change_scene_to_file("res://main.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and option_panel.visible:
		_show_menu()
		get_viewport().set_input_as_handled()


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
	if not option_panel.visible:
		title_rect.modulate.a = 0.9 + 0.1 * sin(time * 2.0)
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
