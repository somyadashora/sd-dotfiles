// sd-side — the SD layout's sidebar, (props {role: "board"}) its agents
// board, (props {role: "pick"}) the Go to… picker and (props {role:
// "radio"}) the radio player (radio.js). Soft cards after
// herdr-nightglass (PickleHik3, MIT), in place of Herdr's two lists (Spaces,
// then Agents):
//
//   [✓ All clear        2 working · 1 idle  ▦]   what needs you; ▦ the board
//   [ my-mac ][ vps ][ All ]                    tiles, with more than one machine:
//                                               a machine's goes to its last space
//   ╭ ▣ my-mac               1 waiting · 2 working  + ╮   a card per machine
//   │ ╭ S sd-dotfiles                  ⑂ main ╮      │   a capsule per space
//   │ │ ■ Fix the parser             12m      │      │   a row per terminal
//   │ │ ╭ ⊟ 2 panes ──────────────────╮        │      │   a split tab, boxed
//   │ │ │ ● Write tests             3m │      │      │
//   │ │ │ ○ src                        │      │      │
//   │ ╰──────────────────────────────────╯      │
//   │   + New space                                │
//   ╰──────────────────────────────────────────────╯
//   ═══════════ (drag)                          the split
//   ⌄ TASKS  Fix the parser               3/7   the tab you are in:
//   ╭ ■ Fix the parser          NEEDS YOU ╮     each agent there, with
//   │ ▬▬▬▬▬▬▬▬▬▬──────  3/7 done           │     its whole task list
//   │ ✓ #1 Read the grammar                │     (tasks.js)
//   │ ◐ #2 Writing the parser              │
//   │ ○ #3 Tests                after #2   │
//   ╰──────────────────────────────────────╯
//   [ CPU ▬▬▬▬──── 37%  Memory ▬▬▬▬▬▬── 72% ]  machine-stats, when it runs
//   [ ♪ Artist – Title                 ⏮ ⏯ ⏭ ]  what bin/sd-radio plays, while
//                                               it plays (radio.js); a click
//                                               opens the player
//
// A row: click shows that terminal (and the terminals, from the board or a
// git view), right-click Herdr's tab menu (in a split, the pane menu), hover
// its close button. A capsule's band: click shows the space, right-click its
// menu, hover + (new tab) and × (close; Herdr asks first). The focused row is
// filled with its space's colour; a waiting one is red until you answer it.
// Tabs put away (tab.settle) are left out unless an agent there needs you.
//
// The board (board.js) is the same mod in a second block, a child of the
// work area's stack: every agent in four columns. The ▦ button and Ctrl+b A
// show it over the terminals and take it away again. The picker (pick.js,
// Ctrl+b f / Ctrl+b w) is the same mod again, as a popup.
//
// Task lists are in the Tasks panel under the cards, not on the rows.
//
// agent.next / agent.prev walk the agents in this order (setAgentOrder).
// Machine stats come from Herdr Power Tools' machine-stats (shared
// "machine-stats"), when it runs: nothing is read here. Narrower than 120 px
// (the sidebar button's rail) it is a column of space chips. Data is the
// app's own but the task lists (tasks.js: a 4 s read while the window shows,
// of the agents working, waiting, focused or just changed, all of them while
// the board is up); the other timer is a 30 s redraw for the ages.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, ScrollHandle } from "gpui-base";
import { checking, focused, openOverlay, props, run, setAgentOrder, shared, theme } from "herdr";
import {
  ALL, ICON, LOCAL, OWN, PULSE_MS, STALE_MS, activeView, alpha, boardEnabled, boardShown, countText, counts, dur,
  icon, inkOn, mArg, machineColor, mark, mname, mono, openRow, questionOf, readLocalName, readQuestions, showBoard,
  showTerminals, snapshot,
  spaceColor, tipOf, windowHidden,
} from "./lib.js";
import { renderBoard } from "./board.js";
import { readTasks, taskPanel } from "./tasks.js";
import { initPick, renderPick } from "./pick.js";
import { initRadio, radioLine, renderRadio, watchRadio } from "./radio.js";

const RAIL = 120;
const FOLDS = "folds";   // localStorage: "s:<space>" -> folded
const OPEN = "open";     // localStorage: the machine tile picked, or ALL
const LAST = "last-space"; // localStorage: machine -> the space last shown there
const SPLIT = "split";   // localStorage: the Tasks panel's share of the height
const TFOLD = "tasks-folded";
const SPLIT_DEFAULT = 0.42;
const stop = (_e, cx) => cx.stop_propagation();

// The machine whose space is shown.
const shownOn = (snap, key) => snap.spaces.find((s) => s.active)?.machine === key;

function stored(key, fallback) {
  try {
    const v = JSON.parse(localStorage.getItem(key) ?? "null");
    return v ?? fallback;
  } catch {
    return fallback;
  }
}

export default class SdSide extends View {
  init(p, cx) {
    const role = (p ?? props())?.role;
    this.role = role === "board" || role === "pick" || role === "radio" ? role : "side";
    // This computer's own name for its card, tile and heading (lib.js).
    if (!checking()) readLocalName(cx);
    if (this.role === "pick") return initPick(this, p, cx);
    if (this.role === "radio") return initRadio(this, p, cx);
    this.scroll = ScrollHandle.new();
    this.width = 268;
    this.folds = stored(FOLDS, {});
    this.open = stored(OPEN, ALL);
    this.last = stored(LAST, {});
    this.shownId = null;
    this.height = 600;
    this.share = Math.min(0.8, Math.max(0.15, Number(stored(SPLIT, SPLIT_DEFAULT)) || SPLIT_DEFAULT));
    this.tasksFolded = stored(TFOLD, false) === true;
    this.drag = null;
    this.order = "";
    this.hover = null;
    this.pulseAt = 0;
    if (checking()) return;
    cx.timer.every(30000, (cx) => cx.notify());
    // The board reads what waiting agents ask, while it is on screen.
    this.readAt = 0;
    if (this.role === "board") cx.timer.every(5000, (cx) => this.ask(cx, snapshot()));
    // The task lists: every copy ticks, the first due one reads (tasks.js).
    cx.timer.every(2000, (cx) => readTasks(cx, snapshot(), boardShown()));
    // What the radio plays: read when its state file changes (radio.js).
    if (this.role === "side") watchRadio(this, cx);
  }

  ask(cx, snap) {
    if (checking() || !boardShown() || windowHidden() || Date.now() - this.readAt < 4500) return;
    this.readAt = Date.now();
    readQuestions(cx, snap);
  }

  fold(id, folded, cx) {
    this.folds = { ...stored(FOLDS, {}), [`s:${id}`]: folded };
    localStorage.setItem(FOLDS, JSON.stringify(this.folds));
    cx.notify();
  }

  // A tile picks which cards show; a machine's tile also goes there.
  pick(key, cx) {
    this.open = key;
    localStorage.setItem(OPEN, JSON.stringify(key));
    if (key !== ALL) this.goMachine(key);
    cx.notify();
  }

  // Show a machine: the space last shown there, which brings back its own
  // last tab (the app keeps one per space), else the one where something
  // changed last, else its first. Nothing when it is already shown or has
  // no space. Read at the click, as things are then.
  goMachine(key) {
    const snap = snapshot();
    const m = snap.mBy.get(key);
    if (!m?.spaces.length || shownOn(snap, key)) return false;
    const recent = (s) => Math.max(0, ...s.groups.map((g) => g.tab.changed_at ?? 0));
    const s = m.spaces.find((x) => x.id === this.last[key]) ?? [...m.spaces].sort((a, b) => recent(b) - recent(a))[0];
    run("space.select", { id: s.id });
    if (activeView() !== "main") showTerminals();
    return true;
  }

  // The shown space, remembered per machine for goMachine. With a machine's
  // tile picked, the pick follows the shown space to another machine (an
  // agent opened from the top line, Ctrl+b ;), so its card stays in view.
  follow(snap) {
    const cur = snap.spaces.find((s) => s.active);
    if (!cur || cur.id === this.shownId || checking()) return;
    const first = this.shownId == null;
    this.shownId = cur.id;
    if (this.last[cur.machine] !== cur.id) {
      this.last = { ...stored(LAST, {}), [cur.machine]: cur.id };
      localStorage.setItem(LAST, JSON.stringify(this.last));
    }
    if (!first && this.open !== ALL && this.open !== cur.machine) {
      this.open = cur.machine;
      localStorage.setItem(OPEN, JSON.stringify(cur.machine));
    }
  }

  hovered(id, on, cx) {
    const next = on ? id : this.hover === id ? null : this.hover;
    if (next !== this.hover) {
      this.hover = next;
      cx.notify();
    }
  }

  // A waiting mark pulses for its first PULSE_MS: redraw once when that ends.
  pulse(snap, cx) {
    const young = snap.agents.filter((r) => r.kind === "waiting" && r.ms < PULSE_MS);
    if (!young.length || checking()) return;
    const at = snap.now + PULSE_MS - Math.min(...young.map((r) => r.ms));
    if (at <= this.pulseAt) return;
    this.pulseAt = at;
    cx.spawn(async (cx) => {
      await cx.sleep(Math.max(0, at - Date.now()) + 50);
      cx.notify();
    });
  }

  // ---- parts ----

  boardButton(t, snap) {
    if (!boardEnabled()) return null;
    const on = boardShown();
    const n = snap.attention.filter((r) => r.kind === "waiting").length;
    return h_flex().id("sd-side-board").min_w(26).h(24).flex_none().gap(5).px(n ? 6 : 0).justify_center().items_center().rounded(7)
      .bg(on ? t.raised : alpha(t.foreground, 0)).when(on, (el) => el.shadow_sm())
      .cursor_pointer().hover((s) => s.bg(on ? t.raised : t.hover))
      .tooltip(on ? "Back to the terminals (Ctrl+b A)" : "Every agent on one board (Ctrl+b A)")
      .on_mouse_down("left", stop)
      .on_click((_e, cx) => { cx.stop_propagation(); if (on) showTerminals(); else showBoard(); cx.notify(); })
      .child(svg(OWN("board")).size(13).flex_none().text_color(on ? t.foreground : t.muted))
      .when(n > 0, (el) => el.child(div().px(5).rounded(5).bg(t.blocked).font_family(mono()).text_size(10.5)
        .text_color(inkOn(t.blocked)).child(String(n))));
  }

  // What needs you, on any machine: calm, with the counts; else the agent
  // that has waited longest (then the latest done), "+N" for the others.
  attention(t, snap) {
    const board = this.boardButton(t, snap);
    const base = h_flex().id("sd-side-attention").w_full().h(32).flex_none().gap(8).items_center().rounded(10).text_size(12)
      .on_mouse_down("left", stop);
    const att = snap.attention;
    if (!att.length) {
      const c = countText(counts(snap));
      return base.pl(10).pr(board ? 4 : 10).bg(t.raised).border(1).border_color(t.border)
        .child(svg(ICON("circle-check")).size(14).flex_none().text_color(t.done))
        .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(snap.agents.length ? "All clear" : "No agents"))
        .when(Boolean(c) && this.width >= 232, (el) => el.child(div().flex_none().font_family(mono()).text_size(10.5).text_color(t.muted).child(c)))
        .when(Boolean(board), (el) => el.child(board));
    }
    const r = att[0], more = att.length - 1, waiting = r.kind === "waiting";
    const tint = waiting ? t.blocked : t.done;
    return base.pl(10).pr(board ? 4 : 8).bg(alpha(tint, waiting ? 0.16 : 0.12)).border(1).border_color(alpha(tint, waiting ? 0.45 : 0.35))
      .cursor_pointer().hover((s) => s.bg(alpha(tint, waiting ? 0.24 : 0.18)))
      .tooltip([`${waiting ? "Waiting on you" : "Finished"}: ${r.machineName} › ${r.spaceName}`,
        questionOf(r.address) ?? r.report ?? "", more > 0 ? `${more} more` : "", `terminal ${r.address}`].filter(Boolean).join("  ·  "))
      .on_click(() => openRow(r))
      .child(mark(t, r.kind, r.ms))
      .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(r.title))
      .child(div().flex_none().px(6).py(1).rounded(5).bg(tint).font_family(mono()).text_size(10.5).text_color(inkOn(tint)).child(dur(r.ms)))
      .when(more > 0, (el) => el.child(div().flex_none().font_family(mono()).text_size(10.5).text_color(t.muted).child(`+${more}`)))
      .when(Boolean(board), (el) => el.child(board));
  }

  glyph(t, key, color, size) {
    return h_flex().size(size).flex_none().rounded(Math.round(size * 0.3)).justify_center().items_center().bg(alpha(color, 0.18))
      .child(svg(ICON(key === LOCAL ? "monitor" : "server")).size(Math.round(size * 0.6)).text_color(color));
  }

  light(t, kind) {
    const c = kind === "waiting" ? t.blocked : kind === "done" ? t.done : kind === "working" ? t.working : t.dim;
    return div().absolute().top(6).right(6).size(6).rounded(3).bg(c);
  }

  // With more than one machine: All, then each machine; a click picks what
  // the cards below show. At most three a row.
  tiles(t, snap, keys) {
    if (snap.machines.length < 2) return null;
    const tile = (key, name, color, light, tip) => {
      const on = this.open === key;
      return v_flex().id(`sd-tile-${key}`).flex_1().min_w(0).h(52).relative().items_center().justify_center().gap(4).px(6).rounded(10)
        .bg(on ? t.raised : alpha(t.raised, 0.5)).border(1).border_color(on ? alpha(color, 0.55) : t.border)
        .when(on, (el) => el.shadow_sm()).cursor_pointer().hover((s) => s.bg(t.raised)).tooltip(tip)
        .on_click((_e, cx) => this.pick(key, cx))
        .child(key === ALL
          ? h_flex().size(24).flex_none().rounded(7).justify_center().items_center().bg(alpha(t.foreground, 0.1))
            .child(svg(ICON("layers")).size(14).text_color(t.foreground))
          : this.glyph(t, key, color, 24))
        .child(div().max_w_full().truncate().text_size(11).when(on, (el) => el.font_semibold()).text_color(on ? t.foreground : t.muted).child(name))
        .when(Boolean(light), (el) => el.child(this.light(t, light)));
    };
    const all = snap.machines.find((m) => m.light === "waiting")?.light ?? snap.machines.find((m) => m.light)?.light ?? null;
    const list = [tile(ALL, "All", t.foreground, all, "Every machine"),
      ...snap.machines.map((m) => tile(m.key, m.name, machineColor(t, m.key, keys), m.light,
        [m.name, countText(m.count) || "no agents", m.spaces.length && !shownOn(snap, m.key) ? "a click goes to its last space" : ""].filter(Boolean).join(" · ")))];
    const per = Math.ceil(list.length / Math.ceil(list.length / 3));
    const rows = [];
    for (let i = 0; i < list.length; i += per) rows.push(h_flex().w_full().flex_none().gap(4).children(list.slice(i, i + per)));
    return v_flex().w_full().flex_none().gap(4).children(rows);
  }

  // A terminal: mark, title, how long (× on hover). The focused and the
  // waiting one get a second line: what it asks, else where it is. Its id
  // (t7, what hc takes) is in the tooltip.
  row(t, r, color, inSplit) {
    const id = `sd-row-${r.address}`;
    const hover = this.hover === id;
    const waiting = r.kind === "waiting";
    const on = r.focused;
    const ink = on ? inkOn(color) : t.foreground;
    const sub = on ? alpha(ink, 0.72) : t.muted;
    const now = waiting ? questionOf(r.address) ?? r.report ?? r.dir : [r.dir, r.branch].filter(Boolean).join(" · ");
    const second = Boolean(now) && (on || waiting);
    return v_flex().id(id).w_full().min_w(0).h(second ? 44 : 30).flex_none().justify_center().pl(8).pr(5).rounded(7)
      .bg(on ? color : waiting ? alpha(t.blocked, 0.2) : alpha(t.foreground, 0)).when(on, (el) => el.shadow_sm())
      .cursor_pointer().hover((s) => s.bg(on ? color : waiting ? alpha(t.blocked, 0.28) : t.hover))
      .tooltip(tipOf(r, !second))
      .on_hover((h, cx) => this.hovered(id, h, cx))
      .on_mouse_down("left", stop).on_click((_e, cx) => { cx.stop_propagation(); openRow(r); })
      .on_mouse_down("right", (_e, cx) => {
        cx.stop_propagation();
        openOverlay(inSplit
          ? { mod: "menu", kind: "popup", width: 200, props: { tab: "pane", target: { pane: r.pane, terminal: r.address } } }
          : { mod: "menu", kind: "popup", width: 200, props: { tab: "tab", target: { id: r.tab, space: r.space } } });
      })
      .child(h_flex().w_full().h(20).gap(8).items_center()
        .child(mark(t, r.kind, r.ms))
        .when(!r.agent && Boolean(icon(r.program, 12, sub)) && !r.program?.shell, (el) => el.child(icon(r.program, 12, sub)))
        .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(ink).when(on, (el) => el.font_semibold()).child(r.title))
        .when(r.agent && r.kind !== "offline", (el) => el.child(div().flex_none().font_family(mono()).text_size(10.5).text_color(sub).child(dur(r.ms))))
        .when(hover && r.kind !== "offline", (el) => el.child(h_flex().id(`${id}-x`).size(18).flex_none().justify_center()
          .items_center().rounded(5).bg(on ? alpha(ink, 0.15) : t.raised).hover((s) => s.bg(alpha(t.blocked, 0.3))).tooltip("Close terminal")
          .on_mouse_down("left", stop).on_click((_e, cx) => { cx.stop_propagation(); run("pane.close", { pane: r.pane }); })
          .child(svg(ICON("x")).size(11).text_color(ink)))))
      .when(second, (el) => el.child(div().pl(20).w_full().min_w(0).h(16).overflow_hidden()
        .child(div().w_full().truncate().font_family(mono()).text_size(10.5).text_color(on ? sub : waiting ? t.blocked : t.dim).child(now))));
  }

  // A tab with more than one pane: its rows in one box, "N panes" on top.
  split(t, g, color) {
    const c = t.ansi5 ?? t.accent;
    return v_flex().id(`sd-split-${g.tab.id}`).w_full().flex_none().my(2).rounded(8).border(1).border_color(alpha(c, 0.45))
      .bg(alpha(c, 0.07)).px(2).pb(2).gap(1)
      .child(h_flex().id(`sd-split-h-${g.tab.id}`).w_full().h(18).flex_none().pl(6).gap(6).items_center().cursor_pointer()
        .on_click(() => { run("tab.select", { id: g.tab.id }); if (activeView() !== "main") showTerminals(); })
        .child(svg("mods/pane/split-right.svg").size(11).text_color(c))
        .child(div().flex_1().min_w(0).truncate().text_size(10.5).font_medium().text_color(c)
          .child(g.tab.named ? `${g.tab.name} · ${g.panes} panes` : `${g.panes} panes`))
        .when(Boolean(g.tab.zoomed), (el) => el.child(svg("mods/pane/unzoom.svg").size(11).mr(6).text_color(c))))
      .children(g.rows.map((r) => this.row(t, r, color, true)));
  }

  // A tab with no terminal (a mod's: Files, a browser…): its name.
  modTab(t, s, g) {
    const on = g.tab.active && s.active;
    return h_flex().id(`sd-mtab-${g.tab.id}`).w_full().min_w(0).h(30).flex_none().px(8).gap(8).items_center().rounded(7)
      .bg(on ? t.selected : alpha(t.foreground, 0)).cursor_pointer().hover((st) => st.bg(t.hover)).text_size(12)
      .text_color(on ? t.foreground : t.muted)
      .on_click(() => { run("space.select", { id: s.id }); run("tab.select", { id: g.tab.id }); if (activeView() !== "main") showTerminals(); })
      .on_mouse_down("right", (_e, cx) => {
        cx.stop_propagation();
        openOverlay({ mod: "menu", kind: "popup", width: 200, props: { tab: "tab", target: { id: g.tab.id, space: s.id } } });
      })
      .child(svg(ICON("panel-right")).size(12).text_color(on ? t.foreground : t.muted))
      .child(div().flex_1().min_w(0).truncate().child(String(g.tab.name ?? "Tab")));
  }

  // A space: a band with its initial, name and branch over its rows; red
  // when an agent there waits, green when one has finished.
  capsule(t, s, m, keys) {
    const color = spaceColor(t, s.id, s.order);
    const id = `sd-sp-${s.id}`;
    const hover = this.hover === id;
    const wants = s.rows.some((r) => r.kind === "waiting") ? t.blocked : s.rows.some((r) => r.kind === "done") ? t.done : null;
    const strong = wants === t.blocked;
    const folded = this.folds[`s:${s.id}`] === true;
    const chars = [...String(s.name || "?").trim()];
    const rows = folded ? [] : s.groups.map((g) => (g.rows.length > 1 || (g.rows.length && g.panes > 1) ? this.split(t, g, color)
      : g.rows.length ? this.row(t, g.rows[0], color, false) : this.modTab(t, s, g)));
    const rim = wants ? alpha(wants, strong ? 0.5 : 0.38) : s.active ? alpha(color, 0.55) : t.border;
    const n = s.groups.length;
    return v_flex().id(id).w_full().flex_none().rounded(10).overflow_hidden()
      .bg(wants ? alpha(wants, strong ? 0.12 : 0.08) : t.surface ?? t.raised).border(1).border_color(rim)
      .when(strong || s.active, (el) => el.shadow_sm())
      .child(h_flex().id(`${id}-band`).w_full().h(34).flex_none().pl(6).pr(4).gap(8).items_center()
        .bg(t.raised).cursor_pointer().hover((st) => st.bg(t.hover))
        .on_hover((h, cx) => this.hovered(id, h, cx))
        .tooltip([s.name, s.folder, s.branch && `⑂ ${s.branch}`].filter(Boolean).join(" · "))
        .on_click(() => { run("space.select", { id: s.id }); if (activeView() !== "main") showTerminals(); })
        .on_mouse_down("right", (_e, cx) => {
          cx.stop_propagation();
          openOverlay({ mod: "sheet-side", kind: "popup", width: 216, height: 260, props: { menu: "space", space: s.id } });
        })
        .child(h_flex().size(22).flex_none().rounded(6).justify_center().items_center().bg(color)
          .text_color(inkOn(color)).text_size(12).font_bold()
          .child(chars.length > 1 ? chars[0].toUpperCase() : svg(ICON("folder")).size(12).text_color(inkOn(color))))
        .child(div().flex_shrink(1).min_w(0).truncate().text_size(14).font_bold().text_color(t.foreground).child(s.name))
        .child(div().flex_1())
        .when(!hover && Boolean(s.branch) && m.layout !== "unavailable", (el) => el.child(h_flex().flex_shrink(1).min_w(15).gap(4).items_center()
          .child(svg(ICON("git-branch")).size(11).flex_none().text_color(t.muted))
          .child(div().min_w(0).max_w(81).truncate().font_family(mono()).text_size(10.5).text_color(t.muted).child(s.branch))))
        .when(!hover && folded && n > 0, (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(n === 1 ? "1 tab" : `${n} tabs`)))
        .when(hover && m.layout !== "unavailable", (el) => el
          .child(this.bandButton(t, `${id}-n`, "plus", "New tab here", () => {
            if (!s.active) run("space.select", { id: s.id });
            run("tab.new", { space: s.id });
            if (activeView() !== "main") showTerminals();
          }))
          .child(this.bandButton(t, `${id}-x`, "x", "Close space", () => run("space.close", { id: s.id }))))
        .child(h_flex().id(`${id}-f`).w(16).h(22).flex_none().justify_center().items_center().rounded(5)
          .text_color(t.dim).hover((st) => st.bg(t.hover).text_color(t.foreground))
          .tooltip(folded ? "Unfold" : "Fold").on_mouse_down("left", stop)
          .on_click((_e, cx) => { cx.stop_propagation(); this.fold(s.id, !folded, cx); })
          .child(svg(ICON(folded ? "chevron-right" : "chevron-down")).size(11))))
      .when(rows.length > 0, (el) => el.child(v_flex().w_full().min_w(0).p(3).pt(4).gap(1).children(rows)))
      .when(!folded && s.settled > 0, (el) => el.child(div().px(10).pb(6).text_size(10.5).text_color(t.dim)
        .child(s.settled === 1 ? "1 tab put away" : `${s.settled} tabs put away`)));
  }

  bandButton(t, id, name, tip, act) {
    return h_flex().id(id).size(22).flex_none().justify_center().items_center().rounded(6)
      .text_color(t.muted).hover((s) => s.bg(t.hover).text_color(t.foreground)).tooltip(tip)
      .on_mouse_down("left", stop).on_click((_e, cx) => { cx.stop_propagation(); act(); })
      .child(svg(ICON(name)).size(12));
  }

  // A machine: one tint of its colour around its spaces. Its heading goes
  // there, as its tile does.
  card(t, m, keys, snap) {
    const go = m.spaces.length > 0 && !shownOn(snap, m.key);
    const color = machineColor(t, m.key, keys);
    const summary = m.offline ? "offline" : m.layout === "loading" ? "loading…" : countText(m.count);
    const newSpace = (id, label) => h_flex().id(id).w_full().h(28).flex_none().px(10).gap(8).items_center().rounded(8)
      .text_size(12).text_color(t.muted).cursor_pointer().hover((s) => s.bg(alpha(color, 0.14)).text_color(t.foreground))
      .on_mouse_down("left", stop).on_click((_e, cx) => { cx.stop_propagation(); run("space.new", { machine: mArg(m.key) }); })
      .child(svg(ICON("folder-plus")).size(13)).child(div().truncate().child(label));
    return v_flex().id(`sd-card-${m.key}`).w_full().flex_none().rounded(12).p(4).gap(4)
      .bg(alpha(color, 0.09)).border(1).border_color(alpha(color, 0.36)).opacity(m.offline ? 0.62 : 1)
      .child(h_flex().id(`sd-card-head-${m.key}`).w_full().h(28).flex_none().gap(8).px(6).items_center().rounded(8)
        .when(go, (el) => el.cursor_pointer().hover((s) => s.bg(alpha(color, 0.14))).tooltip(`Go to ${m.name}: its last space`)
          .on_mouse_down("left", stop).on_click((_e, cx) => { cx.stop_propagation(); this.goMachine(m.key); }))
        .child(this.glyph(t, m.key, color, 18))
        .child(div().flex_shrink(1).min_w(0).max_w(150).truncate().text_size(13).font_bold().text_color(t.foreground).child(m.name))
        .child(div().flex_1().min_w(0).truncate().text_right().text_size(11)
          .text_color(m.offline ? t.done : m.count.waiting ? t.blocked : t.muted).child(summary)))
      .children(m.spaces.map((s) => this.capsule(t, s, m, keys)))
      .when(!m.offline, (el) => el.child(newSpace(`sd-new-${m.key}`, m.spaces.length ? "New space" : `New space on ${m.name}`)));
  }

  // Herdr Power Tools' machine-stats, where it runs: the machine of the
  // focused space (or the picked tile), as labelled bars.
  stats(t, snap) {
    const all = shared("machine-stats");
    if (!all?.machines) return null;
    const key = this.open !== ALL && snap.mBy.has(this.open) ? this.open
      : snap.spaces.find((s) => s.id === snap.foc?.space)?.machine ?? LOCAL;
    const s = all.machines[key === LOCAL ? "" : key];
    const fresh = s && typeof s.at === "number" && Date.now() - s.at < STALE_MS ? s : null;
    const bar = (label, v) => {
      if (v == null) return null;
      const n = Math.max(0, Math.min(100, Math.round(v)));
      const fill = n >= 85 ? t.blocked : n >= 60 ? (t.ansi3 ?? t.done) : t.accent;
      return h_flex().h(18).gap(8).items_center().text_size(11)
        .child(div().w(48).flex_none().text_color(t.muted).child(label))
        .child(div().flex_1().h(4).rounded(2).bg(t.hover).child(div().h(4).rounded(2).bg(fill).w(`${n}%`)))
        .child(div().w(34).flex_none().text_right().font_family(mono()).text_size(10.5).text_color(t.foreground).child(`${n}%`));
    };
    return v_flex().id("sd-side-stats").flex_none().mx(8).mt(4).mb(8).px(10).py(8).gap(1).rounded(12)
      .bg(t.raised).border(1).border_color(t.border)
      .child(div().pb(2).text_size(10).font_semibold().text_color(t.dim).child(mname(key).toUpperCase()))
      .when(!fresh, (el) => el.child(div().text_size(10.5).text_color(t.dim).child("reading stats…")))
      .when(Boolean(fresh), (el) => el.children([bar("CPU", fresh.cpu), bar("GPU", fresh.gpu), bar("Memory", fresh.ram), bar("Disk", fresh.disk)].filter(Boolean)));
  }

  // The line between the cards and the Tasks panel: drag it; a double click
  // puts it back.
  divider(t) {
    const on = this.drag != null;
    return h_flex().id("sd-split").w_full().h(9).flex_none().justify_center().items_center().cursor_row_resize()
      .hover((s) => s.bg(alpha(t.foreground, 0.04)))
      .tooltip("Drag to resize the Tasks panel (double-click: back to the default)")
      .on_mouse_down("left", (e, cx) => {
        cx.stop_propagation();
        if (e.click_count >= 2) {
          this.drag = null;
          this.share = SPLIT_DEFAULT;
          localStorage.setItem(SPLIT, JSON.stringify(this.share));
        } else this.drag = { y: e.position.y, share: this.share };
        cx.notify();
      })
      .child(div().w(36).h(3).rounded(2).bg(on ? t.accent : t.border));
  }

  rail(t, snap) {
    const board = this.boardButton(t, snap);
    return v_flex().id("sd-side-rail").size_full().items_center().gap(4).pt(6).overflow_y_scrollbar()
      .when(Boolean(board), (el) => el.child(board).child(div().w(20).h(1).my(2).bg(t.border)))
      .children(snap.spaces.map((s) => {
        const color = spaceColor(t, s.id, s.order);
        const wants = s.rows.some((r) => r.kind === "waiting") ? "waiting" : s.rows.some((r) => r.kind === "done") ? "done" : null;
        return h_flex().id(`sd-r-${s.id}`).size(32).flex_none().relative().items_center().justify_center().rounded(9)
          .when(s.active, (el) => el.bg(t.selected)).hover((st) => st.bg(t.hover)).cursor_pointer()
          .tooltip(s.name).on_click(() => { run("space.select", { id: s.id }); if (activeView() !== "main") showTerminals(); })
          .child(h_flex().size(22).items_center().justify_center().rounded(6).bg(color).text_color(inkOn(color))
            .text_size(11).font_bold().child([...String(s.name || "?")][0].toUpperCase()))
          .when(Boolean(wants), (el) => el.child(div().absolute().top(2).right(2).size(7).rounded_full()
            .bg(wants === "waiting" ? t.blocked : t.done)));
      }));
  }

  render(cx) {
    const t = theme();
    if (this.role === "pick") return renderPick(this, t, cx);
    if (this.role === "radio") return renderRadio(this, t, cx);
    const snap = snapshot();
    this.pulse(snap, cx);
    if (this.role === "board") {
      this.ask(cx, snap);
      return renderBoard(this, t, snap);
    }
    const order = snap.agents.map((r) => r.address).join("\n");
    if (order !== this.order && !checking()) {
      this.order = order;
      setAgentOrder(snap.agents.map((r) => r.address));
    }
    const keys = snap.machines.map((m) => m.key);
    this.follow(snap);
    if (this.open !== ALL && !snap.mBy.has(this.open)) this.open = ALL;
    const root = v_flex().id("sd-side").size_full().min_h(0)
      .on_size_change(({ width, height }, cx) => {
        if (height > 0) this.height = height;
        if (Math.abs(width - this.width) >= 1) {
          this.width = width;
          cx.notify();
        }
      })
      // The split's drag follows the pointer anywhere in the window.
      .on_window_mouse_move((e, cx) => {
        if (!this.drag) return;
        if (e.pressed_button !== "left") {
          this.drag = null;
          cx.notify();
          return;
        }
        const s = Math.min(0.8, Math.max(0.15, this.drag.share - (e.position.y - this.drag.y) / Math.max(1, this.height)));
        if (Math.abs(s - this.share) > 0.002) {
          this.share = s;
          cx.notify();
        }
      })
      .on_window_mouse_up("left", (_e, cx) => {
        if (!this.drag) return;
        this.drag = null;
        localStorage.setItem(SPLIT, JSON.stringify(this.share));
        cx.notify();
      });
    if (this.width < RAIL) return root.child(this.rail(t, snap));
    const shown = snap.machines.filter((m) => (this.open === ALL ? m.spaces.length > 0 || m.key === LOCAL || m.layout !== "ready" : m.key === this.open));
    return root
      .child(v_flex().id("sd-side-body").w_full().flex_1().min_h(0).px(8).pt(6).gap(10).overflow_y_scrollbar().track_scroll(this.scroll)
        .child(this.attention(t, snap))
        .child(this.tiles(t, snap, keys) ?? div())
        .children(shown.map((m) => this.card(t, m, keys, snap)))
        .child(div().h(4).flex_none()))
      .when(!this.tasksFolded, (el) => el.child(this.divider(t)))
      .when(this.tasksFolded, (el) => el.child(div().w_full().h(1).flex_none().mt(4).bg(t.border)))
      .child(div().w_full().flex_none().min_h(0).h(this.tasksFolded ? 28 : `${Math.round(this.share * 1000) / 10}%`)
        .child(taskPanel(this, t, snap, this.tasksFolded, (cx) => {
          this.tasksFolded = !this.tasksFolded;
          localStorage.setItem(TFOLD, JSON.stringify(this.tasksFolded));
          cx.notify();
        })))
      .child(this.stats(t, snap) ?? div())
      .child(radioLine(this, t) ?? div());
  }
}
