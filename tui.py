"""Text menu for apply_patch.py (standard library only): finds the official files, toggles options, writes the images."""

import sys
from pathlib import Path

import apply_patch as ap
import lang
from lang import tr

MAX_SCAN_BYTES = 64 << 20
LABELS = {"MAIN": "MAIN V02.07 (ZIP/.SFL)", "TFT": "TFT V02-00 (ZIP/.bin)", "EDSP": "DSP V01.12 (ZIP/.dat)"}


def check(path, name):
    """None if path is the official input for name, else the reason it is not."""
    recipe = ap.recipe_for(name)
    try:
        data = ap.load_input(path, recipe["member"])
    except Exception as error:  # unreadable, not a ZIP, member missing
        return tr(f"Cannot be read ({type(error).__name__})", f"読み込めません（{type(error).__name__}）")
    if len(data) != recipe["input_size"] or ap.sha256(data) != recipe["input_sha256"]:
        return tr("File size or SHA-256 differs from the supported official firmware", "対応する純正ファイルとサイズまたは SHA-256 が一致しません")
    return None


def candidates(folder):
    return [p for p in sorted(Path(folder).iterdir())
            if p.is_file() and p.suffix.lower() in (".zip", ".sfl", ".bin", ".dat") and p.stat().st_size <= MAX_SCAN_BYTES]


def scan(folder, names=("MAIN", "TFT", "EDSP")):
    """First file in folder accepted for each name."""
    files = candidates(folder)
    return {name: next((p for p in files if check(p, name) is None), None) for name in names}


def free_dir(folder):
    for i in range(1, 1000):
        candidate = Path(folder) / ("out" if i == 1 else f"out{i}")
        if not candidate.exists() or not any(candidate.iterdir()):
            return candidate
    raise ValueError(tr("No output folder is available from out through out999", "出力先に使えるフォルダ名が残っていません"))


def clean(text):
    return text.strip().strip('"')


def run(folder, ask=input, say=print):
    folder = Path(folder)
    inputs = scan(folder)
    options = {"dnr": False, "rf": False, "out": free_dir(folder)}
    keys = {"1": "MAIN", "2": "TFT", "3": "EDSP"}
    while True:
        say(tr("\n== FT-991A firmware patcher ==", "\n== FT-991A ファームウェアパッチャー =="))
        for key, name in keys.items():
            path = inputs[name]
            missing = tr("(not found - enter the number on the left to choose a file)", "（未検出．左の番号を入力してファイルを指定してください）")
            say(f" {key}) {LABELS[name]:<24} {path.name if path else missing}")
        say(tr(" 4) Alternative DNR coefficients (DSP) ", " 4) DNR 係数の変更（DSP）    ") + ("ON" if options["dnr"] else "OFF"))
        say(tr(" 5) RF scope gain and dial acceleration ", " 5) RF スコープのゲイン調整とメインダイヤルの加速 ") + ("ON  (SP9TKN, GPL-3.0)" if options["rf"] else "OFF"))
        say(tr(" 6) Output folder            ", " 6) 出力先                  ") + str(options["out"]))
        say(tr(" 7) Scan folder again   8) 日本語   r) Build   q) Quit", " 7) フォルダを再検索   8) English   r) 作成   q) 終了"))
        try:
            choice = clean(ask("> ")).lower()
        except EOFError:
            return 0
        if choice == "q":
            return 0
        if choice in keys:
            name = keys[choice]
            text = clean(ask(tr(f"Path of {LABELS[name]} (leave empty to scan again): ", f"{LABELS[name]} のパス（空欄で再検索）: ")))
            if not text:
                inputs[name] = scan(folder, (name,))[name]
            else:
                reason = check(Path(text), name)
                if reason:
                    say(tr(f"  Cannot use this file: {reason}", f"  このファイルは使えません: {reason}"))
                else:
                    inputs[name] = Path(text)
        elif choice == "4":
            options["dnr"] = not options["dnr"]
        elif choice == "5":
            options["rf"] = not options["rf"]
        elif choice == "6":
            text = clean(ask(tr("Output folder (new or empty): ", "出力先（新規または空のフォルダ）: ")))
            if text:
                options["out"] = Path(text)
        elif choice == "7":
            inputs = scan(folder)
        elif choice == "8":
            lang.set("en" if lang.current == "ja" else "ja")
        elif choice == "r":
            missing = [LABELS[name] for name in keys.values() if inputs[name] is None]
            if missing:
                say(tr("  Missing input files: ", "  入力ファイルが足りません: ") + ", ".join(missing))
                continue
            try:
                ap.build(inputs, options["out"], options["dnr"], say=say, rf_gain=options["rf"])
            except ValueError as error:
                say(tr(f"  Failed: {error}", f"  失敗しました: {error}"))
                continue
            say(tr("Created all three files. The radio has not been updated yet.\nThe required reset erases stored memories and restores factory settings. Record anything you want to keep before writing all three files with Yaesu's updaters.",
                   "書き込み用の 3 ファイルを作成しました．無線機への書き込みはまだ行っていません．\n書き込み後のリセットで，メモリーと設定はすべて工場出荷時の状態に戻ります．必要な内容を控えてから，純正アップデータで 3 ファイルすべてを書き込んでください．"))
            return 0


if __name__ == "__main__":
    sys.exit(run(Path.cwd()))
