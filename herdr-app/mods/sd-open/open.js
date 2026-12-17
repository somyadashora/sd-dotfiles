// Opening a file in nvim from Herdr, shared by link.js (Ctrl/Cmd-click a
// path in a terminal) and main.js (pick a path out of a pane's output).
//
// An nvim in the same tab wins: nvim/lua/somya/core/herdr_app.lua starts a
// server in every nvim running in a Herdr app terminal, at
// ~/.cache/sd-herdr-app/nvim-<terminal>.sock (the terminal's address,
// $HC_TERMINAL_ID), so the file opens in the editor you are already reading
// in, and that pane takes focus. Where the layout has sd-bar (SD), its big
// nvim comes before that when it is in view in this tab, and after it
// otherwise: it is started, or brought forward, with the file. Elsewhere,
// with no nvim in the tab (or one without this repo's config): a new nvim
// opens to the right of the pane the path came from.

import { exec, layout, panes, run, setShared, shared, spaces } from "herdr";

// On the machine the nvim runs on (exec's `on`), with that machine's $HOME.
// PATH gains the usual install places: an app started from the Dock has
// only /usr/bin:/bin.
const REMOTE = 'sock="$HOME/.cache/sd-herdr-app/nvim-$1.sock"; [ -S "$sock" ] || exit 3; '
  + 'PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"; '
  + 'exec nvim --server "$sock" --remote-expr "$2"';

const vimString = (s) => "'" + String(s).replace(/'/g, "''") + "'";

// The address as the core on that machine knows it ("vps/t7" -> "t7"),
// made safe for a file name.
export function socketId(terminal) {
  return String(terminal).split("/").pop().replace(/[^A-Za-z0-9_-]/g, "_");
}

const BINARY = /\.(png|jpe?g|gif|webp|bmp|ico|svg|pdf|mp[34]|mov|webm|zip|gz|tgz|xz|bz2|tar|jar|o|a|so|dylib|exe|dll|class|pyc)$/i;

export function editable(path) {
  return Boolean(path) && !BINARY.test(path);
}

// path: absolute on `machine` (null: this computer). line/column 1-based or
// null. tab/pane: where the path came from.
function hostsMod(node, name) {
  if (!node || typeof node !== "object") return false;
  if (node.content?.mod === name) return true;
  return (node.children ?? []).some((c) => hostsMod(c, name));
}

// sd-bar's big nvim: the request goes in shared state, since a mod command
// carries no arguments.
function bigNvim(path, line, column) {
  setShared("sd-bar.open", { id: `${Date.now()}-${Math.random()}`, path, line: line ?? 0, column: column ?? 0, focus: true });
  run("sd-bar.open");
  return "big";
}

export async function openInNvim({ path, line = null, column = null, tab, pane, machine = null, cwd = null }) {
  const big = hostsMod(layout(), "sd-bar");
  if (big) {
    const space = spaces().find((s) => (s.tabs ?? []).some((t) => t.id === tab))?.id;
    const st = space ? (shared("sd-bar.shown") ?? {})[space] : null;
    if (st?.kind === "nvim" && st.tab === tab) return bigNvim(path, line, column);
  }
  const expr = `luaeval('require("somya.core.herdr_app").open(_A[1], _A[2], _A[3])', [${vimString(path)}, ${line ?? 0}, ${column ?? 0}])`;
  const here = panes().filter((p) => p.tab === tab && p.terminal && p.program?.key === "nvim");
  // The pane the path came from, then the focused one, then the rest.
  const rank = (p) => (p.pane === pane ? 0 : p.focused ? 1 : 2);
  here.sort((a, b) => rank(a) - rank(b));
  for (const p of here) {
    let r;
    try {
      r = await exec("/bin/sh", ["-c", REMOTE, "sd", socketId(p.terminal), expr], { on: machine, timeout: 4000 });
    } catch (e) {
      continue;
    }
    if (r.code === 0 && r.stdout.trim() === "ok") {
      run("pane.focus", { pane: p.pane });
      return "nvim";
    }
  }
  if (big) return bigNvim(path, line, column);
  const argv = ["nvim"];
  if (line) argv.push(`+call cursor(${line}, ${column || 1})`, "+normal! zz");
  argv.push(path);
  if (pane) run("pane.focus", { pane });
  const args = { argv, place: "right" };
  if (cwd) args.folder = cwd;
  run("terminal.open", args);
  return "split";
}
