import { lang, tr } from "./lang.js";
import { applyRecipe, loadInput, recipeName, sha256Hex } from "./patch.js";
import { SERIAL, WebSerialTransport, flashDsp, flashMain, flashTft, parseMainSfl, validateDsp, validateTft } from "./writer.js";

const $ = (id) => document.getElementById(id);
const NAMES = { MAIN: "MAIN", DSP: "DSP", TFT: "TFT" };
// Radio-side steps from the official update manual (MAIN: page 4, DSP: page 6, TFT: page 8)
const PREPARE = [
  tr("Check that both the radio and the external power supply are off. Disconnect all cables from the radio, including the DC cable.", "無線機と外部電源装置の両方が OFF であることを確認し，DC ケーブルを含むすべてのケーブルを無線機から外します．"),
  tr("Make sure the FT-991 virtual COM port driver is installed. Connect the radio to the computer with a standard USB cable.", "無線機の USB 端子とパソコンの USB ポートを，市販の USB ケーブルで接続します（FT-991 仮想 COM ポートドライバーのインストールが必要です）．"),
  tr("Make sure the external power supply is off, then connect the DC cable to the radio.", "外部電源装置の電源が入っていないことを確認し，DC ケーブルを無線機に接続します．"),
];
const RESET = tr("To reset the radio, hold down [FAST] and [LOCK] together while pressing and holding [ON/OFF] until the radio turns on. Then press and hold [ON/OFF] again to turn it off.", "無線機をリセットします．[FAST] と [LOCK] を同時に押しながら [ON/OFF] 電源スイッチを長押しします．電源が入ったことを確認してから，もう一度 [ON/OFF] を長押しして電源を切ります．");
const PROCEDURE = {
  MAIN: {
    enter: tr("While holding [TXW] and [SPLIT] on the radio together, turn on the external power supply. Do not use the radio's [ON/OFF] power switch.", "無線機の [TXW] と [SPLIT] を同時に押しながら，外部電源装置の電源を ON にします．無線機の [ON/OFF] 電源スイッチは操作しません．"),
    after: [tr("Turn off the external power supply.", "外部電源装置の電源を OFF にします．"), tr("Disconnect the USB cable.", "USB ケーブルを外します．"), tr("Turn on the external power supply.", "外部電源装置の電源を ON にします．"),
      tr(`If you’re also updating TFT, wait until that update is complete before resetting the radio. ${RESET}`, `TFT も更新する場合は，次のリセット操作を TFT の更新後に行ってください．${RESET}`)],
  },
  DSP: {
    enter: tr("Turn on the external power supply. While holding [F(M-LIST)], [MENU] and [BAND] on the radio together, press and hold the [ON/OFF] power switch to turn the radio on. The MEM indicator (far left) turns green.", "外部電源装置の電源を ON にします．無線機の [F(M-LIST)]，[MENU]，[BAND] の 3 つのキーを同時に押しながら [ON/OFF] 電源スイッチを長押しして電源を ON にします．MEM インジケーター（左端）が緑色に点灯します．"),
    after: [tr("Press and hold the radio's [ON/OFF] power switch to turn it off.", "無線機の [ON/OFF] 電源スイッチを長押しして電源を OFF にします．"), tr("Disconnect the USB cable.", "USB ケーブルを外します．"), RESET],
  },
  TFT: {
    enter: tr("Turn on the external power supply. While holding [F(M-LIST)], [BAND] and [MODE] on the radio together, press and hold the [ON/OFF] power switch to turn the radio on. The VFO-A indicator (center) turns red.", "外部電源装置の電源を ON にします．無線機の [F(M-LIST)]，[BAND]，[MODE] の 3 つのキーを同時に押しながら [ON/OFF] 電源スイッチを長押しして電源を ON にします．VFO-A インジケーター（中央）が赤色に点灯します．"),
    after: [tr("Press and hold the radio's [ON/OFF] power switch to turn it off.", "無線機の [ON/OFF] 電源スイッチを長押しして電源を OFF にします．"), tr("Disconnect the USB cable.", "USB ケーブルを外します．"), tr(`If you’re also updating MAIN, wait until that update is complete before resetting the radio. ${RESET}`, `MAIN も更新する場合は，次のリセット操作を MAIN の更新後に行ってください．${RESET}`)],
  },
};

let stock = {};   // component -> {bytes, name}
let built = {};   // component -> {bytes, name, recipe, url}
let busy = false;

function setBusy(value) {
  busy = value;
  for (const id of ["files", "dnr", "rfgain", "lang"]) $(id).disabled = busy;
  $("build").disabled = busy || !Object.keys(stock).length;
  for (const card of $("flash").children) {
    const input = card.querySelector(".confirm");
    input.disabled = busy;
    input.oninput();
  }
}

function invalidateBuilt() {
  for (const result of Object.values(built)) URL.revokeObjectURL(result.url);
  built = {};
  $("built").replaceChildren();
  renderFlash();
}

$("lang").value = lang();
$("lang").onchange = () => { location.search = `?lang=${$("lang").value}`; };
if (!("serial" in navigator)) $("unsupported").style.display = "block";

const recipeCache = {};
const loadRecipe = async (name) => {
  if (recipeCache[name]) return recipeCache[name];
  const response = await fetch(`../recipes/${name}.json`);
  if (!response.ok) throw new Error(`fetch ../recipes/${name}.json: ${response.status}`);
  return (recipeCache[name] = await response.json());
};

async function readFiles(files) {
  invalidateBuilt();
  stock = {};
  const items = [];
  for (const file of files) items.push({ name: file.name, bytes: new Uint8Array(await file.arrayBuffer()) });
  for (const component of ["MAIN", "DSP", "TFT"]) {
    const recipe = await loadRecipe(recipeName(component));
    for (const item of items) {
      let bytes;
      try { bytes = await loadInput(item.bytes, recipe.member); } catch { continue; }
      if (bytes.length === recipe.input_size && (await sha256Hex(bytes)) === recipe.input_sha256) {
        stock[component] = { bytes, name: item.name };
        break;
      }
    }
  }
  const list = $("found");
  list.replaceChildren(...["MAIN", "DSP", "TFT"].map((c) => {
    const li = document.createElement("li");
    li.textContent = stock[c] ? `${NAMES[c]}: ${stock[c].name}` : `${NAMES[c]}: ${tr("no matching official firmware found in the selected files", "選択したファイルの中に対象バージョンの純正ファイルが見つかりません")}`;
    li.className = stock[c] ? "ok" : "";
    return li;
  }));
}

async function build() {
  invalidateBuilt();
  const box = $("built");
  const options = { dnr: $("dnr").checked, rfGain: $("rfgain").checked };
  for (const component of Object.keys(stock)) {
    const p = document.createElement("p");
    try {
      const recipe = await loadRecipe(recipeName(component, options));
      const bytes = await applyRecipe(stock[component].bytes, recipe);
      check(component, bytes);
      const url = URL.createObjectURL(new Blob([bytes]));
      built[component] = { bytes, name: recipe.output_name, recipe, url };
      const a = document.createElement("a");
      a.href = url;
      a.download = recipe.output_name;
      a.textContent = recipe.output_name;
      p.append(`${NAMES[component]}: `, a, tr(` (${bytes.length.toLocaleString("en")} bytes)`, `（${bytes.length.toLocaleString("en")} バイト）`));
      p.className = "ok";
    } catch (error) {
      p.textContent = `${NAMES[component]}: ${error.message}`;
      p.className = "error";
    }
    box.append(p);
  }
  renderFlash();
}

function check(component, bytes) {
  if (component === "MAIN") return parseMainSfl(bytes);
  if (component === "DSP") return validateDsp(bytes);
  return validateTft(bytes);
}

function renderFlash() {
  const root = $("flash");
  root.replaceChildren();
  for (const component of ["MAIN", "DSP", "TFT"]) {
    if (!built[component]) continue;
    root.append(flashCard(component));
  }
  if (!root.children.length) root.textContent = tr("Apply the patches to see the writing instructions for each component.", "パッチを適用すると，ここから書き込めます．");
}

function flashCard(component) {
  const { bytes, name } = built[component];
  const card = document.createElement("div");
  card.className = "card";
  card.innerHTML = `
    <strong></strong>
    <h3>${tr("Before writing", "書き込み前")}</h3>
    <ol>${[...PREPARE, PROCEDURE[component].enter, tr("Type <code>FT-991A</code> in the box below, press <strong>Connect and write</strong> and select the radio's USB serial port (Enhanced COM Port).",
      "下の欄に <code>FT-991A</code> と入力し，［接続して書き込み］を押して，無線機の USB シリアルポート（Enhanced COM Port）を選択します．")].map((s) => `<li>${s}</li>`).join("")}</ol>
    <input class="confirm" placeholder="FT-991A" autocomplete="off">
    <button class="go" disabled>${tr("Connect and write", "接続して書き込み")}</button>
    <button class="stop" disabled>${tr("Abort", "中止")}</button>
    <progress value="0" max="1"></progress>
    <div class="status"></div>
    <button class="save" disabled>${tr("Save log", "ログを保存")}</button>
    <h3>${tr("After writing", "書き込み後")}</h3>
    <ol>${PROCEDURE[component].after.map((s) => `<li>${s}</li>`).join("")}</ol>
    <p>${tr("If writing fails, disconnect the DC cable from the radio, turn off the external power supply and start again from the first step.",
      "失敗した場合は，無線機の DC ケーブルを外し，外部電源装置の電源も OFF にして，最初からやり直してください．")}</p>`;
  card.querySelector("strong").textContent = `${NAMES[component]}: ${name}`;
  const input = card.querySelector(".confirm"), go = card.querySelector(".go"), stop = card.querySelector(".stop");
  const bar = card.querySelector("progress"), status = card.querySelector(".status"), save = card.querySelector(".save");
  input.oninput = () => { go.disabled = busy || input.value.trim() !== "FT-991A" || !("serial" in navigator); };
  const events = [];
  save.onclick = () => {
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([events.join("\n") + "\n"], { type: "application/jsonl" }));
    a.download = `flash-${component}-${new Date().toISOString().replace(/[:.]/g, "-")}.jsonl`;
    a.click();
  };

  go.onclick = async () => {
    if (busy) return;
    setBusy(true);
    const controller = new AbortController();
    stop.disabled = false; stop.onclick = () => controller.abort();
    status.className = ""; status.textContent = tr("Select the Enhanced COM Port…", "ポートを選択してください…");
    let transport;
    try {
      const port = await navigator.serial.requestPort();
      transport = new WebSerialTransport(port, SERIAL[component]);
      await transport.open();
      const log = (event, details) => {
        // Do not log every data frame (progress events still record the progress)
        if ((event === "tx_frame" && details.command === 0x12) || (event === "rx_frame" && details.command === 0x82)) return;
        events.push(JSON.stringify({ at: new Date().toISOString(), eventName: event, details }));
        if (event === "progress") {
          bar.max = details.total ?? details.totalBlocks;
          bar.value = details.sent ?? details.blocksSent;
          status.textContent = `${Math.round((bar.value / bar.max) * 100)}%`;
        }
      };
      events.push(JSON.stringify({ at: new Date().toISOString(), eventName: "start", details: { component, name, sha256: await sha256Hex(bytes) } }));
      status.textContent = tr("Writing firmware. Keep the power on and the USB cable connected.", "書き込み中です．無線機の電源や USB ケーブルに触れないでください．");
      const options = { log, signal: controller.signal };
      if (component === "MAIN") await flashMain(transport, parseMainSfl(bytes), options);
      else if (component === "DSP") await flashDsp(transport, bytes, options);
      else await flashTft(transport, bytes, options);
      status.className = "ok";
      status.textContent = component === "DSP"
        ? tr("All data sent. The DSP does not confirm that writing is complete. Follow the steps under “After writing”. Then hold down [A=B] and [A/B] together while pressing and holding [ON/OFF]. Check the DSP line on the version screen.", "全データを送信しました．DSP は書き込み完了を通知しません．［書き込み後］の操作を終えたら，[A=B] と [A/B] を同時に押しながら [ON/OFF] を長押しし，バージョン画面の DSP の行を確認してください．")
        : component === "TFT"
          ? tr("The radio reports that writing is complete. Keep the power on until the display returns to normal.", "無線機から書き込み完了の通知を受け取りました．無線機の画面が元に戻るまで電源を切らないでください．")
          : tr("Writing is complete.", "書き込みを完了しました．");
    } catch (error) {
      status.className = "error";
      status.textContent = error.name === "AbortError"
        ? tr("Aborted. The write is incomplete. Turn the radio off as described under \"After writing\" and start again from the first step.",
          "操作を中止しました．書き込みは完了していません．［書き込み後］の手順に従って電源を切り，最初からやり直してください．")
        : tr(`Failed: ${error.message}`, `失敗しました：${error.message}`);
    } finally {
      try { await transport?.close(); } catch { /* ignore */ }
      stop.disabled = true; save.disabled = !events.length;
      setBusy(false);
    }
  };
  return card;
}

const guarded = (fn, target) => async (...args) => {
  if (busy) return;
  setBusy(true);
  try { await fn(...args); }
  catch (error) {
    const message = /fetch|Failed to load|NetworkError/i.test(error.message)
      ? tr("Could not load the patch recipes. If you’re running the page locally, serve the repository root over HTTP and open /web/.", "レシピ（recipes フォルダ）を読み込めません．手元で動かす場合は，リポジトリのルートを HTTP で配信し，/web/ を開いてください．")
      : error.message;
    $(target).replaceChildren(Object.assign(document.createElement("p"), { className: "error", textContent: tr(`Error: ${message}`, `エラー：${message}`) }));
  } finally {
    setBusy(false);
  }
};
$("files").onchange = guarded((e) => readFiles(e.target.files), "found");
$("build").onclick = guarded(build, "built");
for (const id of ["dnr", "rfgain"]) $(id).onchange = () => {
  if (!busy) invalidateBuilt();
};
