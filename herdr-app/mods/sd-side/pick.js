// sd-side's picker (props {role: "pick"}, a popup; Ctrl+b f and Ctrl+b w):
// go to any terminal on any machine. Herdr's own picker lists tabs by their
// stored name, which for a tab nobody renamed is its position ("1", "2"),
// and names only agents beside it. This one has a line per terminal, named
// as the tab bar and the sidebar name it — the tab's name when someone gave
// it one, else the agent's live title, the program, a shell's folder — with
// the program beside it, its state, and where it runs:
//
//   Go to…                                       14 terminals · 4 spaces  Esc
//   [⌕ type to filter                                                        ]
//   S sd-dotfiles                                                   ⑂ main
//     ■ Fix the parser          claude   Do you want to apply this edit?   4m
//     ● Write tests             codex    ⑂ main                            12m
//     ○ src                     zsh      ~/src/sd-dotfiles
//   + New tab · + New space · + New space on vps
//
// Typing filters on everything a line says, and on the tab, space, machine,
// state ("waiting", "needs you", "done") and the terminal's id; every word
// must match, a hit in the title ranks first. ↑/↓ (Ctrl+n / Ctrl+p) move,
// Enter goes, Esc closes. Going brings the terminals back over the agents
// board or a git view, as a sidebar row does. Tabs put away are listed too.

import { div, svg } from "gpui-kit";
import { v_flex, h_flex, Input, InputState, ScrollHandle } from "gpui-base";
import { checking, closeOverlay, props, run } from "herdr";
import {
  ICON, LOCAL, activeView, alpha, dur, icon, inkOn, mArg, machineColor, mark, mono, openRow, questionOf,
  showTerminals, snapshot, spaceColor,
} from "./lib.js";

const STATE = { waiting: "waiting needs you blocked", working: "working busy", done: "done finished", idle: "idle", offline: "offline unreachable" };

// The local machine shows its own name (lib.js localName), and is still
// found by the words Herdr calls it.
const here = (m) => (m.key === LOCAL ? "this computer" : "");

export function initPick(view, p, cx) {
  view.overlay = (p ?? props())?.overlay;
  view.filter = "";
  view.at = null;
  view.list = ScrollHandle.new();
  view.input = InputState.new({ placeholder: "Go to a terminal: title, program, space, folder, branch…" });
  view.input.on("change", (_e, cx) => {
    view.filter = view.input.value();
    view.at = 0;
    view.list.scroll_to_item(0);
    cx.notify();
  });
  view.input.on("submit", (_e, cx) => go(view, view.picks?.[view.at], cx));
  view.handle = cx.focus_handle();
  if (checking()) return;
  view.input.focus();
  // The popup takes the keyboard a beat after it opens (Herdr's picker does the same).
  cx.timer.after(600, () => view.input.focus());
}

function close(view) {
  if (view.overlay != null) closeOverlay(view.overlay);
}

function go(view, e, _cx) {
  if (!e) return;
  close(view);
  if (e.kind === "pane") return openRow(e.r);
  if (e.kind === "tab") {
    run("space.select", { id: e.s.id });
    run("tab.select", { id: e.g.tab.id });
  } else if (e.kind === "new-tab") run("tab.new");
  else if (e.kind === "new-space") run("space.new", { machine: mArg(e.machine) });
  if ((e.kind === "tab" || e.kind === "new-tab") && activeView() !== "main") showTerminals();
}

// Every line, in the sidebar's order: machines, their spaces, each tab's
// terminals (a tab with none — a mod's — is one line with its name).
function entries(snap) {
  const out = [];
  const many = snap.machines.filter((m) => m.spaces.length).length > 1;
  for (const m of snap.machines) {
    for (const s of m.spaces) {
      out.push({ kind: "head", m, s, many });
      for (const g of s.groups) {
        const split = g.rows.length > 1 || (g.rows.length && g.panes > 1);
        if (!g.rows.length) {
          out.push({ kind: "tab", m, s, g, title: g.tab.name, hay: [g.tab.name, s.name, m.name, here(m), "tab"] });
          continue;
        }
        for (const r of g.rows) {
          const prog = r.program?.name ?? "";
          out.push({
            kind: "pane", m, s, g, r, split, title: r.title, prog: prog && prog !== r.title ? prog : "",
            hay: [r.title, prog, g.tab.named ? g.tab.name : "", s.name, m.name, here(m), r.cwd, r.branch, r.address,
              STATE[r.kind] ?? "", r.settled ? "put away" : "", r.agent ? questionOf(r.address) ?? "" : ""],
          });
        }
      }
    }
  }
  return out;
}

// The filter: every word somewhere on the line; a hit in the title first,
// then the program, then the rest, else as listed.
function filtered(all, text) {
  const words = text.toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return all;
  const rank = (e) => {
    const title = e.title.toLowerCase();
    if (title.startsWith(words[0])) return 0;
    if (words.every((w) => title.includes(w))) return 1;
    if (e.prog && e.prog.toLowerCase().includes(words[0])) return 2;
    return 3;
  };
  return all
    .filter((e) => e.kind !== "head")
    .map((e, i) => ({ e, i, hay: e.hay.filter(Boolean).join(" ").toLowerCase() }))
    .filter(({ hay }) => words.every((w) => hay.includes(w)))
    .map((x) => ({ ...x, k: rank(x.e) }))
    .sort((a, b) => a.k - b.k || a.i - b.i)
    .map((x) => x.e);
}

function move(view, by, cx) {
  const n = view.picks?.length ?? 0;
  if (!n) return;
  view.at = (view.at + by + n) % n;
  // The list's children: the lines shown, then (unfiltered) one row of adders.
  const child = view.shown.indexOf(view.picks[view.at]);
  view.list.scroll_to_item(child >= 0 ? child : view.shown.length);
  cx.notify();
}

function head(t, e, keys) {
  const color = spaceColor(t, e.s.id, e.s.order);
  return h_flex().id(`sd-pk-h-${e.s.id}`).w_full().h(28).flex_none().px(10).pt(6).gap(8).items_center().text_size(11.5)
    .child(h_flex().size(18).flex_none().rounded(5).justify_center().items_center().bg(color).text_size(10.5).font_bold()
      .text_color(inkOn(color)).child(([...String(e.s.name ?? "?")][0] ?? "?").toUpperCase()))
    .when(e.many, (el) => el.child(div().flex_none().max_w(140).truncate().font_medium()
      .text_color(machineColor(t, e.m.key, keys)).child(`${e.m.name} ›`)))
    .child(div().flex_1().min_w(0).truncate().font_semibold().text_color(t.muted).child(e.s.name ?? ""))
    .when(Boolean(e.s.branch), (el) => el.child(div().flex_none().max_w(160).truncate().font_family(mono()).text_size(10.5)
      .text_color(t.dim).child(`⑂ ${e.s.branch}`)));
}

function line(view, t, e, on, flat, keys) {
  const color = spaceColor(t, e.s.id, e.s.order);
  const r = e.r;
  const waiting = r?.kind === "waiting";
  const here = r ? r.focused : e.g.tab.active && e.s.active;
  const q = waiting ? questionOf(r.address) ?? r.report : null;
  const where = r ? q ?? [r.branch && `⑂ ${r.branch}`, r.dir].filter(Boolean).join("  ") : "tab";
  const place = flat ? [e.many ? e.m.name : "", e.s.name].filter(Boolean).join(" › ") : "";
  return h_flex().id(`sd-pk-${r ? r.address : e.g.tab.id}`).w_full().h(32).flex_none().pl(on ? 7 : 10).pr(10).gap(8)
    .items_center().rounded(7).cursor_pointer()
    .bg(on ? t.selected : alpha(t.foreground, 0)).when(on, (el) => el.border_l(3).border_color(color))
    .hover((s) => s.bg(on ? t.selected : t.hover))
    .on_click((_e, cx) => go(view, e, cx))
    .child(div().w(flat ? 0 : 10).flex_none())
    .child(r ? mark(t, r.kind, Infinity) : svg(ICON("layers")).size(12).flex_none().text_color(t.dim))
    .when(Boolean(r && e.split), (el) => el.child(svg("mods/pane/split-right.svg").size(11).flex_none().text_color(t.dim)))
    .when(Boolean(r && icon(r.program, 13, t.muted)), (el) => el.child(icon(r.program, 13, t.muted)))
    .child(div().flex_none().max_w(260).truncate().text_size(13).text_color(r?.settled ? t.muted : t.foreground)
      .when(here, (d) => d.font_semibold()).child(e.title))
    .when(Boolean(e.prog), (el) => el.child(div().flex_none().max_w(110).truncate().font_family(mono()).text_size(11)
      .text_color(t.muted).child(e.prog)))
    .when(Boolean(place), (el) => el.child(div().flex_none().max_w(160).truncate().text_size(11).text_color(color).child(place)))
    .child(div().flex_1().min_w(0).truncate().text_size(11).text_color(waiting ? t.blocked : t.dim)
      .when(!waiting, (d) => d.font_family(mono()).text_size(10.5)).child(where || ""))
    .when(Boolean(r?.settled), (el) => el.child(div().flex_none().text_size(10.5).text_color(t.dim).child("put away")))
    .when(Boolean(r?.agent && r.kind !== "offline"), (el) => el.child(div().flex_none().font_family(mono()).text_size(10.5)
      .text_color(waiting ? t.blocked : r.kind === "done" ? t.done : t.muted).child(dur(r.ms))));
}

function adder(view, t, e, on) {
  const label = e.kind === "new-tab" ? "New tab" : e.machine === LOCAL ? "New space" : `New space on ${e.name}`;
  return h_flex().id(`sd-pk-${e.kind}-${e.machine ?? ""}`).h(28).flex_none().px(10).gap(6).items_center().rounded(7)
    .text_size(12).text_color(on ? t.foreground : t.muted).cursor_pointer()
    .bg(on ? t.selected : alpha(t.foreground, 0)).hover((s) => s.bg(on ? t.selected : t.hover))
    .on_click((_e, cx) => go(view, e, cx))
    .child(svg(ICON("plus")).size(12).text_color(t.dim))
    .child(label);
}

export function renderPick(view, t, cx) {
  const snap = snapshot({ all: true });
  const keys = snap.machines.map((m) => m.key);
  const all = entries(snap);
  const flat = Boolean(view.filter.trim());
  const shown = filtered(all, view.filter);
  const adders = flat ? [] : [
    { kind: "new-tab" },
    ...snap.machines.filter((m) => m.layout === "ready").map((m) => ({ kind: "new-space", machine: m.key, name: m.name })),
  ];
  const picks = [...shown.filter((e) => e.kind !== "head"), ...adders];
  view.shown = shown;
  view.picks = picks;
  if (view.at === null) view.at = Math.max(0, picks.findIndex((e) => e.r?.focused));
  view.at = Math.min(Math.max(0, view.at), Math.max(0, picks.length - 1));
  const sel = picks[view.at];
  const terms = all.filter((e) => e.kind === "pane").length;
  const spacesN = snap.spaces.length;

  return v_flex().id("sd-pick").track_focus(view.handle).size_full().min_h(0).p(14).gap(10).bg(t.popover).text_size(13)
    .on_key_down((e, cx) => {
      const k = e.key, ctl = e.modifiers?.control;
      if (k === "escape") return close(view);
      if (k === "down" || (ctl && (k === "n" || k === "j"))) move(view, 1, cx);
      else if (k === "up" || (ctl && (k === "p" || k === "k"))) move(view, -1, cx);
      else return;
      cx.stop_propagation();
    })
    .child(h_flex().w_full().gap(8).items_center()
      .child(div().flex_1().text_size(15).font_semibold().text_color(t.foreground).child("Go to…"))
      .child(div().font_family(mono()).text_size(10.5).text_color(t.dim)
        .child(`${terms} terminal${terms === 1 ? "" : "s"} · ${spacesN} space${spacesN === 1 ? "" : "s"}`))
      .child(div().id("sd-pk-esc").px(6).py(2).rounded(5).text_size(11).text_color(t.dim).cursor_pointer()
        .hover((s) => s.bg(t.hover).text_color(t.foreground)).on_click(() => close(view)).child("Esc")))
    .child(h_flex().h(36).flex_none().px(10).gap(8).items_center().rounded(9).border_1().border_color(t.accent).bg(t.background)
      .child(svg(ICON("search")).size(15).text_color(t.dim))
      .child(Input.new(view.input).flex_1().h_full().text_size(12.8).text_color(t.foreground)))
    .child(v_flex().id("sd-pk-list").w_full().flex_1().min_h(0).gap(1).overflow_y_scrollbar().track_scroll(view.list)
      .children(shown.map((e) => (e.kind === "head" ? head(t, e, keys) : line(view, t, e, e === sel, flat, keys))))
      .when(flat && !shown.length, (el) => el.child(div().px(10).py(12).text_size(12).text_color(t.dim)
        .child(`Nothing matches “${view.filter.trim()}”.`)))
      .when(adders.length > 0, (el) => el.child(h_flex().w_full().mt(6).pt(6).gap(4).flex_wrap().border_t(1).border_color(t.border)
        .children(adders.map((a) => adder(view, t, a, a === sel))))))
    .child(div().flex_none().text_size(10.5).text_color(t.dim)
      .child("↑↓ or Ctrl+n/p move · Enter go · Esc close · every word must match"));
}
