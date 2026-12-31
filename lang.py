"""Message language of the patcher: English or Japanese, from the system locale unless set()."""

import locale

current = "ja" if (locale.getlocale()[0] or "").lower().startswith("ja") else "en"


def set(name):
    global current
    current = name


def tr(en, ja):
    return ja if current == "ja" else en
