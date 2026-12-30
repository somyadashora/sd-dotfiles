// Stand-ins for the Herdr app's modules, for tests under node (register.mjs).
// The builders draw nothing: they keep each element's id and click handler
// in T.clicks and the last key handler in T.key, so a test can press them.
// herdr's API reads T.world and T.shared, keeps every command run in T.runs,
// and exec answers with T.exec where a test sets one.
const T = (globalThis.T ??= { runs: [], clicks: {}, world: {} });
const store = new Map();
globalThis.localStorage ??= { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) };
function node() {
  const n = { id: null };
  const p = new Proxy(function () {}, {
    get(_t, k) {
      if (k === "then") return undefined;
      if (k === "id") return (x) => { n.id = x; return p; };
      if (k === "on_click") return (fn) => { if (n.id) T.clicks[n.id] = fn; return p; };
      if (k === "on_key_down") return (fn) => { T.key = fn; return p; };
      if (k === "when") return (c, fn) => (c ? fn(p) ?? p : p);
      return () => p;
    },
  });
  return p;
}
export const div = () => node(), svg = () => node(), image = () => node(), v_flex = () => node(), h_flex = () => node();
export const ScrollHandle = { new: () => node() };
export class View {}
export class Input { static new() { return node(); } }
// Text state: set_value and type() (what a person types) raise "change".
export const InputState = { new: () => {
  const on = {}; let v = "";
  const say = (e) => on[e]?.({}, T.cx);
  return T.input = {
    on: (e, fn) => { on[e] = fn; }, value: () => v, set_value: (x) => { v = x; say("change"); },
    type: (x) => { v += x; say("change"); }, submit: () => say("submit"), focus: () => say("focus"), blur: () => say("blur"),
  };
} };
const w = () => T.world;
export const checking = () => false;
export const spaces = () => w().spaces ?? [];
export const panes = () => w().panes ?? [];
export const terminals = () => [];
export const agents = () => [];
export const machines = () => w().machines ?? [];
export const focused = () => null;
export const layout = () => w().layout ?? null;
export const layoutOptions = () => ({});
export const settings = () => ({});
export const shared = (k) => T.shared?.[k];
export const setShared = (k, v) => { (T.shared ??= {})[k] = v; };
export const run = (name, args) => { T.runs.push([name, args]); return null; };
export const setAgentOrder = () => {};
export const openOverlay = () => {}, closeOverlay = (id) => { T.closed = id; }, notify = () => {};
export const props = () => ({});
export const theme = () => new Proxy({}, { get: () => "#808080" });
export const window = () => ({ visible: true });
export const exec = (cmd, args, opts) => (T.exec ? T.exec(cmd, args, opts) : new Promise(() => {}));
export const hc = () => new Promise(() => {});
export const appHome = () => "/nowhere";
export const watchFolder = () => { const p = new Promise(() => {}); p.cancel = () => {}; return p; };
