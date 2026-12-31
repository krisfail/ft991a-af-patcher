# SP9TKN/ft991a-spectrum-gain

- Source: https://github.com/SP9TKN/ft991a-spectrum-gain
- Commit: `610564ccbb667a43f1fb6fe9756034d06310be5c`
- License: GPL-3.0 (`LICENSE`), copyright notice © 2026 SP9TKN
- Files included: `tools/build_test.py`, `build_test08.py`, `build_test09.py`, `build_test10.py`, `build_test12.py`
- Changes: in `tools/build_test.py`, the handler base address (originally the literal `0x3D810`) is now the module variable `HANDLER_BASE`, with the same default value. The SFL encoding key constant `KEY` was removed and set to `None` (`enc`/`dec` are not used in this repository; to use them, set the value recovered from the SFL). The other files are unchanged.
- Use: `tools/sp9_rf_gain.py` loads these files and overlays their code on this project's MAIN and TFT images.
