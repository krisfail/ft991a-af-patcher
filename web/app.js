import { applyRecipe, loadInput, recipeName, sha256Hex } from "./patch.js";
import { SERIAL, WebSerialTransport, flashDsp, flashMain, flashTft, parseMainSfl, validateDsp, validateTft } from "./writer.js";

const $ = (id) => document.getElementById(id);
const NAMES = { MAIN: "MAIN", DSP: "DSP", TFT: "TFT" };
// 公式アップデート手順書（MAIN 4 ページ，DSP 6 ページ，TFT 8 ページ）の無線機側の操作
const PREPARE = [
  "無線機と外部電源装置の電源が入っていないことを確認し，無線機に接続されている DC ケーブルなどのケーブル類をすべて外します．",
  "無線機の USB 端子とパソコンの USB ポートを，市販の USB ケーブルで接続します（FT-991 仮想 COM ポートドライバーのインストールが必要です）．",
  "外部電源装置の電源が入っていないことを確認し，DC ケーブルを無線機に接続します．",
];
const RESET = "無線機の [FAST] と [LOCK] を同時に押しながら [ON/OFF] 電源スイッチを長押しして電源を ON にし（リセット操作），電源が入ったことを確認してから [ON/OFF] を長押しして OFF にします．";
const PROCEDURE = {
  MAIN: {
    enter: "無線機の [TXW] と [SPLIT] を同時に押しながら，外部電源装置の電源を ON にします．無線機の [ON/OFF] 電源スイッチは操作しません．",
    after: ["外部電源装置の電源を OFF にします．", "USB ケーブルを外します．", "外部電源装置の電源を ON にします．",
      `${RESET}（TFT も更新する場合は，TFT の更新後に行います．）`],
  },
  DSP: {
    enter: "外部電源装置の電源を ON にし，無線機の [F(M-LIST)]，[MENU]，[BAND] の 3 つのキーを同時に押しながら [ON/OFF] 電源スイッチを長押しして電源を ON にします．MEM インジケーター（左端）が緑になります．",
    after: ["無線機の [ON/OFF] 電源スイッチを長押しして電源を OFF にします．", "USB ケーブルを外します．", RESET],
  },
  TFT: {
    enter: "外部電源装置の電源を ON にし，無線機の [F(M-LIST)]，[BAND]，[MODE] の 3 つのキーを同時に押しながら [ON/OFF] 電源スイッチを長押しして電源を ON にします．VFO-A インジケーター（中央）が赤になります．",
    after: ["無線機の [ON/OFF] 電源スイッチを長押しして電源を OFF にします．", "USB ケーブルを外します．", `${RESET}（MAIN も更新する場合は，MAIN の更新後に行います．）`],
  },
};

let stock = {};   // component -> {bytes, name}
let built = {};   // component -> {bytes, name, recipe, url}
let busy = false;

function setBusy(value) {
  busy = value;
  for (const id of ["files", "dnr", "rfgain"]) $(id).disabled = busy;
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
    li.textContent = stock[c] ? `${NAMES[c]}：${stock[c].name}` : `${NAMES[c]}：純正ファイルが見つかりません`;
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
      p.append(`${NAMES[component]}：`, a, `（${bytes.length.toLocaleString()} バイト）`);
      p.className = "ok";
    } catch (error) {
      p.textContent = `${NAMES[component]}：${error.message}`;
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
  if (!root.children.length) root.textContent = "パッチを適用すると，ここから書き込めます．";
}

function flashCard(component) {
  const { bytes, name } = built[component];
  const card = document.createElement("div");
  card.className = "card";
  card.innerHTML = `
    <strong></strong>
    <h3>書き込み前</h3>
    <ol>${[...PREPARE, PROCEDURE[component].enter, "下の欄に <code>FT-991A</code> と入力し，［接続して書き込み］を押して，無線機の USB シリアルポート（Enhanced COM Port）を選択します．"].map((s) => `<li>${s}</li>`).join("")}</ol>
    <input class="confirm" placeholder="FT-991A" autocomplete="off">
    <button class="go" disabled>接続して書き込み</button>
    <button class="stop" disabled>中止</button>
    <progress value="0" max="1"></progress>
    <div class="status"></div>
    <button class="save" disabled>ログを保存</button>
    <h3>書き込み後</h3>
    <ol>${PROCEDURE[component].after.map((s) => `<li>${s}</li>`).join("")}</ol>
    <p>失敗した場合は，無線機の DC ケーブルを外し，外部電源装置の電源も OFF にして，最初からやり直してください．</p>`;
  card.querySelector("strong").textContent = `${NAMES[component]}：${name}`;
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
    status.className = ""; status.textContent = "ポートを選択してください…";
    let transport;
    try {
      const port = await navigator.serial.requestPort();
      transport = new WebSerialTransport(port, SERIAL[component]);
      await transport.open();
      const log = (event, details) => {
        // データフレームごとの記録は省く（進捗は progress で残る）
        if ((event === "tx_frame" && details.command === 0x12) || (event === "rx_frame" && details.command === 0x82)) return;
        events.push(JSON.stringify({ at: new Date().toISOString(), eventName: event, details }));
        if (event === "progress") {
          bar.max = details.total ?? details.totalBlocks;
          bar.value = details.sent ?? details.blocksSent;
          status.textContent = `${Math.round((bar.value / bar.max) * 100)}%`;
        }
      };
      events.push(JSON.stringify({ at: new Date().toISOString(), eventName: "start", details: { component, name, sha256: await sha256Hex(bytes) } }));
      status.textContent = "書き込み中です．無線機の電源や USB ケーブルに触れないでください．";
      const options = { log, signal: controller.signal };
      if (component === "MAIN") await flashMain(transport, parseMainSfl(bytes), options);
      else if (component === "DSP") await flashDsp(transport, bytes, options);
      else await flashTft(transport, bytes, options);
      status.className = "ok";
      status.textContent = component === "DSP"
        ? "送信を完了しました．DSP は無線機側の書き込み完了を確認できないため，下記の手順で電源を切ってから，無線機の表示を確認してください．"
        : component === "TFT"
          ? "無線機が完了を通知しました．画面の表示が戻るまで電源を切らないでください．"
          : "書き込みを完了しました．";
    } catch (error) {
      status.className = "error";
      status.textContent = error.name === "AbortError" ? "中止しました．書き込みが途中で止まっているため，書き込み後の手順で電源を切り，最初からやり直してください．" : `失敗しました：${error.message}`;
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
      ? "レシピ（recipes フォルダ）を読み込めません．手元で動かす場合は，リポジトリのルートを HTTP で配信し，/web/ を開いてください．"
      : error.message;
    $(target).replaceChildren(Object.assign(document.createElement("p"), { className: "error", textContent: `エラー：${message}` }));
  } finally {
    setBusy(false);
  }
};
$("files").onchange = guarded((e) => readFiles(e.target.files), "found");
$("build").onclick = guarded(build, "built");
for (const id of ["dnr", "rfgain"]) $(id).onchange = () => {
  if (!busy) invalidateBuilt();
};
