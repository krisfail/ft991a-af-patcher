"""Apply the AF-FFT patch recipes to the user's own official FT-991A firmware files (standard library only).

    python apply_patch.py            (no options: text menu; finds the official files in the current folder)
    python apply_patch.py --main FT-991A_MAIN_V0207.zip --tft TFW_V0200.zip --dsp FT-991A_FW-DSP_V0112.zip --out out
    add --dnr to use recipes/dsp-dnr.json (DNR coefficients) instead of recipes/dsp.json
    add --rf-gain for the RF scope SPECTRUM GAIN of SP9TKN (GPL-3.0) in the MAIN and TFT images

Each input may be the official ZIP or the extracted firmware file.  The recipes contain only bytes written by
this project; the official file is checked by SHA-256 before and the result after patching.
Nothing is written to the radio.  Flashing is done with Yaesu's own updaters, and only after reading the notes.
"""

import argparse
import base64
import hashlib
import json
import sys
from pathlib import Path
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def load_input(path, member):
    path = Path(path)
    if path.suffix.lower() == ".zip":
        with ZipFile(path) as archive:
            return archive.read(member.split(":", 1)[1])
    return path.read_bytes()


def apply(stock, recipe):
    if recipe["version"] != 1:
        raise ValueError("未対応のレシピの版です")
    if len(stock) != recipe["input_size"] or sha256(stock) != recipe["input_sha256"]:
        raise ValueError("純正ファイルではありません（大きさまたは SHA-256 が一致しません）")
    out, pos = bytearray(), 0
    for hunk in recipe["hunks"]:
        if hunk["at"] < pos:
            raise ValueError("レシピのハンクが重なっています")
        out += stock[pos:hunk["at"]] + base64.b64decode(hunk["insert"])
        pos = hunk["at"] + hunk["delete"]
    out += stock[pos:]
    if sha256(bytes(out)) != recipe["output_sha256"]:
        raise ValueError("出力の SHA-256 が一致しません")
    return bytes(out)


TARGETS = (("MAIN", "main.json"), ("TFT", "tft.json"), ("EDSP", "dsp.json"))


def recipe_for(name, dnr=False, recipes=HERE / "recipes", rf_gain=False):
    file = dict(TARGETS)[name]
    if name == "EDSP" and dnr:
        file = "dsp-dnr.json"
    elif name in ("MAIN", "TFT") and rf_gain:
        file = file.replace(".json", "-rfgain.json")
    return json.loads((Path(recipes) / file).read_text(encoding="utf-8"))


def build(sources, out, dnr=False, recipes=HERE / "recipes", say=print, rf_gain=False):
    """sources: {"MAIN": path, "TFT": path, "EDSP": path}.  Writes the patched files to the empty directory out."""
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    if any(out.iterdir()):
        raise ValueError("出力先は空のフォルダにしてください")
    outputs = []
    for name, _ in TARGETS:
        recipe = recipe_for(name, dnr, recipes, rf_gain)
        try:
            data = apply(load_input(sources[name], recipe["member"]), recipe)
        except (KeyError, ValueError, OSError) as error:
            raise ValueError(f"{name}: {error}") from error
        target = out / recipe["output_name"]
        outputs.append((target, data, f"{name}: {target}  SHA-256 {sha256(data)}  ({recipe['label']})"))

    for target, data, message in outputs:
        target.write_bytes(data)
        say(message)


def main():
    if len(sys.argv) == 1:  # no options: interactive text menu
        sys.path.insert(0, str(HERE))
        import tui
        return tui.run(Path.cwd())
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--main", type=Path, required=True, help="純正の MAIN V02.07（ZIP または .SFL）")
    parser.add_argument("--tft", type=Path, required=True, help="純正の TFT V02-00（ZIP または .bin）")
    parser.add_argument("--dsp", type=Path, required=True, help="純正の DSP V01.12（ZIP または .dat）")
    parser.add_argument("--dnr", action="store_true", help="DNR 係数入りの DSP を作る")
    parser.add_argument("--rf-gain", action="store_true", help="RF スコープのゲイン（SP9TKN，GPL-3.0．MENU 154 と C.S 長押し）を加える．"
                        "MAIN と TFT のファイル名が変わる．THIRD_PARTY.md を参照")
    parser.add_argument("--recipes", type=Path, default=HERE / "recipes")
    parser.add_argument("--out", type=Path, required=True, help="出力先（新規または空のフォルダ）")
    args = parser.parse_args()
    try:
        build({"MAIN": args.main, "TFT": args.tft, "EDSP": args.dsp}, args.out, args.dnr, args.recipes, rf_gain=args.rf_gain)
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
