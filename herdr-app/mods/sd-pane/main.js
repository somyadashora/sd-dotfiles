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
import { checking, exec, home, panes, props, run, shared, terminals, theme } from "herdr";

// "machine|pid" -> tty ("pts/3", "ttys003"); "" when it has none; absent
// until asked, null while asking.
const TTY = new Map();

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
  init() {
    this.hovered = false;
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
      .child(div().id(`sd-pane-w-${pane}`).flex_1().min_w(0).truncate().text_color(t.dim)
        .when(folder(p.cwd, true) !== folder(p.cwd), (el) => el.tooltip(folder(p.cwd, true)))
        .child(where))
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
