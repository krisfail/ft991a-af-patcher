# SP9TKN/ft991a-spectrum-gain

- 出典: https://github.com/SP9TKN/ft991a-spectrum-gain
- コミット: `0ca7c8623fa0eece008a31ca78c6aa466daa69e0`
- ライセンス: GPL-3.0（`LICENSE`），著作権表示 © 2026 SP9TKN
- 取り込んだファイル: `tools/build_test.py`，`build_test08.py`，`build_test09.py`，`build_test10.py`
- 変更: `tools/build_test.py` のハンドラ先頭アドレス（元は即値 `0x3D810`）をモジュール変数 `HANDLER_BASE` にした．既定値は元と同じ．SFL の符号化の鍵 `KEY` の定数を削除し `None` にした（このリポジトリでは `enc`／`dec` を使わない．使う場合は SFL から求めた値を設定する）．他のファイルは無変更．
- 利用: `tools/sp9_rf_gain.py` がこれらを読み込み，当方の MAIN/TFT 候補イメージへ重ねる．
