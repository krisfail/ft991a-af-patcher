# FT-991A ファームウェアパッチャー

八重洲無線の FT-991A の純正ファームウェアに差分を適用して，機能を加えるツールです．適用後のファイルは，純正のアップデータでそのまま書き込めます．

## 使い方

Python 3.9 以降（標準ライブラリのみ）と，次の純正ファームウェアが必要です．

- `FT-991A_MAIN_V0207.zip`（MAIN V02.07）
- `TFW_V0200.zip`（TFT 02.00）
- `FT-991A_FW-DSP_V0112.zip`（DSP V01.12）

純正ファイルは[八重洲無線の配布ページ](https://connect.yaesu.com/indivisual/items/ft-991a/)から各自で入手してください．バージョン違いや改変済みのファイルは拒否します．

オプションなしで起動すると，同じフォルダの純正ファイルを自動で検出し，対話式のメニューでパッチを選べます．番号で入力を変え，4 で DNR 係数，5 で RF スコープのゲイン，6 で出力先を選び，`r` で作成します．

```powershell
python apply_patch.py                      # 対話式メニュー
python apply_patch.py --main FT-991A_MAIN_V0207.zip --tft TFW_V0200.zip --dsp FT-991A_FW-DSP_V0112.zip --out out
python apply_patch.py ... --dnr --out out2     # DNR 係数入りの DSP
python apply_patch.py ... --rf-gain --out out3   # RF スコープのゲイン（MAIN と TFT のファイル名が変わる）
```

出力は純正のアップデータが受け付けるファイルです．次のアップデータで，3 本をセットで書き込んでください．

| ファイル | アップデータ |
|---|---|
| `AH067_V0115.dat` | FW-DSP.exe |
| `AH067_V02A7.SFL`（`--rf-gain` では `AH067_V02G7.SFL`） | YFSW024.exe |
| `TFT_AF_R18.bin`（`--rf-gain` では `TFT_AF_R18G.bin`） | TFW.exe |

## Web 版（パッチの適用と書き込み）

ブラウザだけで，パッチの適用から無線機への書き込みまでを行えます．このフォルダで `python -m http.server` を実行し，`http://localhost:8000/web/` を開いてください．HTML ファイルを直接開いても動きません．Web サーバーで公開する場合は HTTPS で配信してください．純正ファイルはブラウザの外へ送信されません．書き込みには Web Serial に対応した Chrome または Edge（デスクトップ版）が必要です．

1. 純正の ZIP を選択します．
2. オプションを選び，［パッチを適用］を押します．
3. 書き込む項目ごとに，画面に表示される手順で無線機を更新モードにし，`FT-991A` と入力してから［接続して書き込み］を押します．

プロトコルの詳細と検証範囲は [docs/technical.md](docs/technical.md) を参照してください．

## 機能

標準のパッチは常に適用されます．オプションは指定したときだけ適用されます．詳細は [docs/features.md](docs/features.md) を参照してください．

- 標準: AF-FFT，ウォーターフォール，AF-FFT のゲイン調整，マルチメーター，オーバーレイ．
- オプション: DNR 係数（`--dnr`），RF スコープのゲイン（`--rf-gain`）．

## 配布物の内容

- `recipes/*.json`: 純正ファイルに対する差分です．形式は [docs/technical.md](docs/technical.md) を参照してください．
- ファームウェア本体とアップデータは含みません．

## 注意

YAESU は八重洲無線株式会社の商標で，FT-991A は同社の製品名です．本リポジトリは八重洲無線と関係がなく，また承認を受けたものでもありません．

実機で動作を確認したのは，以前の版の AF-FFT，マルチメーター，オーバーレイと，その表示の切り替えまでです．この版のファイル，ウォーターフォール，AF-FFT のゲイン調整，`--dnr`，`--rf-gain`，Web 版の書き込みは，実機では確認していません．本パッチを当てたファームウェアによる無線機の故障，通信上の不具合，その他いかなる損害についても責任を負いかねます．

## テスト

```powershell
python -m unittest discover -s tests
```

純正の ZIP をこのフォルダに置くと，全レシピが記録済みの SHA-256 を再現することも確認します．

## 謝辞

`--rf-gain` の着想と実装は，[SP9TKN/ft991a-spectrum-gain](https://github.com/SP9TKN/ft991a-spectrum-gain)（GPL-3.0）によるものです．

`--dnr` の DNR 係数は，[WG5EEK](https://wg5eek.com/lab/) が公開している FT991A DSP V0112 DNR NEWGEN BACKPORT の値です．

## ライセンス

Copyright (C) 2026 JL1LYE

[GPL-3.0](LICENSE)．`recipes/main-rfgain.json` と `recipes/tft-rfgain.json` は SP9TKN の GPL-3.0 のコードから生成したバイト列を含むため，この配布物全体を GPL-3.0 とします．出典と変更点は [THIRD_PARTY.md](THIRD_PARTY.md) に記載しています．

recipe を生成するソースは [source/](source/README.md) にあります．アセンブリのソース（`.s`，`.asm`）は CC0 1.0 です．
