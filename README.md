# Neon Ripple

中央のキャラクターを回して、360度から飛んでくるネオンの玉を左右の盾で受け続ける、集中力のゲームです。
1回でも顔に当たったらゲームオーバー。5分前後で集中力が限界になるくらいの難しさを目指しています。

## 遊び方

- **A / D**：左回転 / 右回転
- **SPACE**：ゲームオーバー後にリトライ（一時停止中は再開）
- **ESC**：タイトルへ戻る

画面の言語は、最初は OS の言語に合わせて日本語か英語になります。OPTION の「言語 / Language」で切り替えられます。

1分ごとに玉が速くなり、BGMのパートが1つずつ重なっていきます。

## 曲モード（MUSIC）

手持ちの曲（WAV / MP3 / OGG）を選ぶと、ゲームの中で曲を解析して、曲のリズムに合わせて玉が飛んできます。

- メニューの **MUSIC** →「曲を選ぶ…」で曲を選びます（ウィンドウにドラッグ＆ドロップでも可）
- 解析で BPM・拍の位置・小節の頭・曲の盛り上がりを推定します。結果は曲ごとに保存されるので、2回目からは待ちません
- 決まったパターンは使わず、曲の打音（キック・スネア・ハイハットなど）1つ1つに玉が対応して、その音が鳴る瞬間に盾に届きます。強い音・拍の上の音ほど優先され、時間とともに細かい音まで拾うようになります
- 玉の向きは音の種類で変わります（高い音は同じ向きに少し、スネアのような音は逆向きへ、低い音は大きく。小節頭の強いキックは左右同時）。静かな所では玉が休みます
- 曲の最後まで生き残れば CLEAR。自己ベストは曲ごとに記録されます
- 「試聴」でクリック音を鳴らして、拍とずれていないか確かめられます。ずれていたら BPM・タイミング・小節の頭を手で直せます

解析は「テンポが一定の4拍子の曲」を前提にした推定です。テンポが揺れる曲や変拍子の曲、拍がはっきりしない曲では合わないことがあります。

## ダウンロード

[Releases](../../releases) から `NeonRipple.exe` をダウンロードして、ダブルクリックで起動します（Windows 64bit）。
署名のないexeなので、Windowsの「PCを保護しました」が出たら「詳細情報」→「実行」で起動できます。

## 開発

- Godot 4.7.2（GL Compatibility）
- `scripts/main.gd`：ゲーム本体（難易度の調整値はファイル先頭）
- `scripts/title.gd`：タイトル画面・メニュー・オプション
- `scripts/settings.gd`：設定の保存と反映
- `scripts/music_analyzer.gd`：曲の解析（BPM・拍・小節の頭・音量）
- `scripts/music_map.gd`：解析結果から拍や小節の時刻を引く
- `tools/make_test_song.gd`・`tools/analyze_cli.gd`・`tools/onsets_cli.gd`：曲モード確認用（BPMの分かっているテスト曲を作る・解析結果や拾った打音を表示）
- `tools/make_bgm.gd`：BGMの5レイヤーを合成して `assets/bgm/` に書き出す
- `tools/make_icon.gd`：アイコンを作る

## フォント / Fonts

- [Dela Gothic One](https://fonts.google.com/specimen/Dela+Gothic+One)（大きな文字）— SIL Open Font License 1.1（`assets/fonts/OFL_DelaGothicOne.txt`）
- [Fredoka](https://fonts.google.com/specimen/Fredoka)（小さな文字の英数字）— SIL Open Font License 1.1（`assets/fonts/OFL_Fredoka.txt`）
- [M PLUS Rounded 1c](https://fonts.google.com/specimen/M+PLUS+Rounded+1c)（小さな文字の日本語）— SIL Open Font License 1.1（`assets/fonts/OFL_MPLUSRounded1c.txt`）

## ライセンス / Licenses

Neon Ripple は [Godot Engine](https://godotengine.org/license)（MIT License）で作られています。Godot とそれに含まれる部品、フォントのライセンス全文は、タイトル画面右下の「LICENSES」から読めます。

Made with Claude.
