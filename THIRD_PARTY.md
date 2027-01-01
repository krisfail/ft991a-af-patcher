# Third-party code and data

## SP9TKN/ft991a-spectrum-gain

- Source: https://github.com/SP9TKN/ft991a-spectrum-gain (commit `610564ccbb667a43f1fb6fe9756034d06310be5c`)
- License: GPL-3.0, Copyright (C) 2026 SP9TKN

SP9TKN’s scripts generate code for two recipes.

- `recipes/main-rfgain.json` adds MENU 154, the C.S long-press action and MENU 155.
- `recipes/tft-rfgain.json` applies the gain to the RF scope and displays its value.

We relocated the generated code and adapted it as follows.

- We relocated SP9TKN’s MAIN code to `0x3E1F0`, the next 16-byte boundary after our code. The default address (`0x3D810`) would cause the two code blocks to overlap.
- The TFT gain and readout routines were relocated to `0x0C268200` and `0x0C268300`. The readout includes the digit font from `build_test09.py` and uses an eight-byte buffer at `0x0C268500`. The gain readout runs after our RF scope column hook. This hook pauses the RF scope while the AF-FFT is visible.
- The version display was changed from `V11-00` to `VG1-00`.

See the [notes on the bundled scripts](source/third_party/sp9tkn-spectrum-gain/SOURCE.md), the [integration code](source/tools/sp9_rf_gain.py) and the [build instructions](source/README.md).

Neither the upstream repository nor this distribution contains official firmware.

## WG5EEK DNR coefficients

The nine replacement values listed in `DNR_PATCH_WORDS` ([dsp_af_dat.py](source/tools/dsp_af_dat.py)) match the CUSTOM image in [WG5EEK’s distribution](https://wg5eek.com/lab/), `YaesuFT991ACUSTOM.zip`. They are used only in `recipes/dsp-dnr.json`.

- Archive member: `FT991A_DSP_V0112_DNR_NEWGEN_BACKPORT/CUSTOM/AH067_V0112.dat`
- SHA-256 of that DAT file: `4d600ac2170b7104d1b1ff29d57c11fcd09fc8923377ef9405c3df28b1a58136`

We have not established who first chose these values. The original DAT file and updater are not included.

## fregster/FT991-A

- Source: https://github.com/fregster/FT991-A (commit `42b8f340`), `patches/scope-spans`
- Used in: `recipes/main.json` and `recipes/main-rfgain.json`. [SPAN_PATCHES](source/tools/main_af_metrics.py) reproduces both replacements from the [upstream patch](https://github.com/fregster/FT991-A/blob/42b8f340a6fe0757158de50cd244fcebd0cac240/patches/scope-spans/scope-spans.toml) at `0x17F80` and `0x1DD2C` to enable RF scope spans of 5, 10 and 20 kHz. The span labels on the TFT are this project's own code.
- Development tool: the SH-2A interpreter in `tests/sh2a_emu.py` at the same revision rendered the README screenshots. The interpreter is not bundled.
- License: MIT

```text
MIT License

Copyright (c) 2026 Paul Fryer

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
