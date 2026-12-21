// sd-side's radio: the player (props {role: "radio"}, a popup: Ctrl+b Alt+p,
// or a click on the line below) and the now-playing line at the bottom of
// the sidebar. Both drive bin/sd-radio from the checkout this mod is linked
// from, on this computer: the music plays where the player runs.
//
//   Radio                                                     Esc
//   ╭──────────────────────────────────────────────────────────╮
//   │ ♪  Artist – Title                                         │
//   │    swiss-jazz · track 3/12                                │
//   │    ⏮  ⏯  ⏭  ■              🔈 ▬▬▬▬▬▬▬──── 80  🔊          │
//   ╰──────────────────────────────────────────────────────────╯
//   STATIONS · 4 · 1 private
//   › 1 ● swiss-jazz          stream.srg-ssr.ch
//     2   soma-sonic          ice1.somafm.com
//     4   my-mix      private  music.youtube.com
//   Space play/pause · n/p next/prev · s stop · +/- volume · …
//
//   sidebar:  [ ♪ Artist – Title                     ⏮ ⏯ ⏭ ]   while it plays
//
// Nothing polls. sd-radio's player (mpv, with a small Lua script) rewrites a
// state file in its runtime dir when the title, the pause state or the
// volume changes; `sd-radio status` prints it, with that dir, and the copies
// that show it (the sidebar, the player) watch the dir (watchFolder) and read
// it again when the state file or the pid file changes. What they read is
// shared ("sd-radio.state"), so every copy agrees.

import { div, svg } from "gpui-kit";
import { v_flex, h_flex, ScrollHandle } from "gpui-base";
import { appHome, checking, closeOverlay, exec, notify, openOverlay, props, setShared, shared, watchFolder } from "herdr";
import { ICON, OWN, alpha, inkOn, mono } from "./lib.js";
import { parseStations, parseStatus, titleOf, where } from "./radio-data.js";

const KEY = "sd-radio.state";
const STEP = 5; // volume, per press

// bin/sd-radio of the checkout this mod is linked from, as sd-prefix finds
// it: $1 is the app's home, the rest sd-radio's arguments.
const SH = 'l=$(readlink "$1/mods/sd-side" 2>/dev/null); '
  + 'case $l in */herdr-app/mods/sd-side) r=${l%/herdr-app/mods/sd-side}/bin/sd-radio ;; '
  + '*) echo "sd-side is not linked from a dotfiles checkout: run install.sh there." >&2; exit 1 ;; esac; '
  + 'shift; exec "$r" "$@"';

function radio(...args) {
  return exec("/bin/sh", ["-c", SH, "sd", appHome(), ...args], { timeout: 8000 });
}

function publish(st) {
  const old = shared(KEY);
  if (JSON.stringify(old) !== JSON.stringify(st)) setShared(KEY, st);
}

async function readStatus() {
  try {
    const r = await radio("status");
    if (r.code !== 0) return null;
    const st = parseStatus(r.stdout);
    publish(st);
    return st;
  } catch {
    return null;
  }
}

// Read once, then again whenever the player's state or pid file changes.
// A batch with only mpv's log (or a .tmp) in it is not a change.
export function watchRadio(view, cx) {
  if (checking() || view.radioWatching) return;
  view.radioWatching = true;
  cx.spawn(async (cx) => {
    let st = await readStatus();
    for (;;) {
      if (!st?.dir) {
        await cx.sleep(60000);
        st = await readStatus();
        continue;
      }
      const dir = st.dir.replace(/\/+$/, "");
      const tail = dir.slice(dir.lastIndexOf("/"));
      const started = Date.now();
      let paths;
      try {
        paths = await watchFolder(dir);
      } catch {
        await cx.sleep(60000);
        st = await readStatus();
        continue;
      }
      const hit = !paths.length || paths.some((p) => {
        const q = String(p).replace(/\/+$/, "");
        return q.endsWith("/state") || q.endsWith("/pid") || q.endsWith(tail);
      });
      // A watch that ends at once with nothing (reclaimed, cancelled) is not
      // a reason to spin.
      if (!paths.length && Date.now() - started < 1000) await cx.sleep(2000);
      if (!hit) continue;
      await cx.sleep(150); // the file is renamed into place: let a burst settle
      st = (await readStatus()) ?? st;
    }
  });
}

// Run sd-radio ARGS, then read the state at once (the watch would too, a
// beat later). Resolves to sd-radio's complaint, or "".
async function act(args) {
  let say = "";
  try {
    const r = await radio(...args);
    say = (r.code === 0 ? "" : (r.stderr || r.stdout)).trim().split("\n").pop()?.replace(/^sd-radio: /, "") ?? "";
    if (r.code !== 0 && !say) say = "sd-radio failed";
  } catch (e) {
    say = String(e?.message ?? e);
  }
  await readStatus();
  return say;
}

export function openPlayer() {
  openOverlay({ mod: "sd-side", kind: "popup", at: "top", offset: 40, width: 500, height: 480, props: { role: "radio" } });
}

// ---- the sidebar's line ------------------------------------------------------

function sideAct(view, cx, args) {
  cx.spawn(async (cx) => {
    const say = await act(args);
    if (say) notify({ title: "Radio", body: say, level: "error" });
    cx.notify();
  });
}

function smallButton(t, id, icon, tip, onClick) {
  return h_flex().id(id).size(22).flex_none().justify_center().items_center().rounded(6)
    .text_color(t.muted).hover((s) => s.bg(t.hover).text_color(t.foreground)).tooltip(tip)
    .on_mouse_down("left", (_e, cx) => cx.stop_propagation())
    .on_click((e, cx) => { cx.stop_propagation(); onClick(e, cx); })
    .child(svg(icon).size(12));
}

// What plays, at the bottom of the sidebar; nothing while the player is
// stopped. A click opens the player; on hover, previous / play-pause / next.
export function radioLine(view, t) {
  const st = shared(KEY);
  if (!st || st.state === "stopped") return null;
  const id = "sd-side-radio";
  const hover = view.hover === id;
  const paused = st.state === "paused";
  const title = titleOf(st);
  const tint = paused ? t.muted : t.accent;
  const info = [st.station && st.station !== title ? st.station : "", st.tracks > 1 ? `track ${st.track}/${st.tracks}` : "",
    st.volume != null ? `volume ${st.volume}%` : "", paused ? "paused" : ""].filter(Boolean).join(" · ");
  return h_flex().id(id).flex_none().mx(8).mb(8).h(34).pl(10).pr(5).gap(8).items_center().rounded(10)
    .bg(alpha(t.accent, paused ? 0.05 : 0.1)).border(1).border_color(alpha(t.accent, paused ? 0.2 : 0.38))
    .cursor_pointer().hover((s) => s.bg(alpha(t.accent, 0.16)))
    .tooltip([title, info, "Click: the player (Ctrl+b Alt+p)"].filter(Boolean).join("  ·  "))
    .on_hover((h, cx) => view.hovered(id, h, cx))
    .on_mouse_down("left", (_e, cx) => cx.stop_propagation())
    .on_click((_e, cx) => { cx.stop_propagation(); openPlayer(); })
    .child(svg(OWN(paused ? "pause" : "music")).size(13).flex_none().text_color(tint))
    .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(paused ? t.muted : t.foreground).child(title))
    .when(hover, (el) => el
      .child(smallButton(t, `${id}-prev`, OWN("skip-back"), "Previous (Ctrl+b Alt+p, then p)", (_e, cx) => sideAct(view, cx, ["prev"])))
      .child(smallButton(t, `${id}-next`, OWN("skip-forward"), "Next", (_e, cx) => sideAct(view, cx, ["next"]))))
    .child(smallButton(t, `${id}-toggle`, OWN(paused ? "play" : "pause"), paused ? "Play (Ctrl+b Alt+m)" : "Pause (Ctrl+b Alt+m)",
      (_e, cx) => sideAct(view, cx, ["toggle"])));
}

// ---- the player (role "radio") -----------------------------------------------

export function initRadio(view, p, cx) {
  view.overlay = (p ?? props())?.overlay;
  view.stations = [];
  view.sel = 0;
  view.busy = "";
  view.msg = "";
  view.list = ScrollHandle.new();
  view.handle = cx.focus_handle();
  if (checking()) return;
  view.handle.focus();
  // The popup takes the keyboard a beat after it opens (as Go to… does).
  cx.timer.after(600, () => view.handle.focus());
  watchRadio(view, cx);
  cx.spawn(async (cx) => {
    try {
      const r = await radio("list");
      view.stations = r.code === 0 ? parseStations(r.stdout) : [];
      if (r.code !== 0) view.msg = (r.stderr || "").trim().split("\n").pop()?.replace(/^sd-radio: /, "") ?? "";
    } catch (e) {
      view.msg = String(e?.message ?? e);
    }
    const st = shared(KEY);
    const at = view.stations.findIndex((s) => st && st.state !== "stopped" && s.name === st.station);
    if (at >= 0) view.sel = at;
    cx.notify();
  });
}

function close(view) {
  if (view.overlay != null) closeOverlay(view.overlay);
}

function run(view, cx, label, args) {
  if (view.busy) return;
  view.busy = label;
  view.msg = "";
  cx.notify();
  cx.spawn(async (cx) => {
    view.msg = await act(args);
    view.busy = "";
    cx.notify();
  });
}

function playAt(view, cx, i) {
  const s = view.stations[i];
  if (!s) return;
  view.sel = i;
  view.list.scroll_to_item(i);
  run(view, cx, `Starting ${s.name}…`, ["play", s.name]);
}

function move(view, by, cx) {
  const n = view.stations.length;
  if (!n) return;
  view.sel = Math.min(n - 1, Math.max(0, view.sel + by));
  view.list.scroll_to_item(view.sel);
  cx.notify();
}

function key(view, e, cx) {
  const k = String(e.key ?? "").toLowerCase();
  const c = e.key_char;
  const m = e.modifiers ?? {};
  const st = shared(KEY);
  const stopped = !st || st.state === "stopped";
  if (k === "escape") return close(view);
  if (m.control && (k === "n" || k === "j")) return move(view, 1, cx);
  if (m.control && (k === "p" || k === "k")) return move(view, -1, cx);
  if (m.control || m.alt || m.platform) return;
  if (k === "down" || c === "j") return move(view, 1, cx);
  if (k === "up" || c === "k") return move(view, -1, cx);
  if (k === "enter") return playAt(view, cx, view.sel);
  if (k === "space" || c === " ") return stopped ? playAt(view, cx, view.sel) : run(view, cx, "…", ["toggle"]);
  if (c === "q") return close(view);
  if (c === "n") return run(view, cx, "Next…", ["next"]);
  if (c === "p" || c === "b") return run(view, cx, "Previous…", ["prev"]);
  if (c === "s") return run(view, cx, "Stopping…", ["stop"]);
  if (c === "+" || c === "=") return run(view, cx, "", ["volume", `+${STEP}`]);
  if (c === "-" || c === "_") return run(view, cx, "", ["volume", `-${STEP}`]);
  if (typeof c === "string" && /^[1-9]$/.test(c)) return playAt(view, cx, Number(c) - 1);
}

function button(t, id, icon, tip, big, onClick, disabled) {
  const size = big ? 36 : 30;
  return h_flex().id(id).size(size).flex_none().justify_center().items_center().rounded(big ? 18 : 8)
    .bg(big ? t.accent : alpha(t.foreground, 0)).text_color(big ? inkOn(t.accent) : disabled ? t.dim : t.foreground)
    .when(!disabled, (el) => el.cursor_pointer().hover((s) => (big ? s.opacity(0.88) : s.bg(t.hover))))
    .tooltip(tip)
    .on_click((_e, cx) => { if (!disabled) onClick(cx); })
    .child(svg(icon).size(big ? 16 : 15));
}

function nowCard(view, t, st, cx) {
  const stopped = !st || st.state === "stopped";
  const paused = st?.state === "paused";
  const title = stopped ? "Nothing playing" : titleOf(st);
  const info = stopped ? "Space or a station plays · yours: ~/.config/sd-radio/stations"
    : [st.station && st.station !== title ? st.station : "", st.tracks > 1 ? `track ${st.track}/${st.tracks}` : "", paused ? "paused" : ""]
      .filter(Boolean).join(" · ");
  const vol = st?.volume;
  const fill = vol == null ? 0 : Math.max(0, Math.min(100, vol));
  const tint = stopped ? t.dim : paused ? t.muted : t.accent;
  return v_flex().w_full().flex_none().p(12).gap(10).rounded(12).bg(t.raised).border(1)
    .border_color(stopped ? t.border : alpha(t.accent, 0.4))
    .child(h_flex().w_full().gap(12).items_center()
      .child(h_flex().size(40).flex_none().rounded(10).justify_center().items_center().bg(alpha(tint, 0.16))
        .child(svg(OWN(paused ? "pause" : "music")).size(20).text_color(tint)))
      .child(v_flex().flex_1().min_w(0).gap(2)
        .child(div().w_full().max_h(38).overflow_hidden().text_size(14).font_semibold().text_color(stopped ? t.muted : t.foreground).child(title))
        .when(Boolean(info), (el) => el.child(div().w_full().truncate().text_size(11).text_color(t.dim).child(info)))))
    .child(h_flex().w_full().gap(6).items_center()
      .child(button(t, "sd-rd-prev", OWN("skip-back"), "Previous (p)", false, (cx) => run(view, cx, "Previous…", ["prev"]), stopped))
      .child(button(t, "sd-rd-toggle", OWN(stopped || paused ? "play" : "pause"), stopped ? "Play (Space)" : paused ? "Play (Space)" : "Pause (Space)", true,
        (cx) => (stopped ? playAt(view, cx, view.sel) : run(view, cx, "…", ["toggle"]))))
      .child(button(t, "sd-rd-next", OWN("skip-forward"), "Next (n)", false, (cx) => run(view, cx, "Next…", ["next"]), stopped))
      .child(button(t, "sd-rd-stop", ICON("square"), "Stop (s)", false, (cx) => run(view, cx, "Stopping…", ["stop"]), stopped))
      .child(div().flex_1())
      .child(button(t, "sd-rd-down", OWN("volume-low"), "Volume down (-)", false, (cx) => run(view, cx, "", ["volume", `-${STEP}`]), stopped))
      .child(div().w(96).h(4).flex_none().rounded(2).bg(t.hover)
        .child(div().h(4).rounded(2).bg(stopped ? t.dim : t.accent).w(`${fill}%`)))
      .child(div().w(26).flex_none().text_right().font_family(mono()).text_size(10.5).text_color(t.muted).child(vol == null ? "" : String(vol)))
      .child(button(t, "sd-rd-up", OWN("volume-high"), "Volume up (+)", false, (cx) => run(view, cx, "", ["volume", `+${STEP}`]), stopped)));
}

function stationRow(view, t, s, i, st) {
  const on = i === view.sel;
  const playing = st && st.state !== "stopped" && s.name === st.station;
  const dot = playing ? (st.state === "paused" ? t.muted : t.done) : null;
  return h_flex().id(`sd-rd-s-${i}`).w_full().h(30).flex_none().pl(on ? 7 : 10).pr(10).gap(8).items_center().rounded(7)
    .cursor_pointer().bg(on ? t.selected : alpha(t.foreground, 0)).when(on, (el) => el.border_l(3).border_color(t.accent))
    .hover((x) => x.bg(on ? t.selected : t.hover))
    .on_click((_e, cx) => playAt(view, cx, i))
    .child(div().w(12).flex_none().font_family(mono()).text_size(10.5).text_color(t.dim).child(i < 9 ? String(i + 1) : ""))
    .child(h_flex().w(10).flex_none().justify_center().child(dot ? div().size(7).rounded_full().bg(dot) : div()))
    .child(div().flex_none().max_w(200).truncate().text_size(13).text_color(t.foreground).when(playing, (d) => d.font_semibold()).child(s.name))
    .when(s.private, (el) => el.child(div().flex_none().px(5).rounded(4).bg(alpha(t.foreground, 0.08)).text_size(9.5)
      .text_color(t.muted).tooltip("Yours: ~/.config/sd-radio/stations, on this machine only").child("private")))
    .child(div().flex_1().min_w(0).truncate().text_right().font_family(mono()).text_size(10.5).text_color(t.dim).child(where(s.url)));
}

export function renderRadio(view, t, cx) {
  const st = shared(KEY);
  const n = view.stations.length;
  const mine = view.stations.filter((s) => s.private).length;
  return v_flex().id("sd-radio").track_focus(view.handle).size_full().min_h(0).p(14).gap(10).bg(t.popover).text_size(13)
    .on_key_down((e, cx) => { cx.stop_propagation(); key(view, e, cx); })
    .child(h_flex().w_full().gap(8).items_center()
      .child(svg(OWN("music")).size(15).text_color(t.accent))
      .child(div().flex_1().text_size(15).font_semibold().text_color(t.foreground).child("Radio"))
      .when(Boolean(view.busy), (el) => el.child(div().text_size(11).text_color(t.muted).child(view.busy)))
      .child(div().id("sd-rd-esc").px(6).py(2).rounded(5).text_size(11).text_color(t.dim).cursor_pointer()
        .hover((s) => s.bg(t.hover).text_color(t.foreground)).on_click(() => close(view)).child("Esc")))
    .child(nowCard(view, t, st, cx))
    .child(div().pt(2).text_size(10).font_semibold().text_color(t.dim)
      .child(n ? `STATIONS · ${n}${mine ? ` · ${mine} private` : ""}` : "STATIONS"))
    .child(v_flex().id("sd-rd-list").w_full().flex_1().min_h(0).gap(1).overflow_y_scrollbar().track_scroll(view.list)
      .children(view.stations.map((s, i) => stationRow(view, t, s, i, st)))
      .when(!n, (el) => el.child(div().px(10).py(8).text_size(12).text_color(t.dim)
        .child("No stations: radio/stations in the dotfiles (public), or ~/.config/sd-radio/stations (yours), one NAME URL a line."))))
    .when(Boolean(view.msg), (el) => el.child(div().w_full().truncate().text_size(11.5).text_color(t.blocked).child(view.msg)))
    .child(div().flex_none().text_size(10.5).text_color(t.dim)
      .child("Space play/pause · n/p next/prev · s stop · +/- volume · 1-9 or ↑↓ Enter a station · Esc"));
}
