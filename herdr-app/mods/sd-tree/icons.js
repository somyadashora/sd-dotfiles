// File icons as nvim-tree draws them with nvim-web-devicons: a Nerd Font
// glyph and that plugin's colour per extension or file name. Drawn in the
// terminal font (settings().font_family, MesloLGS Nerd Font after
// install.sh), since the app's own UI font has no Nerd Font glyphs.

const I = (icon, color) => ({ icon, color });

const CHIP = I("\u{f035b}", "#019833"); // 󰍛 SystemVerilog / Verilog (nvim-web-devicons' own)
const SHELL = I("\u{e795}", "#89e051");
const IMAGE = I("\u{f1c5}", "#a074c4");
const ARCHIVE = I("\u{f410}", "#eca517");
const CONFIG = I("\u{e615}", "#6d8086");
const MD = I("\u{f48a}", "#dddddd");

export const BY_NAME = {
  "makefile": I("\u{e779}", "#6d8086"),
  "dockerfile": I("\u{f308}", "#458ee6"),
  "license": I("\u{e60a}", "#d0bf41"),
  "license.md": I("\u{e60a}", "#d0bf41"),
  "readme.md": MD,
  "readme": MD,
  ".gitignore": I("\u{e702}", "#f54d27"),
  ".gitattributes": I("\u{e702}", "#f54d27"),
  ".gitmodules": I("\u{e702}", "#f54d27"),
  ".gitconfig": I("\u{e702}", "#f54d27"),
  ".bashrc": SHELL, ".bash_profile": SHELL, ".zshrc": SHELL, ".zshenv": SHELL, ".profile": SHELL,
  ".vimrc": I("\u{e62b}", "#019833"),
  ".tmux.conf": CONFIG,
  ".env": I("\u{f462}", "#faf743"),
  "package.json": I("\u{e71e}", "#e8274b"),
  "cargo.toml": I("\u{e7a8}", "#dea584"),
  "cargo.lock": I("\u{e7a8}", "#dea584"),
  "go.mod": I("\u{e627}", "#00add8"),
  "go.sum": I("\u{e627}", "#00add8"),
  "brewfile": I("\u{e791}", "#701516"),
  "claude.md": MD,
  "agents.md": MD,
};

export const BY_EXT = {
  sv: CHIP, svh: CHIP, v: CHIP, vh: CHIP, vams: CHIP,
  f: I("\u{f0ca}", "#7ebae4"), // a filelist
  lua: I("\u{e620}", "#51a0cf"),
  vim: I("\u{e62b}", "#019833"),
  js: I("\u{e74e}", "#cbcb41"), mjs: I("\u{e74e}", "#f1e05a"), cjs: I("\u{e74e}", "#cbcb41"),
  ts: I("\u{e628}", "#519aba"), mts: I("\u{e628}", "#519aba"),
  jsx: I("\u{e7ba}", "#20c2e3"), tsx: I("\u{e7ba}", "#1354bf"),
  json: I("\u{e60b}", "#cbcb41"), jsonc: I("\u{e60b}", "#cbcb41"),
  md: MD, markdown: MD, mdx: MD,
  py: I("\u{e606}", "#ffbc03"),
  sh: SHELL, bash: SHELL, zsh: SHELL, fish: SHELL, ksh: SHELL,
  ps1: I("\u{e795}", "#4273ca"),
  rs: I("\u{e7a8}", "#dea584"),
  go: I("\u{e627}", "#00add8"),
  c: I("\u{e61e}", "#599eff"), h: I("\u{f0fd}", "#a074c4"),
  cc: I("\u{e61d}", "#f34b7d"), cpp: I("\u{e61d}", "#519aba"), cxx: I("\u{e61d}", "#519aba"),
  hpp: I("\u{f0fd}", "#a074c4"), hh: I("\u{f0fd}", "#a074c4"),
  java: I("\u{e738}", "#cc3e44"), kt: I("\u{e634}", "#7f52ff"), swift: I("\u{e755}", "#e37933"),
  rb: I("\u{e791}", "#701516"), php: I("\u{e608}", "#a074c4"), pl: I("\u{e769}", "#519aba"),
  tcl: I("\u{f06ac}", "#1e5cb3"),
  html: I("\u{e736}", "#e44d26"), css: I("\u{e749}", "#42a5f5"), scss: I("\u{e603}", "#f55385"),
  toml: I("\u{e6b2}", "#9c4221"), yaml: I("\u{e6a8}", "#6d8086"), yml: I("\u{e6a8}", "#6d8086"),
  xml: I("\u{f05c0}", "#e37933"), csv: I("\u{e64a}", "#89e051"),
  conf: CONFIG, cfg: CONFIG, ini: CONFIG, config: CONFIG,
  txt: I("\u{f0219}", "#89e051"), log: I("\u{f0331}", "#dddddd"),
  lock: I("\u{f023}", "#bbbbbb"),
  svg: I("\u{f0721}", "#ffb13b"),
  png: IMAGE, jpg: IMAGE, jpeg: IMAGE, gif: IMAGE, webp: IMAGE, bmp: IMAGE, ico: IMAGE,
  pdf: I("\u{e67d}", "#b30b00"),
  zip: ARCHIVE, gz: ARCHIVE, tgz: ARCHIVE, xz: ARCHIVE, bz2: ARCHIVE, tar: ARCHIVE, zst: ARCHIVE,
  diff: I("\u{e728}", "#41535b"), patch: I("\u{e728}", "#41535b"),
  sql: I("\u{e706}", "#dad8d8"), db: I("\u{e706}", "#dad8d8"),
  tmtheme: I("\u{e615}", "#6d8086"),
};

export const FILE = I("\u{f15b}", null); //  a file nothing above names

// nvim-tree's own folder glyphs.
export const FOLDER = {
  closed: "\u{e5ff}", //
  open: "\u{e5fe}", //
  empty: "\u{f114}", //
  emptyOpen: "\u{f115}", //
  symlink: "\u{f482}", //
};
export const SYMLINK = "\u{f481}"; //  a link to a file

export function fileIcon(name) {
  const lower = name.toLowerCase();
  if (BY_NAME[lower]) return BY_NAME[lower];
  const dot = lower.lastIndexOf(".");
  if (dot > 0 && dot < lower.length - 1) return BY_EXT[lower.slice(dot + 1)] ?? FILE;
  return FILE;
}

// nvim-tree's git glyphs, most urgent first (a folder shows its
// descendants' most urgent one).
export const GIT = [
  ["unmerged", "\u{e727}"], //
  ["deleted", "\u{f458}"],  //
  ["dirty", "✗"],
  ["renamed", "➜"],
  ["staged", "✓"],
  ["untracked", "★"],
  ["ignored", "◌"],
];
