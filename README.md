# FT-991A firmware patcher

[日本語](README.ja.md)

Add an audio spectrum display (AF-FFT), a CW decoder and other features to the Yaesu FT-991A. The [web patcher](https://ghp.jl1lye.com/?lang=en) can write the patched firmware directly to your radio. The Python patcher creates files for use with Yaesu’s updaters.

| AF-FFT | Waterfall below (`AF WF: BTM`) |
|---|---|
| ![AF-FFT](docs/images/af-fft.png) | ![Waterfall below (`AF WF: BTM`)](docs/images/waterfall-below.png) |
| **Waterfall above (`AF WF: TOP`)** | **Multi-meter** |
| ![Waterfall above (`AF WF: TOP`)](docs/images/waterfall-above.png) | ![Multi-meter](docs/images/multi-meter.png) |
| **SWR plot** | **RF scope at 5 kHz span** |
| ![SWR plot](docs/images/swr-plot.png) | ![RF scope at 5 kHz span](docs/images/rf-scope-5khz.png) |
| **CW decoder** | |
| ![CW decoder](docs/images/cw-decoder.png) | |

The screenshots show the patched TFT firmware running in an emulator with simulated signals and meter readings.

## Before you start

**The required reset after the update erases stored memories and restores all settings to their factory defaults. Record anything you want to keep before writing to the radio.**

Download all three files from [Yaesu’s FT-991A page](https://connect.yaesu.com/indivisual/items/ft-991a/) (in Japanese). Both patchers accept the ZIP archives or the firmware files extracted from them. They reject modified files and other versions.

| Component | Official ZIP file |
|---|---|
| MAIN V02.07 | `FT-991A_MAIN_V0207.zip` |
| DSP V01.12 | `FT-991A_FW-DSP_V0112.zip` |
| TFT V02-00 | `TFW_V0200.zip` |

## Write from your browser

Open the [web patcher](https://ghp.jl1lye.com/?lang=en). It processes the files in your browser without uploading them. Writing to the radio requires Web Serial in desktop Chrome or Edge.

1. Select all three files together. Check that a file name appears next to MAIN, DSP and TFT.
2. Choose any [optional patches](#optional-patches) and click **Apply patches**. To save a patched file, click its name.
3. Follow **Before writing** for the component you’re updating. With the radio in update mode, type `FT-991A`, click **Connect and write** and select **Enhanced COM Port**.
4. Follow the status message and the **After writing** instructions. Repeat steps 3 and 4 for the remaining components. The DSP does not report when it finishes writing, so [check the installed versions](#check-the-installed-versions) after the update.

To run the web patcher locally, run `python -m http.server --bind 127.0.0.1` from the repository root and open `http://127.0.0.1:8000/web/`. Opening the HTML file directly won’t work. The page defaults to your browser’s language. Use the menu at the top right to switch languages before selecting files, since switching reloads the page.

See the [technical notes](docs/technical.md) for the serial protocol and test coverage.

## Use Python and Yaesu’s updaters

The patcher requires Python 3.9 or later and uses only the standard library. Put the official files in the repository root and run this command there.

```powershell
python apply_patch.py
```

The menu scans the current folder for the official files. Check the inputs and output folder, then choose any optional patches.

| Key | Action |
|---|---|
| `1` | Select the MAIN file |
| `2` | Select the TFT file |
| `3` | Select the DSP file |
| `4` | Toggle the alternative DNR coefficients for the DSP |
| `5` | Toggle RF scope gain control and main dial acceleration together |
| `6` | Choose a new or empty output folder |
| `7` | Scan the current folder again |
| `8` | Switch between English and Japanese |
| `r` | Create all three files |
| `q` | Quit |

The menu defaults to your system language. To override it at startup, use `--lang en` or `--lang ja`.

### Command line

To create the files without opening the menu, specify all three inputs and the output folder.

```powershell
python apply_patch.py --main FT-991A_MAIN_V0207.zip --tft TFW_V0200.zip --dsp FT-991A_FW-DSP_V0112.zip --out out
```

Append `--dnr` for the alternative DNR coefficients, `--rf-gain` for RF scope gain control and main dial acceleration, or both.

### Write the files with Yaesu’s updaters

**The required reset erases stored memories and restores factory settings. Record anything you want to keep before writing.**

Write all three files using the corresponding updaters.

| Component | Default file | With `--rf-gain` | Updater |
|---|---|---|---|
| DSP | `AH067_V1100.dat` | `AH067_V1100.dat` | FW-DSP.exe |
| MAIN | `AH067_V1100.SFL` | `AH067_VG100.SFL` | YFSW024.exe |
| TFT | `TFT_AF_V1100.bin` | `TFT_AF_VG100.bin` | TFW.exe |

## Check the installed versions

Hold down [A=B] and [A/B] together, then press and hold [ON/OFF] while keeping both keys down. For v1.0.0, check the three lines on the version screen against this table.

| Options | Main | DSP | TFT |
|---|---|---|---|
| Standard | `V11-00` | `V11-00` | `V11-00` |
| RF scope gain control and main dial acceleration | `VG1-00` | `V11-00` | `V11-00` |

If a line differs, rewrite that component. The display does not indicate which DNR coefficients are installed. The usual format for release X.Y.Z is `V1X-YZ`. The leading 1 distinguishes patched releases from official firmware.

## Features

### Standard patches

- AF-FFT with adjustable display gain, a waterfall and overlays for the filter passband and other settings
- Multi-meter and a dual PO/SWR meter
- SWR plot, automatic sweep (`SWEEP`) and tuning carrier (`TUNE`)
- CW decoder
- 5, 10 and 20 kHz RF scope spans and smoother RF waterfall colors

**Both `TUNE` and `SWEEP` transmit. Use a dummy load for your first test.** A sweep transmits at 31 frequencies across the segment containing the current frequency. Check the [frequency ranges and operating conditions](docs/features.md#tune-and-sweep) first. Each time you power on the radio, `TX TUNE` starts at OFF. Set it to ON in the menu to show both buttons on the SWR plot.

The multi-meter derives power, SWR and current from the radio’s meter readings. These values have not been calibrated against external instruments. TMP shows the raw temperature sensor reading in hexadecimal (`--` for zero). Its relationship to temperature in °C is unknown.

Release v1.0.0 was tested on a radio before publication. No CW signal was available during testing, so the CW decoder was tested only with simulated data on a PC.

### Optional patches

- `--dnr` (DSP) changes the coefficients to make noise reduction less aggressive overall.
- `--rf-gain` (MAIN and TFT) adds RF scope gain control and main dial acceleration.

See the [feature guide](docs/features.md) for operating instructions.

### Restore the official firmware

Before restoring the official MAIN firmware, set the RF scope span to 50 kHz or wider. Alternatively, reset the radio after restoring MAIN. The official firmware lacks the 5, 10 and 20 kHz settings.

## Contents

The [recipes](docs/technical.md#recipes) in `recipes/*.json` describe the changes to the official firmware. The distribution includes neither the official firmware nor Yaesu’s updaters.

## Disclaimer

YAESU is a trademark of Yaesu Musen Co., Ltd., and FT-991A is the name of one of its products. This repository is not affiliated with or endorsed by Yaesu Musen.

The author accepts no liability for radio failure, communication problems or any other damage caused by firmware patched with this tool.

## Tests

```powershell
python -m unittest discover -s tests
```

With all three official ZIP files in the repository root or its parent folder, the tests apply all six recipes and compare each output’s SHA-256 with the value recorded in its recipe.

## Credits

Thank you to the radio amateurs who shared their code, measurements and firmware experiments.

### Code and patches we incorporated

- **RF scope gain and main dial acceleration.** We bundled [SP9TKN’s build scripts](source/third_party/sp9tkn-spectrum-gain/SOURCE.md) from [ft991a-spectrum-gain](https://github.com/SP9TKN/ft991a-spectrum-gain) (GPL-3.0). The `--rf-gain` recipes include the MAIN and TFT code they generate, including the font for the gain readout. We relocated the code and connected it to our display routines.
- **5, 10 and 20 kHz spans.** Both MAIN recipes use the two edits published by Paul Fryer (fregster) in [scope-spans](https://github.com/fregster/FT991-A/tree/42b8f340a6fe0757158de50cd244fcebd0cac240/patches/scope-spans) (MIT). We wrote the TFT label display separately.

### Design and research we drew on

- **SWR plot and automatic sweep.** We studied the on-radio SWR graph in [R3NB’s Black Cat](https://github.com/3x1le/Yaesu-FT991a-Black-Cat-custom-firmware), [SQ9PD’s work on other Yaesu radios](https://sq9pd.pl/) and the PC-controlled `ft991a cat swr-scan` in [Paul Fryer’s FT991-A](https://github.com/fregster/FT991-A). Paul’s notes on low forward power and retuning between transmissions helped us design the measurement sequence. In our implementation, [MAIN](source/tools/main_tune.asm) controls the 31-point sweep and [TFT](source/tools/tft_af_tx.s) draws the graph.
- **PO/SWR dual meter.** [Pavel (CO7WT)](https://github.com/stdevPavelmc/FT-991A_co7wt_blend) showed how to display two readings by splitting the transmit meter bar. We implemented the display independently. Our upper bar shows SWR, or PO when the lower bar already shows SWR.
- **AF-FFT gain.** SP9TKN’s RF spectrum gain control inspired the independently implemented [AF GAIN control](source/tools/tft_af_menu.s).

### Coefficient data and development tools

- We used Paul Fryer’s [SH-2A interpreter](https://github.com/fregster/FT991-A/blob/42b8f340a6fe0757158de50cd244fcebd0cac240/tests/sh2a_emu.py) to render the screenshots above. We tested the MAIN tuning and sweep routines in [Ghidra](https://github.com/NationalSecurityAgency/ghidra) with H8SX support from [Ghidra-Rare](https://github.com/aleph-void/Ghidra-Rare/releases/tag/v1.1.0).
- [WG5EEK](https://wg5eek.com/lab/) distributed *FT991A DSP V0112 DNR NEWGEN BACKPORT*. The nine coefficient values used by `--dnr` come from that package.

See [Third-party code and data](THIRD_PARTY.md) for the exact sources, modifications and license notices.

## License

Copyright (C) 2026 JL1LYE

[GPL-3.0](LICENSE). `recipes/main-rfgain.json` and `recipes/tft-rfgain.json` contain bytes generated from SP9TKN's GPL-3.0 code, so this distribution as a whole is licensed under GPL-3.0. Sources and changes are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

The source that generates the recipes is in [source/](source/README.md). The assembly sources (`.s`, `.asm`) are CC0 1.0.
