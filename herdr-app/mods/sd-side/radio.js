// sd-side's radio: the player (props {role: "radio"}, a popup: Ctrl+b Alt+p,
// or a click on the line below) and the now-playing line at the bottom of
// the sidebar. Both drive bin/sd-radio from the checkout this mod is linked
// from, on this computer: the music plays where the player runs.
//
//   Radio                                                     Esc
//   ╭──────────────────────────────────────────────────────────╮
//   │ ♪  Artist – Title                                         │
//   │    clocked-by-jazz · 3/77 · shuffle                       │
//   │    ⏮  ⏯  ⏭  ■  ⤨           🔈 ▬▬▬▬▬▬▬──── 80  🔊          │
//   ╰──────────────────────────────────────────────────────────╯
//   [Radio 3] [Playlists 3] [Songs 120]     ⌕ Search            /
//   › 1 ● giant-steps          John Coltrane – Giant Steps
//     2   blue-train           John Coltrane – Blue Train
//         So What                              clocked-by-jazz
//   Space play/pause · n/p next/prev · z shuffle · s stop · …
//
// Songs has the songs of the stations files, then the ones inside the
// playlists, which sd-radio reads with yt-dlp once a day when the player
// opens. A search looks through all three tabs. A song is followed by the
// rest of its list, round and round: your songs, or its playlist.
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
import { v_flex, h_flex, Input, InputState, ScrollHandle } from "gpui-base";
import { appHome, checking, closeOverlay, exec, notify, openOverlay, props, setShared, shared, watchFolder } from "herdr";
import { ICON, OWN, alpha, inkOn, mono } from "./lib.js";
import { TABS, filterItems, isPlaying, itemKey, parseItems, parseStatus, tabOf, titleOf, where } from "./radio-data.js";

const KEY = "sd-radio.state";
const STEP = 5; // volume, per press
const ROWS = 200; // drawn at first; more as the selection gets there

// bin/sd-radio of the checkout this mod is linked from, as sd-prefix finds
// it: $1 is the app's home, the rest sd-radio's arguments.
const SH = 'l=$(readlink "$1/mods/sd-side" 2>/dev/null); '
  + 'case $l in */herdr-app/mods/sd-side) r=${l%/herdr-app/mods/sd-side}/bin/sd-radio ;; '
  + '*) echo "sd-side is not linked from a dotfiles checkout: run install.sh there." >&2; exit 1 ;; esac; '
  + 'shift; exec "$r" "$@"';

function radio(args, timeout = 8000) {
  return exec("/bin/sh", ["-c", SH, "sd", appHome(), ...args], { timeout });
}

// The last line sd-radio complained with.
const complaint = (r) => String(r?.stderr ?? "").trim().split("\n").pop().replace(/^sd-radio: /, "");

function publish(st) {
  const old = shared(KEY);
  if (JSON.stringify(old) !== JSON.stringify(st)) setShared(KEY, st);
}

async function readStatus() {
  try {
    const r = await radio(["status"]);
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
    // A playlist's song may have to read the playlist first.
    const r = await radio(args, args[0] === "play" ? 60000 : 8000);
    say = (r.code === 0 ? "" : (r.stderr || r.stdout)).trim().split("\n").pop()?.replace(/^sd-radio: /, "") ?? "";
    if (r.code !== 0 && !say) say = "sd-radio failed";
  } catch (e) {
    say = String(e?.message ?? e);
  }
  await readStatus();
  return say;
}

export function openPlayer() {
  openOverlay({ mod: "sd-side", kind: "popup", at: "top", offset: 40, width: 580, height: 580, props: { role: "radio" } });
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
  const info = [st.station && st.station !== title ? st.station : "", st.tracks > 1 ? `${st.track}/${st.tracks}` : "", st.tracks > 1 && st.shuffle ? "shuffle" : "",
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
  view.items = [];
  view.raw = null;
  view.tab = "radio";
  view.q = "";
  view.finding = false;
  view.sel = 0;
  view.rows = ROWS;
  view.busy = "";
  view.msg = "";
  view.reading = false;
  view.list = ScrollHandle.new();
  view.input = InputState.new({ placeholder: "Search" });
  view.input.on("focus", (_e, cx) => { view.finding = true; cx.notify(); });
  view.input.on("blur", (_e, cx) => { view.finding = false; cx.notify(); });
  view.input.on("change", (_e, cx) => {
    // The "/" that opened the search is not part of it.
    const q = view.input.value().replace(/^\//, "");
    if (q === view.q) return;
    view.q = q;
    select(view, 0);
    cx.notify();
  });
  view.input.on("submit", (_e, cx) => playAt(view, cx, view.sel));
  view.handle = cx.focus_handle();
  if (checking()) return;
  view.handle.focus();
  // The popup takes the keyboard a beat after it opens (as Go to… does).
  cx.timer.after(600, () => { if (!view.finding) view.handle.focus(); });
  watchRadio(view, cx);
  cx.spawn(async (cx) => {
    // What plays is known already, unless no sidebar has read it.
    await Promise.all([readItems(view), shared(KEY) ? null : readStatus()]);
    const st = shared(KEY);
    if (st && st.state !== "stopped" && TABS.some(([id]) => id === st.kind)) view.tab = st.kind;
    toPlaying(view);
    cx.notify();
    if (view.items.every((it) => it.kind === "radio")) return;
    // The songs in the playlists, those sd-radio has not read for a day, and
    // the titles of your own songs, once: each in the list as it comes.
    view.reading = true;
    cx.notify();
    const reading = radio(["tracks"], 300000)
      .then((r) => { if (r.code !== 0 && !view.msg) view.msg = complaint(r); }, () => {})
      .finally(() => { view.reading = false; });
    while (view.reading) {
      await Promise.race([reading, cx.sleep(2000)]);
      await readItems(view);
      cx.notify();
    }
  });
}

const shown = (view) => filterItems(view.items, view.tab, view.q);

function select(view, i) {
  const n = shown(view).length;
  view.sel = Math.max(0, Math.min(n - 1, i));
  view.rows = Math.max(ROWS, Math.ceil((view.sel + 50) / ROWS) * ROWS);
  view.list.scroll_to_item(view.sel);
}

// On what plays, where this tab has it.
function toPlaying(view) {
  const st = shared(KEY);
  select(view, Math.max(0, shown(view).findIndex((it) => isPlaying(st, it))));
}

function toTab(view, tab, cx) {
  view.tab = tab;
  toPlaying(view);
  cx.notify();
}

// Read the list again; the selection stays on the line it was on.
async function readItems(view) {
  try {
    const r = await radio(["items"]);
    if (r.code !== 0 || complaint(r)) view.msg = complaint(r) || "sd-radio failed";
    if (r.code !== 0 || r.stdout === view.raw) return;
    const key = itemKey(shown(view)[view.sel]);
    view.raw = r.stdout;
    view.items = parseItems(r.stdout);
    const at = shown(view).findIndex((it) => itemKey(it) === key);
    if (at >= 0 && at !== view.sel) select(view, at);
  } catch (e) {
    view.msg = String(e?.message ?? e);
  }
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
  const it = shown(view)[i];
  if (!it) return;
  // What a search found plays, and its tab shows it.
  if (view.q) {
    view.tab = tabOf(it);
    stopFinding(view);
    i = shown(view).findIndex((x) => itemKey(x) === itemKey(it));
  }
  select(view, i);
  run(view, cx, `Starting ${it.kind === "track" ? it.title : it.name}…`, it.kind === "track" ? ["play", it.name, it.url] : ["play", it.name]);
}

function stopFinding(view) {
  view.q = "";
  view.finding = false;
  if (view.input.value()) view.input.set_value("");
  view.handle.focus();
}

function move(view, by, cx) {
  select(view, view.sel + by);
  cx.notify();
}

// True when it was a key of the player's (then nothing else gets it). While
// the search has the keyboard, letters are its own.
function key(view, e, cx) {
  const k = String(e.key ?? "").toLowerCase();
  const c = e.key_char;
  const m = e.modifiers ?? {};
  const st = shared(KEY);
  const stopped = !st || st.state === "stopped";
  if (k === "escape") {
    if (view.finding || view.q) { stopFinding(view); toPlaying(view); cx.notify(); } else close(view);
    return true;
  }
  if (k === "down" || (m.control && (k === "n" || k === "j"))) return move(view, 1, cx), true;
  if (k === "up" || (m.control && (k === "p" || k === "k"))) return move(view, -1, cx), true;
  if (k === "pagedown") return move(view, 10, cx), true;
  if (k === "pageup") return move(view, -10, cx), true;
  if (view.finding) return false; // Enter is the input's "submit"
  const tab = (by) => toTab(view, TABS[(TABS.findIndex(([id]) => id === view.tab) + by + TABS.length) % TABS.length][0], cx);
  if (m.control && k === "d") move(view, 5, cx);
  else if (m.control && k === "u") move(view, -5, cx);
  else if (m.control || m.alt || m.platform) return true;
  else if (k === "tab") tab(m.shift ? -1 : 1);
  else if (k === "right" || c === "l") tab(1);
  else if (k === "left" || c === "h") tab(-1);
  else if (c === "/") view.input.focus();
  else if (c === "j") move(view, 1, cx);
  else if (c === "k") move(view, -1, cx);
  else if (k === "home" || c === "g") move(view, -view.sel, cx);
  else if (k === "end" || c === "G") move(view, view.items.length, cx);
  else if (k === "enter") playAt(view, cx, view.sel);
  else if (k === "space" || c === " ") stopped ? playAt(view, cx, view.sel) : run(view, cx, "…", ["toggle"]);
  else if (c === "q") close(view);
  else if (c === "n") run(view, cx, "Next…", ["next"]);
  else if (c === "p" || c === "b") run(view, cx, "Previous…", ["prev"]);
  else if (c === "z") run(view, cx, "", ["shuffle"]);
  else if (c === "s") run(view, cx, "Stopping…", ["stop"]);
  else if (c === "+" || c === "=") run(view, cx, "", ["volume", `+${STEP}`]);
  else if (c === "-" || c === "_") run(view, cx, "", ["volume", `-${STEP}`]);
  else if (typeof c === "string" && /^[1-9]$/.test(c)) playAt(view, cx, Number(c) - 1);
  return true;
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
  const mixed = Boolean(st?.shuffle);
  const info = stopped ? "Space or a line below plays · yours: ~/.config/sd-radio/stations"
    : [st.station && st.station !== title ? st.station : "", st.tracks > 1 ? `${st.track}/${st.tracks}` : "",
      st.tracks > 1 && mixed ? "shuffle" : "", paused ? "paused" : ""].filter(Boolean).join(" · ");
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
      .child(h_flex().rounded(8).bg(alpha(t.accent, mixed ? 0.22 : 0))
        .child(button(t, "sd-rd-shuffle", OWN("shuffle"), mixed ? "Shuffle is on (z)" : "Shuffle the playlist or your songs (z)", false,
          (cx) => run(view, cx, "", ["shuffle"]))))
      .child(div().flex_1())
      .child(button(t, "sd-rd-down", OWN("volume-low"), "Volume down (-)", false, (cx) => run(view, cx, "", ["volume", `-${STEP}`]), stopped))
      .child(div().w(96).h(4).flex_none().rounded(2).bg(t.hover)
        .child(div().h(4).rounded(2).bg(stopped ? t.dim : t.accent).w(`${fill}%`)))
      .child(div().w(26).flex_none().text_right().font_family(mono()).text_size(10.5).text_color(t.muted).child(vol == null ? "" : String(vol)))
      .child(button(t, "sd-rd-up", OWN("volume-high"), "Volume up (+)", false, (cx) => run(view, cx, "", ["volume", `+${STEP}`]), stopped)));
}

// One line: a station, a playlist or one of your songs by its name, a song
// inside a playlist by its title, with the playlist at the end.
function itemRow(view, t, it, i, st) {
  const on = i === view.sel;
  const playing = isPlaying(st, it);
  const dot = playing ? (st.state === "paused" ? t.muted : t.done) : null;
  const track = it.kind === "track";
  const info = track ? it.name : it.kind === "playlists" ? (it.n == null ? where(it.url) : `${it.n} songs`) : it.title || where(it.url);
  const kind = view.q && it.kind === "radio" ? "radio · " : view.q && it.kind === "playlists" ? "playlist · " : "";
  return h_flex().id(`sd-rd-s-${i}`).w_full().h(30).flex_none().pl(on ? 7 : 10).pr(10).gap(8).items_center().rounded(7)
    .cursor_pointer().bg(on ? t.selected : alpha(t.foreground, 0)).when(on, (el) => el.border_l(3).border_color(t.accent))
    .hover((x) => x.bg(on ? t.selected : t.hover))
    .on_click((_e, cx) => playAt(view, cx, i))
    .child(div().w(12).flex_none().font_family(mono()).text_size(10.5).text_color(t.dim).child(!view.q && i < 9 ? String(i + 1) : ""))
    .child(h_flex().w(10).flex_none().justify_center().child(dot ? div().size(7).rounded_full().bg(dot) : div()))
    .child(track
      ? div().flex_1().min_w(0).truncate().text_size(13).text_color(t.foreground).when(playing, (d) => d.font_semibold()).child(it.title)
      : div().flex_none().max_w(220).truncate().text_size(13).text_color(t.foreground).when(playing, (d) => d.font_semibold()).child(it.name))
    .when(it.private && !track, (el) => el.child(div().flex_none().px(5).rounded(4).bg(alpha(t.foreground, 0.08)).text_size(9.5)
      .text_color(t.muted).tooltip("Yours: ~/.config/sd-radio/stations, on this machine only").child("private")))
    .child(track
      ? div().flex_none().max_w(170).truncate().font_family(mono()).text_size(10.5).text_color(t.dim).child(info)
      : div().flex_1().min_w(0).truncate().text_right().font_family(mono()).text_size(10.5).text_color(t.dim).child(kind + info));
}

function tabButton(view, t, id, label, n) {
  const on = !view.q && view.tab === id;
  return h_flex().id(`sd-rd-t-${id}`).h(28).flex_none().px(10).gap(6).items_center().rounded(8).cursor_pointer()
    .bg(on ? t.accent : alpha(t.foreground, 0)).text_color(on ? inkOn(t.accent) : t.muted)
    .hover((s) => (on ? s : s.bg(t.hover).text_color(t.foreground)))
    .on_click((_e, cx) => { stopFinding(view); toTab(view, id, cx); })
    .child(div().text_size(12.5).font_semibold().child(label))
    .child(div().text_size(10.5).child(String(n)));
}

export function renderRadio(view, t, cx) {
  const st = shared(KEY);
  const lines = shown(view);
  const drawn = lines.slice(0, view.rows);
  const empty = view.q ? `Nothing matches “${view.q.trim()}”.`
    : "None yet: add NAME URL lines under [radio], [playlists] or [songs] in radio/stations in the dotfiles (public) or ~/.config/sd-radio/stations (yours).";
  return v_flex().id("sd-radio").track_focus(view.handle).size_full().min_h(0).p(14).gap(10).bg(t.popover).text_size(13)
    .on_key_down((e, cx) => { if (key(view, e, cx)) cx.stop_propagation(); })
    .child(h_flex().w_full().gap(8).items_center()
      .child(svg(OWN("music")).size(15).text_color(t.accent))
      .child(div().flex_1().text_size(15).font_semibold().text_color(t.foreground).child("Radio"))
      .when(Boolean(view.busy || view.reading), (el) => el.child(div().text_size(11).text_color(t.muted).child(view.busy || "reading the titles…")))
      .child(div().id("sd-rd-esc").px(6).py(2).rounded(5).text_size(11).text_color(t.dim).cursor_pointer()
        .hover((s) => s.bg(t.hover).text_color(t.foreground)).on_click(() => close(view)).child("Esc")))
    .child(nowCard(view, t, st, cx))
    .child(h_flex().w_full().flex_none().gap(4).items_center()
      .children(TABS.map(([id, label]) => tabButton(view, t, id, label, view.items.filter((it) => tabOf(it) === id).length)))
      .child(h_flex().flex_1().min_w(0).h(30).ml(6).px(8).gap(6).items_center().rounded(8).border_1()
        .border_color(view.finding ? t.accent : t.border).bg(t.background)
        .child(svg(ICON("search")).size(13).flex_none().text_color(t.dim))
        .child(Input.new(view.input).flex_1().h_full().text_size(12.5).text_color(t.foreground))
        .child(div().flex_none().text_size(10.5).text_color(t.dim).child(view.q ? `${lines.length} found` : "/"))))
    .child(v_flex().id("sd-rd-list").w_full().flex_1().min_h(0).gap(1).overflow_y_scrollbar().track_scroll(view.list)
      .children(drawn.map((it, i) => itemRow(view, t, it, i, st)))
      .when(lines.length > drawn.length, (el) => el.child(h_flex().id("sd-rd-more").w_full().h(30).flex_none().justify_center().items_center()
        .rounded(7).cursor_pointer().text_size(11.5).text_color(t.muted).hover((s) => s.bg(t.hover).text_color(t.foreground))
        .on_click((_e, cx) => { view.rows += ROWS; cx.notify(); }).child(`${lines.length - drawn.length} more`)))
      .when(!lines.length, (el) => el.child(div().px(10).py(8).text_size(12).text_color(t.dim).child(empty))))
    .when(Boolean(view.msg), (el) => el.child(div().w_full().truncate().text_size(11.5).text_color(t.blocked).child(view.msg)))
    .child(div().flex_none().text_size(10.5).text_color(t.dim)
      .child(view.finding ? "Type to search all three · ↑↓ move · Enter plays · Esc back"
        : "Space play/pause · n/p next/prev · z shuffle · s stop · +/- volume · Tab tabs · / search · 1-9 or j/k Enter · Esc"));
}
