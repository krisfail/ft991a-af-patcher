"""Revision shown on the radio's version screen so a flashed AF build can be recognised.

MAIN: "V02-A<rev>" (string at 0x3D802).  EDSP: "01-<12+rev>" (mvk immediate, 4-bit range, rev 1..3).
TFT: not patched (its version report has not been located).  Bump on every image that is flashed.
"""

AF_REV = 3
MAIN_REV = 7  # MAIN is rebuilt more often than the EDSP image; "V02-A<n>" is one character
if not 1 <= MAIN_REV <= 9:
    raise ValueError("MAIN_REV must be 1..9")
if not 1 <= AF_REV <= 3:
    raise ValueError("AF_REV must be 1..3 (EDSP minor version is a 5-bit signed compact immediate)")
