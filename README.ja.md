# FT-991A ファームウェアパッチャー

[English](README.md)

FT-991A の純正ファームウェアに，AF-FFT や CW デコーダーなどの機能を追加します．[Web 版](https://ghp.jl1lye.com/?lang=ja)ではブラウザから無線機に書き込めます．Python 版では書き込み用のファイルを作成し，八重洲無線のアップデータで書き込みます．

| AF-FFT | ウォーターフォールを下に表示（`AF WF: BTM`） |
|---|---|
| ![AF-FFT](docs/images/af-fft.png) | ![ウォーターフォールを下に表示（`AF WF: BTM`）](docs/images/waterfall-below.png) |
| **ウォーターフォールを上に表示（`AF WF: TOP`）** | **マルチメーター** |
| ![ウォーターフォールを上に表示（`AF WF: TOP`）](docs/images/waterfall-above.png) | ![マルチメーター](docs/images/multi-meter.png) |
| **SWR グラフ** | **RF スコープ（スパン 5 kHz）** |
| ![SWR グラフ](docs/images/swr-plot.png) | ![RF スコープ（スパン 5 kHz）](docs/images/rf-scope-5khz.png) |
| **CW デコーダー** | |
| ![CW デコーダー](docs/images/cw-decoder.png) | |

画像はパッチ適用後の TFT ファームウェアをエミュレーターで実行し，合成した信号とメーター値を使って描画したものです．

## 準備

**書き込み後に必要なリセットを行うと，無線機のメモリーと設定はすべて工場出荷時の状態に戻ります．書き込みを始める前に，残しておきたい内容を控えてください．**

Web 版と Python 版のどちらでも，[八重洲無線の配布ページ](https://connect.yaesu.com/indivisual/items/ft-991a/)から次の 3 ファイルを入手してください．ZIP のままでも，展開したファームウェアファイルでも使えます．別のバージョンや改変済みのファイルには適用できません．

| 対象 | 純正ファイル |
|---|---|
| MAIN V02.07 | `FT-991A_MAIN_V0207.zip` |
| DSP V01.12 | `FT-991A_FW-DSP_V0112.zip` |
| TFT V02-00 | `TFW_V0200.zip` |

## Web 版で書き込む

[Web 版（日本語）](https://ghp.jl1lye.com/?lang=ja)を開きます．ファイルはブラウザ内で処理し，サーバーには送信しません．無線機への書き込みには Web Serial に対応したデスクトップ版の Chrome または Edge が必要です．

1. 純正ファイルを 3 つまとめて選び，MAIN，DSP，TFT の各欄にファイル名が表示されたことを確認します．
2. 必要なオプションを選び，［パッチを適用］を押します．ファイル名をクリックすると，書き込み用のファイルを保存できます．
3. 各項目の［書き込み前］の手順に従って無線機を更新モードにします．確認欄に `FT-991A` と入力し，［接続して書き込み］を押して Enhanced COM Port を選びます．
4. 画面の指示に従って［書き込み後］の操作を行います．残りの項目も手順 3，4 を繰り返します．DSP は書き込み完了を通知しないため，更新後に必ずバージョンを確認してください．

手元で Web 版を動かすには，リポジトリのルートで `python -m http.server --bind 127.0.0.1` を実行し，`http://127.0.0.1:8000/web/` を開きます．HTML ファイルを直接開いても動作しません．表示言語の初期値はブラウザの設定に従います．言語を変更するとページが再読み込みされるので，ファイルを選ぶ前に右上のメニューで切り替えてください．

通信手順と検証範囲は[技術資料](docs/technical.md)（英語）を参照してください．

## Python 版と純正アップデータを使う

Python 3.9 以降の標準ライブラリだけで動作します．純正ファイルをリポジトリのルートに置き，そのフォルダで次のコマンドを実行します．

```powershell
python apply_patch.py
```

起動時に現在のフォルダから純正ファイルを探します．メニューで入力ファイルと出力先を確認し，必要なオプションを選んでください．

| キー | 操作 |
|---|---|
| `1` | MAIN の入力ファイルを指定 |
| `2` | TFT の入力ファイルを指定 |
| `3` | DSP の入力ファイルを指定 |
| `4` | DSP の DNR 係数の変更をオン／オフ |
| `5` | RF スコープのゲイン調整とメインダイヤルの加速をまとめてオン／オフ |
| `6` | 出力先を指定（新規または空のフォルダ） |
| `7` | 現在のフォルダを再検索 |
| `8` | 日本語と英語を切り替え |
| `r` | 書き込み用の 3 ファイルを作成 |
| `q` | 終了 |

表示言語の初期値は OS の設定に従います．起動時に `--lang ja` または `--lang en` で指定できます．

### コマンドラインで指定する場合

```powershell
python apply_patch.py --main FT-991A_MAIN_V0207.zip --tft TFW_V0200.zip --dsp FT-991A_FW-DSP_V0112.zip --out out
```

DNR 係数を変更するには `--dnr`，RF スコープのゲイン調整とメインダイヤルの加速を追加するには `--rf-gain` を末尾に付けます．両方を指定することもできます．

### 純正アップデータでの書き込み

**書き込み後に必要なリセットで，メモリーと設定はすべて工場出荷時の状態に戻ります．必要な内容を先に控えてください．**

次の 3 ファイルを，それぞれ対応するアップデータで書き込んでください．

| 対象 | 通常のファイル名 | `--rf-gain` 指定時 | アップデータ |
|---|---|---|---|
| DSP | `AH067_V1100.dat` | `AH067_V1100.dat` | FW-DSP.exe |
| MAIN | `AH067_V1100.SFL` | `AH067_VG100.SFL` | YFSW024.exe |
| TFT | `TFT_AF_V1100.bin` | `TFT_AF_VG100.bin` | TFW.exe |

## 書き込み後の確認

[A=B] と [A/B] を同時に押しながら [ON/OFF] 電源スイッチを長押しし，バージョン画面を開きます．v1.0.0 の表示は次のとおりです．

| 設定 | Main | DSP | TFT |
|---|---|---|---|
| 標準 | `V11-00` | `V11-00` | `V11-00` |
| RF スコープのゲイン調整とメインダイヤルの加速を追加 | `VG1-00` | `V11-00` | `V11-00` |

表示が異なる項目は，該当するファイルを書き込み直してください．DNR 係数を変更したかどうかは表示からは分かりません．通常，バージョン X.Y.Z は純正と区別するために先頭に 1 を付けて `V1X-YZ` と表示します．

## 機能

### 標準機能

- AF-FFT，AF-FFT のゲイン調整，ウォーターフォール，フィルターの通過帯域などの重ね合わせ表示
- マルチメーター，PO と SWR の 2 段メーター
- SWR グラフ，自動掃引（`SWEEP`），チューン用の連続送信（`TUNE`）
- CW デコーダー
- RF スコープの 5・10・20 kHz スパン，RF ウォーターフォールの色の補間

**`TUNE` と `SWEEP` は実際に電波を送信します．最初はダミーロードで試してください．** `SWEEP` は現在の周波数を含む区間内の 31 点で送信します．使用前に[掃引区間と送信条件](docs/features.md#tune-and-sweep)（英語）を確認してください．電源を入れるたびに `TX TUNE` は OFF になります．MENU で ON にすると，SWR グラフに両方のボタンが表示されます．

マルチメーターの電力，SWR，電流は無線機内部のメーター値から換算しており，測定器による校正はしていません．TMP は温度センサーの読み取り値を 16 進数で表示します（0 のときは `--`）．実際の温度（℃）との対応は分かっていません．

v1.0.0 は公開前に実機で試験しました．試験時に CW 信号を受信できなかったため，CW デコーダーだけは PC 上で合成データを使って検証し，実機での動作は未確認です．

### オプション

- `--dnr`（DSP）は DNR の効きを全般に弱めるように係数を変更します．
- `--rf-gain`（MAIN，TFT）は RF スコープのゲイン調整とメインダイヤルの加速を追加します．

各機能の操作方法は[機能一覧](docs/features.md)（英語）を参照してください．

### 純正ファームウェアに戻す場合

純正の MAIN に戻すときは，先に RF スコープのスパンを 50 kHz 以上にするか，書き込み後にリセットしてください．純正には 5・10・20 kHz の設定がありません．

## 配布物の内容

- `recipes/*.json`: 純正ファイルに対する差分です．形式は [docs/technical.md](docs/technical.md) を参照してください．
- ファームウェア本体とアップデータは含みません．

## 注意

YAESU は八重洲無線株式会社の商標で，FT-991A は同社の製品名です．本リポジトリは八重洲無線と関係がなく，また承認を受けたものでもありません．

本パッチを当てたファームウェアによる無線機の故障，通信上の不具合，その他いかなる損害についても責任を負いかねます．

## テスト

```powershell
python -m unittest discover -s tests
```

純正の ZIP をこのフォルダに置くと，6 種類のレシピそれぞれについて，出力ファイルの SHA-256 がレシピの記録値と一致するか確認します．

## 謝辞

FT-991A の解析結果やコード，ほかの無線機での実装例を公開してくださった皆さんに感謝します．

### 取り込んだコードと差分

- **RF スコープのゲイン調整とメインダイヤルの加速**には，[SP9TKN の ft991a-spectrum-gain](https://github.com/SP9TKN/ft991a-spectrum-gain)（GPL-3.0）のコードを使用しています．[同梱したビルドスクリプト](source/third_party/sp9tkn-spectrum-gain/SOURCE.md)が生成する MAIN・TFT のコードとゲイン表示用のフォントを `--rf-gain` のレシピに取り込みました．本パッチに合わせて配置先を変え，描画処理を接続しています．
- **5・10・20 kHz スパン**には，Paul Fryer（fregster）の [scope-spans パッチ](https://github.com/fregster/FT991-A/tree/42b8f340a6fe0757158de50cd244fcebd0cac240/patches/scope-spans)（MIT）を使用しています．MAIN の 2 か所の変更を標準版と `--rf-gain` 版の両方に取り込み，TFT のラベル表示は独自に実装しました．

### 参考にした設計と解析

- **SWR グラフと自動掃引**の設計では，[R3NB の Black Cat](https://github.com/3x1le/Yaesu-FT991a-Black-Cat-custom-firmware) の本体内蔵 SWR グラフ，[SQ9PD](https://sq9pd.pl/) による八重洲無線の他機種での実装例，[Paul Fryer（fregster）の FT991-A](https://github.com/fregster/FT991-A) で PC から掃引する `ft991a cat swr-scan` を参考にしました．特に，前方電力が小さいときの SWR の読み方と，送信を止めてから周波数を変える手順には，Paul さんの解析が役立ちました．掃引を制御する [MAIN のコード](source/tools/main_tune.asm)と，グラフを描く [TFT のコード](source/tools/tft_af_tx.s)は独自に実装しました．
- **PO/SWR 2 段メーター**では，[Pavel（CO7WT）のファームウェア](https://github.com/stdevPavelmc/FT-991A_co7wt_blend) で送信時のバーを上下に分け，2 つの値を同時に表示する方法を参考にしました．本パッチでは表示処理を独自に実装し，上段には通常 SWR を，下段に SWR を選んだときは PO を表示します．
- **AF-FFT のゲイン調整**は，SP9TKN の RF スコープのゲイン調整に着想を得て，[AF GAIN](source/tools/tft_af_menu.s) として独自に実装しました．

### 利用した係数と検証ツール

- 冒頭の画面例は，Paul Fryer の [SH-2A インタープリター](https://github.com/fregster/FT991-A/blob/42b8f340a6fe0757158de50cd244fcebd0cac240/tests/sh2a_emu.py)で描画しました．MAIN のチューンと掃引の検証には，[Ghidra](https://github.com/NationalSecurityAgency/ghidra) と [Ghidra-Rare](https://github.com/aleph-void/Ghidra-Rare/releases/tag/v1.1.0) の H8SX 拡張を使用しました．
- `--dnr` で変更する 9 個の係数は，[WG5EEK](https://wg5eek.com/lab/) が配布した *FT991A DSP V0112 DNR NEWGEN BACKPORT* の値です．

出典と変更点，ライセンス表示は [THIRD_PARTY.md](THIRD_PARTY.md)（英語）にまとめています．

## ライセンス

Copyright (C) 2026 JL1LYE

[GPL-3.0](LICENSE)．`recipes/main-rfgain.json` と `recipes/tft-rfgain.json` は SP9TKN の GPL-3.0 のコードから生成したバイト列を含むため，この配布物全体を GPL-3.0 とします．出典と変更点は [THIRD_PARTY.md](THIRD_PARTY.md) に記載しています．

レシピを生成するソースは [source/](source/README.md) にあります．アセンブリのソース（`.s`，`.asm`）は CC0 1.0 です．
