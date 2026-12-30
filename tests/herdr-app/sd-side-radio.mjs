// sd-side's radio player (radio.js), under node with the app's stand-ins:
//   node --import tests/herdr-app/register.mjs tests/herdr-app/sd-side-radio.mjs herdr-app/mods/sd-side ITEMS
// ITEMS is what `sd-radio items` printed, with no playlist read yet. The
// three tabs, the search over all of them, what Enter runs for each kind of
// line, a playlist's songs arriving while the player is open, shuffle, a list
// drawn 200 rows at a time.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const T = globalThis.T ??= { runs: [], clicks: {}, world: {} };
const { initRadio, renderRadio } = await import(pathToFileURL(resolve(process.argv[2], "radio.js")).href);
const items = readFileSync(process.argv[3], "utf8");
const track = (list, n, title) => `track\t${list}\thttps://example.org/${list}/${n}\tpublic\t${title}\t${n}\n`;
const list = items.split("\n").find((l) => l.startsWith("playlists")).split("\t")[1];
const songs = items.split("\n").filter((l) => l.startsWith("songs")).map((l) => l.split("\t")[1]);
let all = items, status = "dir=/x\nstate=stopped\nshuffle=off\n", readAll;
const ran = [];
T.exec = async (_cmd, args) => {
  const a = args.slice(4);
  const ok = (stdout) => ({ code: 0, stdout, stderr: "" });
  if (a[0] === "status") return ok(status);
  if (a[0] === "items") return ok(all);
  if (a[0] === "tracks") return new Promise((done) => { readAll = () => done(ok("")); });
  ran.push(a.join(" "));
  return a[0] === "shuffle" ? ok("Shuffle on\n") : ok("");
};
const idle = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setTimeout(r, 1)); };
const cx = T.cx = {
  timer: { every() {}, after() {} }, notify() {}, stop_propagation() { cx.kept = true; }, focus_handle: () => ({ focus() { T.input?.blur(); } }),
  spawn: (fn) => { fn(cx); }, sleep: () => new Promise((r) => setTimeout(r, 2)),
};
const t = new Proxy({}, { get: () => "#808080" });
const v = {};
const draw = () => { T.clicks = {}; renderRadio(v, t, cx); return Object.keys(T.clicks).filter((k) => k.startsWith("sd-rd-s-")).length; };
const press = async (key, { char = key.length === 1 ? key : null, ...modifiers } = {}) => {
  cx.kept = false; T.key({ key, key_char: char, modifiers }, cx); await idle(); draw(); return cx.kept;
};
const last = () => ran.at(-1);

initRadio(v, { overlay: 7 }, cx);
await idle();
const n = { radio: draw() };
assert.equal(v.tab, "radio"); assert.ok(n.radio >= 1);
assert.equal(v.reading, true, "the playlists are being read");
await press("tab"); assert.equal(v.tab, "playlists");
await press("tab"); assert.equal(v.tab, "songs");
assert.equal(draw(), songs.length, "only the songs of the file yet");
await press("2"); assert.equal(last(), `play ${songs[1]}`);
// The songs of a playlist arrive: the selection stays on its line.
all = items + track(list, 1, "Naima (Take 5)") + track(list, 2, "So What") + Array.from({ length: 400 }, (_, i) => track(list, i + 3, `Filler ${i}`)).join("");
await idle(); await idle();
assert.equal(v.items.filter((it) => it.kind === "track").length, 402, "read while it goes on");
readAll(); await idle(); await idle();
assert.equal(v.reading, false);
assert.equal(v.sel, 1);
assert.equal(draw(), 200, "200 rows at a time");
await press("end"); assert.equal(v.sel, songs.length + 401); assert.ok(draw() > songs.length + 401, "the rows reach the selection");
// Search: letters go to the input, words match across the tabs, Enter plays
// and its tab shows it.
assert.equal(await press("/"), true); assert.equal(v.finding, true);
assert.equal(await press("s"), false, "a letter is the search's while it has the keyboard");
T.input.type("/"); assert.equal(v.q, "");
T.input.type("5 naima"); assert.equal(draw(), 1);
await press("down"); assert.equal(v.sel, 0);
T.input.submit(); await idle();
assert.equal(last(), `play ${list} https://example.org/${list}/1`);
assert.deepEqual([v.q, v.finding, v.tab, v.sel], ["", false, "songs", songs.length]);
await press("/"); T.input.type(list); draw();
T.clicks["sd-rd-s-0"]({}, cx); await idle();
assert.equal(last(), `play ${list}`); assert.equal(v.tab, "playlists");
await press("/"); T.input.type("zzzz"); assert.equal(draw(), 0);
await press("escape"); assert.deepEqual([v.q, v.finding, T.closed], ["", false, undefined]);
// The player's keys, and Esc closes.
await press("z"); assert.equal(last(), "shuffle");
await press("n"); assert.equal(last(), "next");
await press("tab", { shift: true }); assert.equal(v.tab, "radio");
await press(" "); assert.match(last(), /^play /);
await press("escape"); assert.equal(T.closed, 7);
// It opens on what plays: the song inside the playlist, in its tab.
status = `dir=/x\nstate=playing\ntitle=So What\nstation=${list}\nkind=playlists\nurl=https://example.org/${list}/2\ntrack=2\ntracks=402\nshuffle=on\n`;
T.shared = {}; initRadio(v, { overlay: 8 }, cx); await idle(); draw();
assert.equal(v.tab, "playlists");
await press("tab"); assert.equal(v.sel, songs.length + 1);
await press(" "); assert.equal(last(), "toggle");
readAll(); await idle();
process.exit(0);
