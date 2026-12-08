extends SceneTree
## アイコン（中央のキャラクター）を assets/icon.png（256×256）に書き出すツール。
## 実行: Godot_..._console.exe --headless --path D:\Claude\FocusGame --script res://tools/make_icon.gd
## 形はゲーム内の _draw_character と同じ（丸い顔・縦線の目・左右の弧の壁、壁は±36度）。

const SIZE := 256
const K := 1.13                      # ゲーム内の大きさ → アイコンへの倍率
const FACE_R := 56.0 * K
const WALL_R := 95.0 * K
const WALL_HALF := deg_to_rad(36.0)
const LINE_W := 13.0                 # 小さく表示しても見える太さ
const BG := Color("0b0820")
const GLOW := Color("00f0ff")


func _init() -> void:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var c := Vector2(SIZE, SIZE) * 0.5
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x + 0.5, y + 0.5) - c
			# 背景の丸（ふちをなめらかに）
			var bg_a := clampf(SIZE * 0.5 - 2.0 - p.length() + 0.5, 0.0, 1.0)
			var d := _dist(p) - LINE_W * 0.5
			var core := clampf(0.5 - d, 0.0, 1.0)
			var glow := exp(-maxf(d, 0.0) / 7.0) * 0.75
			var col := BG.lerp(GLOW, glow)
			col = col.lerp(Color.WHITE, core)
			col.a = maxf(bg_a, core)
			img.set_pixel(x, y, col)
	img.save_png(ProjectSettings.globalize_path("res://assets/icon.png"))
	_save_ico(img, ProjectSettings.globalize_path("res://assets/icon.ico"))
	print("icon written")
	quit()


# Windows 用の .ico（中身は各サイズの PNG）
func _save_ico(src: Image, path: String) -> void:
	var sizes := [256, 128, 64, 48, 32, 16]
	var pngs: Array = []
	for s in sizes:
		var im := src.duplicate()
		if s != SIZE:
			im.resize(s, s, Image.INTERPOLATE_LANCZOS)
		pngs.append(im.save_png_to_buffer())
	var out := PackedByteArray()
	var head := PackedByteArray()
	head.resize(6)
	head.encode_u16(0, 0)
	head.encode_u16(2, 1)
	head.encode_u16(4, sizes.size())
	out.append_array(head)
	var offset := 6 + 16 * sizes.size()
	for i in sizes.size():
		var e := PackedByteArray()
		e.resize(16)
		e.encode_u8(0, 0 if sizes[i] >= 256 else sizes[i])
		e.encode_u8(1, 0 if sizes[i] >= 256 else sizes[i])
		e.encode_u8(2, 0)
		e.encode_u8(3, 0)
		e.encode_u16(4, 1)
		e.encode_u16(6, 32)
		e.encode_u32(8, pngs[i].size())
		e.encode_u32(12, offset)
		offset += pngs[i].size()
		out.append_array(e)
	for p in pngs:
		out.append_array(p)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(out)
	f.close()


func _dist(p: Vector2) -> float:
	var d := absf(p.length() - FACE_R)                       # 顔
	for ex in [-0.30, 0.30]:                                 # 目
		d = minf(d, _seg(p, Vector2(ex * FACE_R, -0.48 * FACE_R), Vector2(ex * FACE_R, 0.06 * FACE_R)))
	for base in [0.0, PI]:                                   # 左右の壁
		var a := angle_difference(base, p.angle())
		if absf(a) <= WALL_HALF:
			d = minf(d, absf(p.length() - WALL_R))
		else:
			d = minf(d, p.distance_to(Vector2.from_angle(base - WALL_HALF) * WALL_R))
			d = minf(d, p.distance_to(Vector2.from_angle(base + WALL_HALF) * WALL_R))
	return d


func _seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)
