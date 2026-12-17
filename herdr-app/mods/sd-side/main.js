// sd-side — the SD layout's sidebar list: every machine, its spaces, each
// space's tabs and the panes in them, as ONE indented tree, with the agents
// in it where they run. After herdr-nightglass (PickleHik3, MIT): one list
// instead of Herdr's two (Spaces, then Agents), a line on top that says what
// needs you, machine stats at the bottom; and after the LCARS layout of
// jkuepker/herdr-layouts (MIT): each space a slab FILLED with its colour, the
// shown one in full, the rest a filled chip. The guides are nvim-tree's
// indent markers (`│ ├ └`), drawn as lines so they meet whatever the font.
//
//   machine                    only when there is more than one
//   ├ ■ space    ⑂ branch  ●   click: show it · chevron: fold · right: its menu
//   │ ├ 1 tab        3 panes   click: show it · right: rename / close
//   │ │ ├ ● claude  Fix the …  12m   click: focus that pane · right: its menu
//   │ │ └ zsh       ~/src
//   │ └ 2 tab · nvim           a tab with one pane is one row
//
// What is unfolded: the shown space, a space with an agent that needs you or
// has finished, the active tab and a tab with an agent in it; a click on a
// chevron overrides that and is kept (localStorage). Tabs put away
// (tab.settle) are left out unless an agent there needs you.
//
// agent.next / agent.prev walk the agents in this order (setAgentOrder).
// Machine stats come from Herdr Power Tools' machine-stats (shared
// "machine-stats"), when it runs: nothing is read here.
//
// Narrower than 120 px (the sidebar button's rail) it is a column of space
// chips. Data is the app's own (spaces(), panes(), agents()): no exec, no
// timer but a 30 s redraw for the ages.

import { View, div, svg, image } from "gpui-kit";
import { v_flex, h_flex, ScrollHandle } from "gpui-base";
import { agents, checking, focused, machines, openOverlay, panes, run, setAgentOrder, shared, spaces, theme } from "herdr";

const ICON = (name) => `mods/workspace-chrome/${name}.svg`;
const G = 14;            // one indent column
const H = { machine: 28, space: 32, tab: 26, pane: 24 };
const RAIL = 120;        // narrower than this: chips only
const STALE_MS = 3 * 60 * 1000;
const FOLDS = "folds";   // localStorage: "s:<space>" / "t:<tab>" / "m:<machine>" -> folded

// Space colours as Herdr's own sidebar stores them (shared "space.colors":
// a theme token such as "ansi6", or #rrggbb); else one by position. No red:
// red is "needs you".
const CYCLE = ["ansi5", "ansi4", "ansi6", "ansi2", "ansi3"];
const URGENCY = { blocked: 4, done: 3, working: 2, idle: 1 };

const hex6 = (c) => typeof c === "string" && /^#[0-9a-f]{6}$/i.test(c);
function luminance(c) {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(c.slice(i, i + 2), 16) / 255)
    .map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
// Text on a filled colour: near-black or white, whichever reads better.
const inkOn = (fill) => (hex6(fill) && (luminance(fill) + 0.05) / 0.05 >= 1.05 / (luminance(fill) + 0.05) ? "#1b1724" : "#ffffff");
// #rrggbb at an opacity; anything else as it is.
const alpha = (c, a) => (hex6(c) ? c + Math.round(a * 255).toString(16).padStart(2, "0") : c);

function age(ms) {
  if (ms == null || !Number.isFinite(ms) || ms < 0) return "";
  const m = Math.floor(ms / 60000);
  if (m < 1) return "now";
  if (m < 60) return `${m}m`;
  const h = Math.floor(m / 60);
  return h < 24 ? `${h}h` : `${Math.floor(h / 24)}d`;
}

const base = (path) => {
  if (!path) return "";
  const p = String(path).replace(/\/+$/, "");
  return p === "" ? "/" : p.split("/").pop() || p;
};

function folds() {
  try {
    const v = JSON.parse(localStorage.getItem(FOLDS) ?? "{}");
    return v && typeof v === "object" && !Array.isArray(v) ? v : {};
  } catch {
    return {};
  }
}

function icon(program, size, t) {
  if (!program?.icon) return null;
  return program.tint ? svg(program.icon).size(size).flex_none().text_color(t.muted) : image(program.icon).size(size).flex_none();
}

// The status marks: needs you a red square that pulses, working the app's
// spinner, done a gold dot, idle a ring, nothing an empty slot.
function mark(t, status) {
  const slot = h_flex().w(14).flex_none().items_center().justify_center();
  if (status === "blocked") return slot.child(div().size(7).rounded(2).bg(t.blocked).loop("opacity", { from: 0.35, to: 1, period: 900 }));
  if (status === "working") return slot.child(svg(ICON("spinner")).size(12).text_color(t.working).spin(900));
  if (status === "done") return slot.child(div().size(7).rounded_full().bg(t.done));
  if (status === "idle") return slot.child(div().size(7).rounded_full().border(1.5).border_color(t.idle ?? t.dim));
  return slot;
}

function top(a, b) {
  return (URGENCY[b] ?? 0) > (URGENCY[a] ?? 0) ? b : a;
}

export default class SdSide extends View {
  init(_props, cx) {
    this.scroll = ScrollHandle.new();
    this.width = 268;
    this.folds = folds();
    this.order = "";
    if (checking()) return;
    cx.timer.every(30000, (cx) => cx.notify());
  }

  fold(key, folded, cx) {
    this.folds = { ...folds(), [key]: folded };
    localStorage.setItem(FOLDS, JSON.stringify(this.folds));
    cx.notify();
  }

  // Folded: as the person last chose, else by what is in it.
  folded(key, auto) {
    const v = this.folds[key];
    return typeof v === "boolean" ? v : auto;
  }

  colorOf(t, s, i) {
    const chosen = (shared("space.colors") ?? {})[s.id];
    const c = hex6(chosen) ? chosen : t[chosen] ?? t[CYCLE[i % CYCLE.length]] ?? t.accent;
    return hex6(c) ? c : t.accent;
  }

  // The tree, flattened into rows, each with the guides it draws: for every
  // ancestor whether its line goes on, then the row's own connector.
  rows(t) {
    const sp = spaces();
    const ps = panes();
    const byAgent = new Map(agents().map((a) => [a.pane, a]));
    const ms = machines();
    const keys = [...new Set([null, ...ms.map((m) => m.name ?? null), ...sp.map((s) => s.machine ?? null)])];
    const groups = keys.map((m) => ({ m, spaces: sp.filter((s) => (s.machine ?? null) === m) }))
      .filter((g) => g.spaces.length > 0 || (g.m !== null && ms.some((x) => x.name === g.m)));
    const headers = groups.length > 1;
    const out = [];
    const order = [];
    groups.forEach((g, gi) => {
      const state = ms.find((x) => (x.name ?? null) === g.m)?.layout ?? "ready";
      const mguides = headers ? [gi < groups.length - 1] : [];
      const mFolded = headers && this.folded(`m:${g.m ?? ""}`, false);
      if (headers) out.push({ kind: "machine", m: g.m, state, spaces: g.spaces, folded: mFolded, guides: [], last: gi === groups.length - 1 });
      if (mFolded) return;
      g.spaces.forEach((s, si) => {
        const color = this.colorOf(t, s, sp.indexOf(s));
        const sLast = si === g.spaces.length - 1;
        const tabs = s.tabs.filter((c) => !c.settled || c.status === "blocked" || c.active);
        const put = s.tabs.length - tabs.length;
        const sFolded = this.folded(`s:${s.id}`, !(s.active || s.status === "blocked" || s.status === "done"));
        out.push({ kind: "space", s, color, folded: sFolded, guides: mguides, last: sLast, depth: headers ? 1 : 0, put });
        const inSpace = ps.filter((p) => s.tabs.some((c) => c.id === p.tab));
        // The agent order follows the tree, folded or not.
        for (const c of s.tabs) for (const p of inSpace) if (p.tab === c.id && p.status && p.terminal) order.push(p.terminal);
        if (sFolded) return;
        const sguides = [...mguides, !sLast];
        tabs.forEach((c, ci) => {
          const cLast = ci === tabs.length - 1 && put === 0;
          const own = inSpace.filter((p) => p.tab === c.id);
          const tFolded = own.length > 1 && this.folded(`t:${c.id}`, !(c.active || own.some((p) => p.status)));
          out.push({ kind: "tab", s, c, own, color, folded: tFolded, guides: sguides, last: cLast, agent: own.length === 1 ? byAgent.get(own[0].pane) : null });
          if (own.length < 2 || tFolded) return;
          const tguides = [...sguides, !cLast];
          own.forEach((p, pi) => out.push({ kind: "pane", s, c, p, agent: byAgent.get(p.pane), guides: tguides, last: pi === own.length - 1 }));
        });
        if (put > 0) out.push({ kind: "put", s, n: put, guides: sguides, last: true });
      });
    });
    const joined = order.join("\n");
    if (joined !== this.order && !checking()) {
      this.order = joined;
      setAgentOrder(order);
    }
    return { out, headers, sp };
  }

  // nvim-tree's markers as lines: a column per ancestor (a line when it goes
  // on below), then this row's ├ or └.
  guides(t, r, h) {
    const line = alpha(t.dim, 0.55);
    const cols = r.guides.map((on) => div().w(G).h(h).flex_none().relative()
      .when(on, (el) => el.child(div().absolute().left(6).top(0).w(1).h(h).bg(line))));
    if (r.kind === "machine") return cols;
    const own = div().w(G).h(h).flex_none().relative()
      .child(div().absolute().left(6).top(0).w(1).h(r.last ? h / 2 : h).bg(line))
      .child(div().absolute().left(6).top(h / 2).w(G - 7).h(1).bg(line));
    return [...cols, own];
  }

  chevron(t, key, folded, size = 11) {
    return div().id(`fold-${key}`).w(14).h(18).flex_none().flex().items_center().justify_center().rounded(4)
      .text_color(t.dim).hover((s) => s.text_color(t.foreground).bg(t.hover)).cursor_pointer()
      .on_click((_e, cx) => { cx.stop_propagation(); this.fold(key, !folded, cx); })
      .child(svg(ICON(folded ? "chevron-right" : "chevron-down")).size(size));
  }

  attention(t) {
    const all = agents();
    const blocked = all.filter((a) => a.status === "blocked").sort((a, b) => (a.since ?? 0) - (b.since ?? 0));
    const done = all.filter((a) => a.status === "done").sort((a, b) => (b.since ?? 0) - (a.since ?? 0));
    const working = all.filter((a) => a.status === "working").length;
    const idle = all.filter((a) => a.status === "idle").length;
    const lead = blocked[0] ?? done[0] ?? null;
    const row = h_flex().id("sd-side-attention").h(32).mx(8).mb(4).px(8).gap(7).flex_none().items_center().rounded(8).text_size(12);
    if (!lead) {
      return row.bg(t.hover).text_color(t.muted)
        .child(svg(ICON("circle-check")).size(13).text_color(t.done).flex_none())
        .child(div().flex_1().min_w(0).truncate().child(all.length ? "All clear" : "No agents"))
        .when(working + idle > 0, (el) => el.child(div().flex_none().text_size(11).text_color(t.dim)
          .child([working && `${working} working`, idle && `${idle} idle`].filter(Boolean).join(" · "))));
    }
    const red = lead.status === "blocked";
    const more = blocked.length + done.length - 1;
    const tone = red ? t.blocked : t.done;
    return row.bg(alpha(tone, 0.2)).text_color(t.foreground).cursor_pointer()
      .hover((s) => s.bg(alpha(tone, 0.3)))
      .tooltip(`${red ? "Needs you" : "Done"}: ${lead.space_name} · ${lead.tab_name}`)
      .on_click(() => run("pane.focus", { pane: lead.pane }))
      .child(mark(t, lead.status))
      .child(div().flex_none().font_semibold().text_color(tone).child(red ? "Needs you" : "Done"))
      .child(div().flex_1().min_w(0).truncate().child(lead.title || lead.program?.name || lead.tab_name))
      .when(more > 0, (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(`+${more}`)));
  }

  machineRow(t, r) {
    const here = r.m === null;
    const status = r.spaces.reduce((a, s) => top(a, s.status), null);
    const light = r.state === "ready" ? t.done : r.state === "loading" ? t.dim : t.blocked;
    return h_flex().id(`sd-m-${r.m ?? ""}`).h(H.machine).pl(4).pr(8).gap(5).flex_none().items_center()
      .text_size(11).font_semibold().text_color(t.muted).hover((s) => s.bg(t.hover)).rounded(6)
      .on_click((_e, cx) => this.fold(`m:${r.m ?? ""}`, !r.folded, cx))
      .child(this.chevron(t, `m:${r.m ?? ""}`, r.folded, 10))
      .child(svg(ICON(here ? "monitor" : "server")).size(13).flex_none().text_color(t.accent))
      .child(div().flex_1().min_w(0).truncate().child((here ? "This computer" : r.m).toUpperCase()))
      .when(r.state !== "ready", (el) => el.child(div().flex_none().text_size(10).text_color(light).child(r.state)))
      .child(mark(t, status))
      .child(div().id(`sd-new-${r.m ?? ""}`).size(18).flex_none().flex().items_center().justify_center().rounded(4)
        .text_color(t.dim).hover((s) => s.bg(t.hover).text_color(t.foreground)).cursor_pointer()
        .tooltip("New space here").on_click((_e, cx) => { cx.stop_propagation(); run("space.new", { machine: r.m ?? "" }); })
        .child(svg(ICON("plus")).size(12)));
  }

  // A slab: the shown space filled with its colour, the others a filled chip.
  spaceRow(t, r) {
    const { s, color } = r;
    const on = s.active;
    const ink = on ? inkOn(color) : t.foreground;
    const sub = on ? alpha(ink, 0.7) : t.dim;
    const tabs = s.tabs.length;
    return h_flex().id(`sd-s-${s.id}`).h(H.space).flex_none().items_center()
      .children(this.guides(t, r, H.space))
      .child(h_flex().id(`sd-sb-${s.id}`).h(28).flex_1().min_w(0).pl(2).pr(6).gap(6).items_center().rounded(7)
        .when(on, (el) => el.bg(color))
        .when(!on, (el) => el.hover((st) => st.bg(t.hover)))
        .when(s.status === "blocked" && !on, (el) => el.bg(alpha(t.blocked, 0.16)))
        .cursor_pointer().text_color(ink)
        .tooltip([s.name, s.folder, s.branch && `⑂ ${s.branch}`].filter(Boolean).join(" · "))
        .on_click(() => run("space.select", { id: s.id }))
        .on_mouse_down("right", (_e, cx) => {
          cx.stop_propagation();
          openOverlay({ mod: "sheet-side", kind: "popup", width: 216, height: 260, props: { menu: "space", space: s.id } });
        })
        .child(div().id(`sd-sf-${s.id}`).w(14).h(18).flex_none().flex().items_center().justify_center().rounded(4)
          .text_color(sub).hover((st) => st.bg(alpha(on ? ink : t.foreground, 0.12)))
          .on_click((_e, cx) => { cx.stop_propagation(); this.fold(`s:${s.id}`, !r.folded, cx); })
          .child(svg(ICON(r.folded ? "chevron-right" : "chevron-down")).size(11)))
        .child(h_flex().size(18).flex_none().items_center().justify_center().rounded(5)
          .bg(on ? alpha(inkOn(color) === "#ffffff" ? "#ffffff" : "#000000", 0.16) : color)
          .text_color(on ? ink : inkOn(color)).text_size(10.5).font_bold()
          .child(String(s.index)))
        .child(div().flex_1().min_w(0).truncate().text_size(13).font_semibold().child(s.name))
        .when(Boolean(s.branch), (el) => el.child(h_flex().flex_none().max_w(96).gap(3).items_center().text_size(11).text_color(sub)
          .child(svg(ICON("git-branch")).size(11).flex_none())
          .child(div().min_w(0).truncate().child(s.branch))))
        .when(r.folded && tabs > 0, (el) => el.child(div().flex_none().text_size(11).text_color(sub).child(tabs === 1 ? "1 tab" : `${tabs} tabs`)))
        .child(s.status === "blocked" && on
          ? h_flex().h(16).px(5).flex_none().items_center().rounded(4).bg(t.blocked).text_color(inkOn(t.blocked)).text_size(10).font_bold().child("!")
          : mark(t, s.status)));
  }

  tabRow(t, r, f) {
    const { s, c, own } = r;
    const solo = own.length === 1 ? own[0] : null;
    const on = c.active && s.active;
    const label = solo ? this.paneLabel(solo, r.agent, s) : null;
    // An unnamed tab is called by its position, which the chip already says:
    // call it by the pane that leads it (an agent first) instead.
    const lead = own.find((p) => p.status) ?? own[0];
    const name = c.named || !lead ? c.name : solo ? label.main : this.paneLabel(lead, null, s).main;
    const since = r.agent?.since ?? c.changed_at;
    const focusedHere = solo && f?.pane === solo.pane;
    return h_flex().id(`sd-t-${c.id}`).h(H.tab).flex_none().items_center()
      .children(this.guides(t, r, H.tab))
      .child(h_flex().id(`sd-tb-${c.id}`).h(24).flex_1().min_w(0).pl(2).pr(6).gap(5).items_center().rounded(6).text_size(12)
        .when(on, (el) => el.bg(t.selected)).hover((st) => st.bg(t.hover)).cursor_pointer()
        .text_color(on ? t.foreground : t.muted)
        .on_click(() => {
          if (solo) run("pane.focus", { pane: solo.pane });
          else { run("space.select", { id: s.id }); run("tab.select", { id: c.id }); }
        })
        .on_mouse_down("right", (_e, cx) => {
          cx.stop_propagation();
          openOverlay({ mod: "menu", kind: "popup", width: 200, props: { tab: "tab", target: { id: c.id, space: s.id } } });
        })
        .child(own.length > 1 ? this.chevron(t, `t:${c.id}`, r.folded, 10) : div().w(2).flex_none())
        .child(h_flex().h(16).min_w(16).px(4).flex_none().items_center().justify_center().rounded(4)
          .bg(on ? alpha(r.color, 0.9) : t.raised ?? t.hover).text_color(on ? inkOn(r.color) : t.muted)
          .text_size(10).font_semibold().child(String(c.index)))
        .when(Boolean(solo && icon(solo.program, 13, t)), (el) => el.child(icon(solo.program, 13, t)))
        .child(div().flex_1().min_w(0).truncate().when(on || focusedHere, (el) => el.font_semibold().text_color(t.foreground))
          .child(name))
        .when(Boolean(solo && (c.named ? label.main : label.detail)), (el) => el.child(div().flex_shrink(1).min_w(0).max_w(110).truncate()
          .text_size(11).text_color(t.dim).child(c.named ? label.main : label.detail)))
        .when(own.length > 1 && r.folded, (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(`${own.length} panes`)))
        .when(Boolean(c.zoomed), (el) => el.child(svg("mods/pane/unzoom.svg").size(11).flex_none().text_color(t.accent)))
        .when(Boolean(c.status) && Boolean(since), (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(age(Date.now() - since))))
        .child(mark(t, c.status)));
  }

  // What a pane is called: its name, else the agent's title, else the
  // program; and a second, dimmer part (the folder for a shell).
  paneLabel(p, a, s) {
    if (p.mod) return { main: p.title || p.mod, detail: "" };
    const prog = p.program?.name || p.title || "terminal";
    const folder = base(p.cwd);
    const branch = p.branch && p.branch !== s.branch ? `⑂ ${p.branch}` : "";
    if (p.name) return { main: p.name, detail: prog };
    if (a || p.status) {
      const title = (a?.title || p.title || "").trim();
      return title && title !== prog ? { main: title, detail: prog } : { main: prog, detail: folder };
    }
    if (p.program?.shell) return { main: folder || prog, detail: [prog, branch].filter(Boolean).join(" ") };
    return { main: prog, detail: folder };
  }

  paneRow(t, r, f) {
    const { s, p, agent } = r;
    const on = f?.pane === p.pane;
    const label = this.paneLabel(p, agent, s);
    const pic = icon(p.program, 12, t);
    return h_flex().id(`sd-p-${p.pane}`).h(H.pane).flex_none().items_center()
      .children(this.guides(t, r, H.pane))
      .child(h_flex().id(`sd-pb-${p.pane}`).h(22).flex_1().min_w(0).pl(4).pr(6).gap(5).items_center().rounded(6).text_size(11.5)
        .when(on, (el) => el.bg(t.selected)).hover((st) => st.bg(t.hover)).cursor_pointer()
        .text_color(on ? t.foreground : t.muted)
        .tooltip([label.main, label.detail, p.cwd].filter(Boolean).join(" · "))
        .on_click(() => run("pane.focus", { pane: p.pane }))
        .on_mouse_down("right", (_e, cx) => {
          cx.stop_propagation();
          openOverlay({ mod: "menu", kind: "popup", width: 200, props: { tab: "pane", target: { pane: p.pane, terminal: p.terminal } } });
        })
        .when(Boolean(pic), (el) => el.child(pic))
        .child(div().flex_shrink(1).min_w(0).truncate().when(on, (el) => el.font_semibold()).child(label.main))
        .child(div().flex_1().min_w(0).truncate().text_size(10.5).text_color(t.dim).child(label.detail))
        .when(Boolean(agent?.since) && Boolean(p.status), (el) => el.child(div().flex_none().text_size(10.5).text_color(t.dim).child(age(Date.now() - agent.since))))
        .child(mark(t, p.status)));
  }

  putRow(t, r) {
    return h_flex().id(`sd-put-${r.s.id}`).h(H.pane).flex_none().items_center()
      .children(this.guides(t, r, H.pane))
      .child(div().pl(4).text_size(11).text_color(t.dim).child(r.n === 1 ? "1 tab put away" : `${r.n} tabs put away`));
  }

  // Herdr Power Tools' machine-stats, where it runs: the focused space's
  // machine, as labelled bars.
  stats(t, sp) {
    const all = shared("machine-stats");
    if (!all?.machines) return null;
    const f = focused();
    const machine = sp.find((s) => s.id === f?.space)?.machine ?? null;
    const s = all.machines[machine ?? ""];
    const fresh = s && typeof s.at === "number" && Date.now() - s.at < STALE_MS ? s : null;
    const bar = (label, v) => {
      if (v == null) return null;
      const n = Math.max(0, Math.min(100, Math.round(v)));
      const fill = n >= 90 ? t.blocked : n >= 70 ? t.done : t.accent;
      return h_flex().h(16).gap(8).items_center().text_size(10.5)
        .child(div().w(34).flex_none().text_color(t.dim).child(label))
        .child(div().flex_1().h(4).rounded(2).bg(t.hover).child(div().h(4).rounded(2).bg(fill).w(`${n}%`)))
        .child(div().w(34).flex_none().text_color(t.muted).child(`${n}%`));
    };
    return v_flex().id("sd-side-stats").flex_none().mx(10).mt(4).mb(6).gap(1)
      .child(div().text_size(10).font_semibold().text_color(t.dim).child((machine ?? "This computer").toUpperCase()))
      .when(!fresh, (el) => el.child(div().text_size(10.5).text_color(t.dim).child("reading stats…")))
      .when(Boolean(fresh), (el) => el.children([bar("CPU", fresh.cpu), bar("GPU", fresh.gpu), bar("RAM", fresh.ram), bar("Disk", fresh.disk)].filter(Boolean)));
  }

  rail(t, sp) {
    return v_flex().id("sd-side-rail").size_full().items_center().gap(4).pt(4).overflow_y_scrollbar()
      .children(sp.map((s, i) => {
        const color = this.colorOf(t, s, i);
        return h_flex().id(`sd-r-${s.id}`).size(30).flex_none().relative().items_center().justify_center().rounded(8)
          .when(s.active, (el) => el.bg(t.selected)).hover((st) => st.bg(t.hover)).cursor_pointer()
          .tooltip(s.name).on_click(() => run("space.select", { id: s.id }))
          .child(h_flex().size(20).items_center().justify_center().rounded(6).bg(color).text_color(inkOn(color))
            .text_size(11).font_bold().child(String(s.index)))
          .when(s.status === "blocked" || s.status === "done", (el) => el.child(div().absolute().top(2).right(2)
            .size(7).rounded_full().bg(t[s.status])));
      }));
  }

  render(_cx) {
    const t = theme();
    const f = focused();
    const { out, sp } = this.rows(t);
    const root = v_flex().id("sd-side").size_full().min_h(0)
      .on_size_change(({ width }, cx) => {
        if (Math.abs(width - this.width) >= 1) {
          this.width = width;
          cx.notify();
        }
      });
    if (this.width < RAIL) return root.child(this.rail(t, sp));
    const draw = (r) => r.kind === "machine" ? this.machineRow(t, r)
      : r.kind === "space" ? this.spaceRow(t, r)
      : r.kind === "tab" ? this.tabRow(t, r, f)
      : r.kind === "pane" ? this.paneRow(t, r, f)
      : this.putRow(t, r);
    return root
      .child(div().h(4).flex_none())
      .child(this.attention(t))
      .child(v_flex().id("sd-side-rows").flex_1().min_h(0).px(6).overflow_y_scrollbar().track_scroll(this.scroll)
        .children(out.map(draw))
        .when(sp.length === 0, (el) => el.child(h_flex().id("sd-side-new").h(30).px(8).gap(6).items_center().rounded(7)
          .text_size(12).text_color(t.muted).hover((s) => s.bg(t.hover)).cursor_pointer()
          .on_click(() => run("space.new", {})).child(svg(ICON("plus")).size(12)).child("New space")))
        .child(div().h(8).flex_none()))
      .child(this.stats(t, sp) ?? div());
  }
}
