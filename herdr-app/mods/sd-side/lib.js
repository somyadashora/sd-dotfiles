// sd-side: what the sidebar (main.js) and the agents board (board.js) share:
// colours, the status marks, and one pass over Herdr's live data that both
// draw from. The data model follows herdr-nightglass (PickleHik3, MIT): one
// row per terminal, grouped by tab, space and machine, each with how long it
// has been in its state.
import { div, svg, image } from "gpui-kit";
import { h_flex } from "gpui-base";
import { agents, exec, focused, hc, layout, layoutOptions, machines, panes, run, setShared, settings, shared, spaces, terminals, window } from "herdr";

export const ICON = (name) => `mods/workspace-chrome/${name}.svg`;
export const OWN = (name) => `mods/sd-side/${name}.svg`;
// The terminal font (Settings > Look), for ids, ages and counts.
export const mono = () => settings()?.font_family || "JetBrains Mono";
export const LOCAL = "@local";
export const ALL = "@all";
export const STALE_MS = 3 * 60 * 1000;
export const PULSE_MS = 10000;

// The work area's stack (herdr-app/sd-layout): the terminals ("main") and
// the views over them, this board among them.
export const WORK = "sd-work";
export const BOARD = "sd-board";

export function findNode(node, id) {
  if (!node || typeof node !== "object") return null;
  if (node.id === id) return node;
  for (const c of node.children ?? []) {
    const hit = findNode(c, id);
    if (hit) return hit;
  }
  return null;
}
export const activeView = () => findNode(layout(), WORK)?.active ?? "main";
export const boardShown = () => activeView() === BOARD;
// The layout has one, and Settings > Look > Agents board has not turned it off.
export const boardEnabled = () => Boolean(findNode(layout(), BOARD)) && layoutOptions()?.board !== false;
export const showBoard = () => run("layout.select", { stack: WORK, child: BOARD });
export const showTerminals = () => run("layout.select", { stack: WORK, child: "main" });
export const windowHidden = () => window()?.visible === false;

// ---- colours ----
export const hex6 = (c) => typeof c === "string" && /^#[0-9a-f]{6}$/i.test(c);
function luminance(c) {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(c.slice(i, i + 2), 16) / 255)
    .map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
// Text on a filled colour: near-black or white, whichever reads better.
export const inkOn = (fill) => (hex6(fill) && (luminance(fill) + 0.05) / 0.05 >= 1.05 / (luminance(fill) + 0.05) ? "#14121c" : "#ffffff");
// #rrggbb at an opacity; anything else as it is.
export const alpha = (c, a) => (hex6(c) ? c + Math.round(a * 255).toString(16).padStart(2, "0") : c);

// Machine colours by theme slot (this computer: the accent), space colours
// as Herdr's own sidebar stores them (shared "space.colors": a theme token
// such as "ansi6", or #rrggbb), else one by position. Never red: red is
// "needs you".
const MACHINE_CYCLE = ["ansi4", "ansi6", "ansi2", "ansi3", "ansi5"];
const SPACE_CYCLE = ["ansi5", "ansi4", "ansi6", "ansi2", "ansi3"];
const token = (t, c) => (hex6(c) ? c : hex6(t[c]) ? t[c] : null);
export function machineColor(t, key, keys) {
  if (key === LOCAL) return token(t, "accent") ?? "#cba6f7";
  const i = Math.max(0, keys.filter((k) => k !== LOCAL).indexOf(key));
  return token(t, MACHINE_CYCLE[i % MACHINE_CYCLE.length]) ?? token(t, "accent") ?? "#cba6f7";
}
export function spaceColor(t, id, index) {
  return token(t, (shared("space.colors") ?? {})[id]) ?? token(t, SPACE_CYCLE[index % SPACE_CYCLE.length]) ?? token(t, "accent") ?? "#cba6f7";
}

// ---- words ----
// 12 minutes, 1 hour 5, 2 days 3 hours: as short as the row allows.
export function dur(ms) {
  const m = Math.floor(Math.max(0, ms) / 60000);
  if (m < 1) return "<1m";
  if (m < 60) return `${m}m`;
  const h = Math.floor(m / 60);
  if (h < 24) return `${h}h${String(m % 60).padStart(2, "0")}m`;
  return `${Math.floor(h / 24)}d${h % 24}h`;
}
export const base = (path) => {
  if (!path) return "";
  const p = String(path).replace(/\/+$/, "");
  return p === "" ? "/" : p.split("/").pop() || p;
};
export const short = (address) => String(address ?? "").split("/").pop();
export const mkey = (name) => name ?? LOCAL;
export const mname = (key) => (key === LOCAL ? localName() : key);

// This computer goes by its own name rather than Herdr's "This computer":
// on a Mac the name it gives itself on the network (scutil's LocalHostName,
// e.g. "my-mac", System Settings > General > Sharing), elsewhere the host
// name up to its first dot. One sh, by the first copy of the mod to start in
// an app run; the name is kept in shared() for the other copies (the board,
// the picker) and in localStorage, so the first draw after a restart has it
// already. "This computer" until then, and wherever it cannot be read.
// Herdr's own screens (Settings > Machines, its sidebar) still say "This
// computer": only Herdr names its machines there.
const HOST = "sd-side.host";
const HOST_SH = 'n=$(scutil --get LocalHostName 2>/dev/null) || n=; '
  + '[ -n "$n" ] || n=$(hostname -s 2>/dev/null) || n=; '
  + '[ -n "$n" ] || n=$(uname -n 2>/dev/null) || n=; printf "%s" "${n%%.*}"';
const hostOf = (v) => (typeof v === "string" ? v.replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, 40) : "");
let saved;
function savedHost() {
  if (saved === undefined) {
    try { saved = hostOf(JSON.parse(localStorage.getItem(HOST) ?? "null")); } catch { saved = ""; }
  }
  return saved;
}
export function localName() {
  return hostOf(shared(HOST)) || savedHost() || "This computer";
}
let asked = false;
export function readLocalName(cx) {
  if (asked || hostOf(shared(HOST))) return;
  asked = true;
  cx.spawn(async (cx) => {
    try {
      const res = await exec("/bin/sh", ["-c", HOST_SH], { timeout: 5000 });
      const n = res.code === 0 ? hostOf(res.stdout) : "";
      if (!n) return;
      setShared(HOST, n);
      if (n !== savedHost()) {
        saved = n;
        try { localStorage.setItem(HOST, JSON.stringify(n)); } catch { /* the name is still shown */ }
      }
      cx.notify();
    } catch { /* "This computer" stays */ }
  });
}
export const mArg = (key) => (key === LOCAL ? "" : key);

// ---- marks ----
export function icon(program, size, color) {
  if (!program?.icon) return null;
  return program.tint ? svg(program.icon).size(size).flex_none().text_color(color) : image(program.icon).size(size).flex_none();
}
// Needs you: a red square, pulsing for PULSE_MS after it began (a loop
// redraws the whole window, and an agent can wait for hours: after that the
// solid red says it). Working a dot, done a check, idle a ring; a terminal
// that is no agent: a dim dot while a program runs in it, a dim ring at the
// prompt.
export function mark(t, kind, ms = Infinity, slot = 12) {
  const box = h_flex().w(slot).h(slot).flex_none().justify_center().items_center();
  if (kind === "waiting") {
    const dot = div().size(7).rounded(2).bg(t.blocked);
    return box.child(ms < PULSE_MS ? dot.loop("opacity", { from: 0.3, to: 1, period: 1000 }) : dot);
  }
  if (kind === "working") return box.child(div().size(6).rounded(3).bg(t.working));
  if (kind === "done") return box.child(svg(ICON("check")).size(11).flex_none().text_color(t.done));
  if (kind === "idle") return box.child(div().size(8).rounded(4).border(1.5).border_color(t.idle ?? t.dim));
  if (kind === "offline") return box.child(div().w(7).h(2).rounded(1).bg(t.dim));
  if (kind === "program") return box.child(div().size(5).rounded(3).bg(t.dim));
  return box.child(div().size(6).rounded(3).border(1).border_color(alpha(t.dim, 0.8)));
}

// ---- the data ----
// When each terminal entered its present state: the agent's own `since`,
// else the core's status_ms, else the tab's changed_at, else when this mod
// first saw it so. Module scope, so the sidebar and the board agree.
const seen = new Map();
const sane = (v, now) => typeof v === "number" && v > 1.5e12 && v <= now;
function sinceOf(address, status, own, term, tab, now) {
  const prev = seen.get(address);
  if (!prev || prev.status !== status || (sane(own, now) && prev.at !== own)) {
    const at = sane(own, now) ? own : sane(term?.status_ms, now) ? term.status_ms
      : sane(tab?.changed_at, now) ? tab.changed_at : now;
    seen.set(address, { status, at });
  }
  return now - seen.get(address).at;
}
// What an agent reported (OSC 7501), when the core carries a readable message.
function reportText(term) {
  const r = term?.report;
  if (typeof r === "string") return r.trim() || null;
  if (r && typeof r === "object") {
    for (const k of ["message", "status_message", "detail", "text", "summary", "activity", "task"]) {
      if (typeof r[k] === "string" && r[k].trim()) return r[k].trim();
    }
  }
  return null;
}
const tilde = (cwd, home) => (!cwd ? "" : home && cwd === home ? "~" : home && cwd.startsWith(home + "/") ? "~" + cwd.slice(home.length) : cwd);
// A folder as the shell prompts draw it (shell/prompt.sh): the last two
// directories once it is deeper than that, "…" for the rest.
//   ~/a/b -> ~/a/b    ~/a/b/c -> …/b/c    /usr/local/share -> …/local/share
export const shortPath = (p) => {
  if (!p || p === "~" || p === "/") return p ?? "";
  const parts = p.replace(/^~?\//, "").replace(/\/+$/, "").split("/");
  return parts.length > 2 ? "…/" + parts.slice(-2).join("/") : p;
};
const homeOf = (cwd) => {
  const m = /^(\/home\/[^/]+|\/Users\/[^/]+|\/root)(\/|$)/.exec(cwd ?? "");
  return m ? m[1] : null;
};

// A row's tooltip: where it is (when the row does not already say), then the
// terminal's id — the address hc takes (`hc read t7`), and a link in any
// terminal's output.
export function tipOf(r, where = true) {
  return [where && r.cwd, where && r.branch && `⑂ ${r.branch}`, `terminal ${r.address}`].filter(Boolean).join("  ·  ");
}

// A name the person gave a tab, for a tab that is one terminal: the tab bar
// shows it, so the row does too. A tab Herdr named after its program is not
// one (the tab bar follows the agent's live title there). A split keeps its
// panes' own titles; its box carries the tab's name.
export function tabTitle(tab, own, prog) {
  if (!tab?.named || own.length !== 1) return null;
  const name = String(tab.name ?? "").trim();
  return name && name !== prog?.name ? name : null;
}

// Everything both views draw, from one pass: machines (this computer first)
// with their spaces, each space's tabs as groups of rows (one row per
// terminal), the counts, and the agents in tree order. `all`: tabs put away
// too (the picker).
export function snapshot({ all = false } = {}) {
  const sp = spaces(), ps = panes(), foc = focused();
  const termBy = new Map(terminals().map((x) => [x.address, x]));
  const agentBy = new Map(agents().map((a) => [a.address, a]));
  const state = new Map(machines().map((m) => [mkey(m.name), m.layout]));
  const keys = [...new Set([LOCAL, ...state.keys(), ...sp.map((s) => mkey(s.machine))])]
    .sort((a, b) => (a === LOCAL ? -1 : b === LOCAL ? 1 : a.localeCompare(b)));
  const now = Date.now();
  const ms = keys.map((key) => ({
    key, name: mname(key), layout: state.get(key) ?? "ready", spaces: [],
    count: { waiting: 0, working: 0, done: 0, idle: 0 }, agents: 0,
  }));
  const mBy = new Map(ms.map((m) => [m.key, m]));
  const byTab = new Map();
  for (const p of ps) {
    if (!byTab.has(p.tab)) byTab.set(p.tab, []);
    byTab.get(p.tab).push(p);
  }
  const rows = [], allSpaces = [];
  sp.forEach((s, si) => {
    const m = mBy.get(mkey(s.machine));
    const offline = m.layout === "unavailable";
    const space = { id: s.id, index: s.index, order: si, name: s.name, branch: s.branch, folder: s.folder,
      active: s.active, status: s.status, machine: m.key, groups: [], rows: [], settled: 0 };
    for (const tab of s.tabs ?? []) {
      const own = byTab.get(tab.id) ?? [];
      const wants = tab.status === "blocked" || tab.status === "done";
      if (!all && tab.settled && !tab.active && !wants) {
        space.settled++;
        continue;
      }
      const group = { tab, rows: [], mods: own.filter((p) => !p.terminal).length, panes: own.length };
      for (const p of own) {
        if (!p.terminal) continue;
        const a = agentBy.get(p.terminal), term = termBy.get(p.terminal);
        const agent = p.status != null;
        const status = agent ? (p.status === "blocked" ? "waiting" : p.status) : p.program?.shell ? "shell" : "program";
        const prog = p.program ?? a?.program;
        const cwd = tilde(p.cwd, homeOf(p.cwd));
        const title = p.name || tabTitle(tab, own, prog) || (agent && (a?.title || p.title))
          || (p.program?.shell ? base(cwd) || prog?.name : prog?.name) || short(p.terminal);
        const r = {
          address: p.terminal, short: short(p.terminal), pane: p.pane, space: s.id, spaceName: s.name,
          tab: tab.id, tabName: tab.name, machine: m.key, machineName: m.name, agent,
          status, kind: offline ? "offline" : status, program: prog, title: String(title).trim() || short(p.terminal),
          cwd, dir: shortPath(cwd), branch: p.branch, focused: foc?.pane === p.pane, pinned: Boolean(a?.pinned), settled: Boolean(tab.settled),
          ms: sinceOf(p.terminal, status, a?.since, term, tab, now), report: agent ? reportText(term) : null,
          // For the task lists (tasks.js): which agent, and its process.
          app: p.app ?? a?.app ?? null, pid: term?.foreground?.pid ?? null,
        };
        group.rows.push(r);
        space.rows.push(r);
        rows.push(r);
        if (agent) {
          m.agents++;
          if (!offline) m.count[status]++;
        }
      }
      space.groups.push(group);
    }
    m.spaces.push(space);
    allSpaces.push(space);
  });
  for (const m of ms) {
    m.offline = m.layout === "unavailable";
    m.light = m.offline ? "offline" : m.count.waiting ? "waiting" : m.count.done ? "done" : m.count.working ? "working" : null;
  }
  const order = rows.filter((r) => r.agent);
  const attention = [
    ...order.filter((r) => r.kind === "waiting").sort((a, b) => b.ms - a.ms),
    ...order.filter((r) => r.kind === "done").sort((a, b) => a.ms - b.ms),
  ];
  return { machines: ms, mBy, spaces: allSpaces, rows, agents: order, attention, foc, now };
}

export function counts(snap) {
  const c = { waiting: 0, working: 0, done: 0, idle: 0 };
  for (const m of snap.machines) for (const k of Object.keys(c)) c[k] += m.count[k];
  return c;
}
export const countText = (c) => [["waiting", c.waiting], ["working", c.working], ["done", c.done], ["idle", c.idle]]
  .filter(([, n]) => n > 0).map(([k, n]) => `${n} ${k}`).join(" · ");

// Opening a row: its pane, with the terminals in front (a board or a git
// view over them would hide it).
export function openRow(r) {
  if (r.agent) run("agent.focus", { terminal: r.address });
  else run("pane.focus", { pane: r.pane });
  if (activeView() !== "main") showTerminals();
}

// ---- the board's state, shared by every copy of the mod ----
// What a waiting agent asks: the lowest line of its screen that ends in "?",
// read with `hc read` every few seconds while the board shows, for the
// waiting agents only.
const QUESTIONS = "sd-side.questions";   // { address: { q, at } }
const ANSI = /\u001b\[[0-9;?]*[ -/]*[@-~]|\u001b\][^\u0007]*\u0007/g;
export function pickQuestion(text) {
  const lines = String(text ?? "").replace(ANSI, "").split("\n");
  for (let i = lines.length - 1; i >= 0; i--) {
    const l = lines[i].replace(/^[\s│┃|>❯›•●◆*-]+/, "").replace(/[\s│┃|]+$/, "");
    if (l.length > 3 && l.endsWith("?")) return l.length > 200 ? `${l.slice(0, 199)}…` : l;
  }
  return null;
}
export const questionOf = (address) => shared(QUESTIONS)?.[address]?.q ?? null;
let reading = false;
export function readQuestions(cx, snap) {
  const want = snap.agents.filter((r) => r.kind === "waiting").slice(0, 8);
  const cur = shared(QUESTIONS) ?? {};
  if (reading || windowHidden() || (!want.length && !Object.keys(cur).length)) return;
  reading = true;
  cx.spawn(async (cx) => {
    const next = {};
    for (const r of want) {
      try {
        const res = await hc(["read", r.address]);
        next[r.address] = res.code === 0 ? { q: pickQuestion(res.stdout), at: Date.now() } : cur[r.address] ?? { q: null, at: Date.now() };
      } catch {
        next[r.address] = cur[r.address] ?? { q: null, at: Date.now() };
      }
    }
    reading = false;
    setShared(QUESTIONS, next);
    cx.notify();
  });
}

// Finished agents put away from the board's Done column (into Idle) until
// they finish again: { address: when dismissed }.
const DISMISSED = "sd-side.dismissed";
export const isDismissed = (r) => (shared(DISMISSED)?.[r.address] ?? 0) >= Date.now() - r.ms;
export function dismiss(rows) {
  const next = { ...(shared(DISMISSED) ?? {}) }, now = Date.now();
  for (const r of rows) next[r.address] = now;
  const keys = Object.keys(next);
  if (keys.length > 200) for (const k of keys.sort((a, b) => next[a] - next[b]).slice(0, keys.length - 200)) delete next[k];
  setShared(DISMISSED, next);
}
