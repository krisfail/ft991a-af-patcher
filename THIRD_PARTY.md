# 第三者のコード

## SP9TKN/ft991a-spectrum-gain

- 出典: https://github.com/SP9TKN/ft991a-spectrum-gain（コミット `0ca7c8623fa0eece008a31ca78c6aa466daa69e0`）
- ライセンス: GPL-3.0，Copyright (C) 2026 SP9TKN
- 利用箇所: `recipes/main-rfgain.json`（MAIN の MENU 154 と C.S 長押しの処理）と `recipes/tft-rfgain.json`（RF スコープへのゲインの適用と値の表示）．上のリポジトリのスクリプトが生成するコードを，配置番地だけ変えて重ねたバイト列を含みます．
- 変更点:
  - MAIN のコードの置き場所を，このパッチのコードの直後（`0x3DC70` 以降）に移しました．上流の既定は `0x3D810` で，このパッチのコードと重なります．
  - TFT のスタブを，空き領域の `0x0C262000`・`0x0C262100`・`0x0C262300` に移しました．RF スコープの列描画の呼び出しは，このパッチのフック（AF-FFT 表示中は RF スコープを止める）の先に，値を表示するスタブをつなぎました．
  - 版表示を `V02-A7` から `V02-G7` にしました．
- ソース: 上流のファイルは `source/third_party/sp9tkn-spectrum-gain/` に，再配置と連結の処理は `source/tools/sp9_rf_gain.py` にあります．手順は [source/README.md](source/README.md) を参照してください．
- 上流のリポジトリもこの配布物も，純正ファームウェアを含みません．
