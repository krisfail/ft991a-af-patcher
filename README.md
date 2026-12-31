# FT-991A firmware patcher

[日本語](README.ja.md)

This tool adds features to the Yaesu FT-991A by applying patches to the official firmware files. The patched files can be written with Yaesu's own updaters.

| AF-FFT | Waterfall below (`AF WF: BTM`) |
|---|---|
| ![AF-FFT](docs/images/af-fft.png) | ![Waterfall below (`AF WF: BTM`)](docs/images/waterfall-below.png) |
| **Waterfall above (`AF WF: TOP`)** | **Multi-meter** |
| ![Waterfall above (`AF WF: TOP`)](docs/images/waterfall-above.png) | ![Multi-meter](docs/images/multi-meter.png) |
| **SWR plot** | **RF scope at 5 kHz span** |
| ![SWR plot](docs/images/swr-plot.png) | ![RF scope at 5 kHz span](docs/images/rf-scope-5khz.png) |
| **CW decoder** | |
| ![CW decoder](docs/images/cw-decoder.png) | |

These images were rendered by running the patched TFT firmware in an emulator. The signal and meter values are synthetic.

## Usage

You need Python 3.9 or later (standard library only) and these official firmware files:

- `FT-991A_MAIN_V0207.zip` (MAIN V02.07)
- `TFW_V0200.zip` (TFT 02.00)
- `FT-991A_FW-DSP_V0112.zip` (DSP V01.12)

Download them yourself from [Yaesu's download page](https://connect.yaesu.com/indivisual/items/ft-991a/) (in Japanese). Other versions and modified files are rejected.

Without options, the tool finds the official files in the current folder and shows a text menu. Keys 1 to 3 select the input files, 4 the DNR coefficients, 5 the RF scope gain and dial acceleration, and 6 the output folder. Press `r` to build the files, 7 to scan the folder again, or 8 to switch between English and Japanese. The language follows the system locale unless you add `--lang en` or `--lang ja`.

```powershell
python apply_patch.py                      # text menu
python apply_patch.py --main FT-991A_MAIN_V0207.zip --tft TFW_V0200.zip --dsp FT-991A_FW-DSP_V0112.zip --out out
python apply_patch.py ... --dnr --out out2     # DSP with the DNR coefficients
python apply_patch.py ... --rf-gain --out out3   # RF scope gain and dial acceleration (changes the MAIN and TFT file names)
```

The output files are accepted by Yaesu's updaters. Write all three as a set with the updaters below. The reset required after writing returns all memories and settings of the radio to the factory defaults, so note down what you need before you start.

| File | Updater |
|---|---|
| `AH067_V1100.dat` | FW-DSP.exe |
| `AH067_V1100.SFL` (`AH067_VG100.SFL` with `--rf-gain`) | YFSW024.exe |
| `TFT_AF_V1100.bin` (`TFT_AF_VG100.bin` with `--rf-gain`) | TFW.exe |

To check what is in the radio, hold [A=B] and [A/B] together and press and hold the [ON/OFF] power switch. For v1.0.0, the Main, DSP and TFT lines all show `V11-00` (Main shows `VG1-00` with `--rf-gain`). If a line differs, write that file again. `--dnr` does not change the display. For version X.Y.Z, the lines show `V1X-YZ`; the leading 1 distinguishes them from the official firmware.

## Browser version (patching and writing)

The browser version applies the patches and writes them to the radio. Open https://ghp.jl1lye.com/. To run it locally, run `python -m http.server` in this folder and open `http://localhost:8000/web/`. Opening the HTML file directly does not work. The official files are never sent outside the browser. Writing requires a desktop version of Chrome or Edge, which support Web Serial. The page is in English or Japanese, following the browser language; the menu at the top right switches it.

The reset after writing returns all memories and settings to the factory defaults, so note down what you need first.

1. Select the official ZIP files.
2. Choose the options and press **Apply patches**.
3. For each item you want to write, put the radio in update mode as shown on the page, type `FT-991A` and press **Connect and write**.

See [docs/technical.md](docs/technical.md) for the protocol and what has been verified.

## Features

The standard patches are always applied. Options are applied only when selected. See [docs/features.md](docs/features.md) for details.

- Standard: AF-FFT, waterfall, AF-FFT gain, multi-meter, PO/SWR dual meter, SWR plot with automatic sweep, tune carrier (both off until `TX TUNE` is turned ON in the MENU), CW decoder, 5/10/20 kHz RF scope spans, smoother RF waterfall colors and overlays.
- Options: DNR coefficients that make DNR weaker in general (`--dnr`), and RF scope gain with main dial acceleration (`--rf-gain`).

The tune carrier (`TUNE`) and the automatic sweep (`SWEEP`) transmit. `SWEEP` transmits across the whole band segment that contains the current frequency. Try both with a dummy load first.

The multi-meter power, SWR and current values are converted from the radio's own meter readings and have not been calibrated against instruments. TMP is the temperature sensor reading in hexadecimal, not a temperature in degrees.

This release was tested on a radio before publication, but the CW decoder could not be checked there because there was no signal to decode. It has only been checked on a PC with simulated data.

Before going back to the official MAIN firmware, set the RF scope span to 50 kHz or wider, or reset the radio afterwards. The official firmware does not offer the 5, 10 and 20 kHz settings.

## Contents

- `recipes/*.json`: the differences from the official files. See [docs/technical.md](docs/technical.md) for the format.
- The firmware itself and the updaters are not included.

## Disclaimer

YAESU is a trademark of Yaesu Musen Co., Ltd., and FT-991A is the name of one of its products. This repository is not affiliated with or endorsed by Yaesu Musen.

The author accepts no liability for radio failure, communication problems or any other damage caused by firmware patched with this tool.

## Tests

```powershell
python -m unittest discover -s tests
```

If the official ZIP files are in this folder, the tests also check that every recipe reproduces its recorded SHA-256.

## Credits

The idea and implementation of `--rf-gain` come from [SP9TKN/ft991a-spectrum-gain](https://github.com/SP9TKN/ft991a-spectrum-gain) (GPL-3.0).

The DNR coefficients of `--dnr` are the values from the FT991A DSP V0112 DNR NEWGEN BACKPORT published by [WG5EEK](https://wg5eek.com/lab/).

The 5/10/20 kHz span change is based on [fregster/FT991-A](https://github.com/fregster/FT991-A) (MIT).

## License

Copyright (C) 2026 JL1LYE

[GPL-3.0](LICENSE). `recipes/main-rfgain.json` and `recipes/tft-rfgain.json` contain bytes generated from SP9TKN's GPL-3.0 code, so this distribution as a whole is licensed under GPL-3.0. Sources and changes are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

The source that generates the recipes is in [source/](source/README.md). The assembly sources (`.s`, `.asm`) are CC0 1.0.
