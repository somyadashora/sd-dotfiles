// sd-open's pickers. sd-prefix opens this mod as an unsized window (so as
// big as what it draws: nothing) with props {action, terminal, pane, tab,
// cwd, machine}; it runs fzf in a dialog and opens the pick in nvim the way a
// Ctrl-click does (open.js: the big nvim in the SD layout). A window, because
// the waiting has to outlive sd-prefix's popup, which closes before the
// dialog can take the keyboard; this copy closes itself when done.
//
//   pick   Ctrl+b Alt+o (or Ctrl+b g f) — the herdr-nvim plugin's "pick a
//          file out of the agent's output": the pane's scrollback, every
//          path in it that exists, newest first
//   files  Ctrl+b Alt+f — go to file: every file of the repo (fd / rg /
//          git, as the shell's Ctrl+T lists them), bat preview
//   grep   Ctrl+b / — project search: live ripgrep, the match's line in
//          the preview, the pick opens at that line
//
// The dialog runs on the pane's machine in the pane's folder (files and grep
// from the top of its git repo), so relative paths ("src/x.sv:12") and git's
// "a/" "b/" prefixes resolve where the agent printed them. The pick comes
// back through a file in /tmp on that machine. fzf's own colours are the
// shell's FZF_DEFAULT_OPTS (fzf/fzf.sh): the interactive shell sets them.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, exec, hc, notify, openOverlay, props, readTextFile } from "herdr";
import { openInNvim } from "./open.js";

const MAX = 400;          // candidates offered
const LINES = "5000";     // scrollback lines read
const WAIT_MS = 15 * 60 * 1000;

// Words that look like paths: a slash or an extension, an optional :line or
// :line:col, quotes / brackets / trailing punctuation stripped. Existence is
// checked on the pane's machine (PICK below), not here.
export function candidates(text) {
  const out = [];
  const seen = new Set();
  const lines = String(text).split("\n");
  for (let i = lines.length - 1; i >= 0 && out.length < MAX; i--) {
    for (let w of lines[i].split(/[\s"'`()<>[\]{}|,;=]+/).reverse()) {
      w = w.replace(/^file:\/\//, "").replace(/[.:]+$/, "");
      if (w.length < 2 || w.length > 400 || /^[a-z]+:\/\//i.test(w)) continue;
      const m = /^(.+?)(?::(\d+)(?::(\d+))?)?$/.exec(w);
      const path = m[1];
      if (!/[\/]/.test(path) && !/\.[A-Za-z0-9]{1,8}$/.test(path)) continue;
      if (/^[-+]/.test(path) || /^v?\d+(\.\d+)*$/i.test(path)) continue;
      if (seen.has(w)) continue;
      seen.add(w);
      out.push(w);
      if (out.length >= MAX) break;
    }
  }
  return out;
}

// $1 = result file, $2.. = candidates. Keeps those that exist (trying git's
// a/ b/ prefixes too), prints them absolute, lets fzf pick (a numbered menu
// without fzf), and writes the pick (or nothing) to $1 atomically.
const PICK = [
  'out=$1; shift',
  'list=$(for w in "$@"; do f=${w%%:*}; rest=${w#"$f"}; case $f in "~/"*) f=$HOME/${f#"~/"} ;; esac',
  '  for g in "$f" "${f#a/}" "${f#b/}"; do [ -f "$g" ] || continue; case $g in /*) ;; *) g=$PWD/$g ;; esac; printf "%s%s\\n" "$g" "$rest"; break; done',
  'done | awk "!seen[\\$0]++")',
  'pick=',
  'if [ -z "$list" ]; then echo "No existing file paths in that pane\'s output."; sleep 2',
  'elif command -v fzf >/dev/null 2>&1; then',
  '  pick=$(printf "%s\\n" "$list" | fzf --prompt "open in nvim> " --no-sort --layout=reverse --height=100% \\',
  '    --preview \'f={}; l=${f#"${f%%:*}"}; f=${f%%:*}; l=${l#:}; l=${l%%:*}; case $l in ""|*[!0-9]*) l=1 ;; esac; s=$((l > 10 ? l - 10 : 1)); bat --color=always --style=numbers --highlight-line "$l" --line-range "$s:" "$f" 2>/dev/null || sed -n "$s,\\$p" "$f"\' \\',
  '    --preview-window "right,55%")',
  'else',
  '  printf "%s\\n" "$list" | awk "{ printf \\"%3d  %s\\\\n\\", NR, \\$0 }" | tail -n 40',
  '  printf "number (Enter cancels): "; read -r n',
  '  case $n in ""|*[!0-9]*) ;; *) pick=$(printf "%s\\n" "$list" | sed -n "${n}p") ;; esac',
  'fi',
  'printf "%s" "$pick" > "$out.tmp" && mv "$out.tmp" "$out"',
].join("\n");

// Shared tail: the pick (or nothing) to $out, atomically.
const DONE = 'printf "%s" "$pick" > "$out.tmp" && mv "$out.tmp" "$out"';
const NEED = (tool, what) => `command -v ${tool} >/dev/null 2>&1 || { echo "${what} is not installed here `
  + `(installers/install-*-tools.sh installs it)."; sleep 3; pick=; ${DONE}; exit 0; }`;

// $1 = result file. From the top of the git repo, else here: every file,
// listed as the shell's Ctrl+T lists them.
const FILES = [
  'out=$1; pick=',
  'r=$(git rev-parse --show-toplevel 2>/dev/null) && cd "$r"',
  NEED("fzf", "fzf"),
  'list() {',
  '  if [ -n "$FZF_DEFAULT_COMMAND" ]; then eval "$FZF_DEFAULT_COMMAND"',
  '  elif command -v fd >/dev/null 2>&1; then fd --type f --hidden --exclude .git',
  '  elif command -v fdfind >/dev/null 2>&1; then fdfind --type f --hidden --exclude .git',
  '  elif command -v rg >/dev/null 2>&1; then rg --files --hidden -g "!.git"',
  '  elif git rev-parse >/dev/null 2>&1; then git ls-files -co --exclude-standard',
  '  else find . -type f ! -path "*/.git/*" | sed "s|^\\./||"; fi',
  '}',
  'pick=$(list | fzf --prompt "go to file> " --scheme=path --layout=reverse \\',
  '  --preview \'bat --color=always --style=numbers --line-range :300 {} 2>/dev/null || sed -n 1,300p {}\' \\',
  '  --preview-window "right,55%" --height=100%)',
  'case $pick in "") ;; /*) ;; *) pick=$PWD/${pick#./} ;; esac',
  DONE,
].join("\n");

// $1 = result file. Live ripgrep: rg searches as you type, fzf only draws
// (--disabled), seeded from an empty list rather than fzf's start: binding,
// which older fzf lacks. rg is given `.`: with no path it searches its stdin
// whenever that is not a terminal. The pick is file:line:col.
const GREP = [
  'out=$1; pick=',
  'r=$(git rev-parse --show-toplevel 2>/dev/null) && cd "$r"',
  NEED("fzf", "fzf"),
  NEED("rg", "ripgrep (rg)"),
  'RG="rg --column --line-number --no-heading --color=always --smart-case"',
  'pick=$(: | fzf --ansi --disabled --prompt "rg> " --delimiter : --layout=reverse \\',
  '  --bind "change:reload:$RG -- {q} . || true" \\',
  '  --preview \'bat --color=always --style=numbers --highlight-line {2} {1} 2>/dev/null || sed -n "{2},\\$p" {1}\' \\',
  '  --preview-window "right,55%,+{2}+3/3" --height=100%)',
  'if [ -n "$pick" ]; then f=${pick%%:*}; rest=${pick#*:}; l=${rest%%:*}; rest=${rest#*:}; c=${rest%%:*}',
  '  case $f in /*) ;; *) f=$PWD/${f#./} ;; esac; pick=$f:$l:$c; fi',
  DONE,
].join("\n");

const SCRIPTS = { files: FILES, grep: GREP };

// The person's shell, interactive (login on macOS), so PATH has fzf and bat.
const WRAP = 'export TERM=xterm-256color COLORTERM=truecolor TERM_PROGRAM=herdr; s=${SHELL:-/bin/sh}; case ${s##*/} in sh|bash|zsh|dash|ksh|mksh) ;; *) s=/bin/sh ;; esac; '
  + 'f=-ic; [ "$(uname -s)" = Darwin ] && f=-lic; exec "$s" "$f" \'exec "$@"\' "$s" "$@"';

export function parsePick(text) {
  const m = /^(.*?)(?::(\d+)(?::(\d+))?)?$/.exec(String(text).trim());
  if (!m || !m[1]) return null;
  return { path: m[1], line: m[2] ? Number(m[2]) : null, column: m[3] ? Number(m[3]) : null };
}

export default class SdOpen extends View {
  init(_props, cx) {
    const p = props() ?? {};
    if (checking() || !p.overlay || !(p.action === "pick" || SCRIPTS[p.action])) return;
    cx.spawn(async (cx) => {
      try {
        await this.pick(p, cx);
      } catch (e) {
        notify({ title: "Couldn't pick a file", body: String(e?.message ?? e), level: "error" });
      } finally {
        closeOverlay(p.overlay);
      }
    });
  }

  async pick(p, cx) {
    let script = SCRIPTS[p.action], words = [];
    if (!script) {
      const r = await hc(["read", p.terminal, "--lines", LINES]);
      if (r.code !== 0) throw new Error(r.stderr.trim() || `hc read exited ${r.code}`);
      words = candidates(r.stdout);
      if (!words.length) {
        notify({ title: "No file paths in that pane's output", body: "", level: "info" });
        return;
      }
      script = PICK;
    }
    const out = `/tmp/sd-herdr-app-pick-${Date.now()}-${Math.floor(Math.random() * 1e9)}`;
    const on = p.machine ?? null;
    const argv = ["/bin/sh", "-c", WRAP, "sd", "/bin/sh", "-c", script, "sd", out, ...words];
    const args = ["run", "--bg", "--json", "--rm", "--no-parent"];
    if (p.cwd) args.push("--cwd", p.cwd);
    if (on) args.push("--on", on);
    args.push("--", ...argv);
    const run = await hc(args);
    if (run.code !== 0) throw new Error(run.stderr.trim() || `hc exited ${run.code}`);
    const { address } = JSON.parse(run.stdout);
    openOverlay({ kind: "dialog", modal: true, width: 0.85, height: 0.75,
      layout: { type: "block", content: { terminal: address } } });
    // The script writes the result file last, empty when cancelled.
    let text = null;
    for (const until = Date.now() + WAIT_MS; Date.now() < until;) {
      await cx.sleep(250);
      text = await readTextFile(out, { on }).catch(() => null);
      if (text !== null) break;
    }
    exec("rm", ["-f", out], { on }).catch(() => {});
    const pick = text && parsePick(text);
    if (!pick) return;
    await openInNvim({ ...pick, tab: p.tab, pane: p.pane, machine: on, cwd: p.cwd ?? null });
  }

  // Nothing, ever: a window takes the mouse over its whole area, so anything
  // drawn here would be a dead spot in the app while the picker waits.
  render() {
    return div();
  }
}
