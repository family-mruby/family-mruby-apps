"use strict";
// Swing Adventure: the stage editor's page. The server (tools/editor.rb) asks
// the game's own code for every square's picture and for what is in reach.

const $ = (id) => document.getElementById(id);
const THINGS = [
  ["#", "土"], ["%", "石"], ["=", "床"], ["^", "針"], ["o", "掛け具"], ["F", "旗"], ["G", "出口"], ["~", "落ちる床"], ["W", "水"], [":", "動く道"], ["M", "動く床"], ["O", "動く輪"], ["S", "落ちる石"],
  [">", "右の風"], ["<", "左の風"], ["U", "上の風"], ["I", "沈む柱"], ["n", "雲 1"], ["N", "雲 2"], ["Z", "番人"], ["|", "門"],
  ["f", "かえる"], ["w", "走る獣"], ["e", "ワシ"], ["B", "こうもり"], ["*", "コイン"], ["+", "実"], ["$", "隠し宝"],
  ["K", "石の顔"], ["k", "石の箱"], ["c", "木箱"], ["C", "大木箱"],
  ["T", "木"], ["P", "やし"], ["p", "松"], ["b", "茂み"], ["r", "岩"], ["s", "骨"], ["m", "きのこ"], ["i", "看板"], [".", "消す"],
];
let stand, art, tiles, things, items, spikes, boss, theme = "day";
const looks = {};           // theme -> its tiles and things
// A square's own picture, for the ones that are a single square.
const plain = (c) => ({ "#": art.EARTH + 1, "%": art.STONE + 1, "=": art.FLOOR, "~": art.CRUMBLE, "^": art.SPIKES, "o": art.HOOK, "W": art.WATER_TOP, ":": art.TRACK, "n": art.CLOUD, "N": art.CLOUD, "|": art.GATE })[c];
// What is laid over the squares: sheet, x, y, w, h of the picture, and where its corner is from the square's.
function laid(c) {
  const foe = { f: art.FROG, w: art.RUNNER, e: art.EAGLE, B: art.BAT }[c], item = { "*": art.COIN, "+": art.CHERRY, "$": art.JEWEL }[c];
  if (foe !== undefined) return [things, foe * art.THING_W, 0, art.THING_W, art.THING_H, 8 - art.THING_W / 2, 16 - art.THING_H];
  if (c === "M") return [items, art.LEDGE * 32, 8, 32, 16, -8, 0];
  if (c === "O") return [items, art.RUNNING_HOOK * 32 + 8, 8, 16, 16, 0, 0];
  if (c === "S") return [spikes, 0, 0, 54, 52, -19, 0];
  if (c === "I") return [spikes, 108, 0, 32, 96, -8, 0];
  if (c === "Z") return [boss, 0, art.BOSS_H, art.BODY_W, art.BOSS_H, 8 - art.BODY_W / 2, 16 - art.BOSS_H];
  if (item !== undefined) return [items, item * 32, 0, 32, 32, -8, -8];
  return null;
}
let name, version, remarks = [], rows = [], saved = "";
let pics = [], undo = [], redo = [];
let tool = "pen", thing = "#", last = [0, 0], over = null, drag = null;
let reachAt = null, reach = null, tryAt = null, checked = null;

async function api(method, path, body) {
  const r = await fetch(path, { method, headers: { "X-Stage-Editor": "1" }, body: body && JSON.stringify(body) });
  const d = await r.json();
  if (d.error) throw new Error(d.error);
  return d;
}
const image = (src) => new Promise((ok, ng) => { const i = new Image(); i.onload = () => ok(i); i.onerror = ng; i.src = src; });
const text = () => rows.join("\n") + "\n";
const whole = () => remarks.map((r) => r + "\n").join("") + text();      // with the settings
const note = (s) => { $("note").textContent = s; };
const tell = (e) => { $("problem").textContent = e.message || e; };

// ---- drawing ----

const map = $("map"), cx = map.getContext("2d");
function draw() {
  const z = +$("zoom").value, S = 16 * z, w = rows[0].length, h = rows.length;
  if (map.width !== w * S || map.height !== h * S) { map.width = w * S; map.height = h * S; }
  cx.imageSmoothingEnabled = false;
  cx.fillStyle = { cave: "#18284a", dusk: "#d88070" }[theme] || "#58b8d8"; cx.fillRect(0, 0, map.width, map.height);
  if ($("grid").checked) {
    cx.fillStyle = "#0002";
    for (let x = 0; x <= w; x++) cx.fillRect(x * S, 0, 1, h * S);
    for (let y = 0; y <= h; y++) cx.fillRect(0, y * S, w * S, 1);
  }
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const n = pics[y]?.[x];
    if (n) cx.drawImage(tiles, n % 32 * 16, (n >> 5) * 16, 16, 16, x * S, y * S, S, S);
  }
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++)
  {
    const p = laid(rows[y][x]);
    if (p) cx.drawImage(p[0], p[1], p[2], p[3], p[4], (x * 16 + p[5]) * z, (y * 16 + p[6]) * z, p[3] * z, p[4] * z);
  }
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) mark(cx, rows[y][x], x * S, y * S, S);
  if (reach) drawReach(z, S);
  if (drag?.box) {
    const [x0, y0, x1, y1] = corners(drag.from, over || drag.from);
    cx.strokeStyle = "#f0b040"; cx.lineWidth = 2; cx.strokeRect(x0 * S, y0 * S, (x1 - x0 + 1) * S, (y1 - y0 + 1) * S);
  } else if (over) { cx.strokeStyle = "#fff"; cx.lineWidth = 1; cx.strokeRect(over[0] * S + .5, over[1] * S + .5, S - 1, S - 1); }
}
// What has no picture of its own (wind), or one that says too little (which cloud).
const MARKS = { ">": "→", "<": "←", "U": "↑", "n": "1", "N": "2" };
function mark(g, c, x, y, S) {
  if (!MARKS[c]) return;
  g.fillStyle = "nN".includes(c) ? "#304070" : "#ffffffb0"; g.font = `bold ${S * .7}px sans-serif`; g.textAlign = "center"; g.textBaseline = "middle";
  g.fillText(MARKS[c], x + S / 2, y + S / 2);
}
function drawReach(z, S) {
  cx.fillStyle = "#40e06088";
  for (const [x, y] of reach.land) cx.fillRect(x * S, y * S + S * .75, S, S / 4);
  const lines = (list, color) => {
    cx.strokeStyle = color; cx.lineWidth = Math.max(1, z * .8);
    for (const p of list) { cx.beginPath(); for (let i = 0; i < p.length; i += 2) cx.lineTo(p[i] * z, p[i + 1] * z); cx.stroke(); }
  };
  lines(reach.jumps, "#ffffffcc"); lines(reach.swings, "#ff9020");
  if (reach.from) { cx.fillStyle = "#ff4040"; cx.beginPath(); cx.arc(reach.from[0] * z, reach.from[1] * z, 3 * z, 0, 7); cx.fill(); }
}
function drawSections() {
  const box = $("sections"), S = 16 * +$("zoom").value;
  box.replaceChildren();
  for (const s of checked || []) {
    const e = document.createElement("div"), p = s.got * 100 / s.tries;
    e.className = "sec";
    e.style.left = s.from * S + "px"; e.style.width = (s.to - s.from) * S - 2 + "px";
    e.style.background = s.got === 0 && !s.way ? "#ff7060" : p < 5 ? "#f0b040" : "#70d880";
    e.textContent = s.got === 0 ? (s.way ? `難しい・道はある（${s.way.toFixed(1)} 秒）` : "道が見つからない") : `${p < 1 ? p.toFixed(1) : Math.round(p)}% 通れた・最速 ${s.best.toFixed(1)} 秒`;
    e.title = `でたらめな操作 ${s.tries} 回のうち ${s.got} 回が通れた`;
    box.append(e);
  }
}

// Asks for the pictures again; when several changes come close, once more at the end.
let asking = false, dirty = false;
async function refresh() {
  if (asking) { dirty = true; return; }
  asking = true;
  try {
    do {
      dirty = false;
      const t = text(), d = await api("POST", "/api/render", { text: whole() });
      pics = d.pics; await wear(d.theme); tell(d.problem || "");
      if (reachAt) reach = await api("POST", "/api/reach", { text: whole(), x: reachAt[0], y: reachAt[1] });
      draw();
    } while (dirty);
  } catch (e) { tell(e); } finally { asking = false; }
  buttons();
}
async function wear(t) {
  if (!looks[t]) looks[t] = await Promise.all([image(`/gfx/tiles_${t}.png`), image(`/gfx/things_${t}.png`)]);
  if (t !== theme || !tiles) { theme = t; [tiles, things] = looks[t]; palette(); }
}
function buttons() {
  $("undo").disabled = !undo.length; $("redo").disabled = !redo.length;
  const m = text() !== saved;
  $("save").textContent = m ? "保存 *" : "保存"; document.title = (m ? "* " : "") + name + " - ステージエディタ";
  document.querySelectorAll("[data-tool]").forEach((b) => b.setAttribute("aria-pressed", b.dataset.tool === tool));
  document.querySelectorAll("#pal button").forEach((b) => b.setAttribute("aria-pressed", b.dataset.c === thing));
  $("w").value = rows[0].length; $("h").value = rows.length;
}

// ---- changing ----

function keep() { undo.push(rows.slice()); if (undo.length > 200) undo.shift(); redo = []; checked = null; drawSections(); }
function put(x, y, c) {
  const r = rows[y];
  if (r === undefined || x < 0 || x >= r.length || r[x] === c) return;
  rows[y] = r.slice(0, x) + c + r.slice(x + 1);
}
function line(a, b, c) {
  const n = Math.max(Math.abs(b[0] - a[0]), Math.abs(b[1] - a[1]), 1);
  for (let i = 0; i <= n; i++) put(Math.round(a[0] + (b[0] - a[0]) * i / n), Math.round(a[1] + (b[1] - a[1]) * i / n), c);
}
const corners = (a, b) => [Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[0], b[0]), Math.max(a[1], b[1])];
function step(from, to) {
  if (!from.length) return;
  to.push(rows.slice()); rows = from.pop(); checked = null; drawSections(); refresh();
}
const square = (e) => {
  const r = map.getBoundingClientRect(), S = 16 * +$("zoom").value;
  return [Math.max(0, Math.min(rows[0].length - 1, Math.floor((e.clientX - r.left) / S))), Math.max(0, Math.min(rows.length - 1, Math.floor((e.clientY - r.top) / S)))];
};
map.addEventListener("contextmenu", (e) => e.preventDefault());
map.addEventListener("pointerdown", (e) => {
  const at = square(e); last = at;
  if (e.altKey || e.button === 1) { thing = rows[at[1]][at[0]]; if (tool !== "box") tool = "pen"; buttons(); return; }
  if (tool === "reach" && e.button === 0) { reachAt = at; refresh(); return; }
  if (tool === "try" && e.button === 0) { tryFrom(at); return; }
  map.setPointerCapture(e.pointerId);
  keep();
  const c = e.button === 2 ? "." : thing;
  drag = { c, from: at, at, box: tool === "box" };
  if (!drag.box) { put(at[0], at[1], c); refresh(); } else draw();
});
map.addEventListener("pointermove", (e) => {
  const at = square(e);
  if (over && at[0] === over[0] && at[1] === over[1]) return;
  over = at; $("at").textContent = `列 ${at[0]}  行 ${at[1]}`;
  if (drag && !drag.box) { line(drag.at, at, drag.c); drag.at = at; last = at; refresh(); } else draw();
});
map.addEventListener("pointerup", () => {
  if (!drag) return;
  if (drag.box) { const [x0, y0, x1, y1] = corners(drag.from, over || drag.from); for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) put(x, y, drag.c); }
  drag = null; refresh();
});
map.addEventListener("pointerleave", () => { if (!drag) { over = null; draw(); } });

$("size").onclick = () => {
  const w = +$("w").value, h = +$("h").value;
  if (!(w >= 27 && w <= 400 && h >= 15 && h <= 80)) return tell("横は 27〜400、縦は 15〜80 です");
  keep();
  rows = rows.map((r) => r.slice(0, w).padEnd(w, r.at(-1) === "#" || r.at(-1) === "%" ? r.at(-1) : "."));
  while (rows.length < h) rows.unshift(".".repeat(w));
  rows = rows.slice(rows.length - h); refresh();
};
$("insert").onclick = () => { if (rows[0].length >= 400) return; keep(); const x = last[0]; rows = rows.map((r) => r.slice(0, x) + ("#%".includes(r[x]) ? r[x] : ".") + r.slice(x)); refresh(); };
$("remove").onclick = () => { if (rows[0].length <= 27) return; keep(); const x = last[0]; rows = rows.map((r) => r.slice(0, x) + r.slice(x + 1)); refresh(); };
$("undo").onclick = () => step(undo, redo);
$("redo").onclick = () => step(redo, undo);
$("zoom").onchange = () => { draw(); drawSections(); };
$("grid").onchange = draw;
document.querySelectorAll("[data-tool]").forEach((b) => { b.onclick = () => { tool = b.dataset.tool; if (tool !== "reach") { reachAt = reach = null; draw(); } buttons(); }; });
$("check").onclick = async () => {
  $("check").disabled = true; note("調べています…");
  try { const t = text(), d = await api("POST", "/api/check", { text: whole() }); if (t === text()) { checked = d.sections; drawSections(); note("旗から旗まで、でたらめな操作で試した結果です"); } }
  catch (e) { tell(e); note(""); } finally { $("check").disabled = false; }
};

// ---- the files ----

async function open(n) {
  const d = await api("GET", "/api/stage/" + n);
  name = d.name; version = d.version; remarks = d.remarks; rows = d.rows; saved = text();
  undo = []; redo = []; reachAt = reach = checked = null; $("stage").value = name; drawSections(); note(""); await refresh();
}
const fill = (list) => $("stage").replaceChildren(...list.map((n) => new Option(n, n)));
async function save() {
  try {
    const t = text(), d = await api("PUT", "/api/stage/" + name, { version, remarks, rows });
    version = d.version; saved = t; fill(d.stages); $("stage").value = name; note(`data/${name}.txt に保存しました`); buttons();
  } catch (e) { tell(e); }
}
$("save").onclick = save;
$("stage").onchange = async () => {
  if (text() !== saved && !confirm("保存していない変更があります。捨てて別のステージを開きますか？")) { $("stage").value = name; return; }
  try { await open($("stage").value); } catch (e) { tell(e); }
};
$("new").onclick = () => {
  if (text() !== saved && !confirm("保存していない変更があります。捨てて新しいステージを作りますか？")) return;
  const n = prompt("ステージの名前（a〜z、0〜9、_）");
  if (!n) return;
  if (!/^[a-z0-9_]{1,20}$/.test(n) || n === "start") return tell("名前に使えるのは a〜z、0〜9、_ です");
  if ([...$("stage").options].some((o) => o.value === n)) return tell(`${n} はもうあります`);
  name = n; version = null; remarks = []; saved = "";
  rows = Array.from({ length: 24 }, (_, y) => (y >= 20 ? "#" : ".").repeat(80));
  put(3, 19, "F"); put(75, 19, "G");
  undo = []; redo = []; reachAt = reach = checked = null;
  $("stage").append(new Option(n + "（未保存）", n)); $("stage").value = n; drawSections(); refresh();
};
addEventListener("beforeunload", (e) => { if (text() !== saved) e.preventDefault(); });

// ---- trying it: the runtime's screen here, the keys to it ----

const KEYS = { ArrowLeft: "left", ArrowRight: "right", ArrowUp: "up", ArrowDown: "down", KeyZ: "z", Space: "space", KeyX: "x", KeyR: "r", KeyN: "n" };
const down = new Set();
let sending = Promise.resolve();
const send = (words) => { sending = sending.then(() => api("POST", "/api/keys", { words })).catch(tell); };
async function tryFrom(at) {
  tryAt = at; note("実行環境で始めています…（初めは数秒かかります）");
  try { await api("POST", "/api/try", { name, text: whole(), x: at[0], y: at[1] }); } catch (e) { note(""); return tell(e); }
  note("");
  if (!$("play").open) { $("play").showModal(); document.activeElement.blur(); show(); }
}
async function show() {
  while ($("play").open) {
    try {
      const r = await fetch("/api/screen");
      if (!r.ok) throw new Error((await r.json()).error);
      const u = URL.createObjectURL(await r.blob()), i = $("screen"), old = i.src;
      i.src = u; await i.decode().catch(() => {}); if (old) URL.revokeObjectURL(old);
    } catch (e) { tell(e); $("play").close(); }
  }
}
$("play").addEventListener("close", () => { for (const k of down) send(["keyup", k]); down.clear(); });
$("close").onclick = () => $("play").close();
$("again").onclick = () => { $("again").blur(); tryFrom(tryAt); };
addEventListener("keydown", (e) => {
  if ($("play").open) {
    const k = KEYS[e.code];
    if (!k) return;
    e.preventDefault();
    if (!down.has(k)) { down.add(k); send(["keydown", k]); }
    return;
  }
  if (e.target.matches("input, select")) return;
  if (e.ctrlKey || e.metaKey) {
    const k = e.key.toLowerCase();
    if (k === "s") { e.preventDefault(); save(); }
    if (k === "z") { e.preventDefault(); e.shiftKey ? step(redo, undo) : step(undo, redo); }
    if (k === "y") { e.preventDefault(); step(redo, undo); }
    return;
  }
  const t = { 1: "pen", 2: "box", 3: "reach", 4: "try" }[e.key];
  if (t) document.querySelector(`[data-tool=${t}]`).click();
});
addEventListener("keyup", (e) => { const k = KEYS[e.code]; if (down.delete(k)) { e.preventDefault(); send(["keyup", k]); } });
addEventListener("blur", () => { for (const k of down) send(["keyup", k]); down.clear(); });

// ---- the start ----

function palette() {
  $("pal").replaceChildren();
  for (const [c, label] of THINGS) {
    const b = document.createElement("button"), v = document.createElement("canvas"), g = v.getContext("2d");
    b.dataset.c = c; b.title = c; v.width = v.height = 32; g.imageSmoothingEnabled = false;
    const n = plain(c), p = laid(c);
    if (n) g.drawImage(tiles, n % 32 * 16, (n >> 5) * 16, 16, 16, 0, 0, 32, 32);
    else if (p) g.drawImage(p[0], p[1], p[2], p[3], p[4], ...("SIZ".includes(c) ? [c === "I" ? 11 : 0, 0, c === "I" ? 11 : 32, 32] : [p[3] > 32 ? -4 : (32 - p[3]) / 2, p[4] > 32 ? -10 : (32 - p[4]) / 2, p[3], p[4]]));
    else if (stand[c]) {
      const [n, w, h] = stand[c], s = Math.min(32 / w, 32 / h, 32);
      for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { const i = n + y * w + x; g.drawImage(tiles, i % 32 * 16, (i >> 5) * 16, 16, 16, (32 - w * s) / 2 + x * s, 32 - h * s + y * s, s, s); }
    } else if (!MARKS[c]) { g.strokeStyle = "#ff8070"; g.lineWidth = 3; g.beginPath(); g.moveTo(8, 8); g.lineTo(24, 24); g.moveTo(24, 8); g.lineTo(8, 24); g.stroke(); }
    mark(g, c, 0, 0, 32);
    b.append(v, label);
    b.onclick = () => { thing = c; if (tool !== "box") tool = "pen"; reachAt = reach = null; draw(); buttons(); };
    $("pal").append(b);
  }
}
(async () => {
  try {
    const d = await api("GET", "/api/start"); stand = d.stand; art = d.art;
    [items, spikes, boss] = await Promise.all(["items", "spikes", "boss"].map((n) => image(`/gfx/${n}.png`)));
    await wear("day"); fill(d.stages); await open(d.stages[0]);
    const m = $("main"); m.scrollTop = m.scrollHeight;
  } catch (e) { tell(e); }
})();
