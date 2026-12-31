# Technical notes

## Recipes

Each JSON recipe describes how to turn one official firmware file into a patched image.

| Field | Meaning |
|---|---|
| `version` | Recipe format version (1) |
| `label` | Release label printed by the Python patcher |
| `member` | ZIP file name and path inside the archive, separated by a colon |
| `input_size`, `input_sha256` | Size in bytes and SHA-256 of the extracted firmware file |
| `hunks` | Ordered edits. Each edit starts at byte offset `at` in the original file, removes `delete` bytes and inserts the Base64-decoded contents of `insert`. |
| `output_name`, `output_size`, `output_sha256` | File name, size in bytes and SHA-256 of the patched image |

Both patchers check the input size and SHA-256, apply the edits in order and verify the output SHA-256. The Python patcher validates all three images before writing any output files. The browser handles each component separately and offers downloads for the images that pass validation.

The inserted data consists of code from this project and SP9TKN, plus a few modified words. The only original firmware bytes included are zeros in unused space.

## Input detection

The Python menu scans the current folder for `.zip`, `.SFL`, `.bin` and `.dat` files up to 64 MiB. For each component it takes the first matching file in sorted order. Menu entries 1, 2 and 3 correspond to MAIN, TFT and DSP respectively.

The browser checks only the files you select. Select all three together for a full update. Select a subset only when rewriting individual components of the same release already installed on the radio.

## Writing from the browser

`web/writer.js` performs the MAIN, DSP and TFT update procedures over Web Serial. The serial settings and frame formats are based on static analysis of Yaesu's updaters (YFSW024.exe, FW-DSP.exe and TFW.exe).

| Item | Serial settings |
|---|---|
| TFT | 115200 bps, 8N2, DTR/RTS not used |
| MAIN | Probes at 9600, 4800 and 2400 bps, then switches to 38400 bps (8N1, DTR/RTS asserted) |
| DSP | 38400 bps, 8N2, DTR/RTS asserted |

For the DSP, the final log event records `state: "transfer_sent"` and `deviceCommitVerified: false`. The radio sends no confirmation that the DSP has finished writing. [Check the DSP version on the radio](../README.md#check-the-installed-versions) after the update.

## Verification

- **Output files.** All six patched images matched the SHA-256 values in their recipes.
- **Radio tests.** Chrome was used to write MAIN, DSP and TFT for the previous release (r18 under the old numbering). The firmware worked on the radio. Release v1.0.0 was also written to a radio and tested before publication. No CW signal was available to test the decoder.
- **Emulation.** The display code ran in an SH-2A emulator and the MAIN code in an H8SX emulator, both with simulated data. Tests of the tuning carrier and sweep included the original transmit sequence. An instruction simulator exercised the DSP code.
- **Serial transfers.** Tests checked the bytes sent for all three components against a simulated radio based on the updater analysis. The tests did not compare those transfers directly with output from Yaesu’s updaters.
