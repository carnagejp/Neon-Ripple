extends SceneTree
# 小さな文字用のフォントを作る: 英数字は Fredoka（太さ Medium）、日本語など Fredoka にない字は M PLUS Rounded 1c で表示
# 実行: Godot --headless --path . -s tools/make_ui_font.gd
func _init():
	var fv := FontVariation.new()
	fv.base_font = load("res://assets/fonts/Fredoka.ttf")
	var ts := TextServerManager.get_primary_interface()
	fv.variation_opentype = {ts.name_to_tag("wght"): 500}
	fv.fallbacks = [load("res://assets/fonts/MPLUSRounded1c-Medium.ttf")]
	print("save: ", ResourceSaver.save(fv, "res://assets/fonts/ui_font.tres"))
	quit()
