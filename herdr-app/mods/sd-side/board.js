// sd-side's agents board: every agent on every machine in four columns —
// Needs you, Working, Done, Idle — shown in the work area in place of the
// terminals (the sidebar's ▦ button, Ctrl+b A; again, or opening an agent,
// goes back). A waiting card quotes what the agent asks (lib.js
// readQuestions, only while the board shows); a finished one can be
// dismissed into Idle until it finishes again. A Claude Code agent's card
// carries its task list (tasks.js). After the board of
// herdr-nightglass (PickleHik3, MIT), itself after jkuepker/herdr-layouts
// (MIT), on Herdr's own agent states.
import { div, svg } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { ALL, ICON, LOCAL, alpha, countText, counts, dismiss, dur, icon, inkOn, isDismissed, machineColor, mark, mono, openRow, questionOf, showTerminals } from "./lib.js";
import { boardTasks } from "./tasks.js";

const COLS = ["waiting", "working", "done", "idle"];
const LABEL = { waiting: "Needs you", working: "Working", done: "Done", idle: "Idle" };
const tone = (t, k) => ({ waiting: t.blocked, working: t.working, done: t.done, idle: t.idle ?? t.dim })[k];
const stop = (_e, cx) => cx.stop_propagation();

// The agents by column: the longest waiting first (the next move), the
// latest change first elsewhere. A dismissed finished one counts as idle;
// an unreachable machine's agents keep their last state, dimmed.
export function columns(snap, filter) {
  const cols = { waiting: [], working: [], done: [], idle: [] };
  for (const r of snap.agents) {
    if (filter !== ALL && r.machine !== filter) continue;
    let k = COLS.includes(r.status) ? r.status : "idle";
    if (k === "done" && isDismissed(r)) k = "idle";
    cols[k].push(r);
  }
  cols.waiting.sort((a, b) => b.ms - a.ms);
  for (const k of ["working", "done", "idle"]) cols[k].sort((a, b) => a.ms - b.ms);
  return cols;
}

const when = (r, k) => (k === "waiting" ? `waiting ${dur(r.ms)}` : k === "working" ? dur(r.ms) : k === "done" ? `done ${dur(r.ms)} ago` : `idle ${dur(r.ms)}`);

function button(t, id, label, primary, tint, act) {
  return h_flex().id(id).h(26).flex_none().px(10).items_center().rounded(7).text_size(12).font_medium().cursor_pointer()
    .bg(primary ? tint : t.hover).text_color(primary ? inkOn(tint) : t.foreground)
    .hover((s) => s.bg(primary ? alpha(tint, 0.85) : t.selected))
    .on_mouse_down("left", stop).on_click((_e, cx) => { cx.stop_propagation(); act(); cx.notify(); })
    .child(label);
}

function card(view, t, r, k, many, keys) {
  const tint = tone(t, k);
  const waiting = k === "waiting";
  const offline = r.kind === "offline";
  const q = waiting ? questionOf(r.address) : null;
  const where = [r.branch, r.dir].filter(Boolean).join(" · ");
  const mc = machineColor(t, r.machine, keys);
  const tasks = boardTasks(view, t, r, k);
  return h_flex().id(`sd-bc-${r.address}`).w_full().flex_none().items_stretch().rounded(10).overflow_hidden()
    .bg(waiting ? alpha(tint, 0.1) : t.raised).border(1).border_color(waiting ? alpha(tint, 0.38) : t.border)
    .opacity(offline ? 0.6 : 1).cursor_pointer().hover((s) => s.bg(waiting ? alpha(tint, 0.16) : t.hover))
    .tooltip(offline ? `${r.machineName} is unreachable: its last known state` : `Open  ·  terminal ${r.address}`)
    .on_click(() => openRow(r))
    .child(div().w(3).flex_none().bg(tint))
    .child(v_flex().flex_1().min_w(0).px(10).py(9).gap(5)
      .child(h_flex().w_full().gap(6).items_center().text_size(11).text_color(t.muted)
        .when(many, (el) => el
          .child(h_flex().size(18).flex_none().rounded(5).justify_center().items_center().bg(alpha(mc, 0.18))
            .child(svg(ICON(r.machine === LOCAL ? "monitor" : "server")).size(11).text_color(mc)))
          .child(div().flex_none().max_w(110).truncate().font_medium().text_color(t.foreground).child(r.machineName)))
        .child(div().flex_1().min_w(0).truncate().child(r.spaceName ?? ""))
        .child(div().flex_none().font_family(mono()).text_size(10.5).text_color(waiting ? tint : t.muted).child(when(r, k))))
      .child(div().w_full().min_w(0).truncate().text_size(13).font_semibold().text_color(t.foreground).child(r.title))
      .when(waiting, (el) => el.child(v_flex().w_full().px(8).py(6).gap(2).rounded(7).bg(alpha(tint, 0.1))
        .child(div().font_family(mono()).text_size(10).font_semibold().text_color(tint).child("ASKS YOU"))
        .child(div().w_full().min_w(0).text_size(12).text_color(q ? t.foreground : t.muted).child(q ?? r.report ?? "reading its screen…"))))
      .when(!waiting && Boolean(r.report), (el) => el.child(div().w_full().min_w(0).truncate().text_size(12).text_color(t.muted).child(r.report)))
      .when(Boolean(tasks), (el) => el.child(tasks))
      .when(Boolean(where), (el) => el.child(div().w_full().min_w(0).truncate().font_family(mono()).text_size(10.5).text_color(t.dim).child(where)))
      .child(h_flex().w_full().gap(6).pt(2).items_center()
        .child(button(t, `sd-bo-${r.address}`, waiting ? "Answer" : "Open", waiting, tint, () => openRow(r)))
        .when(k === "done", (el) => el.child(button(t, `sd-bd-${r.address}`, "Dismiss", false, tint, () => dismiss([r]))))
        .child(div().flex_1())
        .when(Boolean(icon(r.program, 14, t.muted)), (el) => el.child(icon(r.program, 14, t.muted)))
        .when(Boolean(r.program?.name), (el) => el.child(div().flex_none().max_w(96).truncate().text_size(11)
          .text_color(t.muted).child(r.program.name)))));
}

function column(view, t, k, rows, many, keys) {
  const tint = tone(t, k);
  const hot = k === "waiting" && rows.length > 0;
  return v_flex().id(`sd-bcol-${k}`).flex_1().min_w(0).h_full().gap(8).p(8).rounded(16)
    .bg(t.chrome ?? t.raised).border(1).border_color(t.border).shadow_sm()
    .child(h_flex().w_full().h(26).flex_none().px(4).gap(8).items_center()
      .child(mark(t, k))
      .child(div().font_family(mono()).text_size(11).font_semibold().text_color(t.foreground).child(LABEL[k].toUpperCase()))
      .child(div().px(5).rounded(5).bg(hot ? tint : t.hover).font_family(mono()).text_size(10.5)
        .text_color(hot ? inkOn(tint) : t.muted).child(String(rows.length)))
      .child(div().flex_1())
      .when(k === "done" && rows.length > 1, (el) => el.child(button(t, "sd-bd-all", "Dismiss all", false, tint, () => dismiss(rows)))))
    .child(v_flex().id(`sd-bcl-${k}`).w_full().flex_1().min_h(0).gap(8).overflow_y_scroll()
      .children(rows.map((r) => card(view, t, r, k, many, keys)))
      .when(!rows.length, (el) => el.child(div().w_full().py(18).text_center().text_size(12).text_color(t.dim)
        .child(k === "waiting" ? "Nothing needs you" : "None"))));
}

// All, then each machine with agents: a click filters the columns.
function chips(view, t, snap, keys) {
  const f = view.boardFilter ?? ALL;
  const chip = (key, label, color) => {
    const on = f === key;
    const rows = snap.agents.filter((r) => key === ALL || r.machine === key);
    return h_flex().id(`sd-bf-${key}`).h(26).flex_none().px(10).gap(6).items_center().rounded(13).cursor_pointer()
      .bg(on ? t.raised : t.hover).border(1).border_color(on ? alpha(color, 0.6) : t.border)
      .hover((s) => s.bg(t.raised))
      .on_click((_e, cx) => { view.boardFilter = key; cx.notify(); })
      .child(div().text_size(12).font_medium().text_color(on ? t.foreground : t.muted).child(label))
      .child(div().font_family(mono()).text_size(10.5).text_color(t.dim).child(String(rows.length)))
      .when(rows.some((r) => r.kind === "waiting"), (el) => el.child(div().size(6).flex_none().rounded(3).bg(t.blocked)));
  };
  const with_ = snap.machines.filter((m) => snap.agents.some((r) => r.machine === m.key));
  if (with_.length < 2) return [];
  return [chip(ALL, "All", t.foreground), ...with_.map((m) => chip(m.key, m.name, machineColor(t, m.key, keys)))];
}

export function renderBoard(view, t, snap) {
  const keys = snap.machines.map((m) => m.key);
  if (view.boardFilter && view.boardFilter !== ALL && !snap.mBy.has(view.boardFilter)) view.boardFilter = ALL;
  const filter = view.boardFilter ?? ALL;
  const cols = columns(snap, filter);
  const many = snap.machines.filter((m) => m.spaces.length > 0).length > 1;
  const summary = countText(counts(snap)) || "no agents";
  return v_flex().id("sd-board").size_full().p(10).gap(10)
    .child(h_flex().w_full().h(30).flex_none().gap(8).items_center()
      .child(svg("mods/sd-side/board.svg").size(16).flex_none().text_color(t.accent))
      .child(div().flex_none().text_size(15).font_bold().text_color(t.foreground).child("Agents"))
      .child(div().flex_none().font_family(mono()).text_size(11).text_color(t.muted).child(summary))
      .child(h_flex().id("sd-bchips").flex_1().min_w(0).gap(6).justify_end().items_center().overflow_x_scroll().children(chips(view, t, snap, keys)))
      .child(button(t, "sd-board-back", "Terminals", false, t.accent, () => showTerminals())))
    // A plain flex row: h_flex centres its children, which would shrink
    // each column to its header.
    .child(div().flex().flex_row().w_full().flex_1().min_h(0).gap(10)
      .children(COLS.map((k) => column(view, t, k, cols[k], many, keys))));
}
