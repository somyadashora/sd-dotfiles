// sd-side: the task list each Claude Code agent keeps (its TaskCreate /
// TaskUpdate tools), read for the agents board and the sidebar. task-data.js
// says where the lists are and how they are read; this file reads them and
// draws them.
//
// Reading: one `sh` per machine (exec's `on`, so a remote space works), every
// 4 s while the window shows, for the Claude Code agents that are working or
// waiting, the focused one, and one whose state changed since it was last
// read (a turn that ended between two reads) — every Claude Code agent while
// the board is on screen. An unchanged list costs a checksum. What was read is shared ("sd-side.tasks"), so the
// sidebar, the board and the picker agree, and kept when Claude Code clears a
// finished list. Nothing runs under `herdr-app check`.
//
// Drawing: on a board card, a bar with a segment per task, done / total, the
// task in progress and the list itself (folded past 8 lines; a task's
// description on a click), after the Plans panel of FBisca/herdr-app-mods. In
// the sidebar, the second line of an agent whose list is not finished (of the
// focused one, finished or not; a waiting one keeps its question there): a
// small bar, done / total and what it is doing now, or does next.
import { div, svg } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { checking, exec, setShared, shared } from "herdr";
import { ICON, LOCAL, alpha, mono, windowHidden } from "./lib.js";
import { SCRIPT, nextEntry, openBlockers, progress, readOutput, stateOf, windowed } from "./task-data.js";

const STORE = "sd-side.tasks";    // address -> { sid, stamp, start, tasks, at, gone, pid }
const LAST = "sd-side.tasks-at";  // when a copy of the mod last began a read
const EVERY = 4000;
const stop = (_e, cx) => cx.stop_propagation();

export const isClaude = (r) => Boolean(r?.agent) && /claude/i.test(`${r.app ?? ""} ${r.program?.key ?? ""}`);
// The list kept for an agent, or null when it has none.
export function tasksOf(r) {
  const e = isClaude(r) ? shared(STORE)?.[r.address] : null;
  return e?.tasks?.length ? e : null;
}

// ---- reading ----
let busy = false;
export function readTasks(cx, snap, board) {
  if (checking() || busy || windowHidden()) return;
  const store = shared(STORE) ?? {};
  const live = new Set(snap.agents.map((r) => r.address));
  const now = Date.now();
  // Read again until a read lands a few seconds into the agent's present
  // state: the last updates of a turn come just before it ends.
  const stale = (r) => store[r.address]?.pid !== r.pid || store[r.address].at < now - r.ms + 3000;
  const want = snap.agents.filter((r) => isClaude(r) && r.kind !== "offline" && r.pid
    && (board || r.kind === "working" || r.kind === "waiting" || r.focused || stale(r)));
  const missing = want.some((r) => store[r.address]?.pid !== r.pid);
  if (now - (shared(LAST) ?? 0) < EVERY - 500 && !missing) return;
  if (!want.length) {
    if (Object.keys(store).some((a) => !live.has(a))) setShared(STORE, keep(store, live));
    return;
  }
  busy = true;
  const byMachine = new Map();
  for (const r of want) {
    if (!byMachine.has(r.machine)) byMachine.set(r.machine, []);
    byMachine.get(r.machine).push(r);
  }
  cx.spawn(async (cx) => {
    setShared(LAST, Date.now());
    const next = keep(shared(STORE) ?? {}, live);
    for (const [machine, rows] of byMachine) {
      const mine = (r) => (next[r.address]?.pid === r.pid ? next[r.address] : null);
      const args = rows.flatMap((r) => [String(r.pid), mine(r)?.stamp ?? "-"]);
      let out = null;
      try {
        const res = await exec("/bin/sh", ["-c", SCRIPT, "sd-side", ...args], { on: machine === LOCAL ? null : machine, timeout: 8000 });
        out = res.code === 0 ? readOutput(res.stdout) : null;
      } catch (_e) {
        out = null;
      }
      if (!out) continue;
      for (const r of rows) {
        const got = out.get(String(r.pid));
        if (!got) continue;
        // No session: kept as such, so it is not asked for again at once.
        const e = nextEntry(mine(r), got) ?? { sid: null, stamp: null, start: null, tasks: [], at: Date.now() };
        next[r.address] = { ...e, pid: r.pid };
      }
    }
    busy = false;
    setShared(STORE, next);
    cx.notify();
  });
}
// The lists of agents that are still there.
function keep(store, live) {
  const out = {};
  for (const [a, e] of Object.entries(store)) if (live.has(a)) out[a] = e;
  return out;
}

// ---- drawing ----
const TIP = {
  done: "done", active: "in progress", blocked: "in progress — the agent waits on you", stopped: "in progress when the agent stopped",
  ready: "ready", waiting: "waits on another task",
};
// ✓ done, ◐ in progress, ■ waiting on you, ◑ stopped, ○ ready, dim ○ waiting
// on another task. Drawn, not typed: a font need not have the shapes.
export function taskGlyph(t, state, ink = null, slot = 12) {
  const box = h_flex().w(slot).h(slot).flex_none().justify_center().items_center();
  const half = (c) => h_flex().size(9).rounded(5).border(1.5).border_color(c).overflow_hidden().child(div().w(4).h_full().bg(c));
  if (state === "done") return box.child(svg(ICON("check")).size(11).flex_none().text_color(ink ?? t.done));
  if (state === "active") return box.child(half(ink ?? t.working));
  if (state === "blocked") return box.child(div().size(7).rounded(2).bg(ink ?? t.blocked));
  if (state === "stopped") return box.child(half(ink ? alpha(ink, 0.6) : t.dim));
  if (state === "ready") return box.child(div().size(9).rounded(5).border(1.5).border_color(ink ?? alpha(t.foreground, 0.75)));
  return box.child(div().size(9).rounded(5).border(1).border_color(ink ? alpha(ink, 0.5) : alpha(t.dim, 0.8)));
}
function segColor(t, state, ink) {
  if (ink) return state === "done" ? ink : state === "active" || state === "blocked" ? alpha(ink, 0.7) : alpha(ink, 0.28);
  return ({ done: t.done, active: t.working, blocked: t.blocked, stopped: alpha(t.working, 0.4),
    ready: alpha(t.muted, 0.45), waiting: alpha(t.dim, 0.3) })[state] ?? alpha(t.dim, 0.3);
}
// A segment per task while they fit (`most`), else one bar: done, then the
// task on hand, then the rest.
export function taskBar(t, states, { h = 4, most = 24, ink = null } = {}) {
  const row = h_flex().w_full().h(h).flex_none().items_center();
  if (states.length <= most) {
    return row.gap(2).children(states.map((s) => div().flex_1().min_w(2).h(h).rounded(h / 2).bg(segColor(t, s, ink))));
  }
  const n = states.length;
  const done = states.filter((s) => s === "done").length;
  const busyN = states.filter((s) => s === "active" || s === "blocked").length;
  const pct = (k) => `${(100 * k) / n}%`;
  return row.rounded(h / 2).overflow_hidden().bg(segColor(t, "waiting", ink))
    .child(div().h(h).w(pct(done)).bg(segColor(t, "done", ink)))
    .when(busyN > 0, (el) => el.child(div().h(h).w(pct(busyN)).bg(segColor(t, states.includes("blocked") ? "blocked" : "active", ink))));
}

function lists(r, e) {
  const byId = new Map(e.tasks.map((x) => [x.id, x]));
  return { byId, states: e.tasks.map((x) => stateOf(x, byId, r.kind)) };
}
// What the agent is on, in its own words while it works (activeForm).
function nowText(r, cur) {
  if (!cur) return null;
  return cur.status === "active" && r.kind === "working" ? cur.form ?? cur.subject : cur.subject;
}

// The sidebar's second line: for an agent whose list is not finished, and for
// the focused one, a small bar, done / total and what it is doing (or does
// next; "all done"). Null for a waiting one (its question has the line) and
// for one with no list.
export function sideTaskLine(t, r, ink = null) {
  const e = r.kind !== "waiting" && r.kind !== "offline" ? tasksOf(r) : null;
  if (!e) return null;
  const p = progress(e.tasks);
  if (p.finished && !r.focused) return null;
  const { states } = lists(r, e);
  const sub = ink ? alpha(ink, 0.72) : t.muted;
  return h_flex().w_full().min_w(0).h(16).gap(6).items_center()
    .child(div().w(32).flex_none().child(taskBar(t, states, { h: 3, most: 8, ink })))
    .child(div().flex_none().font_family(mono()).text_size(10).text_color(sub).child(`${p.done}/${p.total}`))
    .child(div().flex_1().min_w(0).truncate().text_size(11).text_color(sub).child(p.finished ? "all done" : nowText(r, p.current) ?? ""));
}
// The same in words, for a row's tooltip.
export function taskTip(r) {
  const e = tasksOf(r);
  if (!e) return null;
  const p = progress(e.tasks);
  const now = p.finished ? "all done" : nowText(r, p.current);
  return `tasks ${p.done}/${p.total}${now ? `: ${now}` : ""}`;
}

// A board card's task list. `view` keeps, per agent, whether the list is
// open (by default while it works or waits), shown whole, and which task's
// description is out.
export function boardTasks(view, t, r, k) {
  const e = tasksOf(r);
  if (!e) return null;
  const { byId, states } = lists(r, e);
  const p = progress(e.tasks);
  view.taskOpen ??= {};
  view.taskAll ??= {};
  const key = r.address;
  const open = view.taskOpen[key] ?? (k === "working" || k === "waiting");
  const cur = p.finished ? null : p.current;
  const curState = cur ? states[e.tasks.indexOf(cur)] : null;
  const win = windowed(e.tasks, view.taskAll[key] === true);
  const toggle = (map, v) => (_e, cx) => { cx.stop_propagation(); view[map][key] = v; cx.notify(); };
  const fold = (n, label) => h_flex().id(`sd-tk-${key}-${label}`).w_full().h(18).flex_none().pl(18).items_center().cursor_pointer()
    .text_size(10.5).text_color(t.dim).hover((s) => s.text_color(t.foreground))
    .on_mouse_down("left", stop).on_click(toggle("taskAll", true))
    .child(`${n} ${label}`);
  const row = (x) => {
    const i = e.tasks.indexOf(x);
    const s = states[i];
    const id = `${key}#${x.id}`;
    const out = view.taskDesc === id && Boolean(x.description);
    const waits = s === "waiting" ? openBlockers(x, byId) : [];
    return v_flex().w_full().flex_none()
      .child(h_flex().id(`sd-tk-${id}`).w_full().h(20).flex_none().gap(6).items_center().px(2).rounded(5)
        .cursor_pointer().hover((st) => st.bg(t.hover)).tooltip(`#${x.id} · ${TIP[s] ?? s}${x.description ? "  ·  click for its description" : ""}`)
        .on_mouse_down("left", stop)
        .on_click((_e, cx) => { cx.stop_propagation(); view.taskDesc = out ? null : id; cx.notify(); })
        .child(taskGlyph(t, s))
        .child(div().flex_1().min_w(0).truncate().text_size(12)
          .text_color(s === "done" ? t.muted : s === "waiting" ? t.dim : t.foreground)
          .when(s === "active" || s === "blocked", (el) => el.font_medium())
          .child(s === "active" ? x.form ?? x.subject : x.subject))
        .when(waits.length > 0, (el) => el.child(div().flex_none().font_family(mono()).text_size(10).text_color(t.dim)
          .child(`after ${waits.map((w) => `#${w}`).join(" ")}`))))
      .when(out, (el) => el.child(div().w_full().pl(20).pr(4).pb(4).text_size(11.5).text_color(t.muted).child(x.description)));
  };
  return v_flex().id(`sd-tasks-${key}`).w_full().gap(4).on_mouse_down("left", stop).on_click((_e, cx) => cx.stop_propagation())
    .child(h_flex().id(`sd-tkh-${key}`).w_full().h(18).flex_none().gap(8).items_center().cursor_pointer()
      .tooltip(open ? "Fold the task list" : "Show the task list")
      .on_click(toggle("taskOpen", !open))
      .child(div().flex_1().min_w(0).child(taskBar(t, states)))
      .child(div().flex_none().font_family(mono()).text_size(10.5).text_color(p.finished ? t.done : t.muted)
        .child(p.finished ? `${p.total}/${p.total} done` : `${p.done}/${p.total}`))
      .child(svg(ICON(open ? "chevron-down" : "chevron-right")).size(11).flex_none().text_color(t.dim)))
    .when(!open && Boolean(cur), (el) => el.child(h_flex().w_full().min_w(0).h(18).gap(6).items_center()
      .child(taskGlyph(t, curState))
      .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(t.foreground).child(nowText(r, cur) ?? ""))))
    .when(open, (el) => el.child(v_flex().w_full().gap(0)
      .when(win.earlier > 0, (l) => l.child(fold(win.earlier, "earlier")))
      .children(win.shown.map(row))
      .when(win.more > 0, (l) => l.child(fold(win.more, "more")))));
}
