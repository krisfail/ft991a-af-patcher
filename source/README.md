# recipe のソース

`recipes/*.json` に含まれる追加コードとデータを生成するソースです．純正ファームウェアは含みません．

## ライセンス

| ファイル | ライセンス |
|---|---|
| `tools/*.s`，`tools/main_af_metrics.asm` | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/legalcode)（各ファイル先頭の `SPDX-License-Identifier: CC0-1.0`） |
| `third_party/sp9tkn-spectrum-gain/` | GPL-3.0，Copyright (C) 2026 SP9TKN．出典と変更点は同フォルダの `SOURCE.md` を参照してください． |
| その他（`tools/*.py`） | GPL-3.0（リポジトリの `LICENSE`） |

CC0 のファイルは単体では自由に利用できます．SP9TKN のコードと組み合わせた `recipes/main-rfgain.json` と `recipes/tft-rfgain.json` は GPL-3.0 です．

## 構成

| ソース | 生成物 | recipe |
|---|---|---|
| `tools/dsp_af_code.s`，`tools/dsp_af_build.py` | `AH067_V0115.dat`（`--dnr-patch` で DNR 係数入り） | `dsp.json`，`dsp-dnr.json` |
| `tools/main_af_metrics.asm`，`tools/main_af_metrics.py`（アセンブル済みのコードは `tools/main_af_code.py`） | `AH067_V02A7.SFL` | `main.json` |
| `tools/tft_af_link.s`，`tools/tft_af_scope.s` と，その `.include` 先，`tools/tft_af_patch.py` | `TFT_AF_R18.bin` | `tft.json` |
| `tools/sp9_rf_gain.py`，`third_party/sp9tkn-spectrum-gain/` | `AH067_V02G7.SFL`，`TFT_AF_R18G.bin` | `main-rfgain.json`，`tft-rfgain.json` |

`tools/export_patch.py` が，生成したイメージと純正ファイルの差分を recipe に書き出します．

## ビルド

Windows の Python 3.12 と，GNU binutils 2.45 を MinGW-w64 でビルドしたものを使っています．ビルド用のスクリプトは，このフォルダの `work/toolchain/` の下にある次のディレクトリから `.exe` を呼び出します．

| ディレクトリ | `configure` の `--target` | 追加の指定 |
|---|---|---|
| `build-sh` | `sh-elf` | `--disable-ld` |
| `build-af-c6x-link` | `tic6x-elf` | — |
| `build-af-h8` | `h8300-elf` | — |
| `build-mingw` | `h8300-elf` | `--disable-gas --disable-ld` |

共通の指定は `--host=x86_64-w64-mingw32 --build=x86_64-w64-mingw32 CC=gcc --disable-nls --disable-werror --disable-gdb --disable-gprof --disable-gprofng --disable-sim --disable-gold` です．

純正の `FT-991A_MAIN_V0207.zip`，`TFW_V0200.zip`，`FT-991A_FW-DSP_V0112.zip` をこのフォルダに置き，`TFW_V0200.zip` から `TFW_V0200/TFT_AH067M_V02-00.bin` を `work/TFT.bin` として取り出してから，このフォルダで次を実行します．

```powershell
python -m tools.dsp_af_build --build work/out/AH067_V0115.dat
python -m tools.dsp_af_build --dnr-patch --build work/out/AH067_V0115_dnr.dat
python -m tools.main_af_metrics FT-991A_MAIN_V0207.zip --build work/out/AH067_V02A7.SFL
python -m tools.tft_af_patch work/TFT.bin --build work/out/TFT_AF_R18.bin
python -m tools.sp9_rf_gain --main-zip FT-991A_MAIN_V0207.zip --tft work/out/TFT_AF_R18.bin --out work/rf
python -m tools.export_patch --dsp work/out/AH067_V0115.dat --dsp-dnr work/out/AH067_V0115_dnr.dat --main work/out/AH067_V02A7.SFL --tft work/out/TFT_AF_R18.bin --main-rf work/rf/AH067_V02G7.SFL --tft-rf work/rf/TFT_AF_R18G.bin --label r18 --out work/recipes
```

6 つの生成物の SHA-256 は，対応する recipe の `output_sha256` と一致します．`python -m tools.main_af_metrics --assemble` は，`tools/main_af_metrics.asm` から `tools/main_af_code.py` を作り直します．
