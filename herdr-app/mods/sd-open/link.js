// Ctrl-click (Cmd-click on a Mac) a file path in any terminal: it opens in
// nvim — the nvim already in that tab if there is one, else a new nvim split
// beside the pane — at the :line:column the path carried. Agents print paths
// all the time ("src/x.sv:120"), so this is the shortest way from "the agent
// says it changed X" to reading X.
//
// Directories, pictures, PDFs and archives pass to the next handler (Herdr's
// own opener). Herdr resolves link.path only for this computer's terminals;
// a remote one passes too.

import { exec } from "herdr";
import { editable, openInNvim } from "./open.js";

export async function handleLink({ link, source }) {
  const path = link?.path;
  if (!path || !editable(path)) return "pass";
  const dir = await exec("test", ["-d", path]).catch(() => null);
  if (dir?.code === 0) return "pass";
  await openInNvim({
    path,
    line: link.line ?? null,
    column: link.column ?? null,
    tab: source?.tab,
    pane: source?.pane,
    cwd: source?.cwd ?? null,
  });
  return "handled";
}
