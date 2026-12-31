# Features

The standard patches are always applied. Options are applied only when selected, either with an `apply_patch.py` argument or with a number in the text menu.

## Standard patches

- **AF-FFT**. Shows a 96-bin spectrum of the received audio in the scope frame.
- **Waterfall**. Can be placed below or above the AF-FFT. `AF WF` in the MENU switches OFF → BTM → TOP.
- **AF-FFT gain**. `-` and `+` next to `AF GAIN` in the MENU change the gain in 3 dB steps from −21 to +21 dB. It is 0 dB at power-on.
- **Multi-meter**. Shows PO, SWR, ALC, CMP and ID as segmented bars with a peak marker, and VD and TMP as numbers. PO, SWR, CMP, ID and VD also have values (W, ratio, dB, A, V). They are converted from the radio's own meter readings and are not calibrated. PO, SWR, ALC and CMP are shown only while transmitting. PO uses the same reading and scale as the original PO meter, so the two bars move alike; `5.0+` means 5:1 or higher. TMP is the temperature sensor reading as two hexadecimal digits (`--` when it is 0). How it corresponds to the actual temperature has not been established.
- **Display switching**. Tapping the scope frame switches between the AF-FFT, the multi-meter, the original RF scope, the SWR plot and the CW decoder, in that order.
- **Overlays**. The filter passband and the state of CONTOUR, NOTCH, APF and DNR are drawn over the AF-FFT.
- **PO/SWR dual meter**. While transmitting, the S scale of the original meter becomes an SWR scale, and the upper half of the bar shows SWR. The lower half is the meter selected in the menu. When SWR is selected, the upper half shows PO.
- **SWR plot**. Plots the SWR of the frequencies you transmit on, or of the band segment with an automatic sweep. See below.
- **Tune carrier**. Transmits a carrier of up to 10 W for adjusting an antenna or tuner. See below.
- **CW decoder**. Shows received Morse code as text. See below.
- **RF scope spans of 5, 10 and 20 kHz**. Added to MENU 116 and the CAT command `EX116`. They enlarge the display, but do not separate signals that are closer together. Before going back to the official MAIN firmware, set the span to 50 kHz or wider, or reset the radio afterwards.
- **RF waterfall colors**. Colors are blended between the 29 steps of the original palettes. The seven color settings remain.

### SWR plot

Tap the scope frame until the SWR plot appears. The buttons on the right appear only when `TX TUNE` is ON; see the next section.

Adding points transmits. Transmit only where you are permitted to, and check that the frequency is clear. For the first test, use a dummy load. To add points yourself:

1. Choose a frequency.
2. Transmit a steady carrier (CW, FM or AM) at low power, for about one second. A point is added at that frequency.
3. Stop transmitting, change the frequency and repeat. The frequencies can be in any order.

- Up to 54 points are kept. The lowest SWR and its frequency are shown at the top.
- Transmitting again within 500 Hz of a point replaces it. Readings with very little forward power are ignored.
- The plot is cleared when you leave the screen, or transmit more than 1.7 MHz away from the existing points.
- The values are not calibrated.
- When the internal antenna tuner is on, the plot shows the SWR after the tuner. Turn it off to measure the antenna itself.

### TUNE and SWEEP

**Both buttons transmit.** Use them only on frequencies where you are permitted to, after checking that they are clear. SWEEP transmits across the whole band segment. For the first test, use a dummy load.

They are off at every power-on. Tap `TX TUNE` in the MENU to turn it ON. While it is OFF, the buttons are not shown and nothing is sent.

Then hold `TUNE` or `SWEEP` on the SWR plot for about one second.

- **TUNE** transmits a carrier on the current frequency. It stops after 30 seconds at the latest.
- **SWEEP** transmits a short carrier (0.12 seconds) at 31 frequencies, evenly spread over the band segment that contains the current frequency, and plots the SWR. It takes about 5 to 15 seconds and then returns to the original frequency. The segments are those below, on radios of every region, and SWEEP does not start outside them.

  | Band | SWEEP segments (MHz) |
  |---|---|
  | 1.8 | 1.8–1.875, 1.9075–1.9125 |
  | 3.5 | 3.5–3.58, 3.599–3.612, 3.662–3.687, 3.702–3.716, 3.745–3.77, 3.791–3.805 |
  | 7–24 | 7.0–7.2, 10.1–10.15, 14.0–14.35, 18.068–18.168, 21.0–21.45, 24.89–24.99 |
  | 28, 50 | 28.0–29.3, 50–54 |
  | 144, 430 | 144–145.8, 430–434, 438–439 |

  They follow the [JARL band plan of 2025-07-17](https://www.jarl.org/Japanese/A_Shiryo/A-3_Band_Plan/bandplan20250717.pdf) for Japan, without the satellite and repeater segments, and without anything above 29.3 MHz in the 28 MHz band. Elsewhere, check them against your own limits: some countries allocate less, for example at 50 MHz.
- TUNE does not use these segments. It transmits wherever the original firmware lets the PTT transmit, which includes 7.2–7.3 MHz.
- Both transmit an unmodulated carrier of 10 W or less in any mode.
- To stop, tap the scope frame or press any key or the PTT. Both also stop when the frequency changes, when the original firmware refuses to transmit, or when the normal screen is left.
- A high SWR does not stop them, because finding it is their purpose. The radio's own protection still applies.
- In split or memory mode, TUNE transmits on the transmit frequency, as the PTT does, and not on the receive frequency. With a repeater channel, this is the repeater input.
- Neither starts while transmitting or while the internal tuner is working. SWEEP also does not start in split or memory mode, or on radios modified to transmit outside the amateur bands.

### CW decoder

Works in CW-U and CW-L, and keeps decoding while other scope screens are shown. The estimated speed is shown at the top right. Text you send is not decoded.

- Letters, digits and common punctuation are supported. `*` is an unknown character, `#` is SK, `=` is BT and `+` is AR. Japanese Morse code is not supported.
- Use the narrow CW filter and tune the signal to the centre. In simulations, signals at least 12 dB above the noise in a bandwidth of about 330 Hz were decoded with few errors from 13 to 40 WPM. At 8 WPM, about 15 dB was needed for the same result. Weaker signals give gaps and wrong characters. This has not been compared with real reception.
- After a change of speed, the first few characters may be wrong.
- It needs the DSP file of this release. `CW: NO KEY DATA (OLD DSP)` on the screen means that an older DSP file is still in the radio.

## Options

| Argument | Description |
|---|---|
| `--dnr` | Builds a DSP file with different DNR coefficients. The effect of DNR becomes weaker in general. See [Credits in the README](../README.md#credits) for the source of the coefficients. |
| `--rf-gain` | Makes the sensitivity of the original RF scope adjustable, and adds acceleration to the main dial. See below. |

### `--rf-gain`

Adds MENU 154 `SCOPE SPECTRUM GAIN` (−20 to +20). You can also hold C.S for about one second until it beeps twice, then change the value with MULTI. This changes the sensitivity of the original RF scope (both spectrum views and the waterfall). The value is shown in the corner of the spectrum while you adjust it.

Adds MENU 155 `PROGRESSIVE DIAL` (OFF, SLOW, MEDIUM, FAST). The faster you turn the main dial, the larger the frequency step. Turned slowly, it works as before. The default is OFF.

Both are SP9TKN's implementation, built in at different addresses ([THIRD_PARTY.md](../THIRD_PARTY.md)). The scope gain is separate from the AF-FFT gain (`AF GAIN`).
