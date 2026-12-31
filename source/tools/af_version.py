"""Release version, shared by the MAIN, DSP and TFT images.

The radio's version screen shows "V1X-YZ" for release vX.Y.Z on all three lines, so equal lines mean a matching set.
The leading 1 keeps the numbers apart from the official ones (MAIN 02-07, DSP 01-12, TFT 02-00).  The MAIN image
with the RF scope gain shows "VGX-YZ".  Bump per public release: Z for fixes, Y for new features,
X for incompatible changes.  Test builds before a release are called rc1, rc2, ... and show the same number.
"""

VERSION = (1, 0, 0)
if not (0 <= VERSION[0] <= 5 and 0 <= VERSION[1] <= 9 and 0 <= VERSION[2] <= 9):
    raise ValueError("version does not fit the radio's version screen")  # the DSP major number ends at 15
LABEL = "v{}.{}.{}".format(*VERSION)
HIGH, LOW = 10 + VERSION[0], 10 * VERSION[1] + VERSION[2]
CODE = f"{HIGH}{LOW:02}"  # "1XYZ", used in the file names


def variant(letter):
    """The code with another first character: "GXYZ"."""
    return letter + CODE[1:]


def screen(code):
    return f"V{code[:2]}-{code[2:]}"
