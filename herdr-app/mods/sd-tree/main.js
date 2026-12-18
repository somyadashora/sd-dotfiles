// sd-tree — nvim-tree in the Herdr app's right-hand panel.
//
// It takes the place of Herdr's own Files mod in the SD layout (the block is
// still called "files", so the tab bar's Files button and Ctrl+b Shift+e show
// it) and follows the focused pane's folder the same way. What it adds is
// this repo's nvim-tree (nvim/lua/somya/plugins/nvim-tree.lua), in look and
// in keys:
//
//   look  the terminal's Nerd Font, nvim-web-devicons' icons and colours,
//         `│ └` indent markers, `+` / `-` folder arrows (that config's own),
//         nvim-tree's git glyphs (✗ ✓ ★ ➜ ◌) on files and, for what is
//         inside, on folders; gitignored files shown, dimmed (git.ignore =
//         false there); the file the big nvim (sd-bar) has open in accent
//   keys  nvim-tree's defaults, with that config's `o` = open and stay;
//         g? lists them. Alt+h leaves (sd-nav), Alt+l from the panes comes in.
//
// Files open in sd-bar's big nvim, which then fills the work area. Dragging a
// row onto a terminal pastes its path (Herdr's own drag), and `T` pastes the
// cursor's path into the focused pane, e.g. the agent you are talking to.
//
// The keyboard: "focusable" in mod.json, so pane.go (Alt+l from the pane to
// its left) and a click give it the keys; shared("sd-tree.keys") tells
// sd-nav it has them, so Alt+hjkl moves out of the tree instead of into nvim.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, Input, InputState, ScrollHandle } from "gpui-base";
import {
  checking, exec, focused, home, layout, nextCommand, notify, panes, run,
  setShared, settings, spaces, terminals, theme, watchFolder, window,
} from "herdr";
import { FOLDER, GIT, SYMLINK, fileIcon } from "./icons.js";

const ROW_H = 22;
const PER_FOLDER = 1000, TOTAL = 5000, EXPAND_MAX = 300, HALF_PAGE = 15;
const POLL_MS = 10000, OPENED_MS = 2000;
const SPECIAL = new Set(["cargo.toml", "makefile", "readme.md", "readme"]);
const FILTERED = new Set([".DS_Store"]); // that config's filters.custom

// ---- shell snippets (POSIX sh, on the space's machine) ----------------------

// $1 = folder. Kind then name, NUL-separated: d folder, f file, x executable,
// l link to a file, L link to a folder. .git is never listed.
const LIST = 'n=0; for p in "$1"/* "$1"/.[!.]* "$1"/..?*; do [ -e "$p" ] || [ -L "$p" ] || continue; '
  + 'name=${p##*/}; [ "$name" = .git ] && continue; '
  + 'if [ -L "$p" ]; then if [ -d "$p" ]; then k=L; else k=l; fi; elif [ -d "$p" ]; then k=d; '
  + 'elif [ -x "$p" ]; then k=x; else k=f; fi; '
  + 'printf "%s\\0%s\\0" "$k" "$name"; n=$((n+1)); [ "$n" -gt ' + PER_FOLDER + ' ] && break; done; test -d "$1"';
const CREATE = 'case $1 in */) mkdir -p -- "$1" ;; *) if [ -e "$1" ] || [ -L "$1" ]; then echo "${1##*/} already exists" >&2; exit 1; fi; '
  + 'mkdir -p -- "$(dirname -- "$1")" && : > "$1" ;; esac';
const RENAME = 'if [ -e "$2" ] || [ -L "$2" ]; then echo "${2##*/} already exists" >&2; exit 1; fi; '
  + 'mkdir -p -- "$(dirname -- "$2")" && mv -- "$1" "$2"';
const PASTE = 'mode=$1; dir=$2; shift 2; rc=0; for p; do d="$dir/${p##*/}"; '
  + 'if [ -e "$d" ] || [ -L "$d" ]; then echo "${p##*/} is already in ${dir##*/}" >&2; rc=1; continue; fi; '
  + 'if [ "$mode" = cut ]; then mv -- "$p" "$d" || rc=1; else cp -R -- "$p" "$d" || rc=1; fi; done; exit $rc';
const TRASH = 'PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"; '
  + 'if command -v trash >/dev/null 2>&1; then exec trash "$@"; fi; '
  + 'if command -v gio >/dev/null 2>&1; then exec gio trash -- "$@"; fi; '
  + 'if command -v trash-put >/dev/null 2>&1; then exec trash-put -- "$@"; fi; '
  + 'if [ "$(uname -s)" = Darwin ]; then for p; do osascript -e "on run a" '
  + '-e "tell application \\"Finder\\" to delete (POSIX file (item 1 of a) as alias)" -e "end run" "$p" >/dev/null || exit 1; done; exit 0; fi; '
  + 'echo "No trash command here (gio, trash-put or trash): d deletes instead." >&2; exit 3';
// The OS clipboard, on this computer: what a mod has no call for.
const COPY = 'if command -v pbcopy >/dev/null 2>&1; then printf %s "$1" | pbcopy; '
  + 'elif [ -n "$WAYLAND_DISPLAY" ] && command -v wl-copy >/dev/null 2>&1; then printf %s "$1" | wl-copy; '
  + 'elif command -v xclip >/dev/null 2>&1; then printf %s "$1" | xclip -selection clipboard; '
  + 'elif command -v xsel >/dev/null 2>&1; then printf %s "$1" | xsel -ib; '
  + 'else echo "No clipboard tool here (pbcopy, wl-copy, xclip or xsel)." >&2; exit 3; fi';
// nvim's server in the big nvim (sd-bar), as sd-open reaches it.
const REMOTE = 'sock="$HOME/.cache/sd-herdr-app/nvim-$1.sock"; [ -S "$sock" ] || exit 3; '
  + 'PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"; '
  + 'exec nvim --server "$sock" --remote-expr "$2"';

// ---- helpers ------------------------------------------------------------------

const NAMED = new Set([
  "tab", "enter", "escape", "backspace", "delete", "space", "left", "right", "up", "down",
  "home", "end", "pageup", "pagedown", "insert",
]);

// A keypress as the table below names it: a typed character as typed ("a",
// "G", "?"), a named key ("enter", "shift-tab"), else the chord ("ctrl-v").
// The same rules as sd-prefix's chord().
export function chord(e) {
  const m = e.modifiers ?? {};
  const key = String(e.key ?? "").toLowerCase();
  if (!m.control && !m.alt && !m.platform) {
    if (NAMED.has(key)) return (m.shift ? "shift-" : "") + key;
    const c = e.key_char;
    if (typeof c === "string" && c.length > 0 && c.trim() === c) return c;
    if (key.length === 1) return m.shift ? key.toUpperCase() : key;
    return key;
  }
  const mods = [m.control && "ctrl", m.alt && "alt", m.shift && "shift", m.platform && "cmd"];
  return [...mods.filter(Boolean), key].join("-");
}

const join = (dir, name) => (dir.endsWith("/") ? dir + name : `${dir}/${name}`);
const parentOf = (path) => (path.includes("/") ? path.slice(0, path.lastIndexOf("/")) : "");
const dirname = (abs) => abs.replace(/\/[^/]+\/?$/, "") || "/";
// A folder as the shell prompts draw it (shell/prompt.sh): the last two
// directories once it is deeper than that, "…" for the rest.
//   ~/a/b -> ~/a/b    ~/a/b/c -> …/b/c    /usr/local/share -> …/local/share
const shortPath = (p) => {
  if (!p || p === "~" || p === "/") return p ?? "";
  const parts = p.replace(/^~?\//, "").replace(/\/+$/, "").split("/");
  return parts.length > 2 ? "…/" + parts.slice(-2).join("/") : p;
};
const basename = (abs) => abs.replace(/\/+$/, "").split("/").pop();
const shellQuote = (s) => (/^[A-Za-z0-9_./~+-]+$/.test(s) ? s : "'" + s.replace(/'/g, "'\\''") + "'");
const vimString = (s) => "'" + String(s).replace(/'/g, "''") + "'";
const socketId = (address) => String(address).split("/").pop().replace(/[^A-Za-z0-9_-]/g, "_");
const machineOf = (address) => (String(address).includes("/") ? String(address).split("/")[0] : null);

function label(t, key) {
  const l = t?.labels;
  if (!l) return null;
  if (Array.isArray(l)) {
    const hit = l.find((s) => String(s).startsWith(key + "="));
    return hit ? String(hit).slice(key.length + 1) : null;
  }
  return l[key] ?? null;
}

function hostsMod(node, name) {
  if (!node || typeof node !== "object") return false;
  if (node.content?.mod === name) return true;
  return (node.children ?? []).some((c) => hostsMod(c, name));
}

// Where the tree is: the focused pane's folder, on its space's machine.
function location() {
  const f = focused();
  const space = spaces().find((s) => s.active);
  const pane = f?.pane ? panes().find((p) => p.pane === f.pane) : null;
  return { cwd: pane?.cwd || f?.cwd || space?.folder || null, on: space?.machine ?? null, space: space?.id ?? null };
}

// `git status` letters → nvim-tree's states.
function states(xy) {
  const s = new Set();
  if (xy === "!!") s.add("ignored");
  else if (xy === "??") s.add("untracked");
  else if (xy.includes("U") || xy === "AA" || xy === "DD") s.add("unmerged");
  else {
    const [x, y] = xy;
    if (x === "D" || y === "D") s.add("deleted");
    if (x !== " " && x !== "D") s.add("staged");
    if (y === "M" || y === "T") s.add("dirty");
  }
  return s;
}

const HELP = [
  ["OPEN / NAVIGATE", [
    ["Enter", "open file & jump to it (toggle folder)"],
    ["o", "open file, stay in tree"],
    ["Tab", "preview (stay in tree)"],
    ["l / h", "open folder / close it, or go to parent"],
    ["Ctrl+v Ctrl+x Ctrl+t", "open in vsplit / split / tab of nvim"],
    ["j k  gg G  Ctrl+d Ctrl+u", "move"],
    ["P  /  Backspace", "jump to parent / close parent"],
    ["K  /  J", "first / last sibling"],
    ["-  /  Ctrl+]", "root up a folder / root into this folder"],
  ]],
  ["FILE OPERATIONS", [
    ["a", "create file / folder (end with / for a folder)"],
    ["r", "rename"],
    ["d  /  D", "delete / trash"],
    ["x  c  p", "cut / copy / paste"],
    ["y  Y  gy", "copy name / relative path / absolute path"],
    ["T", "paste the path into the focused pane (the agent)"],
    ["s", "open with the system's app"],
    ["Ctrl+k", "file info"],
  ]],
  ["VIEW / FILTER", [
    ["H  /  I", "toggle dotfiles / gitignored files"],
    ["f  /  F", "live filter / clear filter (/ filters too)"],
    ["E  /  W", "expand all / collapse all"],
    ["R", "refresh"],
    ["]c  /  [c", "next / previous git change"],
  ]],
  ["LEAVE", [
    ["Alt+h  /  Esc", "back to the panes (Alt+l comes back)"],
    ["q", "close the panel"],
    ["g?  /  ?", "this help"],
  ]],
];

// ---- the view -----------------------------------------------------------------

export default class SdTree extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.scroll = ScrollHandle.new();
    this.input = InputState.new({});
    this.input.on("change", (_e, cx) => this.promptChanged(cx));
    this.input.on("submit", (_e, cx) => this.promptSubmit(cx));
    this.input.on("focus", () => { this.inputFocused = true; });
    this.input.on("blur", () => { this.inputFocused = false; });
    this.inputFocused = false;
    this.saved = new Map();  // context key -> { root, folders, cursorPath, hideDot, hideIgnored }
    this.context = null;
    this.entries = new Map(); // folder path relative to root ("" = root) -> [{name, kind}]
    this.folders = new Set(); // open folders
    this.loading = 0;
    this.gen = 0;
    this.git = { top: null, flags: new Map(), dirs: [], agg: new Map() };
    this.cursor = 0;
    this.cursorPath = null;
    this.pending = null;      // first key of a two-key sequence (g, ], [)
    this.prompt = null;       // { kind: "create"|"rename"|"filter", base, path }
    this.confirm = null;      // { kind: "delete"|"trash", paths }
    this.clip = null;         // { mode: "cut"|"copy", paths }
    this.filter = "";
    this.hideDot = false;
    this.hideIgnored = false;
    this.help = false;
    this.keys = false;
    this.opened = null;       // the big nvim's current file
    this.dirty = false;
    this.pollAt = 0;
    this.lostAt = 0;          // when the keyboard last went elsewhere
    if (checking()) return;
    cx.spawn(async (cx) => {
      for (;;) {
        const c = await nextCommand();
        // Ctrl+b E with the tree in view: put it away when it had the
        // keyboard a moment ago (the prefix popup took it), else take it.
        // Back to the panes first if closing the popup gave the keyboard
        // back to the tree; if it went to the pane, it stays there.
        if (c === "toggle" && (this.keys || Date.now() - this.lostAt < 1500)) {
          await cx.sleep(60);
          const mine = this.handle.is_focused() || this.inputFocused;
          this.setKeys(false);
          this.lostAt = 0;
          if (mine) run("pane.go", { direction: "left" });
          run("layout.hide", { id: "panel" });
        } else if (c === "focus" || c === "toggle") {
          this.take();
          cx.notify();
          // Just shown (Ctrl+b E), the tree may not be drawn yet.
          await cx.sleep(120);
          if (!this.handle.is_focused()) this.handle.focus();
        }
        cx.notify();
      }
    });
    cx.timer.every(400, (cx) => this.tick(cx));
    cx.timer.every(OPENED_MS, (cx) => this.pollOpened(cx));
  }

  // ---- context and loading ----------------------------------------------

  get on() { return this.context?.on ?? null; }
  get root() { return this.context?.root ?? null; }
  abs(path) { return path ? join(this.root, path) : this.root; }

  follow(cx) {
    // Holding the keyboard, the tree stays put: focused() can describe the
    // pane behind it differently while a mod has the keys.
    if (this.keys && this.context) return;
    const { cwd, on, space } = location();
    const key = JSON.stringify([on, cwd]);
    if (this.context?.key === key) return;
    if (this.context) {
      this.saved.set(this.context.key, { root: this.context.root, folders: this.folders, cursorPath: this.cursorPath,
        hideDot: this.hideDot, hideIgnored: this.hideIgnored });
      this.context.watch?.cancel?.();
    }
    const saved = this.saved.get(key);
    this.context = { key, cwd, on, space, root: saved?.root ?? cwd };
    this.folders = new Set(saved?.folders ?? []);
    this.cursorPath = saved?.cursorPath ?? null;
    this.hideDot = saved?.hideDot ?? false;
    this.hideIgnored = saved?.hideIgnored ?? false;
    this.entries = new Map();
    this.git = { top: null, flags: new Map(), dirs: [], agg: new Map() };
    this.error = null;
    this.filter = "";
    this.reload(cx);
  }

  setRoot(root, cx) {
    if (!this.context || !root) return;
    const old = this.root;
    this.context.root = root;
    this.entries = new Map();
    // Keep what was open under the new root.
    const rel = (p) => {
      const a = join(old, p);
      return a.startsWith(root + "/") ? a.slice(root.length + 1) : null;
    };
    this.folders = new Set([...this.folders].map(rel).filter(Boolean));
    if (old.startsWith(root + "/")) this.folders.add(old.slice(root.length + 1));
    this.cursorPath = old.startsWith(root + "/") ? old.slice(root.length + 1) : null;
    this.reload(cx);
  }

  async list(path, ctx) {
    const r = await exec("/bin/sh", ["-c", LIST, "sd-tree", this.abs(path)], { on: ctx.on });
    if (r.code !== 0) throw new Error(r.stderr.trim() || "Cannot list this folder");
    const f = r.stdout.split("\0"), out = [];
    for (let i = 0; i + 1 < f.length; i += 2) {
      if (!FILTERED.has(f[i + 1])) out.push({ name: f[i + 1], kind: f[i] });
    }
    const dir = (e) => e.kind === "d" || e.kind === "L";
    return out.sort((a, b) => Number(dir(b)) - Number(dir(a))
      || a.name.localeCompare(b.name, undefined, { sensitivity: "base" }));
  }

  current(ctx, gen) {
    return this.context === ctx && this.gen === gen;
  }

  reload(cx) {
    const ctx = this.context;
    if (!ctx?.root) return;
    const gen = ++this.gen;
    this.loading++;
    this.dirty = false;
    this.pollAt = Date.now() + POLL_MS;
    this.watch(ctx, cx);
    cx.spawn(async (cx) => {
      try {
        const entries = new Map();
        for (const path of ["", ...[...this.folders].sort()]) {
          if (path && !entries.has(parentOf(path))) continue;
          try {
            entries.set(path, await this.list(path, ctx));
          } catch (e) {
            if (!path) throw e;
            this.folders.delete(path);
          }
          if (!this.current(ctx, gen)) return;
        }
        this.entries = entries;
        this.error = null;
        cx.notify();
        await this.loadGit(ctx, gen);
      } catch (e) {
        if (this.current(ctx, gen)) this.error = String(e?.message ?? e);
      } finally {
        this.loading--;
        cx.notify();
      }
    });
  }

  async loadGit(ctx, gen) {
    const top = await exec("git", ["rev-parse", "--show-toplevel"], { cwd: ctx.root, on: ctx.on }).catch(() => null);
    if (!this.current(ctx, gen)) return;
    if (top?.code !== 0) {
      this.git = { top: null, flags: new Map(), dirs: [], agg: new Map() };
      return;
    }
    const root = top.stdout.trim();
    const r = await exec("git", ["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain=v1", "-z",
      "--no-renames", "--untracked-files=normal", "--ignored=traditional"], { cwd: root, on: ctx.on }).catch(() => null);
    if (!this.current(ctx, gen) || r?.code !== 0) return;
    const flags = new Map(), dirs = [], agg = new Map();
    for (const entry of r.stdout.split("\0")) {
      if (entry.length < 4) continue;
      const s = states(entry.slice(0, 2));
      const rel = entry.slice(3);
      const abs = join(root, rel.replace(/\/$/, ""));
      if (rel.endsWith("/")) dirs.push([abs, s]);
      else flags.set(abs, s);
      if (s.has("ignored")) continue;
      // nvim-tree's git.show_on_dirs: a folder wears what is inside it.
      for (let d = dirname(abs); d.length >= root.length && d !== "/"; d = dirname(d)) {
        const a = agg.get(d) ?? new Set();
        for (const x of s) a.add(x);
        agg.set(d, a);
        if (d === root) break;
      }
    }
    this.git = { top: root, flags, dirs, agg };
  }

  watch(ctx, cx) {
    if (ctx.on || ctx.watchRoot === ctx.root) return;
    ctx.watch?.cancel?.();
    const root = (ctx.watchRoot = ctx.root);
    cx.spawn(async (cx) => {
      try {
        while (this.context === ctx && ctx.watchRoot === root) {
          ctx.watch = watchFolder(root);
          const paths = await ctx.watch;
          if (paths.length && this.context === ctx) this.dirty = true;
        }
      } catch {
        if (ctx.watchRoot === root) ctx.watchRoot = null; // too big to watch: the poll carries it
      }
    });
  }

  tick(cx) {
    const has = this.handle.is_focused() || this.inputFocused;
    if (has !== this.keys) {
      this.setKeys(has);
      cx.notify();
    }
    if (window()?.active === false || this.loading || !this.context || !this.visible()) return;
    if (this.dirty || Date.now() >= this.pollAt) this.reload(cx);
  }

  // In view: the panel is shown with this tree in front. Hidden, a copy
  // stays alive (and its timers run), so polls wait until it shows again.
  visible() {
    const root = layout();
    const find = (n, id) => (!n || typeof n !== "object" ? null : n.id === id ? n
      : (n.children ?? []).reduce((hit, c) => hit ?? find(c, id), null));
    const panel = find(root, "panel"), body = find(root, "panel-body");
    if (!panel || !body) return true;
    return !panel.hidden && (body.active ?? "files") === "files";
  }

  // The panel or the layout went: stop watching the folder.
  async close() {
    this.context?.watch?.cancel?.();
    if (this.keys) setShared("sd-tree.keys", false);
  }

  setKeys(v) {
    if (this.keys && !v) this.lostAt = Date.now();
    this.keys = v;
    setShared("sd-tree.keys", v);
  }

  take() {
    this.handle.focus();
    this.setKeys(true);
  }

  // Back to the panes: the nearest one to the left, as Alt+h would.
  leave() {
    if (!this.keys) return;
    this.setKeys(false);
    this.lostAt = 0;
    run("pane.go", { direction: "left" });
  }

  async loadFolder(path, cx) {
    const ctx = this.context, gen = this.gen;
    try {
      const list = await this.list(path, ctx);
      if (this.context !== ctx || gen !== this.gen) return;
      this.entries.set(path, list);
    } catch (e) {
      this.folders.delete(path);
      notify({ title: "Cannot open " + basename(this.abs(path)), body: String(e?.message ?? e), level: "error" });
    }
    cx.notify();
  }

  unfold(path, cx) {
    if (this.folders.has(path)) return;
    this.folders.add(path);
    if (!this.entries.has(path)) cx.spawn(async (cx) => this.loadFolder(path, cx));
  }

  fold(path) {
    for (const f of [...this.folders]) if (f === path || f.startsWith(path + "/")) this.folders.delete(f);
  }

  // ---- what is shown ------------------------------------------------------

  isDir(e) { return e.kind === "d" || e.kind === "L"; }

  status(abs, dir) {
    let s = this.git.flags.get(abs) ?? null;
    if (!s) for (const [d, set] of this.git.dirs) if (abs === d || abs.startsWith(d + "/")) { s = set; break; }
    if (dir) {
      const a = this.git.agg.get(abs);
      if (a) s = s ? new Set([...s, ...a]) : a;
    }
    return s;
  }

  // The flat list of rows: every entry of every open folder, nvim-tree's
  // order, with the indent markers each needs.
  rows() {
    const out = [];
    const f = this.filter.toLowerCase();
    const matches = new Map();
    const hit = (path, e) => {
      if (!f) return true;
      if (matches.has(path)) return matches.get(path);
      let ok = e.name.toLowerCase().includes(f);
      if (!ok && this.isDir(e)) ok = (this.entries.get(path) ?? []).some((c) => hit(`${path}/${c.name}`, c));
      matches.set(path, ok);
      return ok;
    };
    const walk = (prefix, depth, guides) => {
      const list = (this.entries.get(prefix) ?? []).filter((e) => {
        const path = prefix ? `${prefix}/${e.name}` : e.name;
        if (this.hideDot && e.name.startsWith(".")) return false;
        if (this.hideIgnored && this.status(this.abs(path), false)?.has("ignored")) return false;
        return hit(path, e);
      });
      list.forEach((e, i) => {
        if (out.length >= TOTAL) return;
        const path = prefix ? `${prefix}/${e.name}` : e.name;
        const last = i === list.length - 1;
        const dir = this.isDir(e);
        const open = dir && (this.folders.has(path) || (Boolean(f) && this.entries.has(path)));
        out.push({ path, entry: e, depth, guides, last, dir, open });
        if (open) walk(path, depth + 1, [...guides, !last]);
      });
    };
    walk("", 0, []);
    return out;
  }

  // `│ ` for an ancestor with siblings still to come, `└ ` / `│ ` for the
  // row itself: nvim-tree's indent_markers.
  indent(r) {
    if (r.depth === 0) return "";
    let s = "";
    for (let i = 1; i < r.guides.length; i++) s += r.guides[i] ? "│ " : "  ";
    return s + (r.last ? "└ " : "│ ");
  }

  // ---- actions ------------------------------------------------------------

  row(rows) { return rows[this.cursor] ?? null; }

  // The cursor follows its path when rows come and go above it.
  sync(rows) {
    if (!rows.length) return;
    const at = this.cursorPath ? rows.findIndex((r) => r.path === this.cursorPath) : -1;
    this.cursor = at >= 0 ? at : Math.max(0, Math.min(this.cursor, rows.length - 1));
  }

  move(rows, to) {
    if (!rows.length) return;
    this.cursor = Math.max(0, Math.min(rows.length - 1, to));
    this.cursorPath = rows[this.cursor].path;
    this.scroll.scroll_to_item(this.cursor);
  }

  moveToPath(rows, path) {
    const i = rows.findIndex((r) => r.path === path);
    if (i >= 0) this.move(rows, i);
  }

  // A file into the big nvim (sd-bar), or a new nvim split where there is no
  // sd-bar. focus: the keyboard goes to nvim (Enter) or stays here (o, Tab).
  openFile(abs, { focus = true, how = "" } = {}) {
    if (hostsMod(layout(), "sd-bar")) {
      setShared("sd-bar.open", { id: `${Date.now()}-${Math.random()}`, path: abs, line: 0, column: 0, how,
        focus, refocus: focus ? null : "sd-tree" });
      run("sd-bar.open");
    } else {
      const args = { argv: ["nvim", abs], place: "right" };
      if (this.root) args.folder = this.root;
      run("terminal.open", args);
    }
    if (focus) this.leave();
  }

  activate(r, cx, how = "", focus = true) {
    if (!r) return;
    if (r.dir) {
      if (this.folders.has(r.path)) this.fold(r.path);
      else this.unfold(r.path, cx);
      return;
    }
    this.openFile(this.abs(r.path), { focus, how });
  }

  async sh(script, args, { local = false } = {}) {
    const r = await exec("/bin/sh", ["-c", script, "sd-tree", ...args], { on: local ? null : this.on });
    if (r.code !== 0) throw new Error(r.stderr.trim() || `exited ${r.code}`);
    return r;
  }

  op(title, cx, body) {
    cx.spawn(async (cx) => {
      try {
        await body(cx);
      } catch (e) {
        notify({ title, body: String(e?.message ?? e), level: "error" });
      }
      this.reload(cx);
      cx.notify();
    });
  }

  copyText(text, what, cx) {
    cx.spawn(async () => {
      try {
        await this.sh(COPY, [text], { local: true });
        notify({ title: `Copied ${what}`, body: text, level: "info" });
      } catch (e) {
        notify({ title: "Couldn't copy", body: String(e?.message ?? e), level: "error" });
      }
    });
  }

  // T: the path into the focused pane's program, as if pasted (no Enter).
  handToAgent(abs, cx) {
    cx.spawn(async () => {
      try {
        await this.sh(COPY, [shellQuote(abs) + " "], { local: true });
        run("terminal.paste");
      } catch (e) {
        notify({ title: "Couldn't hand the path over", body: String(e?.message ?? e), level: "error" });
      }
    });
  }

  // The folder a new file or a paste goes into: the cursor's folder, or the
  // folder the cursor's file is in.
  targetDir(r) {
    if (!r) return "";
    return r.dir ? r.path : parentOf(r.path);
  }

  ask(kind, base, value, cx) {
    this.prompt = { kind, base };
    this.input.set_value(value);
    this.input.focus();
    cx.notify();
  }

  endPrompt(cx) {
    this.prompt = null;
    this.handle.focus();
    cx.notify();
  }

  promptChanged(cx) {
    if (this.prompt?.kind === "filter") {
      this.filter = this.input.value();
      this.cursor = 0;
      cx.notify();
    }
  }

  promptSubmit(cx) {
    const p = this.prompt;
    if (!p) return;
    const text = this.input.value().trim();
    this.endPrompt(cx);
    if (p.kind === "filter" || !text) return;
    if (p.kind === "create") {
      const rel = p.base ? `${p.base}/${text}` : text;
      this.op("Couldn't create " + text, cx, async () => {
        await this.sh(CREATE, [this.abs(rel)]);
        const clean = rel.replace(/\/+$/, "");
        for (let d = parentOf(clean); d; d = parentOf(d)) this.folders.add(d);
        this.cursorPath = clean;
      });
    } else if (p.kind === "rename") {
      const from = this.abs(p.path);
      const to = join(dirname(from), text);
      this.op("Couldn't rename " + basename(from), cx, async () => {
        await this.sh(RENAME, [from, to]);
        this.cursorPath = parentOf(p.path) ? `${parentOf(p.path)}/${text}` : text;
      });
    }
  }

  confirmed(cx) {
    const c = this.confirm;
    this.confirm = null;
    if (!c) return;
    if (c.kind === "delete") {
      this.op("Couldn't delete", cx, async () => {
        const r = await exec("rm", ["-rf", "--", ...c.paths], { on: this.on });
        if (r.code !== 0) throw new Error(r.stderr.trim());
      });
    } else {
      this.op("Couldn't move to the trash", cx, async () => { await this.sh(TRASH, c.paths); });
    }
  }

  paste(r, cx) {
    const clip = this.clip;
    if (!clip?.paths.length) return;
    const dir = this.targetDir(r);
    if (clip.mode === "cut") this.clip = null;
    this.op("Couldn't paste", cx, async () => {
      if (dir) this.folders.add(dir);
      await this.sh(PASTE, [clip.mode, this.abs(dir), ...clip.paths]);
    });
  }

  clipToggle(mode, r, cx) {
    if (!r) return;
    const abs = this.abs(r.path);
    if (this.clip?.mode !== mode) this.clip = { mode, paths: [] };
    const i = this.clip.paths.indexOf(abs);
    if (i >= 0) this.clip.paths.splice(i, 1);
    else this.clip.paths.push(abs);
    if (!this.clip.paths.length) this.clip = null;
    cx.notify();
  }

  expandAll(cx) {
    cx.spawn(async (cx) => {
      const ctx = this.context;
      let budget = EXPAND_MAX;
      const queue = [""];
      while (queue.length && budget > 0 && this.context === ctx) {
        const path = queue.shift();
        if (!this.entries.has(path)) {
          await this.loadFolder(path, cx);
          budget--;
        }
        if (path) this.folders.add(path);
        for (const e of this.entries.get(path) ?? []) {
          const p = path ? `${path}/${e.name}` : e.name;
          if (e.kind === "d" && !this.status(this.abs(p), false)?.has("ignored")) queue.push(p);
        }
      }
      if (budget <= 0) notify({ title: "Expanded the first " + EXPAND_MAX + " folders", body: "", level: "info" });
      cx.notify();
    });
  }

  nextChange(rows, dir) {
    const changed = (r) => {
      const s = this.status(this.abs(r.path), r.dir);
      return s && [...s].some((x) => x !== "ignored");
    };
    for (let i = 1; i <= rows.length; i++) {
      const j = (this.cursor + dir * i + rows.length * 2) % rows.length;
      if (changed(rows[j])) return this.move(rows, j);
    }
  }

  info(r, cx) {
    if (!r) return;
    cx.spawn(async () => {
      const x = await exec("ls", ["-ld", "--", this.abs(r.path)], { on: this.on }).catch(() => null);
      notify({ title: r.entry.name, body: (x?.stdout ?? "").trim() || this.abs(r.path), level: "info" });
    });
  }

  systemOpen(r, cx) {
    if (!r) return;
    if (this.on) {
      notify({ title: "That file is on " + this.on, body: "s opens files of this computer only.", level: "info" });
      return;
    }
    cx.spawn(async () => {
      const opener = window()?.platform === "macos" ? "open" : "xdg-open";
      const x = await exec(opener, [this.abs(r.path)]).catch((e) => ({ code: 1, stderr: String(e) }));
      if (x.code !== 0) notify({ title: "Couldn't open it", body: x.stderr || opener + " failed", level: "error" });
    });
  }

  // ---- the keys -----------------------------------------------------------

  key(e, cx) {
    const k = chord(e);
    cx.stop_propagation();
    if (this.prompt) {
      if (k === "escape") {
        if (this.prompt.kind === "filter") this.filter = "";
        this.endPrompt(cx);
      }
      return;
    }
    const rows = this.rows();
    this.sync(rows);
    if (this.confirm) {
      if (k === "y" || k === "Y" || k === "enter") this.confirmed(cx);
      else this.confirm = null;
      cx.notify();
      return;
    }
    if (this.help) {
      if (["escape", "q", "?", "g", "enter"].includes(k)) this.help = false;
      cx.notify();
      return;
    }
    const seq = this.pending ? `${this.pending} ${k}` : null;
    this.pending = null;
    const r = this.row(rows);
    switch (seq) {
      case "g g": return this.move(rows, 0), cx.notify();
      case "g y": return r && this.copyText(this.abs(r.path), "the absolute path", cx);
      case "g ?": this.help = true; return cx.notify();
      case "] c": this.nextChange(rows, 1); return cx.notify();
      case "[ c": this.nextChange(rows, -1); return cx.notify();
      default: if (seq) return cx.notify();
    }
    switch (k) {
      case "g": case "]": case "[": this.pending = k; return;
      case "j": case "down": this.move(rows, this.cursor + 1); break;
      case "k": case "up": this.move(rows, this.cursor - 1); break;
      case "G": case "end": this.move(rows, rows.length - 1); break;
      case "home": this.move(rows, 0); break;
      case "ctrl-d": case "pagedown": this.move(rows, this.cursor + HALF_PAGE); break;
      case "ctrl-u": case "pageup": this.move(rows, this.cursor - HALF_PAGE); break;
      case "enter": this.activate(r, cx); break;
      case "o": case "tab": this.activate(r, cx, "", false); break;
      case "ctrl-v": if (r && !r.dir) this.activate(r, cx, "vsplit"); break;
      case "ctrl-x": if (r && !r.dir) this.activate(r, cx, "split"); break;
      case "ctrl-t": if (r && !r.dir) this.activate(r, cx, "tab"); break;
      case "l": case "right":
        if (r?.dir) this.unfold(r.path, cx);
        else this.activate(r, cx, "", false);
        break;
      case "h": case "left":
        if (r?.dir && this.folders.has(r.path)) this.fold(r.path);
        else if (r && parentOf(r.path)) this.moveToPath(rows, parentOf(r.path));
        break;
      case "P": if (r && parentOf(r.path)) this.moveToPath(rows, parentOf(r.path)); break;
      case "backspace": {
        const p = r && (r.dir && this.folders.has(r.path) ? r.path : parentOf(r.path));
        if (p) { this.fold(p); this.moveToPath(this.rows(), p); }
        break;
      }
      case "K": case "J": {
        if (!r) break;
        const sibs = rows.map((x, i) => [x, i]).filter(([x]) => parentOf(x.path) === parentOf(r.path));
        const [, i] = k === "K" ? sibs[0] : sibs[sibs.length - 1];
        this.move(rows, i);
        break;
      }
      case "-": if (this.root && this.root !== "/") this.setRoot(dirname(this.root), cx); break;
      case "ctrl-]": if (r?.dir) this.setRoot(this.abs(r.path), cx); break;
      case "a": this.ask("create", this.targetDir(r), "", cx); break;
      case "r": if (r) { this.ask("rename", null, r.entry.name, cx); this.prompt.path = r.path; } break;
      case "d": if (r) this.confirm = { kind: "delete", paths: [this.abs(r.path)], name: r.entry.name }; break;
      case "D": if (r) this.confirm = { kind: "trash", paths: [this.abs(r.path)], name: r.entry.name }; break;
      case "x": this.clipToggle("cut", r, cx); break;
      case "c": this.clipToggle("copy", r, cx); break;
      case "p": this.paste(r, cx); break;
      case "y": if (r) this.copyText(r.entry.name, "the name", cx); break;
      case "Y": if (r) this.copyText(r.path, "the relative path", cx); break;
      case "T": if (r) this.handToAgent(this.abs(r.path), cx); break;
      case "s": this.systemOpen(r, cx); break;
      case "ctrl-k": this.info(r, cx); break;
      case "H": this.hideDot = !this.hideDot; break;
      case "I": this.hideIgnored = !this.hideIgnored; break;
      case "f": case "/": this.ask("filter", null, this.filter, cx); break;
      case "F": this.filter = ""; break;
      case "E": this.expandAll(cx); break;
      case "W": this.folders = new Set(); this.cursor = 0; break;
      case "R": this.reload(cx); break;
      case "?": this.help = true; break;
      case "q": this.leave(); run("layout.hide", { id: "panel" }); break;
      case "escape": this.leave(); break;
      default: break;
    }
    cx.notify();
  }

  // ---- the big nvim's current file ------------------------------------------

  pollOpened(cx) {
    if (window()?.active === false || !this.context?.space || !this.visible()) return;
    const t = terminals().find((x) => label(x, "sd.kind") === "nvim" && label(x, "sd.space") === this.context.space);
    if (!t) {
      if (this.opened) { this.opened = null; cx.notify(); }
      return;
    }
    if (this.asking) return;
    this.asking = true;
    cx.spawn(async (cx) => {
      try {
        const expr = `luaeval('require("somya.core.herdr_app").current()')`;
        const r = await exec("/bin/sh", ["-c", REMOTE, "sd", socketId(t.address), expr], { on: machineOf(t.address), timeout: 3000 });
        const path = r.code === 0 ? r.stdout.trim() : "";
        if (path && path !== this.opened) {
          this.opened = path;
          this.reveal(path, cx);
          cx.notify();
        }
      } catch {
        // an nvim without this repo's config: nothing to highlight
      } finally {
        this.asking = false;
      }
    });
  }

  // nvim-tree's update_focused_file: open the folders down to it, and put
  // the cursor there unless you are steering the tree yourself.
  reveal(abs, cx) {
    const root = this.root;
    if (!root || !abs.startsWith(root + "/")) return;
    const rel = abs.slice(root.length + 1);
    cx.spawn(async (cx) => {
      const parts = rel.split("/");
      for (let i = 1; i < parts.length; i++) {
        const dir = parts.slice(0, i).join("/");
        this.folders.add(dir);
        if (!this.entries.has(dir)) await this.loadFolder(dir, cx);
      }
      if (!this.keys) {
        this.cursorPath = rel;
        const rows = this.rows();
        const i = rows.findIndex((r) => r.path === rel);
        if (i >= 0) this.move(rows, i);
      }
      cx.notify();
    });
  }

  // ---- drawing --------------------------------------------------------------

  gitGlyphs(s, t) {
    if (!s) return null;
    const color = { unmerged: t.ansi1, deleted: t.ansi1, dirty: t.ansi3, renamed: t.ansi5,
      staged: t.ansi2, untracked: t.ansi4, ignored: t.dim };
    const shown = GIT.filter(([name]) => s.has(name)).slice(0, 2);
    if (!shown.length) return null;
    return h_flex().flex_none().gap(2).children(shown.map(([name, glyph]) => div().text_color(color[name]).child(glyph)));
  }

  drawRow(r, i, t) {
    const abs = this.abs(r.path);
    const e = r.entry;
    const s = this.status(abs, r.dir);
    const ignored = s?.has("ignored");
    const opened = !r.dir && abs === this.opened;
    const clipped = this.clip?.paths.includes(abs);
    let icon, iconColor, nameColor = t.foreground;
    if (r.dir) {
      const empty = this.entries.has(r.path) && !this.entries.get(r.path).length;
      icon = e.kind === "L" ? FOLDER.symlink : empty ? (r.open ? FOLDER.emptyOpen : FOLDER.empty) : r.open ? FOLDER.open : FOLDER.closed;
      iconColor = t.ansi4;
      nameColor = t.ansi4;
    } else if (e.kind === "l") {
      icon = SYMLINK;
      iconColor = t.ansi6;
      nameColor = t.ansi6;
    } else {
      const fi = fileIcon(e.name);
      icon = fi.icon;
      iconColor = fi.color ?? t.muted;
      if (e.kind === "x") nameColor = t.ansi2;
      else if (SPECIAL.has(e.name.toLowerCase())) nameColor = t.ansi3;
    }
    if (ignored) nameColor = t.dim;
    if (opened) nameColor = t.accent;
    const cursor = i === this.cursor;
    return h_flex().id(`sd-tree-${r.path}`).h(ROW_H).flex_none().px(8).items_center().whitespace_nowrap()
      .when(cursor, (el) => el.bg(this.keys ? t.selected : t.hover))
      .hover((st) => st.bg(t.hover)).cursor_pointer()
      .drag_paths([abs], { on: this.on })
      .on_mouse_down("left", () => this.handle.focus())
      // A click opens a file and keeps the keyboard here; a double-click
      // goes to nvim. A folder toggles on the first click only.
      .on_click((ev, cx) => {
        this.setKeys(true);
        this.cursor = i;
        this.cursorPath = r.path;
        const twice = (ev?.click_count ?? 1) >= 2;
        if (!(r.dir && twice)) this.activate(r, cx, "", twice);
        cx.notify();
      })
      .child(div().flex_none().text_color(t.dim).child(this.indent(r)))
      .child(div().flex_none().w(14).text_color(t.muted).child(r.dir ? (r.open ? "-" : "+") : ""))
      .child(div().flex_none().w(20).text_color(iconColor).child(icon))
      .child(div().flex_1().min_w(0).truncate().text_color(nameColor)
        .when(opened || (r.dir && r.open) || e.kind === "x", (el) => el.font_semibold())
        .when(clipped, (el) => el.opacity(0.55))
        .child(e.name))
      .child(this.gitGlyphs(s, t) ?? div());
  }

  drawHelp(t) {
    return v_flex().id("sd-tree-help").flex_1().min_h(0).overflow_y_scrollbar().p(10).gap(10).children(HELP.map(([title, keys]) =>
      v_flex().gap(1)
        .child(div().text_size(11).font_semibold().text_color(t.accent).child(title))
        .children(keys.map(([k, what]) => h_flex().gap(8).items_start()
          .child(div().w(128).flex_none().text_color(t.ansi3).child(k))
          .child(div().flex_1().min_w(0).text_color(t.foreground).child(what))))));
  }

  drawBar(t) {
    const bar = (el) => el.h(30).flex_none().px(10).items_center().gap(8).border_t(1).border_color(t.border).text_size(12);
    if (this.prompt) {
      const what = { create: "Create", rename: "Rename to", filter: "Filter" }[this.prompt.kind];
      const hint = this.prompt.kind === "create" ? (this.prompt.base ? this.prompt.base + "/" : "./") : "";
      return bar(h_flex())
        .child(div().flex_none().text_color(t.accent).font_semibold().child(what))
        .when(Boolean(hint), (el) => el.child(div().flex_none().text_color(t.dim).child(hint)))
        .child(Input.new(this.input).flex_1().h(22).px(6).rounded(5).border_1().border_color(t.accent)
          .bg(t.background).text_color(t.foreground).text_size(12.5));
    }
    if (this.confirm) {
      const verb = this.confirm.kind === "delete" ? "Delete" : "Move to the trash";
      return bar(h_flex()).child(div().text_color(this.confirm.kind === "delete" ? t.ansi1 : t.ansi3).font_semibold()
        .child(`${verb} ${this.confirm.name}? y / N`));
    }
    const bits = [];
    if (this.filter) bits.push(`filter: ${this.filter} (F clears)`);
    if (this.clip) bits.push(`${this.clip.paths.length} to ${this.clip.mode === "cut" ? "move" : "copy"} · p pastes`);
    if (this.hideDot) bits.push("dotfiles hidden (H)");
    if (this.hideIgnored) bits.push("gitignored hidden (I)");
    if (!bits.length && !this.keys) return null;
    return bar(h_flex()).child(div().flex_1().min_w(0).truncate().text_color(t.muted).child(bits.join(" · ")))
      .when(this.keys, (el) => el.child(div().flex_none().text_color(t.dim).child("g? help")));
  }

  render(cx) {
    this.follow(cx);
    const t = theme();
    const st = settings() ?? {};
    const font = st.font_family;
    const size = Math.min(13.5, Number(st.font_size) || 13);
    const rows = this.help ? [] : this.rows();
    this.sync(rows);
    const root = this.root ?? "";
    const h = home();
    const fullRoot = !this.on && h && (root === h || root.startsWith(h + "/")) ? "~" + root.slice(h.length) : root;
    const shownRoot = shortPath(fullRoot);
    const where = this.on ? `${this.on}:` : "";
    const bar = this.drawBar(t);
    return v_flex().id("sd-tree").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
      .size_full().min_h(0).overflow_hidden().text_color(t.foreground).text_size(size)
      .when(Boolean(font), (el) => el.font_family(font))
      .child(h_flex().h(32).flex_none().px(10).gap(6).items_center()
        .child(div().flex_none().text_color(t.ansi4).child(FOLDER.open))
        .child(div().id("sd-tree-root").flex_1().min_w(0).truncate().font_semibold().text_color(t.accent)
          .when(fullRoot !== shownRoot, (el) => el.tooltip(where + fullRoot))
          .child(where + (shownRoot || "No folder") + "/.."))
        .when(this.loading > 0, (el) => el.child(div().flex_none().text_color(t.dim).frames(["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"], 90))))
      .when(this.help, (el) => el.child(this.drawHelp(t)))
      .when(!this.help, (el) => el.child(v_flex().id("sd-tree-rows").flex_1().min_h(0).overflow_y_scrollbar()
        .track_scroll(this.scroll).pb(6)
        .children(rows.map((r, i) => this.drawRow(r, i, t)))
        .when(!rows.length, (el) => el.child(div().p(10).text_size(12).text_color(t.dim)
          .child(this.error || (this.loading ? "Loading…" : this.root ? (this.filter ? "Nothing matches" : "Empty folder") : "No folder"))))))
      .when(Boolean(bar), (el) => el.child(bar));
  }
}
