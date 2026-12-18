// The SD pane header: tmux's pane-border-format, drawn by Herdr.
//
//   [ 1/2 ] nvim 87629   ~/src/chip · main               pts/3 | PID: 87610
//
// Left, as tmux has it: the pane's place in its tab (a pill in the accent
// colour on the focused pane, as tmux's is mauve), the program in the
// foreground and its pid. Right: the terminal's tty and its shell's pid,
// what tmux-watch, kill and strace want. Between them, Herdr's own: the
// folder and git branch, the zoom pill and the agent's state.
//
// In a git repository the branch is followed by what the working tree holds,
// in muted colours — the prompts' marks with their counts, then the lines
// changed against HEAD:
//
//   ~/src/chip · main  ^1 +2 *3 ?1  +120 -34
//
// That is one `git status` and one `git diff HEAD --numstat`, on the pane's
// machine, per folder (panes in one folder share it), at most every 8 s
// (20 s for another machine; three times that when a run took over 1.5 s),
// and only for panes in the shown tab while the window is in front. A
// command finishing in the pane (its foreground program changes) asks again
// at once, so a commit shows when it is made.
//
// The pids cost nothing: Herdr keeps every terminal's shell pid and its
// foreground process (pid, name) from herdr-core's events, in terminals().
// The tty is not there, so `ps` is asked once per shell, on the pane's
// machine, and the answer kept: a terminal's tty never changes.
//
// Where sd-bar has swapped its full-size nvim or lazygit into the pane, the
// header describes that terminal, since it is what the pane shows.
//
// The colours on a program's own background and the hover buttons follow
// Herdr's sheet-pane header (Apache-2.0), whose icons this uses.

import { View, div, svg, image } from "gpui-kit";
import { h_flex } from "gpui-base";
import { checking, exec, focused, home, panes, props, run, shared, terminals, theme, window } from "herdr";

// "machine|pid" -> tty ("pts/3", "ttys003"); "" when it has none; absent
// until asked, null while asking.
const TTY = new Map();

// "machine|folder" -> { at, ms, busy, data }: the git counts the header shows
// (data null when the folder is not a repository or git failed).
const GIT = new Map();
const GIT_SH = `
g() { git --no-optional-locks -c core.fsmonitor=false "$@"; }
g status --porcelain=2 --branch --untracked-files=normal 2>/dev/null || exit 3
echo '#sd-numstat'
if g rev-parse -q --verify HEAD >/dev/null 2>&1; then
  g diff HEAD --numstat --no-renames --no-ext-diff 2>/dev/null
else
  g diff --cached --numstat --no-renames --no-ext-diff 2>/dev/null
fi
exit 0`;

// porcelain v2 + numstat -> counts. A conflicted file counts once, as such.
export function parseGit(out) {
  const g = { staged: 0, modified: 0, untracked: 0, conflicted: 0, ahead: 0, behind: 0, added: 0, deleted: 0 };
  let numstat = false;
  for (const line of out.split("\n")) {
    if (line === "#sd-numstat") numstat = true;
    else if (numstat) {
      const m = /^(\d+|-)\t(\d+|-)\t/.exec(line);
      if (m && m[1] !== "-") g.added += Number(m[1]);
      if (m && m[2] !== "-") g.deleted += Number(m[2]);
    } else if (line.startsWith("# branch.ab ")) {
      const m = /\+(\d+) -(\d+)/.exec(line);
      if (m) [g.ahead, g.behind] = [Number(m[1]), Number(m[2])];
    } else if (line.startsWith("u ")) g.conflicted++;
    else if (line.startsWith("1 ") || line.startsWith("2 ")) {
      if (line[2] !== ".") g.staged++;
      if (line[3] !== ".") g.modified++;
    } else if (line.startsWith("? ")) g.untracked++;
  }
  return g;
}

// The marks, prompt order: ^ahead vbehind, then +staged *modified ?untracked
// !conflicted; then the lines. Each [text, theme slot, what it means].
export function gitMarks(g) {
  if (!g) return { files: [], lines: [] };
  const files = [
    ["^", g.ahead, "ansi6", "ahead of upstream"], ["v", g.behind, "ansi5", "behind upstream"],
    ["+", g.staged, "ansi2", "staged"], ["*", g.modified, "ansi3", "modified"],
    ["?", g.untracked, "dim", "untracked"], ["!", g.conflicted, "ansi1", "conflicted"],
  ].filter((m) => m[1] > 0).map(([sign, n, slot, what]) => [`${sign}${n}`, slot, `${n} ${what}`]);
  const lines = [["+", g.added, "ansi2"], ["-", g.deleted, "ansi1"]]
    .filter((m) => m[1] > 0).map(([sign, n, slot]) => [`${sign}${n}`, slot]);
  return { files, lines };
}

// A colour pulled toward the header's background: present, never loud.
function mute(c, bg, w = 0.35) {
  const hex = (x) => typeof x === "string" && /^#[0-9a-f]{6}$/i.test(x);
  if (!hex(c) || !hex(bg)) return c;
  const a = [1, 3, 5].map((i) => parseInt(c.slice(i, i + 2), 16));
  const b = [1, 3, 5].map((i) => parseInt(bg.slice(i, i + 2), 16));
  return "#" + a.map((v, i) => Math.round(v + (b[i] - v) * w).toString(16).padStart(2, "0")).join("");
}

// A folder as the shell prompts draw it (shell/prompt.sh): the last two
// directories once it is deeper than that, "…" for the rest.
//   ~/a/b -> ~/a/b    ~/a/b/c -> …/b/c    /usr/local/share -> …/local/share
const shortPath = (p) => {
  if (!p || p === "~" || p === "/") return p ?? "";
  const parts = p.replace(/^~?\//, "").replace(/\/+$/, "").split("/");
  return parts.length > 2 ? "…/" + parts.slice(-2).join("/") : p;
};
function folder(cwd, full = false) {
  if (!cwd) return "";
  const h = home();
  const p = cwd === h ? "~" : cwd.startsWith(h + "/") ? "~" + cwd.slice(h.length) : cwd;
  return full ? p : shortPath(p);
}

// "vps/t7" -> "vps"; "t7" (this computer) -> null.
function machineOf(address) {
  const i = String(address).lastIndexOf("/");
  return i > 0 ? address.slice(0, i) : null;
}

// Ink for a header drawn on the program's own background: black or white,
// whichever reads better, with the dimmer shades mixed toward it.
function programInk(t, background) {
  const rgb = [1, 3, 5].map((i) => parseInt(background.slice(i, i + 2), 16));
  const linear = (c) => {
    const s = c / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  };
  const light = 0.2126 * linear(rgb[0]) + 0.7152 * linear(rgb[1]) + 0.0722 * linear(rgb[2]);
  const ink = (light + 0.05) / 0.05 >= 1.05 / (light + 0.05) ? 0 : 255;
  const mix = (w) => "#" + rgb.map((c) => Math.round(c + (ink - c) * w).toString(16).padStart(2, "0")).join("");
  const fg = mix(1);
  return { ...t, foreground: fg, muted: mix(0.85), dim: mix(0.6), hover: mix(0.12), selected: mix(0.18),
    accent: fg, accent_foreground: background, working: fg, blocked: fg, done: fg };
}

function icon(p, size, color) {
  if (!p?.icon) return null;
  return p.tint ? svg(p.icon).size(size).flex_none().text_color(color) : image(p.icon).w(size).h(size).flex_none();
}

export default class Pane extends View {
  init(_props, cx) {
    this.hovered = false;
    // What render last showed: the folder's key, the run it drew, the
    // foreground program. The timer asks again when the folder's numbers are
    // due, and redraws when another pane in the same folder fetched them.
    this.gitKey = null;
    this.gitSeen = 0;
    this.lastFg = null;
    if (!checking()) cx.timer.every(3000, (cx) => this.gitTick(cx));
  }

  gitTick(cx) {
    const key = this.gitKey;
    if (!key) return;
    const e = GIT.get(key);
    if (e && e.at !== this.gitSeen) return cx.notify();
    this.git(key, cx);
  }

  // The counts for "machine|folder", fetched when due. Only for a pane in the
  // shown tab of a window in front: a header nobody sees asks nothing.
  git(key, cx, now = false) {
    if (!key || checking()) return null;
    const e = GIT.get(key) ?? { at: 0, ms: 0, busy: false, data: null };
    GIT.set(key, e);
    const [machine, ...rest] = key.split("|");
    const remote = Boolean(machine);
    const due = (remote ? 20000 : 8000) * (e.ms > 1500 ? 3 : 1);
    const p = panes().find((x) => x.pane === props()?.pane);
    const shown = p && focused()?.tab === p.tab && window()?.active !== false && window()?.visible !== false;
    if (e.busy || !shown || (!now && Date.now() - e.at < due)) return e.data;
    e.busy = true;
    cx.spawn(async (cx) => {
      const t0 = Date.now();
      let data = null;
      try {
        const r = await exec("/bin/sh", ["-c", GIT_SH, "sd-pane"],
          { cwd: rest.join("|"), on: remote ? machine : null, timeout: 20000 });
        data = r.code === 0 ? parseGit(r.stdout) : null;
      } catch (_e) {
        data = null;
      }
      Object.assign(e, { data, busy: false, ms: Date.now() - t0, at: Date.now() });
      cx.notify();
    });
    return e.data;
  }

  // The tty of shell `pid` on `machine`, asked once.
  tty(machine, pid, cx) {
    if (!pid || checking()) return "";
    const key = `${machine ?? ""}|${pid}`;
    if (TTY.has(key)) return TTY.get(key) ?? "";
    TTY.set(key, null);
    cx.spawn(async (cx) => {
      let tty = "";
      try {
        const r = await exec("ps", ["-o", "tty=", "-p", String(pid)], { on: machine, timeout: 4000 });
        const out = r.code === 0 ? r.stdout.trim() : "";
        tty = /^\?+$/.test(out) ? "" : out;
      } catch (e) {
        tty = "";
      }
      TTY.set(key, tty);
      cx.notify();
    });
    return "";
  }

  button(t, id, name, command, args) {
    return div()
      .id(id)
      .p(2)
      .rounded(4)
      .flex_none()
      .text_color(t.dim)
      .hover((s) => s.bg(t.hover).text_color(t.foreground))
      .on_click((_e, cx) => {
        cx.stop_propagation();
        run(command, args);
      })
      .child(svg(`mods/pane/${name}.svg`).size(13));
  }

  render(cx) {
    const pane = props()?.pane;
    const all = panes();
    const p = all.find((x) => x.pane === pane);
    if (!p) return div();
    const background = p.program_background;
    const t = background ? programInk(theme(), background) : theme();
    const on = p.focused;
    const mine = all.filter((x) => x.tab === p.tab);

    // The terminal the pane shows: sd-bar's, while it is swapped in.
    const swapped = Object.values(shared("sd-bar.shown") ?? {}).find((s) => s?.pane === pane);
    const address = swapped?.address ?? p.terminal;
    const rec = address ? terminals().find((r) => r.address === address) : null;
    const fg = rec?.foreground ?? null;
    const command = p.terminal
      ? p.name || fg?.name || rec?.program?.name || p.program?.name || "terminal"
      : p.name || p.title || p.mod || "pane";
    const fgPid = fg?.pid ?? null;
    const pid = rec?.pid ?? null;
    const tty = pid ? this.tty(machineOf(address), pid, cx) : "";
    const pic = swapped ? null : icon(p.program, 12, on ? t.foreground : t.dim);
    const where = p.branch ? `${folder(p.cwd)} · ${p.branch}` : folder(p.cwd);
    const st = p.status;

    // The working tree's marks, where Herdr has found a branch.
    const key = p.branch && p.cwd ? `${machineOf(address) ?? ""}|${p.cwd}` : null;
    const fgNow = fg?.pid ?? null;
    const ran = key && key === this.gitKey && this.lastFg !== null && fgNow !== this.lastFg;
    this.gitKey = key;
    this.lastFg = fgNow;
    const g = key ? this.git(key, cx, ran) : null;
    this.gitSeen = key ? GIT.get(key)?.at ?? 0 : 0;
    const marks = gitMarks(g);
    const bg = background ?? t.background;
    const ink = (slot) => mute(slot === "dim" ? t.dim : t[slot] ?? t.dim, bg);
    const tip = g ? [marks.files.map((m) => m[2]).join(" · "),
      marks.lines.length ? `${g.added} lines added, ${g.deleted} deleted (against HEAD)` : ""]
      .filter(Boolean).join("\n") : "";

    return h_flex()
      .id(`sd-pane-${pane}`)
      .size_full()
      .pl(6)
      .pr(8)
      .gap(6)
      .items_center()
      .when(!background, (el) => el.bg(t.background))
      .text_size(12)
      .on_hover((hovered, cx) => {
        this.hovered = hovered;
        cx.notify();
      })
      .on_click(() => run("pane.focus", { pane }))
      // tmux's " 1/2 " pill: accent on the focused pane, quiet elsewhere.
      .child(div().flex_none().h(16).px(6).flex().items_center().rounded(4)
        .bg(on ? t.accent : t.selected).text_color(on ? t.accent_foreground : t.muted)
        .font_semibold().text_size(11)
        .child(`${mine.indexOf(p) + 1}/${mine.length}`))
      .when(Boolean(pic), (el) => el.child(div().flex_none().opacity(on || background ? 1 : 0.6).child(pic)))
      .child(div().flex_none().truncate().max_w(220).font_semibold()
        .text_color(on ? t.foreground : t.muted).child(command))
      .when(Boolean(fgPid), (el) => el.child(div().flex_none().text_color(t.dim).child(String(fgPid))))
      .when(p.zoomed, (el) => el.child(h_flex().id(`sd-pane-z-${pane}`).flex_none().h(16).px(5).gap(4)
        .items_center().rounded(4).bg(t.accent + "24").text_size(10.5).font_medium().text_color(t.accent)
        .cursor_pointer().hover((s) => s.bg(t.accent + "38")).tooltip("Show all panes")
        .on_click((_e, cx) => {
          cx.stop_propagation();
          run("pane.zoom", { pane });
        })
        .child(svg("mods/pane/unzoom.svg").size(11))
        .child(`zoom · ${mine.length}`)))
      .child(h_flex().flex_1().min_w(0).gap(8).items_center().overflow_hidden()
        .child(div().id(`sd-pane-w-${pane}`).min_w(0).truncate().text_color(t.dim)
          .when(folder(p.cwd, true) !== folder(p.cwd), (el) => el.tooltip(folder(p.cwd, true)))
          .child(where))
        .when(marks.files.length + marks.lines.length > 0, (el) => el.child(
          h_flex().id(`sd-pane-g-${pane}`).flex_none().gap(8).items_center().text_size(11)
            .when(Boolean(tip), (d) => d.tooltip(tip))
            .when(marks.files.length > 0, (d) => d.child(h_flex().gap(5)
              .children(marks.files.map(([text, slot]) => div().text_color(ink(slot)).child(text)))))
            .when(marks.lines.length > 0, (d) => d.child(h_flex().gap(4)
              .children(marks.lines.map(([text, slot]) => div().text_color(ink(slot)).child(text))))))))
      .when(st === "working", (el) => el.child(svg("mods/workspace-chrome/spinner.svg").size(11).flex_none()
        .text_color(t.working).spin(900)))
      .when(st === "blocked", (el) => el.child(div().flex_none().px(5).h(16).flex().items_center().rounded(4)
        .bg(t.blocked + "26").text_size(10.5).font_semibold().text_color(t.blocked).child("Needs you")))
      .when(st === "done", (el) => el.child(div().size(6).flex_none().rounded(3).bg(t.done)))
      // tmux's right side: "pts/3 | PID: 87610".
      .when(Boolean(pid), (el) => el.child(div().flex_none().h(16).px(6).flex().items_center().rounded(4)
        .when(on && !background, (d) => d.bg(t.selected))
        .text_size(11).text_color(on ? t.muted : t.dim)
        .child(tty ? `${tty} | PID: ${pid}` : `PID: ${pid}`)))
      .when(this.hovered, (el) => el
        .child(this.button(t, `sd-pane-r-${pane}`, "split-right", "pane.split", { direction: "right", pane }))
        .child(this.button(t, `sd-pane-d-${pane}`, "split-down", "pane.split", { direction: "down", pane }))
        .child(this.button(t, `sd-pane-m-${pane}`, p.zoomed ? "unzoom" : "zoom", "pane.zoom", { pane }))
        .child(this.button(t, `sd-pane-x-${pane}`, "close", "pane.close", { pane })));
  }
}
