# Neon Ripple

中央のキャラクターを回して、360度から飛んでくるネオンの玉を左右の盾で受け続ける、集中力のゲームです。
1回でも顔に当たったらゲームオーバー。5分前後で集中力が限界になるくらいの難しさを目指しています。

## 遊び方

- **A / D**：左回転 / 右回転
- **SPACE**：ゲームオーバー後にリトライ（一時停止中は再開）
- **ESC**：タイトルへ戻る

1分ごとに玉が速くなり、盾が1割ずつ短くなり、BGMのパートが1つずつ重なっていきます。

## ダウンロード

[Releases](../../releases) から `NeonRipple.exe` をダウンロードして、ダブルクリックで起動します（Windows 64bit）。
署名のないexeなので、Windowsの「PCを保護しました」が出たら「詳細情報」→「実行」で起動できます。

## 開発

- Godot 4.7.2（GL Compatibility）
- `scripts/main.gd`：ゲーム本体（難易度の調整値はファイル先頭）
- `scripts/title.gd`：タイトル画面・メニュー・オプション
- `scripts/settings.gd`：設定の保存と反映
- `tools/make_bgm.gd`：BGMの5レイヤーを合成して `assets/bgm/` に書き出す
- `tools/make_icon.gd`：アイコンを作る
