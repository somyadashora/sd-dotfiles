// Stand-ins for the Herdr app's modules, for tests under node (register.mjs).
// The builders draw nothing: they keep each element's id and click handler
// in T.clicks, so a test can press it. herdr's API reads T.world and keeps
// every command run in T.runs.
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
      if (k === "when") return (c, fn) => (c ? fn(p) ?? p : p);
      return () => p;
    },
  });
  return p;
}
export const div = () => node(), svg = () => node(), image = () => node(), v_flex = () => node(), h_flex = () => node();
export const ScrollHandle = { new: () => node() };
export class View {}
export class Input {}
export const InputState = { new: () => node() };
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
export const shared = () => undefined;
export const setShared = () => {};
export const run = (name, args) => { T.runs.push([name, args]); return null; };
export const setAgentOrder = () => {};
export const openOverlay = () => {}, closeOverlay = () => {}, notify = () => {};
export const props = () => ({});
export const theme = () => new Proxy({}, { get: () => "#808080" });
export const window = () => ({ visible: true });
export const exec = () => new Promise(() => {});
export const hc = () => new Promise(() => {});
export const appHome = () => "/nowhere";
export const watchFolder = () => { const p = new Promise(() => {}); p.cancel = () => {}; return p; };
