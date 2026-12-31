# Technical notes

## Recipes

`recipes/*.json` hold the differences from the official files.

| Field | Contents |
|---|---|
| `version` | Format version (1) |
| `member` | File name inside the input ZIP |
| `input_size`, `input_sha256` | Size and SHA-256 of the official input file |
| `hunks` | List of `at` (position), `delete` (length to delete) and `insert` (bytes to insert, Base64) |
| `output_name`, `output_sha256` | Name and SHA-256 of the output file |

`apply_patch.py` checks the size and SHA-256 of the input, applies the hunks in order and then checks the SHA-256 of the output. If either check fails, it stops without writing any files.

The inserted bytes are code written by this project and by SP9TKN, plus a few changed words. They contain no official firmware bytes, apart from zero-filled unused space.

## Input detection

The text menu looks at the `.zip`, `.SFL`, `.bin` and `.dat` files in the current folder and assigns those whose size and SHA-256 match the official files to entries 1 to 3.

## Writing from the browser

`web/writer.js` performs the MAIN, DSP and TFT update procedures over Web Serial. The serial settings and frame formats are based on static analysis of Yaesu's updaters (YFSW024.exe, FW-DSP.exe and TFW.exe).

| Item | Serial settings |
|---|---|
| TFT | 115200 bps, 8N2, DTR/RTS not used |
| MAIN | Probes at 9600, 4800 and 2400 bps, then switches to 38400 bps (8N1, DTR/RTS asserted) |
| DSP | 38400 bps, 8N2, DTR/RTS asserted |

The DSP does not report when writing has finished, so the browser version cannot confirm completion. Check the DSP line of the radio's version screen after writing.

The following has been verified:

- The patched files match the output SHA-256 of all six recipes.
- The previous release (r18, under the old numbering) was written to a radio from Chrome (MAIN, DSP and TFT), and the written firmware works. Test builds of this release (v1.0.0) were also tried on a radio, and the points found there were corrected. The last test build, whose files are the ones in this release, was written to a radio, where the sweep meter no longer dropped out. The CW decoder could not be judged without a signal. The display code was run in an SH-2A emulator and the MAIN code in an H8SX emulator, both with simulated data. The tune carrier and the sweep were run there together with the original transmit sequence code. The DSP code was checked with a simulator of the instructions it uses.
- The bytes sent by the three procedures were checked against a simulated radio based on the analysis. They have not been compared with Yaesu's updaters.
