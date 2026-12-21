// sd-nav — Alt+hjkl as tmux, herdr and Rex have it in this repo: focus the
// pane in that direction, except that in an nvim pane the key goes to nvim,
// which moves between its own splits and, at its edge split, hands back with
// `herdr-app do pane.go --direction …` (nvim/lua/somya/core/navigate.lua).
// nvim-only, like the others: plain vim is zero-plugin here and would have
// nothing to hand the key back with.
//
// "An nvim pane" includes the big nvim sd-bar shows in a pane's place
// (focused().shown), and the explorer (sd-tree) is a place too: while it has
// the keyboard (shared "sd-tree.keys"), Alt+hjkl moves out of it.
//
// keys.json binds alt-h/j/k/l to sd-nav.left/down/up/right in "layout:sd"
// only, because a mod's commands reach it only where a layout shows it: the
// SD layout hosts this copy in an invisible 0px block. Elsewhere the app's own
// alt-hjkl (pane.go, on Linux) stays.
//
// It also remembers where you were, in any tab or space:
//   back    the prefix's `;` (tmux's last-pane, herdr's last_pane): the pane
//           before this one; a second press comes back
//   older / newer   Ctrl+b Ctrl+o / Ctrl+b Ctrl+i: walk the whole history,
//           nvim's jumplist for panes
// Focusing a pane ends what the app shows in its place, so a pane that had
// the big nvim in it gets it back.
//
// It draws nothing.

import { View, div } from "gpui-kit";
import { checking, commands, focused, hc, nextCommand, panes, run, setShared, shared, terminals } from "herdr";

// keys.json spelling, as terminal.send_key takes it; hc keys wants alt+h.
const DIRECTIONS = { left: "alt-h", down: "alt-j", up: "alt-k", right: "alt-l" };
const NVIM = new Set(["nvim"]);
const HISTORY = 100;

// Whether this app has terminal.send_key, asked once. It hands the key to the
// terminal inside the app; hc keys starts a process per press, which on a Mac
// was about 40 ms of lag on every Alt+hjkl in an nvim pane. run() never
// throws (a failed command shows the app's own error), so the choice is made
// by asking, not by catching.
let sendKey = null;
function canSendKey() {
  sendKey ??= commands().some((c) => c.name === "terminal.send_key");
  return sendKey;
}

export default class SdNav extends View {
  init(_props, cx) {
    this.cur = null;
    this.prev = null;
    this.hist = [];
    this.at = -1;
    this.jumping = null;
    if (checking()) return;
    // A hot reload can leave an older copy's loop waiting on nextCommand():
    // the newest copy takes the generation, and an older loop passes any
    // command it still gets on to the current one.
    const gen = (globalThis.__sdNavGen = (globalThis.__sdNavGen ?? 0) + 1);
    cx.spawn(async (cx) => {
      for (;;) {
        const command = await nextCommand();
        if (globalThis.__sdNavGen !== gen) {
          run(`sd-nav.${command}`);
          return;
        }
        try {
          await this.command(command, cx);
        } catch (e) {
          console.log(`[sd-nav] ${command} failed: ${e}`);
        }
      }
    });
  }

  note() {
    const pane = focused()?.pane ?? null;
    if (!pane) return;
    if (pane !== this.cur) {
      this.prev = this.cur;
      this.cur = pane;
    }
    if (this.jumping) {
      // Our own jump landing: the history keeps its place.
      if (this.jumping === pane) this.jumping = null;
      return;
    }
    if (this.hist[this.at] === pane) return;
    this.hist = this.hist.slice(0, this.at + 1);
    this.hist.push(pane);
    if (this.hist.length > HISTORY) this.hist.shift();
    this.at = this.hist.length - 1;
  }

  // pane.focus, then whatever sd-bar was showing in that pane, back in it.
  focusPane(pane) {
    run("pane.focus", { pane });
    const shown = shared("sd-bar.shown") ?? {};
    for (const st of Object.values(shown)) {
      if (st?.pane === pane && terminals().some((t) => t.address === st.address)) {
        run("terminal.show", { terminal: st.address, pane });
      }
    }
  }

  walk(step) {
    const live = new Set(panes().map((p) => p.pane));
    for (let i = this.at + step; i >= 0 && i < this.hist.length; i += step) {
      if (!live.has(this.hist[i])) continue;
      this.at = i;
      const target = this.hist[i];
      this.jumping = target === focused()?.pane ? null : target;
      this.focusPane(target);
      return;
    }
  }

  async command(command, _cx) {
    this.note();
    if (command === "back") {
      const live = new Set(panes().map((p) => p.pane));
      if (this.prev && live.has(this.prev)) this.focusPane(this.prev);
      return;
    }
    if (command === "older") return this.walk(-1);
    if (command === "newer") return this.walk(1);
    const chord = DIRECTIONS[command];
    if (!chord) return;
    // The explorer has the keyboard: out of it, as from any pane.
    if (shared("sd-tree.keys")) {
      setShared("sd-tree.keys", false);
      run("pane.go", { direction: command });
      return;
    }
    const f = focused();
    const pane = panes().find((p) => p.focused);
    // What the pane shows: the big nvim in its place, else its own program.
    const shown = f?.shown ? terminals().find((t) => t.address === f.shown) : null;
    const target = shown ? shown.address : pane?.terminal;
    const program = shown ? shown.program?.key : pane?.program?.key;
    if (target && NVIM.has(program)) {
      // The target is on screen (the pane's own terminal, or what sd-bar shows
      // in its place), so it has the view send_key needs.
      if (canSendKey()) {
        run("terminal.send_key", { keys: chord, terminal: target });
        return;
      }
      const r = await hc(["keys", target, chord.replace("-", "+")]);
      if (r.code === 0) return;
      // The key could not be delivered: move anyway, so Alt+hjkl never goes dead.
    }
    run("pane.go", { direction: command });
  }

  render() {
    // focused() is live: reading it here re-renders this copy on every focus
    // change, which is how the previous pane and the history are known.
    this.note();
    return div();
  }
}
