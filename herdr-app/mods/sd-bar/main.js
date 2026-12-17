// sd-bar — the nvim and lazygit buttons beside Files / Changes.
//
// Each is ONE program per space, running in the background: click (or
// Ctrl+b v / Ctrl+b Alt+g) and it fills the work area — the sidebar, the tab
// bar and the right-hand panel stay — click again and it goes back to the
// background, still running: nvim keeps its buffers, undo and cursor. `:q`
// (or lazygit's `q`) ends it, and the next click starts a fresh one.
//
// How: the program is a core terminal with no pane (`hc run --bg`, labelled
// sd.kind / sd.space so it is found again after a restart of the app, and
// without herdr.space, so Herdr never adopts it as a tab). Showing it is the
// app's `terminal.show`, which draws it in place of the focused pane's own
// terminal, plus `pane.zoom` when the tab has other panes; hiding is
// `terminal.show` with no terminal, and the zoom undone. The pane's own
// program is untouched underneath.
//
// It also owns "open this file in the big nvim" for the other sd mods
// (sd-open's Ctrl-click and pickers, sd-tree): they put the request in
// shared("sd-bar.open") and run sd-bar.open, since a mod's command carries no
// arguments.

import { View, div, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import {
  checking, exec, focused, hc, machines, nextCommand, notify, panes, props, run,
  setShared, shared, spaces, terminals, theme,
} from "herdr";

// The person's shell, interactive (login on macOS), then `exec "$@"`, as in
// sd-prefix: PATH as their rc files set it. TERM and TERM_PROGRAM as the app
// gives its own terminals: nvim's side (core/herdr_app.lua) keys on
// TERM_PROGRAM=herdr, and `hc run` passes neither.
const WRAP = 'export TERM=xterm-256color COLORTERM=truecolor TERM_PROGRAM=herdr; '
  + 's=${SHELL:-/bin/sh}; case ${s##*/} in sh|bash|zsh|dash|ksh|mksh) ;; *) s=/bin/sh ;; esac; '
  + 'f=-ic; [ "$(uname -s)" = Darwin ] && f=-lic; exec "$s" "$f" \'exec "$@"\' "$s" "$@"';
const WAIT = 'printf "\\n%s" "Enter closes. "; read -r _';
const missing = (name) => `command -v ${name} >/dev/null 2>&1 || { echo "${name} is not installed here `
  + `(installers/install-*-tools.sh installs it)."; ${WAIT}; exit 1; }; `;

export const KINDS = {
  nvim: { label: "nvim", icon: "icons/nvim.svg", key: "Ctrl+b v", script: missing("nvim") + 'exec nvim "$@"' },
  lazygit: { label: "lazygit", icon: "icons/lazygit.svg", key: "Ctrl+b Alt+g", script: missing("lazygit") + "exec lazygit" },
};

// nvim's server, as sd-open/open.js reaches it: on the machine nvim runs on.
const REMOTE = 'sock="$HOME/.cache/sd-herdr-app/nvim-$1.sock"; [ -S "$sock" ] || exit 3; '
  + 'PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"; '
  + 'exec nvim --server "$sock" --remote-expr "$2"';
const vimString = (s) => "'" + String(s).replace(/'/g, "''") + "'";
const socketId = (address) => String(address).split("/").pop().replace(/[^A-Za-z0-9_-]/g, "_");
export const machineOf = (address) => (String(address).includes("/") ? String(address).split("/")[0] : null);

// hc ls --json gives labels as an object; take "k=v" strings too.
export function label(t, key) {
  const l = t?.labels;
  if (!l) return null;
  if (Array.isArray(l)) {
    const hit = l.find((s) => String(s).startsWith(key + "="));
    return hit ? String(hit).slice(key.length + 1) : null;
  }
  return l[key] ?? null;
}

// The background program of this kind for this space, if it runs.
export function bigTerminal(kind, space) {
  return terminals().find((t) => label(t, "sd.kind") === kind && label(t, "sd.space") === space)?.address ?? null;
}

const STARTUP_MS = 3000;
const ORPHAN_MS = 15000;

export default class SdBar extends View {
  init(_props, cx) {
    this.shown = new Map();   // space -> { kind, address, pane, tab, zoomed }
    this.orphans = new Map(); // address -> when its space was first seen gone
    this.busy = null;
    this.chain = Promise.resolve();
    this.lastOpen = null;
    if (checking()) return;
    // As sd-nav: a hot reload can leave an older copy's loop waiting on
    // nextCommand(); it passes the command on to the newest copy.
    const gen = (globalThis.__sdBarGen = (globalThis.__sdBarGen ?? 0) + 1);
    cx.spawn(async (cx) => {
      for (;;) {
        const command = await nextCommand();
        if (globalThis.__sdBarGen !== gen) {
          run(`sd-bar.${command}`);
          return;
        }
        await this.guard(command, cx, () => this.command(command, cx));
      }
    });
    cx.timer.every(5000, () => this.sweep());
  }

  // One thing at a time, in order: an open that arrives while nvim starts
  // waits for it. A second click on a button already starting is dropped.
  async guard(what, cx, body) {
    if (KINDS[what] && this.busy === what) return;
    const step = this.chain.then(async () => {
      this.busy = what;
      cx.notify();
      try {
        await body();
      } catch (e) {
        notify({ title: `sd-bar: ${what} failed`, body: String(e?.message ?? e), level: "error" });
      } finally {
        this.busy = null;
        this.publish();
        cx.notify();
      }
    });
    this.chain = step;
    await step;
  }

  async command(command, cx) {
    if (KINDS[command]) return this.toggle(command, cx);
    if (command === "open") return this.open(shared("sd-bar.open"), cx);
    if (command === "hide") {
      const space = focused()?.space;
      if (space) this.hide(space);
    }
  }

  // Where to show: the focused pane when it has a terminal, else (a mod pane,
  // or the keyboard in a panel) the tab's focused terminal pane, else its first.
  context() {
    const f = focused();
    if (!f?.space) return null;
    const space = spaces().find((s) => s.id === f.space);
    const all = panes();
    let pane = f.pane ? all.find((p) => p.pane === f.pane) : null;
    if (!pane?.terminal) {
      const inTab = all.filter((p) => p.tab === f.tab && p.terminal);
      pane = inTab.find((p) => p.focused) ?? inTab[0] ?? null;
    }
    return {
      space: f.space, tab: f.tab, pane,
      cwd: pane?.cwd ?? f.cwd ?? space?.folder ?? null,
      machine: space?.machine ?? null,
    };
  }

  // Shown in this tab, as far as can be told: the app reports a pane's
  // replacement (`shown`) only for the focused pane.
  visibleIn(st, tab) {
    if (!st || st.tab !== tab) return false;
    if (!terminals().some((t) => t.address === st.address)) return false;
    if (!panes().some((p) => p.pane === st.pane)) return false;
    const f = focused();
    return f?.pane !== st.pane || f.shown === st.address;
  }

  async toggle(kind, cx) {
    const ctx = this.context();
    if (!ctx) return;
    const st = this.shown.get(ctx.space);
    if (st?.kind === kind && this.visibleIn(st, ctx.tab)) return this.hide(ctx.space);
    const address = bigTerminal(kind, ctx.space) ?? await this.start(kind, ctx, [], cx);
    this.show(address, kind, ctx);
  }

  async start(kind, ctx, extra, cx) {
    const args = ["run", "--bg", "--json", "--rm", "--no-parent",
      "--label", `sd.kind=${kind}`, "--label", `sd.space=${ctx.space}`];
    if (ctx.cwd) args.push("--cwd", ctx.cwd);
    if (ctx.machine) args.push("--on", ctx.machine);
    args.push("--", "/bin/sh", "-c", WRAP, "sd", "/bin/sh", "-c", KINDS[kind].script, "sd", ...extra);
    const r = await hc(args);
    if (r.code !== 0) throw new Error(r.stderr.trim() || `hc run exited ${r.code}`);
    const { address } = JSON.parse(r.stdout);
    // terminal.show refuses a terminal the app has not listed yet.
    for (const until = Date.now() + STARTUP_MS; Date.now() < until;) {
      if (terminals().some((t) => t.address === address)) break;
      await cx.sleep(50);
    }
    return address;
  }

  show(address, kind, ctx) {
    const prev = this.shown.get(ctx.space);
    const p = ctx.pane;
    if (!p) {
      // No terminal pane in this tab to show it in: Herdr's peek, over the tab.
      run("terminal.peek", { terminal: address });
      return;
    }
    const same = prev && prev.pane === p.pane;
    if (prev && !same) this.hide(ctx.space);
    run("terminal.show", { terminal: address, pane: p.pane });
    let zoomed = same ? prev.zoomed : false;
    if (!zoomed && !p.zoomed && panes().filter((x) => x.tab === p.tab).length > 1) {
      run("pane.zoom", { pane: p.pane });
      zoomed = true;
    }
    this.shown.set(ctx.space, { kind, address, pane: p.pane, tab: p.tab, zoomed });
  }

  hide(space) {
    const st = this.shown.get(space);
    if (!st) return;
    this.shown.delete(space);
    const p = panes().find((x) => x.pane === st.pane);
    if (!p) return;
    run("terminal.show", { pane: st.pane });
    if (st.zoomed && p.zoomed) run("pane.zoom", { pane: st.pane });
  }

  // A program that ended (`:q`, lazygit's `q`) has already left its pane
  // (the app drops a replacement whose terminal is gone); undo our zoom.
  reconcile() {
    if (this.busy) return; // a program starting is not listed yet
    const live = new Set(terminals().map((t) => t.address));
    const all = panes();
    let changed = false;
    for (const [space, st] of [...this.shown]) {
      const p = all.find((x) => x.pane === st.pane);
      if (p && live.has(st.address)) continue;
      this.shown.delete(space);
      changed = true;
      if (p && st.zoomed && p.zoomed) run("pane.zoom", { pane: st.pane });
    }
    if (changed) this.publish();
  }

  // Other mods read where the big programs are (sd-open, sd-tree).
  publish() {
    const out = {};
    for (const [space, st] of this.shown) out[space] = st;
    setShared("sd-bar.shown", out);
  }

  // The file in the big nvim: start it with the file, or tell the running
  // one to open it, then show it (unless it is already in view and the
  // request asks to keep the keyboard where it is: sd-tree's preview).
  // req: { id, path, line, column, how: ""|"vsplit"|"split"|"tab", focus,
  // refocus: a mod whose `focus` command gets the keyboard back after }.
  async open(req, cx) {
    if (!req?.path || req.id === this.lastOpen) return;
    this.lastOpen = req.id;
    const ctx = this.context();
    if (!ctx) return;
    const line = Number(req.line) || 0, column = Number(req.column) || 0;
    let address = bigTerminal("nvim", ctx.space);
    if (address) {
      const how = ["vsplit", "split", "tab"].includes(req.how) ? req.how : "";
      const expr = `luaeval('require("somya.core.herdr_app").open(_A[1], _A[2], _A[3], _A[4])', [${vimString(req.path)}, ${line}, ${column}, '${how}'])`;
      const r = await exec("/bin/sh", ["-c", REMOTE, "sd", socketId(address), expr], { on: machineOf(address), timeout: 4000 })
        .catch((e) => ({ code: 1, stdout: "", stderr: String(e) }));
      if (r.code !== 0 || r.stdout.trim() !== "ok") {
        notify({ title: "The big nvim did not answer",
          body: "It runs, but has no herdr-app server (this repo's nvim config starts one). Showing it as it is.", level: "info" });
      }
    } else {
      const extra = line ? [`+call cursor(${line}, ${column || 1})`, "+normal! zz", req.path] : [req.path];
      address = await this.start("nvim", ctx, extra, cx);
    }
    const st = this.shown.get(ctx.space);
    if (req.focus === false && st?.kind === "nvim" && st.address === address && this.visibleIn(st, ctx.tab)) return;
    this.show(address, "nvim", ctx);
    if (req.focus === false && req.refocus) run(`${req.refocus}.focus`);
  }

  // A space closed with its big programs still running: end them, once its
  // machine has listed its spaces and the space has stayed gone a while.
  sweep() {
    const list = spaces();
    if (!list.length) return;
    const ids = new Set(list.map((s) => s.id));
    const ready = new Set(machines().filter((m) => m.layout === "ready").map((m) => m.name ?? null));
    const now = Date.now();
    for (const t of terminals()) {
      const kind = label(t, "sd.kind"), space = label(t, "sd.space");
      if (!KINDS[kind] || !space) continue;
      if (ids.has(space) || !ready.has(machineOf(t.address))) {
        this.orphans.delete(t.address);
        continue;
      }
      const since = this.orphans.get(t.address) ?? now;
      this.orphans.set(t.address, since);
      if (now - since >= ORPHAN_MS) {
        this.orphans.delete(t.address);
        run("terminal.kill", { terminal: t.address });
      }
    }
  }

  clicked(kind, cx) {
    cx.spawn(async (cx) => this.guard(kind, cx, () => this.toggle(kind, cx)));
  }

  // The tab bar's own Files / Changes buttons, copied in style: 28px pills,
  // a 14px icon, 12.5 text, `selected` behind the one that is on. A dot in
  // the accent colour: running in the background.
  render(cx) {
    this.reconcile();
    const t = theme();
    const f = focused();
    const space = f?.space ?? null;
    const st = space ? this.shown.get(space) : null;
    const side = props()?.side === "left" ? "left" : "right";
    const stop = (_e, cx) => cx.stop_propagation();
    const button = (kind) => {
      const k = KINDS[kind];
      const running = space ? bigTerminal(kind, space) : null;
      const on = Boolean(st && st.kind === kind && this.visibleIn(st, f?.tab));
      return h_flex().id(`sd-bar-${kind}`).h(28).px(9).gap(6).flex_none().items_center().rounded(7)
        .accessibility_label(k.label).tooltip(`${k.label}: show / back to the background (${k.key})`)
        .text_size(12.5).when(on, (el) => el.bg(t.selected)).text_color(on ? t.foreground : t.muted)
        .hover((s) => s.bg(t.hover)).cursor_pointer().on_mouse_down("left", stop)
        .on_click((_e, cx) => this.clicked(kind, cx))
        .child(svg(k.icon).size(14))
        .child(this.busy === kind ? "…" : k.label)
        .when(Boolean(running) && !on, (el) => el.child(div().size(5).rounded(3).bg(t.accent)));
    };
    return h_flex().id("sd-bar").size_full().items_end()
      .when(side === "right", (el) => el.pr(12))
      .when(side === "left", (el) => el.pl(11))
      .child(h_flex().h(35).flex_none().items_center().child(button("nvim")).child(button("lazygit")));
  }
}
