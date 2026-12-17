// sd-nav — Alt+hjkl as tmux, herdr and Rex have it in this repo: focus the
// pane in that direction, except that in an nvim pane the key goes to nvim,
// which moves between its own splits and, at its edge split, hands back with
// `herdr-app do pane.go --direction …` (nvim/lua/somya/core/navigate.lua).
// nvim-only, like the others: plain vim is zero-plugin here and would have
// nothing to hand the key back with.
//
// keys.json binds alt-h/j/k/l to sd-nav.left/down/up/right in "layout:sd"
// only, because a mod's commands reach it only where a layout shows it: the
// SD layout hosts this copy in an invisible 0px block. Elsewhere the app's own
// alt-hjkl (pane.go, on Linux) stays.
//
// It also remembers the pane you were in before, for the prefix's `;` (tmux's
// last-pane, herdr's last_pane): sd-nav.back focuses it, in any tab or space,
// and a second press comes back.
//
// It draws nothing.

import { View, div } from "gpui-kit";
import { checking, focused, hc, nextCommand, panes, run } from "herdr";

const DIRECTIONS = { left: "alt+h", down: "alt+j", up: "alt+k", right: "alt+l" };
const NVIM = new Set(["nvim"]);

export default class SdNav extends View {
  init(_props, cx) {
    this.cur = null;
    this.prev = null;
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
    if (pane && pane !== this.cur) {
      this.prev = this.cur;
      this.cur = pane;
    }
  }

  async command(command, _cx) {
    this.note();
    if (command === "back") {
      const live = new Set(panes().map((p) => p.pane));
      if (this.prev && live.has(this.prev)) run("pane.focus", { pane: this.prev });
      return;
    }
    const chord = DIRECTIONS[command];
    if (!chord) return;
    const pane = panes().find((p) => p.focused);
    if (pane?.terminal && NVIM.has(pane.program?.key)) {
      const r = await hc(["keys", pane.terminal, chord]);
      if (r.code === 0) return;
      // The key could not be delivered: move anyway, so Alt+hjkl never goes dead.
    }
    run("pane.go", { direction: command });
  }

  render() {
    // focused() is live: reading it here re-renders this copy on every focus
    // change, which is how the previous pane is known.
    this.note();
    return div();
  }
}
