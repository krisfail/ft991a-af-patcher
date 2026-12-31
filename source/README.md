# Recipe source

This is the source that generates the added code and data in `recipes/*.json`. It contains no official firmware.

## License

| Files | License |
|---|---|
| `tools/*.s`, `tools/*.asm` | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/legalcode) (`SPDX-License-Identifier: CC0-1.0` at the top of each file) |
| `third_party/sp9tkn-spectrum-gain/` | GPL-3.0, Copyright (C) 2026 SP9TKN. See `SOURCE.md` in that folder for the source and changes. |
| Everything else (`tools/*.py`) | GPL-3.0 (`LICENSE` in the repository) |

The CC0 files can be used freely on their own. `recipes/main-rfgain.json` and `recipes/tft-rfgain.json`, which combine them with SP9TKN's code, are GPL-3.0.

## Layout

| Source | Output | Recipe |
|---|---|---|
| `tools/dsp_af_code.s`, `tools/dsp_af_build.py` | `AH067_V1100.dat` (with the DNR coefficients if `--dnr-patch` is given) | `dsp.json`, `dsp-dnr.json` |
| `tools/main_af_metrics.asm`, `tools/main_tune.asm`, `tools/main_af_metrics.py` (the assembled code is in `tools/main_af_code.py`) | `AH067_V1100.SFL` | `main.json` |
| `tools/tft_af_link.s`, `tools/tft_af_scope.s`, `tools/tft_cw.s` and the files they `.include`, `tools/tft_af_patch.py` | `TFT_AF_V1100.bin` | `tft.json` |
| `tools/sp9_rf_gain.py`, `third_party/sp9tkn-spectrum-gain/` | `AH067_VG100.SFL`, `TFT_AF_VG100.bin` | `main-rfgain.json`, `tft-rfgain.json` |

`tools/af_version.py` holds the version, which sets the version display and the file names of all outputs. `tools/export_patch.py` writes the differences between the built images and the official files as recipes.

## Build

The build uses Python 3.12 on Windows and GNU binutils 2.45 built with MinGW-w64. The build scripts call the `.exe` files in these directories under `work/toolchain/` in this folder:

| Directory | `configure --target` | Additional options |
|---|---|---|
| `build-sh` | `sh-elf` | `--disable-ld` |
| `build-af-c6x-link` | `tic6x-elf` | — |
| `build-af-h8` | `h8300-elf` | — |
| `build-mingw` | `h8300-elf` | `--disable-gas --disable-ld` |

The common options are `--host=x86_64-w64-mingw32 --build=x86_64-w64-mingw32 CC=gcc --disable-nls --disable-werror --disable-gdb --disable-gprof --disable-gprofng --disable-sim --disable-gold`.

Put the official `FT-991A_MAIN_V0207.zip`, `TFW_V0200.zip` and `FT-991A_FW-DSP_V0112.zip` in this folder. Extract `TFW_V0200/TFT_AH067M_V02-00.bin` from `TFW_V0200.zip` as `work/TFT.bin`. Then run these commands in this folder:

```powershell
python -m tools.dsp_af_build --build work/out/AH067_V1100.dat
python -m tools.dsp_af_build --dnr-patch --build work/dnr/AH067_V1100.dat
python -m tools.main_af_metrics FT-991A_MAIN_V0207.zip --build work/out/AH067_V1100.SFL
python -m tools.tft_af_patch work/TFT.bin --build work/out/TFT_AF_V1100.bin
python -m tools.sp9_rf_gain --main-zip FT-991A_MAIN_V0207.zip --tft work/out/TFT_AF_V1100.bin --out work/rf
python -m tools.export_patch --dsp work/out/AH067_V1100.dat --dsp-dnr work/dnr/AH067_V1100.dat --main work/out/AH067_V1100.SFL --tft work/out/TFT_AF_V1100.bin --main-rf work/rf/AH067_VG100.SFL --tft-rf work/rf/TFT_AF_VG100.bin --label v1.0.0 --out work/recipes
```

The SHA-256 of each of the six outputs matches `output_sha256` in its recipe. `python -m tools.main_af_metrics --assemble` regenerates `tools/main_af_code.py` from the two `.asm` files. `tools/cw_model.py` is a Python reference model of the CW decoder; the build does not need it.
