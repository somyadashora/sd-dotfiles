// sd-prefix — the herdr TUI's (and tmux's) prefix keys in the Herdr app.
//
// Ctrl+b or Ctrl+Space opens this popup (keys.json: mod.open:sd-prefix); the
// next key runs its action from table.js, which herdr-app/gen-keys writes from
// the one PREFIX table. Unknown key or Esc: gone, nothing done (tmux's way).
// No timeout: the first key after the prefix can take as long as you like.
//
// A chord the app itself binds (alt-1 on Linux, and our own ctrl-b) would run
// the app's action instead of reaching on_key_down, so keys.json's
// "mod:sd-prefix" section routes every modified prefix key to nextCommand()
// as "key-<chord>"; both paths end in press().
//
// Two modes keep the popup open, as a thin bar at the top:
//   resize  hjkl / arrows move the pane's border (Shift: 3x), Enter/Esc leave
//   copy    a keyboard selection built on terminal.select (the app ships the
//           primitives and no copy mode): v/V select, y copies, q leaves
//
// Popups (a shell, getdotfiles, scrollback) are core terminals shown as a
// dialog that closes when the program exits. They run through the person's
// own shell, interactively (login on macOS, as the app's own terminals do),
// so PATH has Homebrew and ~/.local/bin even when Herdr was started from the
// Dock. nvim and lazygit go to sd-bar's big terminals where the layout has
// sd-bar (SD), and fall back to a split and a popup elsewhere.

import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import {
  agents, appHome, checking, closeOverlay, exec, focused, hc, home, layout, layoutOptions, nextCommand,
  notify, openOverlay, panes, props, run, spaces, terminalRows, theme, writeTextFile,
} from "herdr";
import { TABLES } from "./table.js";

const NAMED = new Set([
  "tab", "enter", "escape", "backspace", "delete", "space", "left", "right", "up", "down",
  "home", "end", "pageup", "pagedown", "insert",
]);

// What a keypress is called in table.js: a typed character as typed ("c",
// "|", "H"), a named key ("tab", "shift-tab"), else the chord ("alt-g").
export function chord(e) {
  const m = e.modifiers ?? {};
  const key = String(e.key ?? "").toLowerCase();
  if (!m.control && !m.alt && !m.platform) {
    if (NAMED.has(key)) return (m.shift ? "shift-" : "") + key;
    const c = e.key_char;
    if (c === " ") return m.shift ? "shift-space" : "space";
    if (typeof c === "string" && c.length > 0 && c.trim() === c) return c;
    if (key.length === 1) return m.shift ? key.toUpperCase() : key;
    return key;
  }
  const mods = [m.control && "ctrl", m.alt && "alt", m.shift && "shift", m.platform && "cmd"];
  return [...mods.filter(Boolean), key].join("-");
}

// Display: what the person presses, as a keycap.
export function keycap(key) {
  const named = { "tab": "Tab", "shift-tab": "⇧Tab", "left": "←", "right": "→", "up": "↑",
    "down": "↓", "space": "Space", "enter": "Enter", "ctrl-b": "^B", "ctrl-space": "^Space" };
  if (named[key]) return named[key];
  if (key.startsWith("alt-")) return "⌥" + key.slice(4);
  if (/^ctrl-.$/.test(key)) return "^" + key.slice(5).toUpperCase();
  return key;
}

// Rows as the popup lists them: one row per action (n and j are both "next
// tab"), and one per `merge` text.
export function displayRows(rows, all) {
  const out = [];
  const byKey = new Map();
  for (const r of rows) {
    if (!all && !r.short) continue;
    const id = r.group + "\u0000" + (r.merge ?? JSON.stringify(r.action));
    const seen = byKey.get(id);
    if (seen) {
      seen.keys.push(r.key);
      continue;
    }
    const d = { group: r.group, keys: [r.key], label: r.merge ?? r.label };
    byKey.set(id, d);
    out.push(d);
  }
  return out;
}

// ---- running programs in a popup -----------------------------------------

// The person's shell, interactive (login on macOS), then `exec "$@"`: argv
// runs with the PATH their rc files set up. Other shells' -c differs, so
// anything that is not sh-like gets /bin/sh. The app sets TERM and friends
// only for its own terminals, and an `hc run` one is not, so they are here.
const WRAP = 'export TERM=xterm-256color COLORTERM=truecolor TERM_PROGRAM=herdr; s=${SHELL:-/bin/sh}; case ${s##*/} in sh|bash|zsh|dash|ksh|mksh) ;; *) s=/bin/sh ;; esac; '
  + 'f=-ic; [ "$(uname -s)" = Darwin ] && f=-lic; exec "$s" "$f" \'exec "$@"\' "$s" "$@"';

export function inShell(argv) {
  return ["/bin/sh", "-c", WRAP, "sd", ...argv];
}

export function script(text, ...args) {
  return inShell(["/bin/sh", "-c", text, "sd", ...args]);
}

const WAIT = 'printf "\\n%s" "Enter closes. "; read -r _';

// Radio play / pause: bin/sd-radio from the checkout this mod is linked from,
// found as getdotfiles finds it. Then the line it plays (it keeps one in a
// file), since the app has no status bar to show it in.
const RADIO = 'l=$(readlink "$1/mods/sd-prefix" 2>/dev/null); '
  + 'case $l in */herdr-app/mods/sd-prefix) r=${l%/herdr-app/mods/sd-prefix}/bin/sd-radio ;; '
  + '*) echo "sd-prefix is not linked from a dotfiles checkout: run install.sh there." >&2; exit 1 ;; esac; '
  + '"$r" toggle >/dev/null || exit; sleep 0.3; "$r" now || true';

const POPUPS = {
  lazygit: {
    size: 0.9,
    argv: () => script('command -v lazygit >/dev/null 2>&1 && exec lazygit; '
      + 'echo "lazygit is not installed here (installers/install-*-tools.sh installs it)."; ' + WAIT),
  },
  shell: {
    size: 0.8,
    argv: () => script('exec "${SHELL:-/bin/sh}"'),
  },
  // Runs bin/getdotfiles from the checkout this mod is linked from. Changed
  // keys apply by themselves (Herdr watches keys.json); a changed mod loads
  // on the next start, so the popup says so and waits.
  getdotfiles: {
    size: 0.7,
    local: true,
    argv: () => script(
      'l=$(readlink "$1/mods/sd-prefix" 2>/dev/null); '
      + 'case $l in */herdr-app/mods/sd-prefix) repo=${l%/herdr-app/mods/sd-prefix} ;; '
      + '*) echo "sd-prefix is not linked from a dotfiles checkout: run install.sh there."; ' + WAIT + '; exit 1 ;; esac; '
      + 'cd "$repo" || exit 1; old=$(git rev-parse HEAD 2>/dev/null); '
      + 'bin/getdotfiles; rc=$?; hold=$rc; '
      + 'if [ -n "$old" ] && [ -n "$(git diff --name-only "$old" HEAD -- herdr-app/mods 2>/dev/null)" ]; then '
      + 'echo; echo "Herdr app mods changed: Ctrl+b r restarts Herdr to load them (terminals keep running)."; hold=1; fi; '
      + 'if [ "$hold" != 0 ]; then ' + WAIT + '; else sleep 1; fi; exit "$rc"',
      appHome()),
  },
};

// ---- the popup -------------------------------------------------------------

const RESIZE = { h: "left", j: "down", k: "up", l: "right", left: "left", down: "down", up: "up", right: "right" };
const HALF_PAGE = 15;

export default class SdPrefix extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.handle.focus();
    this.table = "";
    this.all = Boolean(props()?.all);
    this.mode = null; // "resize" | "copy"
    this.busy = null;
    // A big nvim or lazygit swapped into the pane (sd-bar) is what you see
    // there, so it is what Ctrl+b Ctrl+b, copy mode and scrollback act on.
    const f = focused();
    this.at = f?.shown ? { ...f, terminal: f.shown } : f;
    if (checking()) return;
    cx.spawn(async (cx) => {
      for (;;) {
        const c = await nextCommand();
        if (c.startsWith("key-")) this.press(c.slice(4), cx);
      }
    });
  }

  dismiss() {
    const id = props()?.overlay;
    if (id && !this.closed) {
      this.closed = true;
      closeOverlay(id);
    }
  }

  machine() {
    return spaces().find((s) => s.id === this.at?.space)?.machine ?? null;
  }

  key(e, cx) {
    cx.stop_propagation();
    this.press(chord(e), cx);
  }

  press(k, cx) {
    if (this.busy) return;
    if (this.mode === "resize") return this.resizeKey(k, cx);
    if (this.mode === "copy") return this.copyKey(k, cx);
    if (k === "escape") return this.dismiss();
    const row = (TABLES[this.table] ?? []).find((r) => r.key === k);
    if (!row) return this.dismiss();
    const a = row.action;
    if (a.table !== undefined) {
      this.table = a.table;
      cx.notify();
      return;
    }
    if (a.run) {
      // Closed first, so a command that asks (tab.rename) gets the keyboard.
      this.dismiss();
      run(a.run, a.args ?? {});
      return;
    }
    const f = FNS[a.fn];
    if (!f) return this.dismiss();
    f(this, a.arg, cx);
  }

  // A long step (hc, a file) runs here; the popup shows `label` meanwhile.
  task(label, cx, body) {
    this.busy = label;
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        await body(cx);
      } catch (e) {
        notify({ title: label + " failed", body: String(e?.message ?? e), level: "error" });
      } finally {
        this.busy = null;
        this.dismiss();
      }
    });
  }

  // Starts argv as a core terminal and shows it as a dialog that closes when
  // it exits. This popup closes first: closing it after the dialog opened
  // would hand the keyboard back to the pane behind.
  async openTerminal(argv, { size = 0.8, cwd = null, on = null } = {}) {
    const args = ["run", "--bg", "--json", "--rm", "--no-parent"];
    if (cwd) args.push("--cwd", cwd);
    if (on) args.push("--on", on);
    args.push("--", ...argv);
    const r = await hc(args);
    if (r.code !== 0) throw new Error(r.stderr.trim() || `hc exited ${r.code}`);
    const { address } = JSON.parse(r.stdout);
    this.dismiss();
    openOverlay({ kind: "dialog", modal: true, width: size, height: size,
      layout: { type: "block", content: { terminal: address } } });
  }

  // ---- resize mode ----
  resizeKey(k, cx) {
    if (k === "escape" || k === "enter" || k === "q") return this.dismiss();
    const lower = k.length === 1 ? k.toLowerCase() : k.replace(/^shift-/, "");
    const dir = RESIZE[lower];
    if (!dir) return this.dismiss();
    const big = k !== lower;
    run("pane.resize", { direction: dir, px: big ? 120 : 40 });
    cx.notify();
  }

  // ---- copy mode ----
  // The selection IS the cursor: before v it is one cell (at = to), after v
  // it runs from the anchor to the cursor. focused().selection.end is read
  // back on every key, so the app's own idea of where it is always wins.
  copyKey(k, cx) {
    const c = this.copy;
    const term = c.terminal;
    if (k === "escape" || k === "q") {
      run("terminal.clear_selection", { terminal: term });
      return this.dismiss();
    }
    if (k === "y" || k === "enter") {
      if (c.anchor) run("terminal.copy");
      else run("terminal.clear_selection", { terminal: term });
      return this.dismiss();
    }
    if (k === "/") {
      run("terminal.clear_selection", { terminal: term });
      this.dismiss();
      run("terminal.search");
      return;
    }
    const sel = focused()?.terminal === term ? focused()?.selection : null;
    const cur = sel?.end;
    if (!cur) return;
    if (k === "v" || k === "space" || k === "V") {
      c.anchor = { row: cur.row, col: cur.col };
      c.line = k === "V";
      this.select(cur);
      cx.notify();
      return;
    }
    const pos = motion(term, cur, k);
    if (pos) this.select(pos);
  }

  select(pos) {
    const c = this.copy;
    const args = { terminal: c.terminal, at: c.anchor ?? pos, to: pos };
    if (c.anchor && c.line) args.mode = "line";
    run("terminal.select", args);
  }

  render() {
    const t = theme();
    const box = (el) => el.bg(t.popover).text_color(t.foreground).border_1().border_color(t.border)
      .rounded(10).shadow_lg();
    if (this.mode) {
      const text = this.mode === "resize"
        ? "Resize · h j k l / arrows move the border (Shift: more) · Enter or Esc: done"
        : (this.copy?.anchor
          ? "Copy · " + (this.copy.line ? "lines" : "selecting") + " · y / Enter: copy · q / Esc: leave"
          : "Copy mode · hjkl w b 0 $ g G ^u ^d move · v / V select · / find · q leave");
      return v_flex().id("sd-prefix").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
        .size_full().items_center()
        .child(box(h_flex()).h(34).px(14).items_center().text_size(12.5)
          .child(div().text_color(t.accent).font_semibold().child(text)));
    }
    const rows = displayRows(TABLES[this.table] ?? [], this.all || this.table !== "");
    const groups = [];
    for (const r of rows) {
      const g = groups.find((x) => x.name === r.group);
      if (g) g.rows.push(r);
      else groups.push({ name: r.group, rows: [r] });
    }
    // Two columns, balanced by row count.
    const cols = [[], []];
    const size = (g) => g.rows.length + 2;
    const total = groups.reduce((n, g) => n + size(g), 0);
    let left = 0;
    for (const g of groups) {
      if (left < total / 2 || this.table !== "") {
        cols[0].push(g);
        left += size(g);
      } else cols[1].push(g);
    }
    const column = (gs) => v_flex().flex_1().min_w(0).gap(10).children(gs.map((g) =>
      v_flex().gap(1)
        .child(div().text_xs().text_color(t.muted).font_semibold().child(g.name.toUpperCase()))
        .children(g.rows.map((r) => h_flex().h(19).gap(10).items_center()
          .child(div().w(88).flex_none().truncate().text_color(t.accent).font_semibold()
            .child(r.keys.map(keycap).join(" ")))
          .child(div().flex_1().min_w(0).truncate().child(r.label))))));
    const where = this.table ? "Ctrl+b " + this.table + " ·" : "Ctrl+b ·";
    const head = this.busy
      ? this.busy + "…"
      : where + " waiting for a key";
    return box(v_flex()).id("sd-prefix").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
      .size_full().p(14).gap(10).text_size(12.5)
      .child(h_flex().justify_between().items_center()
        .child(div().font_semibold().child(head))
        .child(div().text_color(t.muted).child(this.all ? "Esc cancel · ? fewer" : "Esc cancel · ? all keys")))
      .child(h_flex().flex_1().min_h(0).gap(18).items_start().overflow_y_scrollbar()
        .child(column(cols[0])).when(cols[1].length > 0, (el) => el.child(column(cols[1]))));
  }
}

// ---- copy-mode motions -----------------------------------------------------

function rowChars(term, row) {
  const r = terminalRows(term, row, 1);
  if (!r) return null;
  const chars = [];
  for (const cell of r.rows[0]?.cells ?? []) {
    chars.push(cell.text || " ");
    if (cell.wide) chars.push("");
  }
  return { chars, total: r.total };
}

const isWord = (ch) => ch !== undefined && ch !== "" && ch.trim() !== "";

export function motion(term, cur, k) {
  const here = rowChars(term, cur.row);
  if (!here) return null;
  const last = Math.max(0, here.total - 1);
  const width = Math.max(1, here.chars.length);
  const clampCol = (row, col) => {
    const r = rowChars(term, row);
    return Math.max(0, Math.min(col, Math.max(0, (r?.chars.length ?? width) - 1)));
  };
  const at = (row, col) => ({ row: Math.max(0, Math.min(row, last)), col });
  switch (k) {
    case "h": case "left": return at(cur.row, Math.max(0, cur.col - 1));
    case "l": case "right": return at(cur.row, Math.min(width - 1, cur.col + 1));
    case "j": case "down": { const row = Math.min(last, cur.row + 1); return at(row, clampCol(row, cur.col)); }
    case "k": case "up": { const row = Math.max(0, cur.row - 1); return at(row, clampCol(row, cur.col)); }
    case "ctrl-d": { const row = Math.min(last, cur.row + HALF_PAGE); return at(row, clampCol(row, cur.col)); }
    case "ctrl-u": { const row = Math.max(0, cur.row - HALF_PAGE); return at(row, clampCol(row, cur.col)); }
    case "0": case "home": return at(cur.row, 0);
    case "$": case "end": {
      let col = here.chars.length - 1;
      while (col > 0 && !isWord(here.chars[col])) col--;
      return at(cur.row, Math.max(0, col));
    }
    case "g": return at(0, 0);
    case "G": return at(last, 0);
    case "w": {
      let row = cur.row, chars = here.chars, col = cur.col;
      while (isWord(chars[col])) col++;
      for (let n = 0; n < 200; n++) {
        while (col < chars.length && !isWord(chars[col])) col++;
        if (col < chars.length) return at(row, col);
        if (row >= last) return at(row, cur.row === row ? cur.col : 0);
        row++;
        chars = rowChars(term, row)?.chars ?? [];
        col = 0;
      }
      return null;
    }
    case "b": {
      let row = cur.row, chars = here.chars, col = cur.col - 1;
      for (let n = 0; n < 200; n++) {
        while (col >= 0 && !isWord(chars[col])) col--;
        if (col >= 0) {
          while (col > 0 && isWord(chars[col - 1])) col--;
          return at(row, col);
        }
        if (row <= 0) return at(0, 0);
        row--;
        chars = rowChars(term, row)?.chars ?? [];
        col = chars.length - 1;
      }
      return null;
    }
    default: return null;
  }
}

// ---- the table's functions -------------------------------------------------

function findNode(node, id) {
  if (!node || typeof node !== "object") return null;
  if (node.id === id) return node;
  for (const c of node.children ?? []) {
    const hit = findNode(c, id);
    if (hit) return hit;
  }
  return null;
}

function hostsMod(node, name) {
  if (!node || typeof node !== "object") return false;
  if (node.content?.mod === name) return true;
  return (node.children ?? []).some((c) => hostsMod(c, name));
}

const FNS = {
  // A literal Ctrl+b / Ctrl+Space for the program (readline, nvim-cmp, a
  // tmux inside). hc starts at the call, before closing cancels this view.
  send(self, key, cx) {
    const terminal = self.at?.terminal;
    if (terminal) {
      const pending = hc(["keys", terminal, key]);
      cx.spawn(async () => {
        const r = await pending;
        if (r.code !== 0) console.log(`sd-prefix: ${r.stderr}`);
      });
    }
    self.dismiss();
  },

  cyclePane(self, dir) {
    const tab = self.at?.tab;
    const list = panes().filter((p) => p.tab === tab);
    self.dismiss();
    if (list.length < 2) return;
    const i = Math.max(0, list.findIndex((p) => p.focused));
    run("pane.focus", { pane: list[(i + dir + list.length) % list.length].pane });
  },

  // sd-nav remembers where you were; it lives in the SD layout.
  lastPane(self) {
    self.dismiss();
    if (hostsMod(layout(), "sd-nav")) run("sd-nav.back");
    else notify({ title: "Last pane needs the SD layout", body: "Switch with Ctrl+Shift+L (Cmd+Shift+L on a Mac) and pick SD.", level: "info" });
  },

  attention(self) {
    self.dismiss();
    const all = agents();
    const blocked = all.filter((a) => a.status === "blocked").sort((a, b) => (a.since ?? 0) - (b.since ?? 0));
    const done = all.filter((a) => a.status === "done").sort((a, b) => (b.since ?? 0) - (a.since ?? 0));
    const a = blocked[0] ?? done[0];
    if (a) run("agent.focus", { terminal: a.address });
    else notify({ title: "No agent needs you", body: "Nothing is blocked or newly done.", level: "info" });
  },

  // Go to… (sd-side's picker): every terminal on every machine, named as the
  // tab bar names it. A popup of its own, opened once this one is gone; three
  // quarters of the window wide (a share, not px: 680px cut long titles).
  pick(self) {
    self.dismiss();
    openOverlay({ mod: "sd-side", kind: "popup", at: "top", offset: 40, width: 0.75, height: 0.8, props: { role: "pick" } });
  },

  // The radio player (sd-side, props {role: "radio"}): what plays, the
  // stations, a key per action. A popup of its own, as Go to… is.
  player(self) {
    self.dismiss();
    openOverlay({ mod: "sd-side", kind: "popup", at: "top", offset: 40, width: 500, height: 480, props: { role: "radio" } });
  },

  // The agents board (sd-side, SD layout): over the terminals, or back.
  board(self) {
    self.dismiss();
    const root = layout();
    const stack = findNode(root, "sd-work");
    if (!stack || !findNode(root, "sd-board")) {
      notify({ title: "No agents board here", body: "It is in the SD layout: switch with Ctrl+Shift+L (Cmd+Shift+L on a Mac).", level: "info" });
    } else if (layoutOptions()?.board === false) {
      notify({ title: "The agents board is off", body: "Settings > Look > Agents board turns it on.", level: "info" });
    } else {
      run("layout.select", { stack: "sd-work", child: stack.active === "sd-board" ? "main" : "sd-board" });
    }
  },

  worktree(self) {
    self.dismiss();
    openOverlay({ mod: "worktree", kind: "dialog", width: 460, height: 280,
      props: { space: self.at?.space, folder: self.at?.cwd ?? undefined, action: "new" } });
  },

  // The right-hand Files / Changes panel of Herdr's main layout (and SD):
  // show this one, or hide the panel when it is already showing.
  panel(self, child) {
    self.dismiss();
    const root = layout();
    const panel = findNode(root, "panel"), body = findNode(root, "panel-body");
    if (!panel || !body) {
      notify({ title: "No Files / Changes panel here", body: "This layout has none: switch to SD or Herdr (Ctrl+Shift+L).", level: "info" });
      return;
    }
    if (!panel.hidden && body.active === child) {
      run("layout.hide", { id: "panel" });
    } else {
      run("layout.select", { stack: "panel-body", child });
      run("layout.show", { id: "panel" });
    }
  },

  // Changes: Herdr's Changes panel where the layout has one; in SD with
  // Herdr Power Tools, which has none, the full-size diff view.
  changes(self, cx) {
    const root = layout();
    if (!findNode(root, "changes") && hostsMod(root, "sd-bar") && findNode(root, "sd-diff")) return FNS.big(self, "diff", cx);
    return FNS.panel(self, "changes");
  },

  // The SD layout's tab-bar buttons, from the keyboard: nvim or lazygit over
  // the work area, or back to the background; git and diff, the full-size
  // views (Herdr Power Tools), or back to the terminals. Without sd-bar, nvim
  // opens beside the pane, lazygit in a popup, git and diff in the Changes
  // panel.
  big(self, kind, cx) {
    if (hostsMod(layout(), "sd-bar")) {
      self.dismiss();
      run("sd-bar." + kind);
    } else if (kind === "git" || kind === "diff") {
      FNS.panel(self, "changes");
    } else if (kind === "lazygit") {
      FNS.popup(self, "lazygit", cx);
    } else {
      FNS.nvimSplit(self);
    }
  },

  // nvim-tree's toggle: show the explorer and give it the keyboard; from the
  // explorer itself, put it away. sd-tree decides which, since only it knows
  // whether it had the keyboard before this popup took it.
  explorer(self) {
    const root = layout();
    if (!hostsMod(root, "sd-tree")) return FNS.panel(self, "files");
    self.dismiss();
    const panel = findNode(root, "panel"), body = findNode(root, "panel-body");
    if (panel && !panel.hidden && (body?.active ?? "files") === "files") {
      run("sd-tree.toggle");
      return;
    }
    if (body) run("layout.select", { stack: "panel-body", child: "files" });
    if (panel) run("layout.show", { id: "panel" });
    run("sd-tree.focus");
  },

  // Back / forward through the panes you were in, across tabs and spaces
  // (Ctrl+o / Ctrl+i, as nvim's jump list). sd-nav keeps the list.
  history(self, dir) {
    self.dismiss();
    if (hostsMod(layout(), "sd-nav")) run(dir < 0 ? "sd-nav.older" : "sd-nav.newer");
    else notify({ title: "Pane history needs the SD layout", body: "Switch with Ctrl+Shift+L (Cmd+Shift+L on a Mac) and pick SD.", level: "info" });
  },

  // On this computer, whatever machine the pane is on: the audio plays where
  // the player runs. mpv starts in a session of its own, so it outlives this.
  radio(self, _arg, cx) {
    self.task("Radio", cx, async () => {
      const r = await exec("/bin/sh", ["-c", RADIO, "sd", appHome()], { timeout: 8000 });
      const say = (r.code === 0 ? r.stdout : r.stderr || r.stdout).trim().replace(/^sd-radio: /, "");
      if (r.code !== 0) notify({ title: "Radio", body: say || "sd-radio failed", level: "error" });
      else if (say) notify({ title: "Radio", body: say, level: "info" });
    });
  },

  popup(self, name, cx) {
    const p = POPUPS[name];
    const on = p.local ? null : self.machine();
    const cwd = p.local ? home() : self.at?.cwd;
    self.task("Starting " + name, cx, () => self.openTerminal(p.argv(), { size: p.size, cwd, on }));
  },

  nvimSplit(self) {
    self.dismiss();
    const args = { argv: ["nvim"], place: "right" };
    if (self.at?.cwd) args.folder = self.at.cwd;
    run("terminal.open", args);
  },

  // Go to file (fzf over the project's files) or search it (live ripgrep):
  // sd-open again, which picks in a popup and opens in nvim at the line.
  finder(self, action) {
    const at = self.at;
    self.dismiss();
    openOverlay({ mod: "sd-open", kind: "window", frame: "none",
      props: { action, pane: at?.pane, tab: at?.tab, space: at?.space, cwd: at?.cwd, machine: self.machine() } });
  },

  // fzf over the file paths in this pane's output, then sd-open opens the
  // pick in nvim. sd-open does the waiting in a window of its own: this
  // popup has to close before the picker can take the keyboard, and closing
  // ends its tasks. NO width/height: a window takes every mouse press over
  // its area, and a size up to 1 is a SHARE of the window, so `width: 1`
  // was the whole app, its mouse dead until the picker finished. Unsized, a
  // window is as big as what it draws, and sd-open draws nothing.
  pickFile(self) {
    const at = self.at;
    self.dismiss();
    if (!at?.terminal) return;
    openOverlay({ mod: "sd-open", kind: "window", frame: "none",
      props: { action: "pick", terminal: at.terminal, pane: at.pane, tab: at.tab, space: at.space, cwd: at.cwd, machine: self.machine() } });
  },

  // This pane's scrollback (any machine: hc reads it here) in nvim, read-only,
  // at the end, in a popup; the file goes when nvim does.
  scrollback(self, _arg, cx) {
    const terminal = self.at?.terminal;
    if (!terminal) return self.dismiss();
    self.task("Reading scrollback", cx, async () => {
      const r = await hc(["read", terminal, "--lines", "20000"]);
      if (r.code !== 0) throw new Error(r.stderr.trim() || `hc read exited ${r.code}`);
      const dir = home() + "/.cache/sd-herdr-app";
      await exec("mkdir", ["-p", dir]);
      const file = `${dir}/scrollback-${terminal.replace(/[^A-Za-z0-9_-]/g, "_")}-${Date.now()}.txt`;
      await writeTextFile(file, r.stdout, null);
      const s = 'e=nvim; command -v nvim >/dev/null 2>&1 || e=${EDITOR:-vi}; "$e" -R "+normal! G" "$1"; rm -f "$1"';
      await self.openTerminal(script(s, file), { size: 0.85, cwd: home() });
    });
  },

  copy(self, _arg, cx) {
    const terminal = self.at?.terminal;
    if (!terminal) return self.dismiss();
    self.mode = "copy";
    self.copy = { terminal, anchor: null, line: false };
    run("terminal.select", { terminal, at: "cursor" });
    cx.notify();
  },

  resize(self, _arg, cx) {
    self.mode = "resize";
    cx.notify();
  },

  cheatsheet(self, _arg, cx) {
    self.all = !self.all;
    self.table = "";
    cx.notify();
  },
};
