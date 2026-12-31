"""Export stock-free recipes for a built image set into patcher/recipes (input for patcher/apply_patch.py)."""

import argparse
import json
import sys
from pathlib import Path
from zipfile import ZipFile

from . import patch_recipe

ROOT = Path(__file__).resolve().parents[1]
STOCK = {
    "dsp": ("FT-991A_FW-DSP_V0112.zip", "FT-991A_FW-DSP_V0112/AH067_V0112.dat", "words"),
    "main": ("FT-991A_MAIN_V0207.zip", "FT-991A_MAIN_V0207/AH067_V0207.SFL", "lines"),
    "tft": ("TFW_V0200.zip", "TFW_V0200/TFT_AH067M_V02-00.bin", "equal"),
}


def export(name, built_path, out_dir, label, file_name=None):
    zip_name, member, kind = STOCK[name]
    with ZipFile(ROOT / zip_name) as archive:
        stock = archive.read(member)
    built = Path(built_path).read_bytes()
    recipe = patch_recipe.make(stock, built, kind, f"{zip_name}:{member}", Path(built_path).name)
    recipe["label"] = label
    target = out_dir / (file_name or f"{name}.json")
    target.write_text(patch_recipe.dumps(recipe), encoding="utf-8")
    return target, len(recipe["hunks"]), target.stat().st_size


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsp", type=Path, required=True)
    parser.add_argument("--main", type=Path, required=True)
    parser.add_argument("--tft", type=Path, required=True)
    parser.add_argument("--dsp-dnr", type=Path, help="EDSP image built with --dnr-patch (third-party constants)")
    parser.add_argument("--main-rf", type=Path, help="MAIN image from tools.sp9_rf_gain (RF scope gain variant)")
    parser.add_argument("--tft-rf", type=Path, help="TFT image from tools.sp9_rf_gain (RF scope gain variant)")
    parser.add_argument("--label", required=True, help="release label, e.g. v1.0.0")
    parser.add_argument("--out", type=Path, default=ROOT / "patcher" / "recipes")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    jobs = [("dsp", args.dsp, None), ("main", args.main, None), ("tft", args.tft, None)]
    if args.dsp_dnr:
        jobs.append(("dsp", args.dsp_dnr, "dsp-dnr.json"))
    if args.main_rf:
        jobs.append(("main", args.main_rf, "main-rfgain.json"))
    if args.tft_rf:
        jobs.append(("tft", args.tft_rf, "tft-rfgain.json"))
    for name, path, file_name in jobs:
        target, hunks, size = export(name, path, args.out, args.label, file_name)
        print(f"{target.name}: {hunks} hunks, {size} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
