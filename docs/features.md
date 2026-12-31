# Features

The standard patches are always applied. Options are applied only when selected, either with an `apply_patch.py` argument or with a number in the text menu.

## Standard patches

- **AF-FFT**. Shows a 96-bin spectrum of the received audio in the scope frame. It is also shown while transmitting.
- **Waterfall**. Can be placed below or above the AF-FFT. `AF WF` in the MENU switches OFF → BTM → TOP.
- **AF-FFT gain**. `-` and `+` next to `AF GAIN` in the MENU change the gain in 3 dB steps from −21 to +21 dB. It is 0 dB at power-on.
- **Multi-meter**. Shows PO, ALC, CMP, SWR, ID, VD and TMP in two columns. TMP is the temperature sensor reading as two hexadecimal digits (`--` when it is 0). How it corresponds to the actual temperature has not been established.
- **Display switching**. Tapping the scope frame switches between the AF-FFT, the multi-meter and the original RF scope, in that order.
- **Overlays**. The filter passband and the state of CONTOUR, NOTCH, APF and DNR are drawn over the AF-FFT.

## Options

| Argument | Description |
|---|---|
| `--dnr` | Builds a DSP file with different DNR coefficients. The effect of DNR becomes weaker in general. See [Credits in the README](../README.md#credits) for the source of the coefficients. |
| `--rf-gain` | Makes the sensitivity of the original RF scope adjustable. See below. |

### `--rf-gain`

Adds MENU 154 `SCOPE SPECTRUM GAIN` (−20 to +20). You can also hold C.S for about one second until it beeps twice, then change the value with MULTI. This changes the sensitivity of the original RF scope (both spectrum views and the waterfall). The value is shown in the corner of the spectrum while you adjust it.

This is SP9TKN's implementation, built in at different addresses ([THIRD_PARTY.md](../THIRD_PARTY.md)). It is separate from the AF-FFT gain (`AF GAIN`).
