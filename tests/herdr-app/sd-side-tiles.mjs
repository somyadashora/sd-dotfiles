// sd-side's machine tiles (main.js), under node with the app's stand-ins:
//   node --import tests/herdr-app/register.mjs tests/herdr-app/sd-side-tiles.mjs herdr-app/mods/sd-side
// A machine's tile, or its card's heading, goes to the space last shown on
// that machine (the app keeps each space's own last tab), else the one where
// something changed last; All and the machine already shown only filter;
// with a machine picked, the pick follows the shown space.
import assert from "node:assert/strict";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const dir = pathToFileURL(resolve(process.argv[2])).href;
const T = globalThis.T ??= { runs: [], clicks: {}, world: {} };
const store = new Map();
globalThis.localStorage ??= { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) };
const tab = (id, active, changed_at = null) => ({ id, index: 1, name: "1", named: false, active, status: null, panes: 1, zoomed: false, settled: false, settled_at: null, changed_at, working_since: null });
function world(active, { rvSpaces = true, view = "main" } = {}) {
  const sp = [
    { id: "s1", index: 1, name: "sd-dotfiles", named: false, folder: "", machine: null, branch: "main", active: active === "s1", status: null, tabs: [tab("t1", true, 100), tab("t2", false)] },
  ];
  if (rvSpaces) sp.push(
    { id: "rv-l-23/s5", index: 2, name: "sd-adda", named: false, folder: "", machine: "rv-l-23", branch: "main", active: active === "rv-l-23/s5", status: null, tabs: [tab("rv-l-23/t9", true, 200)] },
    { id: "rv-l-23/s6", index: 3, name: "other", named: false, folder: "", machine: "rv-l-23", branch: null, active: active === "rv-l-23/s6", status: null, tabs: [tab("rv-l-23/t10", true, 900)] },
  );
  const ps = sp.flatMap((s) => s.tabs.map((t) => ({ pane: `p-${t.id}`, tab: t.id, terminal: `${t.id}-term`, status: null, program: { shell: true, name: "bash" }, cwd: "/x", branch: null })));
  T.world = { spaces: sp, panes: ps, machines: [{ name: null, layout: "ready" }, { name: "rv-l-23", layout: "ready" }],
    layout: { id: "root", children: [{ id: "sd-work", active: view, children: [{ id: "main" }, { id: "sd-board" }] }] } };
}
localStorage.setItem("open", JSON.stringify("@local"));
const { default: SdSide } = await import(`${dir}/main.js`);
const cx = { timer: { every() {}, after() {} }, spawn() {}, sleep: async () => {}, notify() { cx.n = (cx.n ?? 0) + 1; }, stop_propagation() {} };
const v = new SdSide();
v.init({}, cx);
v.width = 268;
const draw = () => { T.clicks = {}; T.runs = []; v.render(cx); };
const click = (id) => { assert.ok(T.clicks[id], `no click on ${id}`); T.runs = []; T.clicks[id]({}, cx); return T.runs.slice(); };

// The screenshot: rv-l-23's space shown, the Mac's tile picked.
world("rv-l-23/s5");
draw();
assert.equal(v.open, "@local", "the first render keeps the stored pick");
assert.deepEqual(JSON.parse(localStorage.getItem("last-space")), { "rv-l-23": "rv-l-23/s5" });
// Clicking the Mac's tile again goes to its space.
assert.deepEqual(click("sd-tile-@local"), [["space.select", { id: "s1" }]]);
world("s1"); draw();
assert.equal(v.open, "@local");
// rv-l-23's tile: back to the space last shown there (s5), not the busier s6.
assert.deepEqual(click("sd-tile-rv-l-23"), [["space.select", { id: "rv-l-23/s5" }]]);
assert.equal(v.open, "rv-l-23");
world("rv-l-23/s5"); draw();
// Its own tile again: already there, no jump.
assert.deepEqual(click("sd-tile-rv-l-23"), []);
// All: a filter only.
assert.deepEqual(click("sd-tile-@all"), []);
assert.equal(v.open, "@all");
// The space last shown on the Mac comes back after a visit elsewhere.
assert.deepEqual(click("sd-tile-@local"), [["space.select", { id: "s1" }]]);
// Nothing remembered: the space where something changed last.
localStorage.setItem("last-space", JSON.stringify({}));
v.last = {};
world("s1"); draw();
assert.deepEqual(click("sd-tile-rv-l-23"), [["space.select", { id: "rv-l-23/s6" }]]);
// The pick follows the shown space to another machine (an agent opened, Ctrl+b ;).
v.open = "@local";
world("rv-l-23/s6"); draw();
assert.equal(v.open, "rv-l-23", "the pick follows the shown space");
// ...but not with All picked.
v.open = "@all"; world("s1"); draw();
assert.equal(v.open, "@all");
// A view over the terminals goes away on a jump.
world("s1", { view: "sd-board" }); draw();
assert.deepEqual(click("sd-tile-rv-l-23"), [["space.select", { id: "rv-l-23/s6" }], ["layout.select", { stack: "sd-work", child: "main" }]]);
// The card heading: goes there, only for a machine not shown.
v.open = "@all"; world("s1"); draw();
assert.ok(!T.clicks["sd-card-head-@local"], "the shown machine's heading does nothing");
assert.deepEqual(click("sd-card-head-rv-l-23"), [["space.select", { id: "rv-l-23/s6" }]]);
assert.equal(v.open, "@all", "a heading does not change the pick");
// A machine with no space: picked, nothing to go to, and the pick stays.
world("s1", { rvSpaces: false }); draw();
assert.deepEqual(click("sd-tile-rv-l-23"), []);
draw();
assert.equal(v.open, "rv-l-23", "an empty machine stays picked");
console.log("tile tests: ok");
