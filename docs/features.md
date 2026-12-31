# Features

Both patchers apply the standard patches automatically. Choose [optional patches](#options) in the browser, in the Python text menu or on the command line.

## Standard patches

Tap the scope frame to cycle through AF-FFT, the multi-meter, the original RF scope, the SWR plot and the CW decoder, in that order.

### Audio spectrum and waterfall

AF-FFT displays the received audio spectrum in 96 bins. Overlays show the filter passband and the status of CONTOUR, NOTCH, APF and DNR.

- In the menu, tap `AF WF` to cycle through OFF, BTM (waterfall below the spectrum) and TOP (above).
- Use `-` and `+` beside `AF GAIN` to adjust the display gain from −21 to +21 dB in 3 dB steps. It resets to 0 dB at power-on.

### Multi-meter

PO, SWR, ALC, CMP and ID appear as segmented bars with peak markers. PO, SWR, ALC and CMP appear only during transmission. The PO bar uses the same reading and scale as the original power meter.

The numeric readings for PO (W), SWR (ratio), CMP (dB), ID (A) and VD (V) come from the radio’s internal meters and are uncalibrated. An SWR reading of `5.0+` means 5:1 or higher. TMP shows the temperature sensor reading as two hexadecimal digits, or `--` for zero. The correspondence between this reading and the actual temperature is unknown.

### PO/SWR dual meter

During transmission, the original meter’s S scale changes to an SWR scale. The lower half of the bar shows the meter selected in the menu. The upper half shows SWR unless you selected SWR for the lower half, in which case the upper half shows PO.

### RF scope

MENU 116 and the CAT command `EX116` offer three additional spans of 5, 10 and 20 kHz. These magnify the display without improving frequency resolution. Before restoring the official MAIN firmware, set the span to 50 kHz or wider, or reset the radio after restoring MAIN.

The RF waterfall interpolates colors between the 29 steps of each original palette. All seven color settings remain available.

### SWR plot

Tap the scope frame until the SWR plot appears. You can add points manually or use [SWEEP](#tune-and-sweep).

**Taking a reading requires transmission.** Use a dummy load for the first test. Check that you’re allowed to transmit on the frequency and that it’s clear. With the internal antenna tuner on, the plot shows SWR after tuning. Turn the tuner off to measure the antenna itself.

1. Choose a frequency.
2. Transmit a steady, low-power carrier in CW, FM or AM for about one second. The radio adds a point at that frequency.
3. Stop transmitting, change frequency and repeat. You can take readings in any order.

The plot holds up to 54 points and shows the lowest SWR and its frequency at the top. Readings are uncalibrated. A new reading within 500 Hz of an existing point replaces it. The radio ignores readings with very little forward power.

Leaving the screen or transmitting more than 1.7 MHz away from the existing points clears the plot.

### TUNE and SWEEP

**Both buttons transmit an unmodulated carrier at up to 10 W in any mode.** Use a dummy load for the first test. Before transmitting, check that every frequency you’ll use is clear and within your operating privileges. For `SWEEP`, check the entire segment in the table below. High SWR alone does not stop either operation. The radio’s own protection still applies.

`TX TUNE` defaults to OFF at every power-on. Set it to ON in the menu to show the buttons on the right of the SWR plot. Press and hold either button for about one second to start. To stop, tap the scope frame, press any key or press the PTT.

- **TUNE** transmits a carrier for up to 30 seconds to help you adjust an antenna or tuner. It uses the same transmit frequency as the PTT. In split or memory mode this can differ from the receive frequency. On a repeater channel it’s the repeater input. The sweep limits below apply only to `SWEEP`. For example, `TUNE` can transmit at 7.2–7.3 MHz where the original firmware permits PTT transmission.
- **SWEEP** plots SWR at 31 evenly spaced frequencies across the segment containing the current frequency. It transmits for 0.12 seconds at each point and returns to the original frequency after about 5 to 15 seconds. All regional versions use the same segments. A sweep cannot start outside them.

  | Band | SWEEP segments (MHz) |
  |---|---|
  | 1.8 | 1.8–1.875, 1.9075–1.9125 |
  | 3.5 | 3.5–3.58, 3.599–3.612, 3.662–3.687, 3.702–3.716, 3.745–3.77, 3.791–3.805 |
  | 7–24 | 7.0–7.2, 10.1–10.15, 14.0–14.35, 18.068–18.168, 21.0–21.45, 24.89–24.99 |
  | 28, 50 | 28.0–29.3, 50–54 |
  | 144, 430 | 144–145.8, 430–434, 438–439 |

The segments follow the [Japanese JARL band plan dated 2025-07-17](https://www.jarl.org/Japanese/A_Shiryo/A-3_Band_Plan/bandplan20250717.pdf). They exclude satellite and repeater segments and the portion of the 28 MHz band above 29.3 MHz. Check your local limits before using these ranges elsewhere. Some countries have narrower allocations, for example on 50 MHz.

Neither operation starts while the radio is transmitting or the internal tuner is working. `SWEEP` is also unavailable in split or memory mode and on radios modified to transmit outside the amateur bands. Both operations stop if the frequency changes, the original firmware blocks transmission or you leave the normal operating screen.

### CW decoder

In CW-U and CW-L, the decoder displays received Morse code as text and estimates the speed at the top right. It continues decoding while you view other scope screens. It skips your own transmissions.

Use the narrow CW filter and center the signal in the passband. After a speed change, the first few characters may be incorrect.

- The decoder recognizes letters, digits and common punctuation. It displays `*` for an unknown character, `#` for SK, `=` for BT and `+` for AR. It does not support Japanese Morse code.
- If you see `CW: NO KEY DATA (OLD DSP)`, the radio still has an older DSP image. Install the DSP file from this release.

In simulations at 13–40 WPM, the decoder made few errors with signals at least 12 dB above the noise in a bandwidth of about 330 Hz. At 8 WPM, comparable results required about 15 dB. Weaker signals produced gaps and incorrect characters. These results have not been checked against live reception.

## Options

| Command-line option | Effect |
|---|---|
| `--dnr` | Changes the DSP coefficients to make noise reduction less aggressive overall. See the [coefficient source](../README.md#credits). |
| `--rf-gain` | Adds RF scope gain control and main dial acceleration to MAIN and TFT. |

### `--rf-gain`

**MENU 154 — `SCOPE SPECTRUM GAIN`** adjusts the sensitivity of both RF spectrum views and the RF waterfall from −20 to +20. As a shortcut, hold C.S for about one second until you hear two beeps, then turn MULTI. The value appears in the corner of the spectrum as you adjust it. This control is independent of the AF-FFT display gain (`AF GAIN`).

**MENU 155 — `PROGRESSIVE DIAL`** controls main dial acceleration. Choose OFF (default), SLOW, MEDIUM or FAST. With acceleration enabled, turning the dial faster increases the frequency step. Turning it slowly retains the usual step.

Both features use [SP9TKN’s code](../THIRD_PARTY.md) relocated to different addresses.
