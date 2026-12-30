# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

Personal dotfiles for Neovim, tmux, herdr (the TUI and the Herdr desktop
app), bash, zsh, git, Ghostty, Rex and Sublime Text — focused on VLSI/SystemVerilog development. Runs on Linux,
macOS (zsh login shell, Homebrew) and Termux; the nvim config also on Windows.
Also carries a ZMK keyboard config (`keyboard/`), which is built by CI rather
than symlinked. `install.sh` (bash 3.2-safe, so macOS's `/bin/bash` runs it)
creates the necessary symlinks:

```
nvim/               → ~/.config/nvim
vim/.vimrc          → ~/.vimrc
tmux/.tmux.conf     → ~/.tmux.conf
tmux/scripts/       → ~/.config/tmux/scripts
lazygit/config.yml  → lazygit's config dir (`lazygit --print-config-dir`; macOS
                      default ~/Library/Application Support/lazygit)
ghostty/config      → ~/.config/ghostty/config  (macOS and Linux alike)
herdr/config.toml   → ~/.config/herdr/config.toml
herdr/spreader.yaml → ~/.config/herdr/plugins/config/herdr-spreader/config.yaml
rex/init.lua        → ~/.config/rex/init.lua  ($XDG_CONFIG_HOME/rex when set)
herdr-app/keys.json → ~/.config/herdr-app/keys.json  (keys.macos.json on a Mac;
                      $HERDR_APP_HOME, else $XDG_CONFIG_HOME/herdr-app, when set)
herdr-app/mods/sd-* → ~/.config/herdr-app/mods/  (one link per mod directory)
herdr-app/themes/*.json → ~/.config/herdr-app/themes/  (one link per file)
claude/statusline.sh → ~/.claude/statusline.sh  ($CLAUDE_CONFIG_DIR when set)
claude/themes/*.json → ~/.claude/themes/  (one link per file; same dir rule)
claude/mods/*       → loaded in place: settings.json's env.CLAUDE_CODE_PLUGIN_DIRS
sublime/            → ~/.config/sublime-text/Packages/User  (ST3 dir if that's what exists;
                      macOS: ~/Library/Application Support/Sublime Text/Packages/User)
```

and hooks the rest up in place, each as a marked `# >>> sd-dotfiles >>>` block
appended once (an existing hand-written source line counts, and is never
rewritten): `~/.bashrc` and `~/.zshrc` source `bash/.bash_rc` / `zsh/.zshrc`;
on macOS `~/.bash_profile` sources `~/.bashrc` (macOS terminals start LOGIN
shells, which never read `.bashrc`); `~/.zshenv` sets `skip_global_compinit=1`
(Ubuntu's `/etc/zsh/zshrc` otherwise runs a second, un-`-i`'d compinit before
ours — double the startup cost, and a y/n prompt in every shell when a
completion dir is group-writable); and `~/.gitconfig` includes the alias and
delta files. Claude Code's `~/.claude/settings.json` gets a `statusLine`
pointing at the linked script (see `## Claude Code status line`) and
`env.CLAUDE_CODE_PLUGIN_DIRS` naming the mods in `claude/mods/` (see
`## Claude Code sidebar mod`), which is JSON, not a marked block; the Herdr
app's `settings.json` gets a theme and
font where it has none, `layouts/sd.json` is written once from the app's
own main layout, and its `AGENTS.local.md` gets a marked block pointing the
app's agents at `herdr-app/agent-notes.md` (see `## Herdr app`); and
`~/.claude/skills/` gets herdr / herdr-app / herdr-core skills written from
each installed program's own `--skill` (see `## AI coding skills`); and the
change-tour MCP server is registered with Claude Code, Codex and OpenCode,
whichever are installed (see `## The change tour in Neovim`).
`--no-shell-rc` / `--no-gitconfig` / `--no-claude-settings` /
`--no-herdr-skills` / `--no-mcp` skip those. A second run changes nothing
(`tests/shell-smoke.sh` checks).

## Installation

```bash
./install.sh                             # symlink all configs (first: TPM reads ~/.tmux.conf)
./install.sh -v                          # …and list what was already in place too
bash installers/install-linux-tools.sh   # tools for standard Linux
bash installers/install-macos-tools.sh   # tools for macOS (Homebrew + installers/Brewfile)
bash installers/install-termux-tools.sh  # tools for Termux (Android)
pwsh installers/install-windows-tools.ps1  # tools for Windows (Scoop, no admin)
bash installers/install-*-tools.sh --with-radio  # + sd-radio's mpv / yt-dlp (not Windows)
```

All four tool installers share one contract, because a failing install you
cannot read is the expensive kind. Every step runs isolated (`run_step` in the
shell scripts, `Invoke-Step` in the PowerShell one) so one bad download never
blocks the tools after it. Inside a step `set -e` holds: `run_step` runs it
bare, `( set -e; step )` between `set +e` and `set -e`, never under `if ! (
step )`, which turns set -e off for everything the step calls, so that only
its last command could fail it — a `brew install` that failed went on to
print "Installed mpv". A command a step may survive says so with `|| warn`
(`pkg update`, `fc-cache`). Every run appends a transcript next to the tools —
`$OPT_DIR/install-<platform>-tools.log`, `--no-log`/`-NoLog` to opt out —
because a terminal that closes takes its scrollback with it and a log file is
the only thing left to read. And each refuses to be sourced/dot-sourced, since
an `exit` in a sourced script ends the shell that sourced it, which is
indistinguishable from a crash. The Windows one additionally holds the window
open on failure (`-NoPause` to opt out), which is the double-click case. All of
them exit 0 when a step failed and say so in a final `Finished with failed
steps:` line — which is what CI greps. The Termux one runs under **dash**,
where a `return` at a script's top level acts as `exit`: the usual
`(return 0 2>/dev/null)` probe is true even for a script that was RUN, so it
also checks `$0` — run as `install-termux-tools.sh` it was not sourced (and
zsh's `$ZSH_EVAL_CONTEXT` says `file` when it was). Before that fix it refused
to run at all under dash.

**What they print** (`installers/lib/report.sh`, shared by install.sh and
the three shell installers, POSIX sh plus `local` like lib/zsh-plugins.sh).
Mauve `━━ Section ━━` headers, then one line per thing, each a mark: green
`+` new, `↑` updated (with the version it replaced: `Upgraded lazygit 0.62.0
(was 0.61.1).`), peach `↻` replaced (install.sh: a file moved aside to
`.backup`, or a link that pointed elsewhere), dim `·` already there / up to
date, yellow `!` a warning or a thing to do by hand, red `✗` a failed step,
blue `›` what is happening now; paths from `~`. A last line counts them —
`Done  3 new · 1 updated · 24 up to date · 1 failed` — after which the
`Finished with failed steps:` line still comes, unchanged. install.sh folds
its `·` lines into one `· N already in place` per section, so a second run
is a screen of section headers (`-v` lists them all). Colour only when
stdout is a terminal, `NO_COLOR` is unset and TERM is not dumb, decided when
the lib is sourced, i.e. BEFORE `start_transcript` turns stdout into a pipe
to tee; the marks stay without it, and the transcript gets the text with the
SGR stripped (sed in the tee; on Termux a second fifo, as dash has no process
substitution). Facts it rests on:

- The installers' `ok "…"` calls sort themselves: `… is current` /
  `already …` / `… up to date` is `·`, `Installed …` / `Upgraded …` is `+`,
  or `↑` when `needs_update` (or a marker file, for the commit-pinned
  fetches) set `RP_WAS` to the version being replaced. The Homebrew path
  keeps its `Installing ` / `Upgrading ` log lines, which macos-install.yml's
  second-run check greps.
- `run_step` runs each step in a subshell, where a count would not outlive
  the step, so the tool installers count in a file (`report_file`,
  `$OPT_DIR/.install-report.<pid>`, removed by `report_summary`); install.sh
  keeps them in variables, and feeds what sd-layout / herdr-skills print
  through `show_output < <(…)`: a function at the end of a PIPE is a
  subshell too, and its counts were lost.
- The smoke test reads install.sh's links from its `+` / `↻` lines and
  calls a second run unchanged when no `+ ↻ ↑` line appears and the summary
  says `already in place`.

**sd-radio's player is opt-in**: `--with-radio` adds a "Radio" section.
macOS installs `installers/Brewfile.radio` (mpv, yt-dlp; brew's yt-dlp
brings deno) entry by entry, as the Brewfile; Linux fetches the standalone
yt-dlp release (`yt-dlp_linux` / `_aarch64`, checked against the release's
`SHA2-256SUMS`, in `$OPT_DIR/yt-dlp-<version>`, linked into `~/.local/bin`,
no sudo) and only reports mpv, with the distro's install line (`sudo apt
install mpv`, EPEL + RPM Fusion on RHEL), since mpv needs the system's audio
stack; Termux is `pkg install mpv python-yt-dlp socat`; Windows has none.
Each warns when neither deno nor node is there (yt-dlp needs a JavaScript
runtime for YouTube).

The zsh plugins are one shared library, `installers/lib/zsh-plugins.sh`,
sourced by the Linux, macOS and Termux installers (so it is POSIX sh plus
`local`: dash runs it on Termux, with quoted `local` assignments because dash
word-splits them). zsh-autosuggestions and zsh-syntax-highlighting are
**tag-pinned there once** for every platform and shallow-cloned into
`$OPT_DIR`; zsh-abbrev-alias is fetched raw at the newest commit and recorded
in a marker, like bash-abbrev-alias. macOS passes `--abbrev-only`: Homebrew
supplies the other two (`.zshrc` looks in sd-tools, then
`$HOMEBREW_PREFIX/share`, then the distro paths).

**tmux on Linux** is the host's own unless it is too old for `.tmux.conf`:
`install_tmux` keeps any tmux >= `TMUX_MIN` (3.2 — `display-popup` and
tmux-line-numbers need it; RHEL 8 ships 2.7) and otherwise builds
`TMUX_VERSION` (3.6a, the release Homebrew gives the Mac) from the release
tarball into `$OPT_DIR/tmux-<version>`, linked as `~/.local/bin/tmux`, which
`shell/env.sh` puts ahead of `/usr/bin`. No sudo: libevent is built static
beside it, and ncurses too when the host has no curses headers to compile
against (the probe compiles a `setupterm()` call). Both tarballs are version-
and **sha256-pinned** — bump `TMUX_VERSION` and `tmux_sha256` together. The
release tarball ships its generated `cmd-parse.c`, so no yacc; it needs `cc`
and `make`, and without them the step warns and keeps what is there. A
`~/.local/bin/tmux` it did not build is left alone; one it did is kept at the
pin. It never kills a running server (the installer may be running inside
it), and a running one matters: 2.7 and 3.6a speak the same client protocol
(version 8), so a new `tmux` attaches to the old server **without a word** and
the session is still drawn by the old tmux. So it prints the `kill-server`
line to run after `prefix + Ctrl-s`. Build output goes to
`$OPT_DIR/tmux-build.log`, tailed on failure; `--skip-tmux` opts out.

`install_tpm` runs next, the same headless TPM install as the macOS one (see
`## macOS`), with `$BIN_DIR` first on PATH so TPM's own `tmux` calls reach the
tmux just built. It is not optional polish: `.tmux.conf` runs catppuccin **by
path** (`run ~/.tmux/plugins/tmux/catppuccin.tmux`), so a box without the
plugins loads the whole config — pane borders included — and only the status
bar silently falls back to tmux's default green one. TPM counts any existing
plugin directory as installed, so the step checks for that file itself.

## Config principle: graceful degradation

These dotfiles land on many machines (Linux workstations, ETX/SLES, Termux,
codespaces) where fancy tools may be missing or uninstallable. **Whenever a
config replaces or upgrades a base tool's behavior — now or for any future
tool — the base behavior must still work when the upgrade is absent.** Guard
the upgrade with a runtime check (`command -v X … || <stock fallback>`) instead
of assuming X exists; a missing optional tool must never break the underlying
command. Existing examples: delta's `core.pager`/`diffFilter` fall back to
plain less/cat (`git/delta.gitconfig`), bat themes fall back to built-ins,
image.nvim picks a backend per machine and no-ops on dumb terminals,
`nvim-clip` only activates when xclip/xsel/wl-copy are absent.

## macOS

A clone on a Mac (Apple Silicon or Intel, zsh login shell, admin rights) is
`./install.sh` then `bash installers/install-macos-tools.sh`; the latter is
the macOS twin of the Linux installer and keeps the shared contract above.

**The installer.** Homebrew is the package manager (bootstrapped with its
official script when missing, after an Xcode CLT check). `installers/Brewfile`
is the package list — formulae plus three casks (the two Nerd Fonts, Ghostty);
`installers/Brewfile.radio` (mpv, yt-dlp) is added with `--with-radio` —
but the installer reads only their `brew "x"` / `cask "x"` lines and installs
each as its own `run_step`, so one bad bottle never blocks the rest;
`brew bundle` is all-or-nothing, which is why it is not used. The list is
read on fd 3 so brew keeps the terminal as stdin. A cask already present
outside Homebrew (Ghostty in /Applications, a font in ~/Library/Fonts) is
skipped; `tree-sitter-cli` falls back to the older `tree-sitter` formula
name. What Homebrew does not carry is fetched as on Linux, with the same pins:
abbrev-alias for both shells, fzf-git.sh, the bat themes, TPM + plugins,
verible (its macOS asset is an Apple Silicon build), slang-server (linked into
`~/.local/bin`), the herdr plugins (cargo through rustup when missing;
`--skip-rustup`, `--skip-herdr`, `--skip-casks` opt out).

- **It runs under `/bin/bash` 3.2**, the only bash a fresh Mac has. No
  associative arrays, `${x,,}`, `mapfile`, `printf %(…)T`; `${1+"$@"}` for
  an argument list that may be empty under `set -u` (3.2 calls an empty
  `"$@"` unbound); `FAILED_STEPS` is a string, since an empty array's
  `"${a[@]}"` is an error there too. And **brace a variable written right
  before a non-ASCII character** (`"${rule}━"`, never `"$rule━"`): in a
  UTF-8 locale macOS's ctype calls byte 0xE2 a letter (â), so 3.2 reads it
  into the name — `rule\xe2: unbound variable` under `set -u`, half a
  character left in the output otherwise (the smoke test checks
  install.sh's headers for it). `install.sh` and
  `tests/check-macos-install.sh` follow the same rules.
- **No `setsid`(1) on macOS**, so `sandbox_run` (the herdr isolation above)
  falls back to `perl -MPOSIX` doing `setsid()` + `alarm()` + `exec`.
- **terminfo**: where the system ncurses has no `tmux-256color` (it never
  used to; the macOS 26 runner image does), `install_terminfo` compiles it
  from Homebrew's keg-only ncurses into `~/.terminfo` with the SYSTEM `tic`,
  capping `pairs` at 32767 — the most the old format stores. `.tmux.conf`
  falls back to `screen-256color` with an `if-shell` when `infocmp` can't
  find the entry, so a Mac that never ran the installer still gets a working
  tmux.
- **TPM headless**: a private server (`tmux -L … -f /dev/null`, so
  continuum never auto-restores into it) with `TMUX_PLUGIN_MANAGER_PATH` set
  on it — without that TPM dies with "not configured" — then TPM's
  `bin/install_plugins` with `$TMUX` pointed at that socket. It reads the
  `@plugin` lines from `~/.tmux.conf`, hence `./install.sh` first.
- `fix_zsh_completion_dirs` drops group-write from
  `$HOMEBREW_PREFIX/share/zsh`: `compinit -i` silently skips group-writable
  dirs, which would lose every Homebrew completion without a word.
- Two settings it can only print: macOS's "Select the previous input
  source" shortcut owns `Ctrl+Space`, the tmux prefix, so it must be turned
  off in System Settings; and the login shell (`chsh -s /bin/zsh`).

**Shell side.** `shell/env.sh` sets `HOMEBREW_PREFIX` + PATH by hand rather
than `eval "$(brew shellenv)"` (no Ruby-backed script per new shell), and on
macOS *moves* Homebrew's bin to the front even when it is already on PATH:
path_helper (`/etc/zprofile`, `/etc/profile`) puts `/usr/bin` first in every
login shell, including the ones tmux starts. `/bin/bash` 3.2 gets the whole
bash setup except two things that need newer bash: bash-abbrev-alias (4.2:
`typeset -Ag`, and `READLINE_LINE` in its `bind -x` space key — under 3.2 it
would eat the space bar) and the history-file Ctrl+R widget (4.0:
`READLINE_LINE`), where fzf's own Ctrl+R, which has a bash-3 path, stays
bound. The abbreviations fall back to plain aliases.

**Scripts on BSD userland.** The tmux scripts, `watch-ps`, `tmux-sysmon` and
`tmux-watch` run on both; they branch on whether the Linux source exists
(`/proc/loadavg`, `free`, `ps --forest`), never on `uname`. Rules each of
them cost a bug to learn:
- **`ps -o a=,b=` is ONE column** on BSD (and POSIX): the header after `=`
  runs to the end of the argument. Always `-o a= -o b=`.
- BSD `ps -e` means "show the environment" — use `-A`. No `--sort`,
  `--forest`, `--ppid`: `-r` / `-m` sort by CPU / memory, and trees come from
  one `ps -A -o pid= -o ppid=` walked in awk.
- BSD `comm` is the full executable path and a login shell is `-zsh`: strip
  the directory **only when the name starts with `/`**, because Linux kernel
  threads (`kworker/0:1`) contain slashes. Uninterruptible sleep is `U`
  there, `D` on Linux.
- No /proc: load from `sysctl -n vm.loadavg`, cores from `hw.ncpu`, memory
  from `vm_stat` × page size against `hw.memsize` — used = (anonymous −
  purgeable + wired + compressed) pages, Activity Monitor's "Memory Used" —
  swap rates from `vm_stat` Swapins/Swapouts deltas, disk from
  `/System/Volumes/Data` (`/` is the sealed, near-empty system volume).
- No `xargs -r`, `readlink -f`, bare `sed -i`, `grep -P`, `\s` in sed (BSD
  reads it as a literal `s`); `ls` gets `-G` where `--color` is refused.
  `watch` and `pstree` come from the Brewfile.

**Editors and terminal.** nvim counts `pbcopy` as a native clipboard, so the
X11 nvim-clip daemon never starts on a Mac. `bookmarks.lua`'s `init` points
sqlite.lua at Homebrew's libsqlite3 (`$HOMEBREW_PREFIX`, `/opt/homebrew`,
`/usr/local`), else at `/usr/lib/libsqlite3.dylib` — not on disk since Big Sur
(it lives in the dyld shared cache) but `dlopen()` resolves it; sqlite.lua's
own guess is one unchecked path per architecture. Sublime reads
`Default (OSX).sublime-keymap` there. `ghostty/config`: catppuccin mocha with
nvim's yellow cursor (`#ffd866`, not the mauve accent — see the herdr cursor
note), `macos-option-as-alt` (Alt+hjkl and fzf's Alt+C need a real
Alt), shell integration without `cursor` (nvim-zsh / nvim-bash own the cursor
shape) and with `ssh-env` (TERM=xterm-256color over ssh, for Linux boxes with
no xterm-ghostty terminfo). It ends with `config-file =
?~/.config/ghostty/theme.local`, the per-machine theme `bin/ghostty-theme`
writes (see **Themes** under `## Rex`).

## Tests and CI

```bash
tests/prompt-parity.sh          # 360 prompt renders: bash == zsh byte for byte (needs bash >= 4.4)
tests/shell-smoke.sh            # install.sh into a temp HOME (twice), then interactive bash + zsh,
                                # login and not, driven by tests/smoke-probe.sh; .tmux.conf; the
                                # monitoring scripts' one-shot modes; the Claude status line through
                                # its ~/.claude link, wide and narrow; the Claude themes linked and
                                # matching claude/gen-themes; rex/init.lua parsing (where a
                                # luac exists), its mocha theme matching ghostty/config's colours,
                                # the pastel themes matching rex/gen-themes, and every theme the
                                # picker lists having a file; ghostty-theme writing, listing and
                                # removing ~/.config/ghostty/theme.local for every theme; getdotfiles
                                # failing, with the fix, on a pull that leaves a file in conflict
                                # or brings a Herdr app mod / theme not linked yet
                                # or finds no agent-notes block, or brings a Claude Code
                                # mod settings.json does not load; the Claude Code mods
                                # added to CLAUDE_CODE_PLUGIN_DIRS (another folder kept, a
                                # stale one replaced), their JSON parsing, and, where
                                # claude is installed, `claude plugin validate` + `claude
                                # plugin test` on each; the herdr skills
                                # written from stand-ins' --skill (herbstluftwm's hc
                                # ignored, others' skills left alone, removed with their
                                # program); the Herdr app's links, settings.json merge,
                                # AGENTS.local.md block, SD layout and its
                                # agents board (and an
                                # older one brought up to date; Power Tools taken in where
                                # installed and given back where not; what is not linked
                                # yet named, with install.sh), its keys matching
                                # herdr-app/gen-keys, its JSON and (with node) JS parsing,
                                # and sd-side's task-list script and rules; claude/prismantis
                                # against a stand-in claude (install at the pin, off stays
                                # off, update moves the pin, old or no claude); bin/sd-radio
                                # against a stand-in mpv (perl, on the IPC socket): silent
                                # when idle, the mpv hint, the stations file, play / now /
                                # toggle / next / stop, status and volume (kept for the
                                # next player), next on a single stream moving to the next
                                # station, the public stations and a machine's private
                                # ones (added, replacing, hiding; an old generated file
                                # rewritten), cookies only when set, a YouTube link without
                                # yt-dlp, a killed player cleaned up; its headings (and a
                                # misspelled one), the songs as one queue, a playlist's songs
                                # read once a day by a stand-in yt-dlp and a song's title
                                # once, search, shuffle (the
                                # order in a real mpv where there is one, silent); the
                                # player (`ui`) in a tmux pane, the app's radio-data.js and
                                # its player under node (tests/herdr-app/sd-side-radio.mjs);
                                # sd-side's machine tiles under node, with stand-ins for
                                # the app's modules (tests/herdr-app, node 20.6+); the
                                # nvim tour: the MCP server registered with stand-in
                                # claude / codex / opencode (theirs kept, a moved checkout
                                # re-registered, --remove), and the server over stdio
                                # against headless nvims (the project's nvim picked;
                                # quickfix, and Trouble's agent_tour mode keeping its step
                                # order; jumplist, notes; an old tour's marks put back; an
                                # nvim running older tour code named), and its tree-sitter
                                # tools (outline, query, tree) in an nvim of their own
                                # (SystemVerilog's with SD_TEST_SV_PARSER=parser.so).
                                # SMOKE_BASH=/bin/bash for 3.2
tests/check-macos-install.sh    # after the macOS installer: commands, casks, plugins, terminfo,
                                # zsh really loading its plugins, both bashes, tmux, --nvim sqlite
```

`.github/workflows/shell.yml` runs shellcheck (`-S warning`) + `bash -n` /
`zsh -n`, then prompt parity and the smoke test on ubuntu-latest and
macos-latest — the latter under Apple's `/bin/bash` 3.2 and Homebrew's bash
both, which is the only place 3.2 is really exercised.
`.github/workflows/macos-install.yml` runs `install.sh`, then the real
installer on a clean macOS runner, fails on any failed step or on a second run
that installs anything, then runs `check-macos-install.sh --nvim`; it is
paths-filtered to the installer and has `workflow_dispatch`.

A shell started with **no terminal** (CI) prints things a real one never
sees, and the smoke test filters exactly those: the job-control notices,
zsh's `can't change option: zle` (fzf's bindings restore every option when
they finish loading, and `zle` can't be turned on without a terminal), and
terminal control sequences such as the `ESC[?1034h` bash 3.2's readline
writes to stderr. Anything else on stderr fails.

## Neovim architecture

Entry point: `nvim/init.lua` → `somya.core` + `somya.lazy`

- `nvim/lua/somya/core/` — options, keymaps (leader = `<Space>`)
- `nvim/lua/somya/core/navmsg.lua` — the shared "you are here" counter echoed
  after a list jump, modelled on gitsigns' own `Hunk 1 of 5`. All three
  navigation pairs speak in one voice, each labelled by **what** it landed on
  and coloured to match: `]d`/`[d` → `Warn 2 of 7` (severity name, severity
  colour), `]h`/`[h` → `Change 1 of 5` (hunk type, GitSigns colour), `]t`/`[t`
  → `TODO 3 of 4` (keyword, its Todo colour). `M.echo(label, index, total, hl)`
  is the whole API; callers compute their own index (each list has its own
  order) and pass `nil` when the landing spot can't be located, so a miss stays
  silent instead of printing a wrong number. Suppressed by `shortmess+=S` —
  gitsigns' own opt-out, so one setting silences every counter. Each caller
  computes the index over exactly the set its jump walked: diagnostics sort
  `vim.diagnostic.get()` by position (it only sorts per namespace) and match on
  fields since `get()` returns deepcopies; hunks come from `gitsigns.get_hunks`
  via `nav_hunk`'s async callback with `navigation_message = false` suppressing
  gitsigns' own uncoloured message; todos re-scan the buffer with
  todo-comments' own matcher (its pickers shell out to ripgrep, which answers a
  workspace question, not "where am I in this file") — passing a real bufnr,
  never `0`, since its `is_comment` looks the buffer up in
  `treesitter.highlighter.active[buf]` and a `0` silently matches nothing.
  `]d`/`[d` also moved off the deprecated `vim.diagnostic.goto_next/prev`
  (removal in 0.13, and their `float=true` default tripped a second
  deprecation) onto `vim.diagnostic.jump`, which returns the diagnostic it
  landed on; the float those two used to open is now configured once as
  `jump.on_jump` in `lspconfig.lua`, where `scope = "cursor"` is load-bearing —
  `open_float` derives `focus_id` from the scope and the `SdDiag*` alert
  styling only fires for `line`/`cursor`/`buffer`. `]h`/`[h` likewise moved off
  gitsigns' deprecated `next_hunk`/`prev_hunk` onto `nav_hunk`. All three
  honour a count (`3]d`).
- `nvim/lua/somya/core/abbreviations.lua` — insert-mode `:iabbrev`s for notes +
  SV. Three groups, each shaped so they never expand against you: global **prose
  typo fixes** (`teh→the`, …; safe because triggers are misspellings), global
  **`x`-prefixed conveniences** (`xdate`/`xtime`/`xnow` via `<expr>`,
  `xtodo`/`xfix`/`xnote` markers, `xsig`/`xmail`; the `x` shape rarely collides),
  and **SV keyword typo fixes** (`lgoic→logic`, …) kept **buffer-local** to
  `.sv`/`.svh` via a `FileType systemverilog` autocmd so they can't fire in
  prose. Structural SV constructs stay in the LuaSnip sets — this file only
  covers inline keywords + typos.
- `nvim/lua/somya/plugins/dashboard.lua` — alpha-nvim start screen ("SD-NVIM",
  *nvim for Chip Design*) shown on `nvim` with no file args. Buttons run real
  actions (find/grep/explorer/`:Cheatsheet`/`:QfHelp`/Lazy) and display the
  matching `<leader>` keymap, so it doubles as onboarding. It also shows a
  date/time line and a machine-info line (`user@host | OS arch | cores RAM
  | nvim ver`), computed at startup and refreshed once on `User VeryLazy`.
  Both render in a colored "box" (dark text on an accent bg) — the box uses the
  table-form hl (`{{group,0,-1}}`) so alpha offsets it by the centering pad and
  the pill hugs the text instead of painting from the left edge. Every draw
  (`FileType alpha`) re-rolls three things from catppuccin palettes: the box
  accent (also tints subheader/footer), the whole-window background (applied via
  window-local `winhighlight`, cleared on `BufWinLeave`/`BufHidden` so it never
  leaks into files), and a 6-color slice of a color ring for the SD-NVIM
  gradient art — so each launch looks different. `cheatsheet.lua`
  exposes `:Cheatsheet` / `:QfHelp` commands for the buttons.
- `nvim/lua/somya/plugins/which-key.lua` — names every `<leader>` prefix that fans
  out into multiple keys via `opts.spec` (e.g. `c → +Cursor`, `t → +Terminal`), so
  the popup labels groups instead of showing a bare count. Add a row when a new
  prefix grows a second binding.
- `nvim/lua/somya/plugins/bufferline.lua` — the buffer tabline. Its `name_formatter`
  exists because bufferline's own truncation keeps the **head** of a name, which is
  the useless half in a big SV project where every file is `<ProjectTag><Module>.sv`
  (`MyProjectM..`). `shorten()` strips the longest basename prefix **shared by all
  listed buffers** (cached, invalidated on `BufAdd`/`BufDelete`/`BufFilePost`/
  `TabEnter`, since it runs per buffer per tabline redraw; scope.nvim unlists
  out-of-tab buffers so it follows the tab's own set), then left-cuts anything still
  over `MAX_NAME` — either way the distinguishing tail survives: `…ModuleLRU.sv`.
  `truncate_names = false` + `max_name_length = MAX_NAME` keep bufferline from
  re-cutting the head off the result.
- `nvim/lua/somya/lazy.lua` — bootstraps [lazy.nvim](https://github.com/folke/lazy.nvim);
  imports `somya.plugins`, `somya.plugins.lsp`, and `somya.plugins.colorschemes`
  (subdirs need their own import entry — they aren't auto-recursed)
- `nvim/lua/somya/plugins/` — one file per plugin, each returns a lazy spec table
- `nvim/lua/somya/plugins/lsp/` — `mason.lua` (installer) + `lspconfig.lua`
  (server config via `vim.lsp.config()` API, nvim-lspconfig 0.11+)
- `nvim/lua/somya/plugins/colorschemes/` — one file per colorscheme plugin
  (`tokyonight.lua`, `catppuccin.lua`, `monokai-pro.lua`, `material.lua`,
  `kanagawa.lua`, `cyberdream.lua`, `vim-monokai.lua`); the
  switching/orchestration logic lives in `core/theme.lua` (see below)

**Theme / colorscheme management** (`nvim/lua/somya/core/theme.lua` is the single
source of truth): the colorscheme *plugins* live in `plugins/colorschemes/` —
tokyonight (`tokyonight.lua`, customized via `on_colors` + hl overrides) and
catppuccin (`catppuccin.lua`, also a palette source for hl overrides elsewhere)
load eagerly; monokai-pro, material (`material.lua`), kanagawa, cyberdream, and
vim-monokai are lazy, loaded as styler dependencies. The many scheme *names* you
see in `:Telescope colorscheme` (tokyonight-storm/moon, catppuccin-frappe/latte/…,
monokai-pro-spectrum, kanagawa-wave/dragon/lotus) are built-in **variants** of
those plugins, not separate files — except material and cyberdream, which each
have one name (`material` / `cyberdream`; variant set via `vim.g.material_style`
and cyberdream's `variant` opt), and vim-monokai, a classic Vimscript scheme with
the single name `monokai` (no setup()).
`theme.lua` holds `M.default` (the startup
colorscheme — `tokyonight.lua` loads it via `require`; edit this one line to
change the default) and `M.styler_themes` (the per-filetype table). styler.nvim
*overrides* the global scheme **per filetype, window-locally** (sv→monokai,
python→catppuccin, …) and starts **ON**: `plugins/styler.lua` calls
`theme.enable_styler()` when the plugin loads (VeryLazy), so per-filetype themes
apply by default — `:colorscheme X` changes the file explorer but not a pinned
`.sv`/`.py` buffer. Toggle with `<leader>uy` / `:StylerToggle` (off = reset every
window's hl namespace to 0 + drop styler's autocmds; on = `setup()`, which
re-pins all open windows). For a true full-window preview, styler must be off:
`<leader>uc` / `:ThemeBrowse` opens the picker with `enable_preview`, suspending
styler first if it's on (re-enable with `<leader>uy` after picking). The
`<leader>u` prefix is "+UI / Theme".

**Italics** (`core/theme.lua`, "Italics" section): italics in a terminal are a
rendering question, not a taste one — a font with no real italic face makes the
emulator fake the slant, which overhangs the character cell and gets clipped
when the neighbouring cell repaints (comment/keyword tails look cut off and
flicker as the cursor moves). **There is deliberately no auto-detection**:
terminfo's `sitm` — the only signal reachable from inside nvim — describes the
TERMINAL, not the FONT, and VTE/GNOME Terminal advertises it and then
synthesises the slant anyway, so a probe answers "supported" on exactly the
machines where italics are unreadable. It's a look-and-decide call:
`<leader>ui` / `:ItalicsToggle` strips the italic attribute from ns 0 and every
styler namespace (turning italics back ON reloads the scheme and re-pins styler,
since stripping destroyed the originals) and remembers the answer per machine in
`stdpath("state")/sd-italics` — never committed, same philosophy as
`~/.vimrc.local` — so it survives restarts. `M.italics` (default `false`) is
only the fallback for a machine that has never been told; `M.italic_keep`
exempts groups where italic is the content (empty by default). The shell-side
`italic-check` alias prints an upright/italic pair to judge by eye.

**Completion & snippets** (`nvim/lua/somya/plugins/nvim-cmp.lua`): nvim-cmp with
LuaSnip as the snippet engine. `<Tab>`/`<S-Tab>` expand a snippet or jump between
placeholders (falling back to cmp menu nav); `<C-j>`/`<C-k>` move the menu. Two
snippet sources load: `friendly-snippets` (VSCode JSON, via `from_vscode`) and our
own Lua snippets (via `from_lua`, pointed at two roots under
`stdpath("config")/snippets` — `nvim/` is symlinked to `~/.config/nvim`). The Lua
loader is a snipmate-style collection: every `.lua` file in a folder named after the
filetype is loaded, so it's **one snippet per file**. The SystemVerilog set is split
into two collections by synthesizability — `nvim/snippets/sv-design/systemverilog/`
(synthesizable: module, interface, package, function, case, if, for, foreach, begin,
always_ff `aff`/`affs`, `acomb`, `fsm`, `tenum`/`tstruct`, `genfor`) and
`nvim/snippets/sv-tb/systemverilog/` (verification/non-synth: class, uvmclass, task,
constraint, covergroup, comment_box `///`, initial, fork, `assertp`, clocking,
`uvmobj`, `uvmseq`). Both map to the `systemverilog` filetype, so the split is
organizational — **all** snippets are available in any `.sv`/`.svh` buffer.
Files use LuaSnip's `snip_env` globals (`s`, `i`,
`d`, `sn`, `fmt`, `rep`, …) directly — no requires. Snippets are written with `fmt`
(literal `{` `}` escaped as `{{` `}}`); module/class/uvm names default to the file
name via a dynamic node (`d(1, function() return sn(nil, i(1, fname())) end)`).

**Terminal** (`nvim/lua/somya/plugins/toggleterm.lua`): toggleterm.nvim under the
`<leader>t` prefix — `tt` toggle (last used, defaults to float), `tf` float, `th`
bottom/horizontal, `tv` vertical, `ta` toggle-all. Each variant uses a distinct count
so they're independent terminals. (Tab management lives at the `<leader>T` prefix in
`core/keymaps.lua`.) Terminal windows get a distinct catppuccin-based
background (default mint/teal) so they stand out against the navy editor — applied
window-locally (and re-applied on `ColorScheme`, so it survives styler.nvim's
colorscheme-reload cycle) without leaking into normal buffers. `<leader>tc` cycles
through the dark, catppuccin-accented schemes in the `schemes` table: `mint` (Teal,
default), `espresso` (Peach), `purple` (Mauve), `rose` (Pink), `lavender`, `maroon`,
`gold` (Yellow); cycling recolors open terminals live and updates the config so new
terminals follow suit. In terminal mode `jk`
exits to normal, `<C-h/j/k/l>` navigate windows; `<esc>` is left alone so TUI apps work.

**Cursor** (`nvim/lua/somya/plugins/smear-cursor.lua`): the real cursor's
colour is our own group, `SdCursor` — the plugin rewrites `guicursor`'s shape
entries from `core/options.lua` (`-Cursor/` → `-SdCursor/`) — so it is the
`<leader>cC` palette pick on every colorscheme, repainted on `ColorScheme`
(`hi clear` wipes it). smear-cursor hides the real cursor while it animates,
and the config **wraps** its `hide_real_cursor` / `unhide_real_cursor`, never
replaces them: since smear-cursor 948a336 (2026-09) hiding appends
`a:SmearCursorHide` to `guicursor` and only its own unhide removes it, so a
replacement unhide (what this file used to do) left the cursor invisible after
the first motion — on any machine that installed or updated plugins after that
commit, since there is no lockfile. Older smear-cursor instead appends
`a:SmearCursorHideable` permanently and toggles its blend; that group overrides
`SdCursor`, so while it is present it is given our colour too. The manual blink
(`<leader>cb`) works by `blend = 100` on the same group(s).

**Note-taking** (`nvim/lua/somya/plugins/telekasten.lua`): telekasten.nvim over a
single local vault at `~/.somyadashora/sd-notes` (a **local** git repo — never
pushed, so notes stay per-machine; commits are manual). The vault is bootstrapped
on first use (`ensure_repo`: `mkdir -p` the vault + `daily`/`weekly`/`templates`
subdirs — pre-creating them stops telekasten's "create folder?" prompt — +
`git init` + write `notes.md` and `templates/weekly.md` if absent), so no manual
setup. **Templates** live in `vault/templates/`; `Zw` fills
`templates/weekly.md` (`template_new_weekly`) with telekasten's
`{{placeholders}}` ({{title}}, {{week}}, {{year}}, {{monday}}…{{sunday}}, …) for
a new week's note. Bootstrap writes a template only when the file is missing, so
per-machine edits are never overwritten; add more (e.g. `daily.md` +
`template_new_daily`) the same way. All maps live under the `<leader>Z` ("+Notes") prefix. The
headline pair is a jump-to-notes-tab / jump-back: `<leader>Zz` opens (or switches
to) a dedicated **notes tab** — a new tab tagged with a tab-local `vim.t.is_notes_tab`
flag plus a tab-local `name` var set to the vault's base dir name (**"sd-notes"**,
via `fnamemodify(home, ":t")` — same convention as `:TabProject` tabs) — bufferline's
right-side tabpage indicator renders that `name` var in place of the tab number, so
the notes tab shows "sd-notes" there (Neovim tabs have no native name)), `tcd`-scoped to the
vault, opening `notes.md`; `<leader>Zr` returns to the tab you
came from (remembered tabpage handle). The rest are telekasten actions — `Zf` find,
`Zs` search/grep, `Zn` new, `Zd` today's daily, `Zw` this week's weekly, `Zl`/`Zk`
insert/follow link, `Zb` backlinks, `Zc` toggle calendar (calendar-vim dep; in the
calendar `<CR>` opens that day's daily note, ←/→ month, ↑/↓ year, `t`/`r`/`q`
today/redisplay/close), `Zp` panel — plus `Z?`, a help popup that reuses the
cheatsheet float renderer (`somya.cheatsheet` now `return`s `{ open, open_grid }`
so other modules can render help with the same look).

**Markdown rendering** (`nvim/lua/somya/plugins/render-markdown.lua`):
render-markdown.nvim renders Markdown in-buffer as virtual text (heading pills,
bullet glyphs, code-block backgrounds, aligned tables, checkboxes, callouts) —
the file itself is never modified, and the cursor's line un-renders to raw
source for editing. Lazy-loaded on `ft = markdown`, depends on treesitter's
`markdown`/`markdown_inline` parsers + nvim-web-devicons. Starts **on**
(`enabled = true`) for every markdown buffer; `<leader>um` toggles rendering
(under the `<leader>u` "+UI / Theme" group). Pairs with the telekasten vault.

**Mermaid diagrams / inline images** (`nvim/lua/somya/plugins/image.lua` +
`diagram.lua`): image.nvim draws markdown image links as real pictures over the
buffer, and diagram.nvim feeds it rendered ```` ```mermaid ```` fences (plus
plantuml/d2/gnuplot when those CLIs exist). Chosen over snacks.image for the
**ueberzugpp backend**: an X11 overlay that works in ANY terminal with a
`$DISPLAY` (ETX/SLES) — no kitty required. `image.lua`'s `pick_backend()`
chooses per machine: kitty protocol on kitty/ghostty and in the Herdr app's
terminals (`$HC_TERMINAL_ID` + `TERM_PROGRAM=herdr`), else `ueberzug` when
`ueberzugpp` is on PATH, else kitty escapes (harmless no-op). The buffer is
never modified — render-markdown styles the text, these draw the pictures.
Mermaid theme follows `'background'`. Runtime deps (none installed by the
installers): ImageMagick CLI (`processor = "magick_cli"`, `build = false`
skips the luarocks magick rock), `ueberzugpp` for the X11 path, `mmdc`
(`npm i -g @mermaid-js/mermaid-cli`) for mermaid, curl for remote images.
The kitty path inside tmux needs `allow-passthrough on` + `focus-events on`
(set in `.tmux.conf`, `-q`-guarded for tmux <3.3); ueberzugpp needs neither.

**Bookmarks** (`nvim/lua/somya/plugins/bookmarks.lua`): bookmarks.nvim
(LintaoAmons) — **persistent**, SQLite-backed bookmarks that survive across
sessions, carry names/descriptions, group into named lists, and are browsable via
Telescope (`picker_backend = "telescope"`), a tree view, or grep. A richer
complement to the ephemeral `'a`-style marks from marks.nvim. **All maps live under
`<leader>m` ("+Bookmarks")** — that's Space-then-m, a different namespace from the
bare `m` prefix marks.nvim owns (whose recommended `mm/mo/ma/md` would collide with
bare marks), so the two never conflict: `mm` mark/rename, `mo` goto (picker), `md`
describe, `mc` command palette (exposes every action — the fallback if a command
name drifts between versions), `mt` tree, `ml`/`mn` select/new list, `ms` grep
bookmarked files, `mi` info, `m]`/`m[` next/prev, `mv` toggle the bookmark visuals
over code, `m?` help popup (reuses the cheatsheet float renderer). (The multi-cursor
plugin vim-visual-multi moved to `<leader>M` in the same swap.) The gutter mark, its full-line background,
and the tree's list icons are all catppuccin **Mauve** (`#cba6f7` — the repo's neon
purple) so a bookmark never blends with diagnostic/git/todo signs; these hls
re-apply on `ColorScheme` (styler reloads schemes per filetype). The **tree
side-panel** (`mt`) is styled window-locally on `BufWinEnter` (not `FileType` — the
plugin sets the ft before the buffer is windowed, so `FileType`'s current window is
still the code buffer): its gutter is dropped (`BookmarksTree` added to statuscol's
`ft_ignore`, plus signcolumn/fold/number off), it gets a mauve-tinted lifted
background via `winhighlight` (contained — `NormalNC` keeps it lit from the code
window, and it can't leak since the tree buffer is wipe-on-close), and content is
colored by row type via disjoint `\zs` `matchadd` patterns (mauve icons, lavender
list names, muted order numbers, bright bookmark text; a negative-lookahead skips
the active row so the plugin's own **active-list** hl — `treeview.highlights.active_list`,
set to mauve-bold on a bar — shows through). The tree also gets a custom **`K`** key
(via `treeview.keymap`, deep-merged so the defaults stay) that shows the bookmark's
**description** in a markdown hover float — the built-in `i` only lists metadata, and
descriptions (added with `md`) aren't otherwise visible in the tree. `mv` toggles the sign/line-bg/inline-desc visuals by swapping the
sign module's refresh fn (the plugin redraws signs on Win/Buf/InsertLeave, so a
one-shot clean won't stick) — the DB is untouched, so bookmarks/lists persist while
hidden. To keep
bookmarks.nvim the single "bookmark" concept, **marks.nvim's own overlapping
numbered-bookmark feature (`m0`-`m9`, `m}`/`m{`, `dm=`, annotate) is disabled** in
`marks.lua` via its `mappings` table (regular letter marks stay). The SQLite DB sits
per-machine at `stdpath("data")/bookmarks.sqlite.db` (never pushed — same philosophy
as the telekasten vault); back it up before a major-version upgrade (spec pins
`^4.0.0`). Requires `kkharji/sqlite.lua` + the system `libsqlite3` at runtime
(on macOS the spec's `init` sets `vim.g.sqlite_clib_path` — see `## macOS`).

**Indent guides & chunk brackets** — three renderers draw in the indent
columns, each with one job. `indent-blankline.nvim` (`indent-blankline.lua`)
draws a dim `┊` at EVERY indent level. `hlchunk.nvim` (`hlchunk.lua`) brackets
the block the cursor is in — `╭─` on the opening line, `│` down the side, `╰─`
on the closing one — so `end` / `endmodule` is visibly paired with what opened
it. `mini.indentscope` (`mini-indentscope.lua`) draws a `┊` for the current
indent scope and owns the `[i`/`]i` motions + `ii`/`ai` text objects.

The last two answer the same question at different columns, so they **take
turns instead of stacking**: the chunk bracket is ON by default and sets
`vim.g.miniindentscope_disable`; `<leader>uk` / `:ChunkToggle` swaps them
(mini checks that flag only in its drawing path, so `[i`/`]i`/`ii`/`ai` keep
working either way). Both wear catppuccin **Lavender** `#b4befe` — one
indicator identity, two shapes. hlchunk's `ic` text object is "inner chunk"
(`vic`, `dic`), the treesitter-block counterpart to `ii`'s indent block.

Only hlchunk's `chunk` module is enabled — its `indent`/`line_num`/`blank`
modules would duplicate indent-blankline. Two things about it are load-bearing
for this repo: it finds the chunk via **treesitter** (its non-treesitter
fallback is `searchpair("{", "", "}")`, which cannot see `begin`/`end` or
`module`/`endmodule`, so on a host where parsers can't be built it silently
draws nothing and `notify = false` keeps that quiet — the degradation), and its
node-type table had to be **taught SystemVerilog**. hlchunk's built-in
fallback patterns (`^func`, `^if`, `class`, …) are written for brace languages
and miss `module_declaration`, `seq_block`, `always_construct`,
`conditional_statement` and `case_statement` outright. `hlchunk.lua` registers
a real node table (names taken from the pinned gmlarumbe grammar's
`src/node-types.json`) under **both** the `systemverilog` and `verilog`
filetypes, since one grammar serves both. Note the semantics flip once a
filetype has a table: matching becomes **exact, with no regex fallback**, so a
construct left out of the list simply gets no bracket. Adding a language is the
same move. `error_sign` is deliberately off — a tier-2 grammar's parse errors
(UVM macro soup parses badly and is legal) are not authoritative when
slang/verible already report real syntax errors as diagnostics.

**Motions** (`nvim/lua/somya/plugins/sneak.lua`): vim-sneak. `f/F/t/T` are
remapped to `<Plug>Sneak_f`/… (n/x/o) so they — and `;`/`,` repeats — work
across lines instead of stopping at the current one. The 2-char `s{ab}`/`S{ab}`
sneak comes along, with mode-specific keys matching sneak's defaults to dodge
nvim-surround: visual backward is `Z` (visual `S` stays surround), operator-
pending is `z`/`Z` (`ds`/`cs`/`ys` untouched). Native `s` ≡ `cl`. All maps are
lazy.nvim `keys` triggers, so behavior is identical before/after plugin load.
The highlight groups live in `core/theme.lua`'s `M.overrides_common` (sneak's
own colors are `highlight default`, so ours always win): Sneak/SneakCurrent
reuse the Search/CurSearch catppuccin family (muted yellow / peach), and
SneakLabel (+LabelMask) is catppuccin mauve `#cba6f7` — the repo accent —
applied to every scheme + styler namespace like the search overrides.

**Yank history** (`nvim/lua/somya/plugins/yanky.lua`): yanky.nvim — a
persistent kill-ring so an overwritten unnamed register is never lost (chosen
over yankbank-nvim for ring-cycling + the Telescope picker). `y` routes through
`<Plug>(YankyYank)` (also keeps the cursor in place), `p/P/gp/gP` become
ring-aware puts, and **immediately after a put** `[y`/`]y` swap the pasted text
for the previous/next ring entry in place (yanky's default `<c-p>/<c-n>` cycle
keys are avoided — `<C-n>` belongs to vim-visual-multi). `<leader>y` opens the
ring in Telescope (`<CR>` put, `<c-x>` delete entry; custom mappings, since the
extension's defaults bind `<c-k>` and would clobber this config's `<C-j>/<C-k>`
menu nav). Ring persists via shada; system-clipboard copies sync into it.
Yanky's `on_yank` flash is off (the `TextYankPost` autocmd in `core/autocmds.lua`
already flashes) — only its `on_put` flash is kept. All maps are lazy `keys`
triggers.

**SystemVerilog LSP**: two servers are configured — `verible` (Mason-installed) and
`slang-server` (`~/.local/bin/slang-server`). Only one should be active at a time;
switch with `:UseVerible` / `:UseSlang`.

**LSP keymaps** (set on `LspAttach` in `lsp/lspconfig.lua`): generic actions — usable
with any server — live under the `<leader>v` ("LSP / Code") group: `va` code action,
`vr` smart rename, `vi` active-client info, `vR` restart. Navigation stays on `g*`
— but **only `gd` (definitions) and `gR` (references)**, the two methods both SV
servers actually implement. `gD`/`gi`/`gt` are deliberately NOT mapped: neither
slang-server nor verible advertises declaration/implementation/typeDefinition, so
mapping them would shadow the native `gD` (global-declaration search), `gi`
(insert at last insert) and `gt` (next tab) motions just to raise "no client
supports". Neovim 0.11+ already ships `gri`/`grt`/`grn`/`gra`/`grr`/`gO` as
built-in LSP defaults for servers that do support them (lua_ls), and glance's
`gli`/`glt` peek the same things. Plus `K` hover, `<leader>d`/`D` and `[d`/`]d`
diagnostics. Server-specific
maps are guarded by client name: the slang-only maps attach only when `slang-server`
is the client, so they appear/disappear as you `:UseSlang` / `:UseVerible` (which
re-attach the buffer). Those are the cone traces (`<leader>vd` drivers / `vl` loads,
via LSP call-hierarchy) plus four **design queries** built on slang's
`workspace/executeCommand` entry points: `vm` instances of the module under the
cursor (hier paths → Trouble), `vp` yank the hierarchical path of the instance under
the cursor (for waveform search / config_db / plusargs), `vs` browse an elaborated
scope (ports/params/nets with types and **resolved** param values), `vx` expand this
file's macros into a side-by-side scratch buffer. All five render through one
`qf_open` helper (setqflist → `Trouble qflist open`). **slang's command argument
shapes are undocumented and inconsistent** — `getInstancesOfModule`/`getScope` take a
bare string, `getInstances` takes TextDocumentPosition params, and `expandMacros`
takes plain filesystem paths (a `file://` URI fails); the shapes were verified by
probing the server over stdio and are recorded in a comment above `slang_cmd`.

**Surface identities** (chrome groups in `theme.lua`'s `overrides_common`, so
they hold on every scheme + styler namespace): generic floats/panels =
**mint/teal** (NormalFloat, matching the terminal); `K` hover = **"ember"**
dark coffee bg, warm ivory text, glowing gold border + solid gold
" 󰋗 hover " title pill (`SdHover*` groups, stamped
onto hover floats by a one-time `vim.lsp.util.open_floating_preview` wrapper
in `lspconfig.lua` keyed on hover `focus_id`s — stock K and the slang macro K
both pass through it; signature/which-key floats keep teal); diagnostic floats
(`<leader>d`, the auto-float after `]d`/`[d`) = **"alert"** — near-black plum
bg + rounded border and solid title pill tinted by the float's worst severity
(`SdDiag*`, same wrapper, keyed on the scope `focus_id`s vim.diagnostic uses);
glance peek = **"dune"** amber (see Peek below); gitsigns popups (`preview_hunk`,
`blame_line`) = **"neon"** noice.nvim-inspired electric-cyan rounded border +
solid neon title pill (`SdGitPopup*`, applied by a `gitsigns.popup.create`
wrap in `gitsigns.lua`) with neon green/red diff rows. Surfaces also restyle
their **content**, not just the frame: `theme.pin_surface(win, surface)` loads
a real non-pastel colorscheme (`M.surface_schemes`: glance →
`monokai-pro-ristretto`, hover → `kanagawa-dragon` as a no-teal/no-pastel
base, re-accented VIVID WARM — red/orange/gold/green syntax — by
`M.surface_overrides.hover`; a `capture_backfill` step copies concrete attrs
into the ns for common `@`-captures the scheme leaves to nvim's global default
links, which would otherwise leak the pastel editor colors)
into a cached window-local namespace via styler's loader and marks the window
`w.sd_surface`
— styler's `set_theme`/`clear` are guarded (in `enable_styler`) to skip such
windows, since its per-filetype repinning would otherwise snap the peek/hover
back to the pastel schemes. Degrades gracefully without styler (chrome-only).
Diagnostic colors (base/sign/floating/virtual-text/undercurl) and gitsigns
hunk colors are likewise forced to one saturated Monokai accent set — red
`#ff6188` / amber `#ffd866` / cyan `#78dce8` / green `#a9dc76` — on every
scheme, replacing the washed-out per-scheme pastels.

**Peek** (`nvim/lua/somya/plugins/glance.lua`): glance.nvim — VSCode-style
embedded preview under the `gl` prefix ("gl-ance"; `gld`/`glr`/`gli`/`glt` =
peek definitions/references/implementations/type-defs; in the peek: `<Tab>` next
location, `<CR>` jump, `<C-g>` hop between list and preview text (the editable
real buffer; glance's `<leader>l` default is removed — it shadowed the
Lint/LazyGit prefix), `q` close). `gp`/`gP` were deliberately avoided — yanky
owns both as ring-aware puts. Division of labor: `K` hover = info ABOUT a
symbol, Telescope `gd/gR/...` = fuzzy-pick then jump away, Trouble `<leader>xr`
= persistent sidebar, glance = look at the source in place without leaving the
buffer. Fully lazy (cmd/keys). Glance's auto theme is OFF: the peek wears its
own warm **"dune"** identity — dark sand-brown panel bgs + saturated Monokai
amber (`#ffd866`) border rules + a solid-amber winbar pill — via the `Glance*`
groups in `theme.lua`'s `overrides_common`. That's a third hue family,
deliberately apart from the editor's pastels and the mint/teal panel/terminal
family, so peek boundaries are unmistakable. List-row matches are amber-bold
text (`GlanceListMatch`; glance's default links to Search, whose sand-block
override painted every reference row garishly); preview matches keep a
contained warm band. The preview winbar shows the filename only (glance
hardcodes an absolute path; its `Winbar.render` is wrapped to drop it).

**Per-project LSP setup** — two bootstrap scripts in `nvim/scripts/` (aliased in
`.bash_aliases`), run once at a project root:
- `slang-init` — creates `.slang/server.json` + a `.f` filelist (indexing →
  def/refs/diagnostics). `-t TOP` bakes `--top` into the filelist and adds a
  `build` entry so driver/load cone tracing (`<leader>vd`/`vl`) works;
  `--regen-only` refreshes just the filelist. `.svh` headers are pulled in via
  `-I`, not listed as sources.
- `verible-init` — creates `verible.filelist` at the repo root (lists `.sv`/
  `.svh`/`.v` — verible has no `+incdir+`, so headers ARE listed) and a
  `.verible_format` formatter `--flagfile` (auto-detected by conform's verible
  formatter, walking up from the file; falls back to baked-in defaults if absent).
  `--rules` also scaffolds `.rules.verible_lint`. No build/elaboration needed.

**Clipboard fallback** (`nvim/scripts/nvim-clip`): a Python 3.6 tkinter daemon that owns the
X CLIPBOARD selection, used on ETX/SLES environments without xclip/xsel/wl-copy. It is
auto-detected and only activated when those native tools — and macOS's pbcopy — are absent.

## Vim (`vim/.vimrc`)

The companion to the nvim config, **not a copy of it**: nvim is the editor,
plain vim is what you reach for to open a multi-GB simulation log on a machine
you don't control. Deliberately **zero plugins, one self-contained file** —
nothing to install, nothing to update, nothing to break on a locked-down box.
Floor is vim 8.0 (guarded), and it `finish`es immediately without `+eval` so
vim-tiny still starts. Machine-specific settings go in `~/.vimrc.local`, which
the vimrc sources and this repo never contains (same per-machine philosophy as
the telekasten vault and the bookmarks DB).

Shared muscle memory with nvim where it's free: `<Space>` leader, `jk` to
escape, `<leader>s*` splits, `<leader>T*` tabs, `]q`/`[q` quickfix,
`<C-hjkl>` window moves, `<leader>u*` UI toggles.

**Big-file mode** — a `BufReadPre` size check (`g:sd_bigfile_mb`, default 10)
strips everything that is O(file size) before the read: syntax, undo/swap,
relativenumber, cursorline, folding. `BufRead` and `BufReadPost` are the SAME
event, so the log-filetype autocmd would otherwise fire `FileType` *after*
big-file mode and let vim's own `syntaxset` group turn syntax back on — the
`SdBigFileSyntax` augroup is defined last precisely to have the final word.

**Log highlighting** uses `matchadd()`, not a syntax file: it survives
big-file mode's `syntax=off` and only costs anything for lines on screen.
Priorities are negative so `hlsearch` still paints over it — searching is the
point of opening the log. Colours are the repo's Monokai accents (amber
`#ffd866` / cyan `#78dce8` / green `#a9dc76`), except **error**, which is a
deeper crimson `#d20f39` (catppuccin Latte red) rather than nvim's pinkish
`#ff6188` — on a wall of log text the pink reads as decoration, the crimson
reads as a stop sign.

The **file-path** pattern has three constraints that are easy to get wrong and
were each hit in practice. Alternatives must be **longest-first**, because
vim's alternation is leftmost-first rather than longest-match — listing `c`
before `cpp` rendered every real `x.cpp` as `x.c`. The extension needs a `>`
word-end anchor, or an elaborated instance path like `model.lru.common.cell`
matches its own middle as `model.lru.c`. And a `(\.\w)@!` guard is needed on
top of that, so a hierarchy component that happens to *be* an extension
(`model.lru.v.cell`) isn't treated as a file either. Net effect: real files
highlight, hierarchy paths stay plain.

**Patterns are stored twice, on purpose.** The combined `\v`-alternation
regexes are for `matchadd()` only (screen-local, so precision is free). Search
and counting use *lists of alternation-free patterns* instead, because vim can
only take its fast literal-search path when a pattern has no top-level
alternation: measured on a 400k-line, 34 MB log, one combined alternation costs
**~74 µs/line vs ~1.7 µs/line** for the same set split up — 3.7 s vs 0.05 s for
a single `]e`. `s:ScanPats` bounds each successive search by the best hit so
far, tries the pattern that won last time in this buffer first (one log's
markers are overwhelmingly all of one kind), and `s:NearestMatch` checks a
nearby window (`g:sd_log_window`, 5000 lines) before falling back to the whole
buffer — a pattern that matches *nowhere* has to reach EOF before it can say so.

**`]e`/`[e`, `]w`/`[w`** echo a navmsg-style counter (`Error 3 of 12`), and
follow the same rule as the nvim side: counting is O(lines), so above
`g:sd_log_count_max` (20000) the label prints **without** an index rather than
a guessed one. The jump moves to the far edge of the current line first, so a
marker sitting right of the cursor can't make the next `]e` re-find the same
line. `<leader>le` builds a quickfix list from the *same* pattern lists, so it
can never disagree with the jumps.

**Fuzzy finding** (`<leader>ff` files, `fb` lines in this buffer, `fB` buffers,
`fg` live ripgrep) drives the **fzf binary** the installers already ship — and
deliberately **not** fzf's vim plugin. fzf is the fastest option precisely
because the matching runs in an external Go process, which also means a
terminal plus a temp file is the entire interface: `s:FzfRun` pipes a source
into `fzf` under `term_start()`, and `exit_cb` reads the pick back. So the file
stays zero-plugin (nothing sourced, nothing on the runtimepath) and startup
cost stays at ~0.5 ms for the whole section. `--height=100%` is passed **last**
so it overrides the `--height` in the shell's `FZF_DEFAULT_OPTS`, which vim
inherits — that inheritance is what makes these pickers match the catppuccin
theming in `fzf/fzf.bash`, and `$FZF_DEFAULT_COMMAND` is reused for the file
list so it agrees with bash's `Ctrl+T`. `fg` is a **live** picker (`--disabled`
+ `change:reload:rg {q}`: rg searches, fzf only draws) seeded from an empty
list rather than fzf's `start:` binding, which older fzf lacks; `<C-q>` there
sends the whole result set to quickfix, which is the persistent list a live
picker otherwise costs you. `<leader>fw` stays non-interactive (word under
cursor → quickfix) on purpose. Every picker degrades to the stock command it
replaced (`:find`, `/`, `:ls`+`:buffer`, `:grep`) when fzf or `+terminal` is
missing.

Also: `<leader>lf` follow/tail (timer + `checktime`, per-buffer), `<leader>lt`
timestamp deltas, `<leader>gf` smart open of `file:12` / `file(12)` /
`"file", line 12` refs, rg-backed `:grep`, and `<leader>y` OSC-52 yank (the vim
answer to nvim-clip: hands the text to the terminal emulator, the only
clipboard a `-clipboard` vim over ssh can reach).

**Vimscript trap to remember:** `:execute` treats a following `|` as part of
its expression, so `if x | execute x | normal! zz | endif` silently does the
wrong thing (it cost a real bug here — the cursor jump and a following `echohl`
both got swallowed). `:echo` does *not* have this problem. Split any line with
`execute` onto its own statement.

`:VimCS` renders the cheatsheet block in a scratch split (30 lines of `:echo`
runs straight into the more-prompt); `vim-cs` prints the same block in the
shell.

## AI coding skills

`ai/skills/` holds portable skills shared with AI coding agents (Claude Code,
Codex, Gemini, …):
- `sd-code-review` — apply review comments from `.code-review.md` (consumer
  side of the `code-review.nvim` plugin). Language-agnostic.
- `sd-rtl-coding` — synthesizable SV **coding** contract (allowed/banned
  constructs, reset/clock discipline, FSM/latch rules). Project-agnostic.
- `sd-rtl-style` — **naming/style** conventions. A template each project
  customizes (snake_case vs camelCase, suffixes, prefixes).

**Per-project install** — `nvim/scripts/init-ai` (aliased `init-ai`), run once at
a project root. Copies the skills into `<project>/.claude/skills/` (Claude Code
auto-discovers them). For other tools it creates `AGENTS.md` pointing at the
skills **only if one doesn't already exist** — it never edits an existing
`AGENTS.md`/`CLAUDE.md`, printing a paste-ready reference instead. `--force`
overwrites; `--regen-only` refreshes the project-agnostic skills, preserving the
customized `sd-rtl-style` template. Nothing is installed globally — per-project only.

**Herdr skills, global** (`claude/herdr-skills`, POSIX sh) — the exception,
because they describe programs on the machine rather than a project. herdr,
the Herdr app and herdr-core each print their own agent skill, matched to
their version: `herdr --skill` (a complete SKILL.md, bundled in the binary;
it acts only where `HERDR_ENV=1`, i.e. in TUI panes), `herdr-app --skill`
(the app's manual for driving its window; in 0.1.21 plain markdown with no
skill header) and `hc --skill` (herdr-core's: start, read, message and wait
on terminals and agents — not seen here, as the container has no hc). The
script writes each installed one to
`${CLAUDE_CONFIG_DIR:-~/.claude}/skills/{herdr,herdr-app,herdr-core}/SKILL.md`,
adds a header (name + a "use only when the user mentions Herdr" description,
after herdr's own) where the program prints none, and a comment line saying
it was written here. Nothing is copied into the repo. Rules:

- A program counts only when `--version` names it (`herdr `, `herdr-app `,
  `hc `): herbstluftwm ships an unrelated `hc`. It looks where the app
  itself looks for herdr-core (`src/core_bin.rs`: PATH, `~/.local/bin`,
  Homebrew, mise, Nix, cargo, the macOS bundle, under the name `hc` or
  `herdr-core`), and for the app also in `/Applications/Herdr.app`, whose
  binary is `Herdr` (it links `~/.local/bin/herdr-app` itself).
  `--version` and `--skill` both answer before the app opens a window.
- A SKILL.md without that comment line (`npx skills add herdrdev/herdr`,
  or a person) and a linked skill directory are **left alone**. A skill
  written here whose program is gone is removed. A file is rewritten only
  when its text changed (the version is in the comment line, so an update
  rewrites it), so a second run changes nothing.
- `install.sh` runs it (`--no-herdr-skills` opts out); `getdotfiles` runs it
  again with `-q` (only what changed) after every pull where
  `~/.claude/statusline.sh` links into the checkout, which is what follows a
  Herdr update. It never fails either of them.

## The change tour in Neovim (`ai/nvim-mcp/`)

An agent that has just changed files can lay them out in the person's open
nvim **in the order to read them, each with a one-line note**: the quickfix
list `Agent: <title>`, the jumplist and a numbered sign plus the note at
the end of each line. The tour was asked for alone, and the other things
an nvim MCP could do (LSP, buffers, exec) were left out on purpose; the
person later asked for an outline and tree-sitter queries too (see **Code
structure** below). It set marks too (`A`, `B`, … lent and put back on clear)
until the person found the jumplist enough and asked for them gone. Two halves:

- **`ai/nvim-mcp/sd-nvim-mcp`** — an MCP server (stdio, python3 3.6+,
  standard library only: newline-delimited JSON-RPC, protocolVersion echoed
  when known) with two tour tools, `nvim_tour` (`changes[{file, text, line,
  note}]`, `title`, `open`) and
  `nvim_tour_clear` (and the three of **Code structure** below), and
  `instructions` telling the model when to use them
  (when the person asks to be shown the changes in nvim). It reaches nvim
  with `nvim --server SOCK --remote-expr "luaeval(…)"`, so there is no
  pynvim; JSON goes in as `_A`, single quotes doubled. Our own and not one
  of the existing servers (linw1995/nvim-mcp, bigcodegen/mcp-neovim-server,
  murphysean/agent-nvim): none sets quickfix and jumplist together with
  notes in order, and the socket-based ones need one fixed
  `NVIM_SOCKET_PATH` per machine.
- **`nvim/lua/somya/core/tour.lua`** — the nvim half (`setup()` from
  `core/init.lua`): `]a` / `[a` (a count works; the echo is navmsg's `Step 3
  of 9  <note>`), `<leader>il` the list in Trouble (else `copen`),
  through the `agent_tour` mode in `plugins/trouble.lua`: the qflist
  source as one flat list sorted by the `N/M` the rows start with, the
  step in `SdTourSign` and the file on the row, since Trouble's own qflist
  mode groups by file and sorts by position (`groups = false`, as an
  empty `{}` may merge into the inherited list instead of replacing it);
  it first closes any open `qflist` / `quickfix` view (`<leader>xq`),
  which shows the current quickfix list, i.e. this tour grouped by file,
  `<leader>in` the note in a float, `<leader>ic` / `:AgentTourClear` clear,
  `:AgentTour` restart; which-key group `<leader>i`, cheatsheet AGENT TOUR.
  `]a` / `[a` take nvim 0.11's own (the argument list), as `]t` / `[t` took
  the tag ones; with no tour and more than one argument they are still
  `:next` / `:previous`.

Facts it rests on:

- **Which nvim.** Each nvim with a UI writes
  `${XDG_CACHE_HOME:-~/.cache}/sd-nvim/<pid>.json` (`v:servername`, its
  global cwd, last use) on `UIEnter`, again on FocusGained / DirChanged /
  BufEnter (2 s throttle) and removes it on VimLeavePre; a headless nvim has
  no `UIEnter`, so it never registers (the tests force it). The server drops
  entries whose pid is dead or socket gone, and scores the rest: 2 per
  changed file under the nvim's cwd, 1 when the cwd is inside a changed
  file's git root; ties go to the most recently used. No nvim on the
  project is an error naming the ones open. `SD_NVIM_SOCKET` forces one.
- **Positions survive edits**: each change is an extmark (sign
  `SdTourSign` peach, eol note `SdTourNote`), so later edits move it; every
  jump and the list read the extmark's row. A change is found by
  `text` (a plain find; the hit nearest the `line` hint, else the first
  after the previous change in that file), else by `line`, clamped — so the
  model is told to send a line of the new text, since its line numbers go
  stale as it edits.
- **No marks.** A tour that set them left the person's own `A`, `B`, …
  in `stdpath("state")/sd-tour.json` until cleared, so `restore_old_marks`
  puts back what such a file holds once, on `VimEnter` (after shada, where
  global marks live), in the first nvim to start, and deletes it. Each
  mark returns only where the tour's is still in the tour's file or gone.
  A file not open is loaded with `noautocmd` and unloaded again (no
  filetype, LSP or plugins): a mark past line 1 cannot be set in an
  unloaded buffer, which has no lines, while one set and then unloaded
  stays and reaches shada. Remove that once no machine can still have
  the file.
- **The jumplist**: `m'` where the person is, then `m'` at each change in
  order, then `<C-o>` back to the first (`normal! {N-1}\15`), so `<C-i>`
  walks the tour forward and `<C-o>` from the first returns to where they
  were. It jumps only in normal mode with a window holding a file (not a
  float or the tree); otherwise it notifies "Agent tour ready" and `]a`
  starts it. Each tour is a new quickfix list (`" "`), so the person's own
  stays one `:colder` away; `<leader>il` refreshes the same tour's list in
  place (`"r"`, matched by `context.sd_tour`).
- nvim 0.9 is the floor (`vim.uv or vim.loop`); the container's 0.9.5 runs
  the tests. An nvim whose config predates the tour gets "pull the dotfiles
  and restart nvim" from the server, not a Lua error. An nvim started
  before a pull keeps running the tour code it loaded, so `tour.lua` sends
  its `M.version` and the server, from the pulled checkout, adds "tell the
  user to restart nvim" when that is below its `TOUR_VERSION`: **bump
  both together** when a change to tour.lua should be seen.

**Code structure** (`nvim_outline`, `nvim_ts_query`, `nvim_ts_tree`): the
same server reads code with tree-sitter for the agent. `nvim_outline` lists
items (kind, name, line range, the source line it starts on, nested by byte
range) so an agent reads a big file's outline and then only the lines it
needs; `nvim_ts_query` runs a query over files or folders; `nvim_ts_tree`
prints the named nodes, fields and keyword tokens of a few lines, which is
what the agent reads to write a query. Facts:

- **An nvim of their own**, not the person's: each call is `nvim --clean -l
  ai/nvim-mcp/sd-nvim-ts.lua`, JSON on stdin and stdout, reading the files
  from disk. So no nvim needs to be open, nothing in the person's buffers
  is touched, and a pull takes effect at once (no restart, unlike the
  tour). About 0.2 s a file, 1 s for a 46-file RTL tree.
- **What is on its runtimepath**: `stdpath("data")/site` (the install_dir
  `plugins/treesitter.lua` gives nvim-treesitter's main branch),
  `lazy/nvim-treesitter` (the master branch's parser dir), `lazy/aerial.nvim`
  (its `queries/<lang>/aerial.scm`, 60+ languages) and `ai/nvim-mcp`. The
  filetype map is nvim-treesitter's `plugin/filetypes.lua` (verilog and sh
  have no parser of their own) plus `core/filetypes.lua`, and `.v` is
  Verilog (nvim weighs it against V and Coq). A `.txt` is not source.
- **SystemVerilog has its own outline query**,
  `ai/nvim-mcp/queries/systemverilog/sd_outline.scm`: aerial's has no ports
  or parameters, which are most of what an agent needs to know about a
  module. Node names are the pinned grammar's (gmlarumbe b9b112a, as for
  hlchunk). An invalid node type fails a whole query, so when the file does
  not compile, each blank-line-separated block is compiled alone and the
  rest still outline ("1 outline pattern invalid for this grammar").
  always / initial / final are named by keyword and `begin : label`; one
  declaration with two names (`output logic full, empty`) is two siblings.
  Other languages take aerial's query as it is (its markdown headings,
  kind Interface, are shown as headings).
- **Folders** are what `git ls-files --cached --others --exclude-standard`
  lists there, else every file outside hidden folders; 5000 files at most.
  For a folder, files with nothing to outline and those with no parser or
  query are counted on one line, not listed.
- **Query errors an agent can act on**: an invalid node type is answered
  with the grammar's node types of similar names, an invalid field with its
  fields (`vim.treesitter.language.inspect`, a list of `{name, named}` on
  0.9 and a name → named map from 0.10). Where the error is: 0.10+ says
  `at ROW:COL` (1-based), 0.9 `at position N` (0-based), the same character.
  Without `lang`, a query is run on every language it compiles for, and the
  others' errors are shown only when nothing matched.
- **nvim 0.9 is the floor** (`-l`). 0.10 returns one node per capture unless
  `iter_matches` is given `all = true`; 0.9 and 0.11+ take no such option.
  `language.add` raises on 0.9 for a missing parser and returns nil, message
  from 0.10. The SystemVerilog grammar is ABI 15, which only nvim 0.11+
  loads: on an older one the tools say the installed parser does not load,
  and why.
- The smoke test drives all three through a stand-in aerial query for Lua
  (whose parser nvim ships, `/usr/lib/nvim/parser` on Ubuntu) and checks
  the SystemVerilog outline where `SD_TEST_SV_PARSER` names a parser that
  nvim loads.

**Registration** (`ai/nvim-mcp/install`, POSIX sh + python3 for JSON; run
by `install.sh` under "Coding agents", `--no-mcp` skips it; `--remove`
takes it out). It registers the server at its place in the checkout, so a
pull updates it, and is checked against the real CLIs in temp homes
(Claude Code 2.1.358, Codex 0.180.0, OpenCode 1.19.6):

- **Claude Code**: `claude mcp add -s user sd-nvim -- PATH` (into
  `${CLAUDE_CONFIG_DIR:-~}/.claude.json`'s `mcpServers`). Adding a name
  that exists **changes nothing** ("already exists"), so a moved checkout
  is `remove` then `add`; what is registered now is read from that file,
  since `claude mcp get` starts the server to report on it.
- **Codex**: `codex mcp add` replaces an entry of the same name
  (`[mcp_servers.sd-nvim]` in `${CODEX_HOME:-~/.codex}/config.toml`);
  `codex mcp get NAME --json` reads it (exit 1 when absent).
- **OpenCode**: `opencode mcp add` is interactive and there is no remove,
  so the script edits the `mcp` block of
  `${XDG_CONFIG_HOME:-~/.config}/opencode/opencode.json` (`{"type":
  "local", "command": [PATH], "enabled": true}`; other keys kept, written in
  place so a linked file stays a link). An `opencode.jsonc`, or a file that
  is not plain JSON, is left alone with the line to add printed.
- A CLI that is not installed is skipped, and the script never fails
  install.sh. The smoke test drives it against stand-in CLIs.

## tmux architecture

Config: `tmux/.tmux.conf`. **Two prefixes, both real**: `Ctrl+Space`
(`prefix`) and `Ctrl+b` (`prefix2`). `Ctrl+Space` is primary because it is the
one the Sofle can produce as a gesture — both Space thumbs together — while
`Ctrl+b` needs a bottom-row corner Ctrl there (`b` is a left-half key, so the
home-row Ctrl's cross-hand guard refuses the hold and types `db`); `Ctrl+b`
stays because it is what the cheatsheet, herdr and the muscle memory are
written in. tmux swallows **both**, so both `send-prefix` forms are bound
explicitly: `prefix Ctrl+b` sends a literal `Ctrl+b` (`send-prefix -2`) — that
is how you reach a herdr nested in a tmux pane, herdr using `Ctrl+b` as its
own prefix — and `prefix Ctrl+Space` sends a literal `Ctrl+Space`
(`send-prefix`), which is the price of the second prefix: nvim-cmp binds
`<C-Space>` for manual completion, and this is how it still gets its key.

**Seamless pane/split navigation**: `Alt+hjkl` is the one navigator — it moves
between tmux panes, except when the focused pane runs nvim, where tmux's
`is_vim` check forwards the key into nvim instead and nvim hands control back
at the edge split. The nvim keys call `core/navigate.lua`, which picks the
multiplexer by `$TMUX`, then `$HERDR_PANE_ID`, then the Herdr app
(`$HC_TERMINAL_ID` with `TERM_PROGRAM=herdr`), then `$REX_BLOCK`: in tmux the
edge is vim-tmux-navigator's `tmux select-pane`, in herdr it is
`herdr pane focus`, in the Herdr app `herdr-app do pane.go`, in Rex
`rex focus` (their halves are in `## herdr`, `## Herdr app` and `## Rex`). Three things about it are decided and should not be re-litigated:

- **Alt, not Ctrl.** `<C-j>`/`<C-k>` are neoscroll's half-page scroll and stay
  that way. `Ctrl+Shift+hjkl` was considered and rejected: it is **not
  representable in legacy terminal encoding** — `Ctrl+h` is the byte `0x08` and
  the shifted form has no distinct byte, so telling them apart needs the kitty
  protocol / CSI-u (xterm's `modifyOtherKeys=2`) forwarded by *every* hop of
  Windows → ETX → xterm → tmux → nvim. An ETX xterm has it off by default, so
  the chord would silently arrive as `Ctrl+j` and scroll. Alt is an ESC prefix
  and survives every hop. Alt was also completely unused in the nvim config.
- **The check is nvim-only**, unlike upstream's regex which also matches plain
  vim. `vim/.vimrc` is deliberately zero-plugin, so a forwarded `Alt+h` there
  would be swallowed with nothing to handle it and you could not leave the
  pane. Plain vim keeps its own `<C-hjkl>` window moves and `Alt` always means
  "change tmux pane" in it.
- **`g:tmux_navigator_no_mappings = 1` is load-bearing.** Without it the plugin
  claims `<C-hjkl>` at startup and neoscroll (lazy on `WinScrolled`) takes
  `<C-j>`/`<C-k>` back on the first scroll — the same key navigated early in a
  session and scrolled later. The winner is now declared in the spec instead of
  decided by load order.

toggleterm's terminal-mode maps carry `<A-hjkl>` too (through the same
`navigate.go`), so Alt isn't dead inside a terminal buffer; copy mode gets the plain (unconditional) bindings, since a
pane in copy mode is tmux's scrollback rather than nvim's.

**`is_vim` runs only when it must.** It is a `sh` + `ps` + `grep` (20–50 ms
a press on macOS, felt on every move between nvim splits), so each Alt+hjkl
first asks tmux's own `#{pane_current_command}` — the program in front, no
process run: `nvim` / `nvimdiff` gets the key, a shell (`bash zsh sh dash
ksh csh tcsh fish`) moves the pane, and only anything else (git or Claude
Code running nvim as the editor, sudo, lazygit) runs `is_vim`, which finds
an nvim anywhere on the tty. The one case that decides differently: a shell
**script** running nvim without `exec` reads as a shell, so Alt+hjkl moves
the tmux pane there, as Rex and the Herdr app (which look only at the front
program) do. The bindings nest `{ }` blocks and `#{m/r:}`, both tmux 3.0;
the plain `if-shell "$is_vim"` binds stay above them as what an older tmux
keeps. Checked by counting `is_vim` runs through an attached client: none
for a shell or nvim pane, one for a `git` one.

**Status bar**:
- Primary (always on): session name left, Bangalore time + weather right
- Secondary (toggle `prefix+S`): CPU load, RAM, disk, SJC time + weather —
  rendered as `status-format[1]`

**Custom status scripts** in `tmux/scripts/`:
| Script              | What it does                                          |
|---------------------|-------------------------------------------------------|
| `tmux-cpu`          | 1-min load average from `/proc/loadavg` (macOS: `sysctl vm.loadavg`) |
| `tmux-ram`          | used/total RAM from `free -h` (macOS: `vm_stat` + `hw.memsize`, same `3.3Gi/7.0Gi` format) |
| `tmux-disk`         | disk usage of `/` (macOS: `/System/Volumes/Data`, the volume your files are on) |
| `tmux-weather city` | wttr.in weather, 30-min cache in `~/.cache/tmux/` (`.v2` files). Fetches plain `condition\|temp\|wind` and renders with nf-md weather glyphs — wttr's emoji format misaligns in tmux. Unparseable cache prints as-is |
| `tmux-tz-time tz`   | current time in given timezone                        |
| `tmux-open-file`    | open file under cursor in nvim (bound to `prefix+gf`) |
| `tmux-pane-pid tty` | PID of the FOREGROUND process on a pane's tty (the running program, e.g. nvim — not `pane_pid`, the root shell). Used by `pane-border-format` to show `1/2 nvim 87629`. Prints ` <pid>`, or nothing on error so the pill degrades to the command name |
| `tmux-paste`        | paste tmux buffer without trailing newline            |
| `tmux-getdotfiles`  | pull latest dotfiles in a popup (runs `bin/getdotfiles`; waits for Enter when it reports a problem) |
| `tmux-watch`        | watch window for the command running in / last fired from the current pane (`prefix+W`; shell: `watchlast`, `watchthis CMD`): htop scoped to the job's process tree + `ps -f --forest` (watchtty format) + a vitals pane that announces when the job exits. Targets the pane tty's foreground process, falling back to the newest non-shell child of the pane's shell (prompt helpers are skipped), `-g` for newest user process machine-wide |
| `tmux-pad`          | toggle a blank left margin in the current window (`prefix+P`) so the shell isn't glued to the far-left edge of a wide monitor. tmux has no margin setting, so it splits off a narrow empty pane on the left tagged with a pane-local `@sd_pad_pane`; that tag is what keeps it out of the status-bar pane counter, blanks its `pane-border-format`, and drives an `after-select-pane` hook that bounces focus back out. Per-window, and `on` refuses when the window is already split. Width from `@sd_pad_width` (default `15%`) or an arg (`tmux-pad on 30`); percentages are resolved to columns in-script so it works on tmux without `-l N%` |
| `tmux-sysmon`       | lightweight system-health window (`prefix+M`; shell: `watchsys`), no htop: two panes refreshed via `watch -d` so per-refresh changes are highlighted (falls back to a clear+sleep loop where `watch` is missing). Top: top-10 CPU / RAM consumers (`ps`). Bottom: plain-English vitals — CPU queue vs cores, RAM used/still-free, swap spill, `/proc/pressure` PSI stall %, disk space + iowait, frozen D-state programs. The machine-scoped sibling of `tmux-watch`; re-invoking replaces the window |

**Plugins**: catppuccin/tmux (theme), JosephLai241/tmux-line-numbers
(vim-style relative line numbers in a narrow left pane during copy mode —
mauve current line; needs tmux 3.2+), sainnhe/tmux-fzf, tmux-plugins/tmux-yank,
tmux-plugins/tmux-resurrect + tmux-continuum (session save/restore),
tmux-plugins/tpm.

## herdr (`herdr/`)

[herdr](https://github.com/herdrdev/herdr) is a second multiplexer, kept for one
job tmux doesn't do: it knows what a coding agent in a pane is *doing*. It
detects Claude Code / Codex / Copilot / Devin / … by process name and output
pattern and shows each pane's state — **blocked / working / done / idle** — in a
sidebar, so a pane waiting on you is visible without cycling through windows.
Panes survive detach on their own (no resurrect/continuum equivalent needed).

**It coexists with tmux, it does not replace it.** tmux stays the general
multiplexer and keeps everything herdr has no concept of: `synchronize-panes`,
`tmux-pad`, `tmux-watch`, `tmux-sysmon`, the paste-buffer pickers, and the
`g` / `g d` key tables (herdr has **no multi-key tables** at all). herdr is what
you launch to run agents in. herdr's prefix is `Ctrl+b`, which is also one of
tmux's two (see `## tmux architecture`), so `Ctrl+b Ctrl+b` — or
`Ctrl+Space Ctrl+b`, tmux's other prefix then the `send-prefix -2` binding —
drives a herdr nested inside a tmux pane.

**Config** is `herdr/config.toml`, symlinked **file-level** to
`~/.config/herdr/config.toml` — not the whole dir, because herdr keeps installed
plugin checkouts, per-plugin config and runtime state under
`~/.config/herdr/plugins/`. Same reasoning as `lazygit/config.yml`. herdr does
edit the file itself for a few settings (theme, sound, toasts, onboarding), but
its writes are **textual key upserts** (`src/config/write.rs`), not a serde
re-serialize, so the cheatsheet comment block at the top survives them;
`onboarding = false` is pre-set so a fresh machine produces no diff at all.
`herdr config check` validates the file — it reports both unknown action names
(`unknown config key keys.X; ignoring key`) and unparseable combos
(`invalid keybinding: … disabling binding`), so it is the fast check after any
edit, and `prefix+?` in a running herdr is the authority on what is bound.

**Keybindings mirror tmux.** herdr merges `[keys]` over its own defaults, so the
file lists only the divergences. The load-bearing ones: tmux binds `j`/`k` to
next/previous window, and adding those to `next_tab`/`previous_tab` is what
frees `prefix+j`/`k` from stock herdr's pane focus — pane focus then moves to
bare `alt+hjkl` (the herdr-nav commands below), which is where tmux has it
anyway (`bind -n M-h …`), with herdr's own `focus_pane_*` on `prefix+arrows`,
tmux's default pane keys. Those must stay explicit: left to herdr's defaults
they would retake `prefix+hjkl` and clash with the tab keys. Likewise
`reload_config` takes `prefix+r` (tmux) and stock herdr's `resize_mode` moves
off it to `prefix+shift+r`. `split_vertical` is `prefix+|`: single punctuation
chars parse literally, and there is **no `pipe` key name** (`minus`, `comma`,
`ampersand`, `period`, `slash` do exist). `last_pane` is tmux's `prefix+;`
(`prefix+semicolon`); herdr ships it unbound, and it is the general "jump
back": it remembers the previously focused pane session-wide, so it also
undoes a jump to another tab or workspace (an agent, a click, `prefix+3`), and
a second press returns. herdr has no last-tab action. To drive herdr keys from
a test through tmux `send-keys`, pass `'\;'`: a bare `;` is tmux's command
separator and never reaches the pane.

`[[keys.command]]` entries run through a shell that has **not** sourced
`.bash_aliases`, so each one is self-contained — no aliases, no `$DOTFILES_DIR`.
The getdotfiles popup finds the repo by `readlink` on the config symlink.

**herdr writes into this tracked file** (`src/config/write.rs`): its theme
picker saves `[theme] name` + `auto_switch`, and its sound / toast toggles and
onboarding save their keys too. A pull with `--autostash` puts that local
change back on top of the update, and when both touched the same lines git
leaves conflict markers in config.toml — herdr then refuses the whole file
("config.toml invalid; using defaults") and runs on its defaults. That is how
the switch to `name = "terminal"` first landed on the Mac. So `getdotfiles`
is one script, `bin/getdotfiles`, behind every entry point (shell, tmux
`g d f`, herdr `prefix+alt+d`, Rex `sd_getdotfiles`): after the pull it lists
any unmerged file with the `git checkout HEAD -- FILE` / `stash show -p` /
`stash drop` lines that fix it, runs `herdr config check` (it exits 1 on a
bad file) when `~/.config/herdr/config.toml` links into the repo, names any
Herdr app mod or theme in the repo with no link in the app's home (only
where the app's `keys.json` links into this checkout; see **A missing mod**
under `## Herdr app`), an app home whose `AGENTS.local.md` has no
agent-notes block, or a Claude Code mod in `claude/mods/` that
settings.json's `CLAUDE_CODE_PLUGIN_DIRS` does not list (see
`## Claude Code sidebar mod`), and exits non-zero so the popups stay open. Last, it
refreshes Claude Code's herdr skills (`claude/herdr-skills -q`, see
`## AI coding skills`), which is never a failure. The config tells you to pick themes in the
terminal rather than in herdr.

**herdr joins the seamless `Alt+hjkl` navigation** that tmux and nvim share
(see the tmux section). herdr has no `is_vim` — keybindings are unconditional,
with no `#{pane_current_command}` ternary — so the decision tmux makes inline
is an external action: `alt+h/j/k/l` are `type = "shell"` `[[keys.command]]`
entries running `herdr/scripts/herdr-nav left|down|up|right`. It asks
`herdr pane process-info` for the focused pane's foreground job and, when
`nvim`/`nvimdiff` is in it (nvim-only, as tmux's check), hands nvim the same
key with `herdr pane send-keys <pane> alt+h`; otherwise
`herdr pane focus --direction … --pane <pane>`. nvim's edge handler is
`core/navigate.lua`, which runs `herdr pane focus --direction … --current`
when `$TMUX` is unset and `$HERDR_PANE_ID` is. Measured end to end in a real
herdr 0.9.5: ~20 ms from keypress to nvim (the script ~10 ms, each herdr call
~4 ms) — the same order as tmux's `ps`-based `is_vim` (which tmux now runs only when the program in front is neither nvim nor a shell). Facts it rests on, each
found the hard way:

- A shell command binding gets `HERDR_BIN_PATH` (the running herdr) and
  `HERDR_ACTIVE_PANE_ID` (the focused pane), with stdin/stdout/stderr on
  `/dev/null`; every pane's processes get `HERDR_PANE_ID` and
  `HERDR_BIN_PATH`, which `--current` and the nvim side use.
- `process-info` names a process by its **kernel comm** (`/proc/<pid>/stat`),
  not argv — and prints one line of compact JSON, so the script matches
  `"name":"nvim"` as text and needs no jq. A process that `exec`s something
  else takes that name.
- The binding finds the script through the config symlink, like getdotfiles,
  with `${d%/*}` for dirname since it runs per keypress; if `readlink` fails
  it falls back to a plain pane focus, and if `process-info` fails the script
  does, so the key never goes dead.
- Nested multiplexers: the OUTER one owns `Alt+hjkl` outright, since its
  pane's foreground program is the inner multiplexer, not nvim. Inside herdr
  a tmux pane gets pane focus, never the key.
- The community plugins (`paulbkim-dev/vim-herdr-navigation`,
  `aimdevlee/herdr-nvim-nav`) were rejected because both **hardcode
  `ctrl+h/j/k/l`** as the chord they forward into the editor: bound to
  `alt+j`, one would deliver `Ctrl+j` to nvim, which is neoscroll.

**The theme follows the terminal herdr runs in.** herdr colours only its
chrome (sidebar, tab bar, borders, state icons); the panes are drawn in the
outer terminal's colours whatever herdr is set to, and herdr holds only ONE
custom theme (a built-in `name` plus `[theme.custom]` token overrides; no
theme files, no includes), so per-scheme RGB themes would mean rewriting the
tracked config.toml on every switch. Instead it uses herdr's built-in
`terminal` theme, which names ANSI colours and lets the terminal paint them
from its palette: Rex's Crust / Midnight / Deep Ocean / Dragon, or
whichever of the same five `ghostty-theme` gave Ghostty, carry over with
nothing to switch. Overrides: `accent` and `mauve` =
ANSI magenta, the purple slot (mauve in Crust, the scheme's own purple
elsewhere, pink in Mocha, whose catppuccin terminal palette has no mauve),
and `active_row_bg` = ANSI 0 — text keeps at least 4.7:1 on it in all five
themes, against 1.8:1 on herdr's default ANSI 8 in Deep Ocean. Sidebar row
tokens carry no `fg`: herdr parses that as `#RGB` / `#RRGGBB` only, which
would stay put, so they take the theme's own colours and set only bold /
dim. `[ui] accent` is ignored while `theme.custom.accent` is set. Rendered
under tmux, herdr 0.9.5 with this config emits no truecolour SGR at all.
`ui.tab_bar_right` takes `{ type = "command", … }` entries, so the tab bar
reuses `tmux/scripts/tmux-tz-time` and `tmux-weather` directly — those scripts
are plain `/bin/sh` and know nothing about tmux. herdr clears a command entry
when it fails, so this degrades to blank rather than breaking.

**herdr does not forward the cursor colour.** nvim colours its cursor (the
`SdCursor` group, see **Cursor** under Neovim) with OSC 12, which tmux passes to
the outer terminal; herdr 0.9.5 keeps it only to answer colour queries — its
frame protocol carries the cursor's position, visibility and DECSCUSR shape,
never a colour. So inside herdr nvim's cursor is the OUTER terminal's own,
which is why `ghostty/config` sets it to nvim's yellow rather than the mauve
accent (mauve also disappeared against the lavender cursor line), and why
`<leader>cC`'s colour cycle shows nowhere inside herdr. Nothing in nvim can
route around it: nvim's output is herdr's pty, and herdr's VT core consumes
every OSC.

**Plugins** (`herdr plugin install`, checkouts managed by herdr, nothing
vendored here) are installed by `install_herdr_plugins` in the Linux installer
and **ref-pinned** there, same rule as the bat themes and fzf-git.sh — the
marketplace is explicitly unreviewed. Three traps that cost real time: a
non-interactive `herdr plugin install` without `--yes` prints a message and
**exits 0** having installed nothing, so the step confirms success against
`herdr plugin list` rather than `$?`; that list is read **whole, then matched**
(`herdr_has_plugin`) — under the installers' `pipefail`,
`herdr plugin list | grep -q` fails whenever grep matches before herdr's last
line (herdr dies on the closed pipe, status 141), so the first plugin listed
was reported missing and reinstalled on every run; and a `plugin_action`
binding for a plugin that is not installed is **inert, not a config error**
(`herdr config check` passes), so a failed plugin costs one key and nothing
else.

- **herdr-navigator** (`prefix+f`) — fuzzy jump over workspaces/agents/sessions.
  The tmux-fzf analogue, so it keeps tmux's `prefix+f`. Builds with cargo.
- **herdr-nvim** (`prefix+alt+n`) — nvim sidebar in the workspace; also
  linkifies file paths agents print. Prebuilt binary. It has a second, nvim
  half — annotate lines, then paste or submit them to the agent
  (`<leader>ac`/`al`/`as`/`aS`, `:Herdr`) — which is the lazy spec
  `nvim/lua/somya/plugins/herdr-nvim.lua`, loaded only when `$HERDR_TAB_ID` is
  set (every herdr pane has it) on nvim >= 0.10; its `tag` is bumped together
  with the installers' pin. The sidebar is a headless nvim running the user's
  OWN config, which then calls `require('herdr-nvim').setup()` a second time on
  VimEnter, and `setup()` warns once for every map it finds taken. Hence the
  spec's `lazy = false` + `keymaps = false` with the maps in `keys`: our
  `setup()` runs first, the second inherits `keymaps = false` and only
  re-registers `:Herdr`. The README's plain `opts = {}` opens every sidebar
  with five "not overriding existing map" warnings.
- **reviewr** (`prefix+alt+r`) — review an agent's diff and send line comments
  back to it; the herdr-side companion to `ai/skills/sd-code-review`. Prebuilt
  binary, but its installer needs `curl >= 7.71` (`--retry-all-errors`).
- **herdr-spreader** (`prefix+alt+s`) — tmuxinator for herdr. Its layout is a
  dotfile: `herdr/spreader.yaml`, symlinked to
  `~/.config/herdr/plugins/config/herdr-spreader/config.yaml`. Builds with cargo.

**Install**: `install_herdr` reads `https://herdr.dev/latest.json`, the manifest
`herdr update` itself uses — plain curl, no GitHub API (the house rule), and it
carries a per-target SHA-256, so this is the one install step that verifies its
download. The `notes` field is a one-line release-notes blob that mentions
target names in prose, hence the awk scoped to the `assets`/`sha256` objects
rather than a bare grep. There is **no Termux build** — herdr's own installer
refuses Android outright — so tmux remains the multiplexer there.

Every herdr invocation in the installer goes through `sandbox_run` — no stdin,
a hard timeout, and `setsid -w` (its own session, no controlling terminal).
herdr is the only tool the script installs that IS a multiplexer, so it is the
only one that can take the terminal down with it: a child that claims the tty
or signals the shell's process group closes the window, and `run_step`'s
subshell does not help — that isolates a failing *function*, not a child that
kills its terminal. `setsid -w`'s `-w` is load-bearing (a bare `setsid` forks
and returns 0 immediately, so every success check would pass on a step that
never ran). The rest of the debugging story: the script refuses to be
`source`d (an `exit` in a sourced script kills the shell that sourced it, which
looks identical to the terminal dying), every run appends a transcript to
`$OPT_DIR/install-linux-tools.log` (`--no-log` opts out) since a terminal that
closes takes its scrollback with it, `herdr plugin install` output is kept per
plugin in `$OPT_DIR/herdr-logs/<id>.log` and tailed on failure instead of going
to `/dev/null`, and `--skip-herdr` gets the other tools installed meanwhile.

`herdr-cs` prints the cheatsheet block; `Ctrl+b Alt+c` shows the same block in a
popup. That alias's start pattern is `^`-anchored, because the popup binding's
own command line contains the words "HERDR CHEATSHEET" and an unanchored range
would restart there.

## Herdr app (`herdr-app/`)

The [Herdr app](https://github.com/herdrdev/herdr-app) (0.1.21 when this was
written) is herdr's desktop app: a native window (GPUI) over herdr-core, the
same terminal and agent engine as the TUI, so panes, tabs, **spaces** (the
TUI's workspaces) and agent states are the same things. It is a separate
program from the TUI in `## herdr`, with its own home: `$HERDR_APP_HOME`,
else `$XDG_CONFIG_HOME/herdr-app`, else `~/.config/herdr-app` — on macOS
too, not `~/Library`. It is not installed by the installers (`brew install
--cask herdr-app`, or the installer at releases.herdr.dev); `install.sh`
only puts the config in place, and none of it does anything until the app
runs. What the app adds over the TUI is **mods**: JavaScript views docked in
the window or opened as popups, which is how its Files panel (the focused
pane's folder) and Changes panel (git diff) are made. Those two ship with
the app; this repo adds seven mods of its own (sd-prefix, sd-nav, sd-open,
sd-bar, sd-tree, sd-pane, sd-side), four of Herdr Power Tools (fetched, pinned and
patched, never vendored) and the keys, themes and layout around them. **Written from the app's source and docs, not against a
running app window** — the container has no display. `herdr-app check`
loads a mod headless and is the check to run after changing one.

**Keys: one table, four files.** The app has no prefix keys: `keys.json`
binds single chords (`ctrl-shift-t`), in sections `global`, `terminal`,
`layout:<name>` and `mod:<name>`. So the TUI's prefix is a mod: **sd-prefix**,
opened by `Ctrl+b` or `Ctrl+Space` (`mod.open:sd-prefix`), a small popup that
lists what can follow and runs the next key — the keys of `herdr/config.toml`,
which are tmux's. `herdr-app/gen-keys` (python3) holds that table once and
writes `keys.json` (Linux/Windows), `keys.macos.json`, the popup's
`mods/sd-prefix/table.js` and `cheatsheet.txt`; `--check` (the smoke test)
fails a stale one, so edit the table, never the outputs. Facts it rests on:

- **keys.json is the WHOLE key set, not a merge.** The app writes its
  defaults there when the file is missing and reads only that file after,
  so gen-keys carries the app's own defaults (`DEFAULTS`, copied from
  `defaults/keys.json` + `keys.macos.json` of 0.1.21) plus ours. A Herdr
  update that adds a default key does **not** reach a personal keys.json:
  copy it into `DEFAULTS` and regenerate. The app's own file, if it wrote
  one, is kept as `keys.json.backup` by `create_symlink`. It polls the
  file's mtime through the link, so a regenerated keys.json applies at once.
- **An app binding beats a mod's own key handler** while the mod has focus,
  so a prefix key the app also binds (`alt-1` on Linux is `space.select`)
  would run the app's action instead of reaching the popup. keys.json's
  `mod:sd-prefix` section routes every modified prefix key to the popup as
  `sd-prefix.key-<chord>`, which arrives through `nextCommand()`; plain
  characters reach `on_key_down`. Both end in `press()`.
- A typed character is matched **as typed** (`|`, `H`, `(`), from
  `key_char`, so a layout's shifted symbols need no table of their own;
  named keys and chords are `shift-tab`, `alt-g`.
- Two modes keep the popup open as a bar: **resize** (`prefix+R`;
  `pane.resize` by 40px, Shift ×3) and **copy** (`prefix+[`). The app ships
  the primitives and no copy mode: the keyboard cursor IS a one-cell
  `terminal.select`, `v`/`V` anchor it, `y` is `terminal.copy`, `/` hands
  over to the app's find bar.
- **Close your own popup before opening a dialog.** Closing a mod's overlay
  cancels that mod's tasks, and a dialog opened from a popup that then
  closes gets no keyboard (it goes back to the pane). So popups (scratch
  shell, getdotfiles, scrollback in `nvim -R`, lazygit outside SD) are started with
  `hc run --bg --rm --no-parent` (a core terminal that dies with its
  program), the prefix popup dismisses itself, and only then
  `openOverlay({kind: "dialog", modal: true, … terminal: address})`. The
  file picker, which has to wait for fzf, runs as a separate **window**
  copy of sd-open for the same reason, and closes itself. That window is
  unsized and draws nothing: a window takes **every mouse press over its
  area**, and an overlay `width`/`height` up to 1 is a **share of the
  window**, not px — `width: 1, height: 1` was the whole app, and the mouse
  was dead until the picker finished.
- Popup commands go through the person's own shell, interactive (`-ic`;
  `-lic` on macOS, as the app's own terminals do): an app started from the
  Dock has PATH `/usr/bin:/bin`, so lazygit or fzf from Homebrew would be
  "not found" without it. A shell that is not sh-like (fish) is replaced by
  `/bin/sh`. The app sets `TERM`, `COLORTERM` and `TERM_PROGRAM=herdr` only
  for its own terminals, so every `hc run` wrapper exports them itself.
- Mods are read at app start: after a change, `prefix+r` (`app.restart`)
  reloads them, and terminals keep running across it.

**The SD layout.** The app ships layouts that it **replaces on every start**,
and reads personal ones as they are, so a personal layout is the only place
a change to the window's tree survives. `herdr-app/sd-layout` (python3, run
by install.sh) writes `layouts/sd.json` from the app's own `layouts/main.json`
— the clone the app's "duplicate layout" would make — changed in these
places: the right panel **shown**, on the Files tab; the Files block's mod
swapped for **sd-tree** (same id, so the app's Files button and per-space
panel memory still work); the tab bar wrapped in a row `sd-tab-row` with an
**sd-bar** block beside it; an invisible 0px **sd-nav** block in the work
column; **sd-side** before the Spaces block, with Spaces and Agents
**hidden** (a hidden block's mod does not run, so they cost nothing) and a
`sidebar` choice option (Settings → Look → Sidebar → "SD cards" / "Herdr's")
that hides sd-side and shows them; the terminals block `main` moved into a
stack **`sd-work`** beside **`sd-board`**, sd-side's agents board, with a
`board` switch option (Settings → Look → Agents board) whose "off" hides it;
**sd-open first among the link handlers**; the pane header's mod
swapped for **sd-pane** at **24px** (main's is 32) and the root's
`terminal_padding` cut from main's `[6, 18]` to `[6, 4]` — the 18px above
the text read as a band between header and terminal (the app also centres
any leftover part-row, so up to half a row more) — with a `pane_header`
choice option (Settings → Look → Pane header) whose "normal" `set` puts back
both, main's padding recorded there (which is also how a second run knows
the padding is done; options live in settings.json, so the file's own tree
stays the "thin" one whatever is picked); and,
**where Power Tools is installed**, the Changes block **taken out** of the
panel (the git and diff views replace it; sd-bar hides its button, below),
spaces-sidebar in the (hidden) Spaces block, a 0px machine-stats
block in the sidebar column — **not hidden**: a hidden block's mod never
runs, so the first cut, hidden like Power Tools' own layout has it (their
status row un-hides it), drew no stats at all — full-size copies of
git-panel (`sd-git`) and git-diff (`sd-diff`, props `{tab: "sd-diff"}`)
in the `sd-work` stack after the board, sd-bar
widened from 280 to 404px for their buttons, plus their switches (below).
(Those widths include the agents button; an SD whose sd-bar has the widths
from before it, 176 / 300, is widened once, and any other width is yours.)
It is written, not linked, because the app
writes into a personal layout (it enrols link handlers into its root) and
main changes from release to release, so the repo keeps the recipe rather
than a copy. It writes nothing until the app has started once (no
main.json yet; it says so, and install.sh carries on). An existing sd.json
is **updated, not replaced**: one that lacks any of sd-nav / sd-bar /
sd-tree / sd-pane / sd-side / the board gains what it lacks (`add_ours` is idempotent), the old
file kept as `sd.json.old-<time>`; one that already has them, or that gains
nothing (a layout with no tab bar to attach to), is left alone, so a second
install.sh writes nothing. The Power Tools blocks **follow what is
installed** (`mods/<name>/mod.json` in the app home): taken in when the mods
appear, given back to the app's own `changes` (put back after Files) /
`sheet-side` when they go,
so the layout never names a mod that is not there. `--force` rewrites it from main after a Herdr
update. Pick it with `Ctrl+Shift+L` (`Cmd+Shift+L`) or Settings → Look.

**A missing mod, and what keeps SD listed.** Every new mod and theme is
linked one by one by `./install.sh` alone, so a `getdotfiles` that brings
one leaves it out of the app until install.sh runs again — which is how
sd-side and SD Pastel first reached the Mac: the theme simply was not in the
list, and Settings → Look → Sidebar showed its SD choice greyed out. The app's
rule (`missing_mods()` in `src/window.rs`, `required_option_mods()` in
`src/layout/option_sets.rs`): a layout that **needs** a mod missing from
`mods/` is left out of its list altogether, and in a layout with option
sets a mod is only needed when its block is not hidden and **no option's
`set` can hide it**. One an option can hide is optional: the app picks a
choice that hides it and draws the choices that would show it dimmed and
unclickable, the row saying "Requires mod: sd-side." So the `sidebar`
option (and `board`, for the board's block) is what keeps SD listed while
sd-side is unlinked; sd-tree, sd-bar,
sd-nav and sd-pane (a pane **header** mod always counts as needed) have no
such option, and an unlinked one of them takes SD out of Settings and
`Ctrl+Shift+L` without a word. Hence: **a mod added to SD later gets an
option that can hide it**, as sd-side has; sd-layout's `link_hint` names
every repo mod and theme with no link in the app home and the `install.sh`
that links them (powertools runs sd-layout too), and `getdotfiles` does the
same after a pull, where the app's `keys.json` links into the checkout.

**Alt+hjkl** is the fourth implementation of the seamless navigator (tmux's
`is_vim`, herdr's `herdr-nav`, Rex's Lua binding). **sd-nav** is a mod with
commands `left/down/up/right`: when the focused pane's program is `nvim`
(`panes()` → `program.key`) it sends the key to the terminal with the
app's own `terminal.send_key {keys: "alt-h", terminal}`, else `pane.go`.
That is in-app and costs nothing; `hc keys <terminal> alt+h`, which it
used before, starts a process per press (about 40 ms on a Mac, a lag felt
on every move between nvim splits), and is now only the fallback for an
app whose `commands()` has no `send_key`. `run()` never throws (a failed
command shows the app's error), so that is asked, not caught. A mod's command reaches it
only where a layout shows a copy of it, so keys.json binds Alt+hjkl to sd-nav
in **`layout:sd` only**: elsewhere the app's own `alt-hjkl` → `pane.go`
stays (Linux; on macOS the defaults have no Alt+hjkl, and Option must send
Alt — the app's `option_as_alt` setting, Alt on US layouts by default).
nvim's edge handler runs `herdr-app do pane.go --direction …`, the CLI the
macOS app links at `~/.local/bin/herdr-app`. Where sd-bar has swapped a
terminal into the pane, `focused().shown` names it and that terminal's
program decides; while the explorer holds the keyboard
(`shared("sd-tree.keys")`) Alt+hjkl is plain `pane.go`, so `Alt+h` leaves
it. sd-nav also remembers where you were: `prefix+;` (`last_pane`) is the
previous pane, crossing tabs and spaces, and a second press comes back;
`prefix+Ctrl+o` / `prefix+Ctrl+i` walk the whole list (nvim's jump list,
100 deep). Focusing a pane with `pane.focus` **ends a `terminal.show`
swap in it**, so sd-nav re-shows whatever sd-bar had there
(`shared("sd-bar.shown")`) after every jump.

**Full-size nvim and lazygit (sd-bar).** Two buttons in the tab bar, drawn
as the app's own Files / Changes buttons are (28px, 14px icon, `selected`
behind the one that is on; the icons are the app's `icons/nvim.svg` and
`icons/lazygit.svg`), and the same toggle on `prefix+v` / `prefix+alt+g`.
The first press starts the program for this **space** as a core terminal
(`hc run --bg --rm --no-parent --label sd.kind=… --label sd.space=…`, in
the pane's folder, on the pane's machine) and swaps it over the focused
pane with `terminal.show`, zooming the pane when the tab has more than one
(a one-pane tab does not zoom). The next press puts it back in the
background: the pane's own terminal returns and nvim keeps running, its
buffers intact; a dot on the button says so. `:q` (or quitting lazygit)
ends it, which ends the swap. The sidebar, tab bar and panel stay
visible, which is why this is a swap and not a popup. On macOS the bar
goes after the tabs, like the Files / Changes buttons; on Linux and
Windows the app draws no title bar (`window().buttons`) and the tab row
**ends with the window's minimize / maximize / close**, so it goes at the
left end. Facts it rests on:

- `<mod>.<command>` carries no arguments, and reaches only a copy the
  layout shows, so arguments travel through `setShared` (`sd-bar.open`:
  path, line, column, `how`) and the command only says "go".
- The swap ends when its terminal exits and when `pane.focus` targets the
  pane (above). `reconcile()` in render drops state whose terminal or pane
  is gone and unzooms what it zoomed; `publish()` writes
  `shared("sd-bar.shown")` for sd-nav, sd-open and sd-prefix.
- An `hc run` terminal without `herdr.space` / `herdr.tab` labels is
  hidden from the app's lists, which is what keeps these out of the tab
  bar. A sweep every 5s kills the ones whose space has been gone for 15s,
  only while that machine's layout is `ready` (a reconnecting remote lists
  no spaces).
- Work is serialised through one promise chain: an open that arrives while
  nvim is still starting waits for it, and a second click on a button that
  is already starting is dropped.

**Full-size git and diff (sd-bar, Power Tools).** Two more buttons where
the `sd-work` stack has the git and diff views: **git** (`prefix+l`; the app's
`icons/git.svg`) and **diff** (`prefix+=`; git-diff's `split.svg`). Each
`layout.select`s its child of the stack over the terminals, and again
selects `main`; nvim's and lazygit's buttons select `main` too, and from a
view they show their program rather than toggle it off. The app supports a
tab block in a stack beside a mod (its own test is a home page there) and
gives the focused pane the keyboard back when the tab is shown again. The
git view is git-panel at full width: the graph, a commit's message and the
files it changed. The diff button asks git-diff for the working tree of
the focused pane's repository (`git rev-parse --show-toplevel` there, since
git-diff's paths are relative to the top) through shared `git-diff.open`
with `tab: "sd-diff"`, then gives it the keyboard (`git-diff.focus`, after
a beat: it must be on screen first); J/K step through the files. The git
button does the same with `git-panel.focus`. **Both views read the
keyboard** (our `sd-keys.js`, below): in the git view j/k (↓/↑) move the
selection over the commits, Ctrl+d/u and Space / Shift+Space by half and
whole pages, g/G to the ends, Enter shows the selected commit (or the
uncommitted changes) in the diff view, which then has the keyboard, and
Ctrl+j/k scroll the pane under the graph (the commit's message and files) a
file row at a time; in the
diff view J/K stay the files and the file itself scrolls — Ctrl+d/u half a
page, Space / Shift+Space and PgDn/PgUp a page, Ctrl+e/y a line, g/G (Home /
End) the ends, n/N (or `]c` `[c` / `]h` `[h`, as the explorer and nvim
have it) the next and the previous run of changed lines, with three lines
of context above it. `?` in either shows its keys over the view (Esc,
`?` or a click closes it). None of these is a key the app binds, and none
acts while a text field of the view (the commit message, the filter) has
the keyboard: only while the view's own handle does (`is_focused()`).
Rows are moved by **index**, never by pixels, since a mod's scroll handle
only takes `scroll_to_item`: a row is brought to the top by the row half a
screen below it with `"center"`, which lands the same whichever edge the
`"top"` strategy leans to. The pane under the graph is a plain scroll area,
whose handle can only bring a child on screen with the least scrolling, so
its first child is a 1px marker put where the area's edge should go
(`lowerMark`): brought on screen, it moves the area by exactly the step,
never past what there was to scroll, and the next render after the one that
drew it puts it back. Facts:

- git-diff is made for a pane in one tab: it takes only requests for its
  `tab`, and refreshes only while that tab is on screen. So the view's copy
  has the made-up tab `sd-diff`, and the patch makes `shown()` true while
  the stack shows it.
- A file clicked in git-panel (either copy) would split a git-diff pane into
  the tab, hidden under the git view; the patch sends it to the diff view
  instead (`sdDiff()`: `git-diff.open`, then `sd-bar.show-diff`).
- The stack's choice is the window's, not a space's, so while a view is up
  focus moving to another pane (an agent clicked in the sidebar, another
  space or tab, `prefix+;`, git-panel's "Go to Open Checkout") brings the
  terminals back (`follow()` in render, deferred out of the draw), or the
  focus would land in a pane nobody can see. Focus going to the view itself
  (no pane) does not count.
- **No Changes tab.** The bar reads Files, agents, diff, git, nvim,
  lazygit. **agents** is the agents board (`sd-board` in the stack, as
  git and diff are views there): the sidebar's board button and
  `prefix+A` once more, with the sidebar's icon and its red count of agents
  waiting (`agents()` with status `blocked`), and gone where the board is
  (Settings → Look → Agents board, read with `layoutOptions()`, since
  options act on the window and not the layout's tree). It cannot go LEFT
  of Files: sheet-tabs draws Files at its own right end, so whatever
  another block draws is before the tabs or after Files. Files
  is the app's own button (sheet-tabs), drawn from shared
  `workspace.panels` (the welcome screen's choice; unset = both), and that
  list is global, not per layout. So while SD has no Changes block, sd-bar
  takes `"changes"` out of it, keeps what was there in
  `sd-bar.panels-before`, and puts it back in its `async close()` (another
  layout, a restart), so Herdr's own layout keeps its Changes button.
  "files" must stay in the list: sheet-tabs restores each space's panel
  only from it, and hides the panel on a space switch otherwise. On Linux
  and Windows sd-bar sits left of the tabs, so there Files comes last.
  `prefix+C` is the diff view where there is no Changes panel.

**The explorer (sd-tree)** replaces the Files panel with nvim-tree: its
default keys (plus `o` = open and stay, as the nvim config maps it), its
look (indent markers `│ └`, `+`/`-` arrows, nvim-web-devicons glyphs and
colours in `icons.js`, git marks `✗ ✓ ★ ➜  ◌` with `show_on_dirs`), the
same filters (dotfiles shown, git-ignored shown dimmed, `.DS_Store`
hidden). `prefix+E` shows it and gives it the keyboard (`mod.json`
`"focusable": true`); pressed from the tree it puts the panel away. Files
open in the full-size nvim (sd-bar) when the layout has one — `Enter`
jumps there, `o` / `Tab` / a single click keep the tree; `Ctrl+v/x/t` open
in a vsplit / split / tab — else in an nvim split. It follows the focused
pane's folder and machine, except while it holds the keyboard, and keeps
its open folders and cursor per folder. Lists come from one `sh` script
per folder (`exec` with `on`, so a remote space works), git from one
`git status --porcelain=v1 -z --ignored`; local roots are watched
(`watchFolder`), remote ones polled every 10s, and nothing runs while the
panel is hidden or the window inactive. The file the big nvim is showing
(`herdr_app.lua`'s `current()`, polled) is highlighted and revealed. `T`
types the file's quoted path into the agent pane without Enter, by way of
the clipboard (`terminal.paste`; `hc send` would submit it). Three traps:
**never name a mod method `close`** — it is the View lifecycle hook
(`async close(cx)`), so a `close(path)` ran on teardown; a folder acts on
the first click only, or a double-click opens and shuts it; and the prefix
popup takes the keyboard from the tree before `prefix+E` arrives, so the
tree records when it lost it (`lostAt`) and treats a toggle within 1.5s
as "from the tree".

**Reading what an agent wrote** — the point of the setup. **sd-open** is a
link handler: Ctrl-click (Cmd-click) a path in any terminal, `x.sv:120:4`
included, and it opens at that line in the first nvim of: the space's
full-size nvim when it is showing in this tab, an nvim pane in this tab,
the full-size nvim (started if need be) where the layout has sd-bar, and
else a new nvim split to the right of the pane. That nvim takes focus. The first half is `nvim/lua/somya/core/herdr_app.lua`: in an app
terminal (`$HC_TERMINAL_ID` + `TERM_PROGRAM=herdr`, not inside nvim's own
`:terminal`) nvim listens on `~/.cache/sd-herdr-app/nvim-<terminal>.sock`,
and sd-open calls its `open()` through `nvim --server … --remote-expr`
**on the pane's machine** (`exec`'s `on`), so it works for a remote space
too. Directories, images, PDFs and archives pass to the app's own opener.
`prefix+alt+o` (and tmux's `prefix+g f`) is the herdr-nvim plugin's "pick a
file out of the agent's output": the pane's scrollback (`hc read`) → every
word that looks like a path and exists on that machine (relative ones and
git's `a/` `b/` resolved in the pane's folder) → fzf with a bat preview at
the line, newest first (a numbered menu without fzf) → nvim as above.
The same window runs two more pickers, each from the pane's git root (else
its folder) and on its machine: `prefix+alt+f` **go to file** (fzf over
`$FZF_DEFAULT_COMMAND`, else fd / rg / `git ls-files` / find, bat preview)
and `prefix+/` **search the project** (live ripgrep: fzf `--disabled`
with `change:reload:rg … {q} .`, preview at the line). The `.` is
load-bearing: rg with no path searches **stdin** whenever stdin is not a
terminal, and under fzf's reload it is not, so every search came back
empty. `prefix+e` opens the scrollback itself in `nvim -R`;
`prefix+alt+n` an nvim split beside the pane. Outside the SD layout
`prefix+v` is that split and `prefix+alt+g` lazygit in a popup at 90% of
the window, in the pane's folder, and on its machine.

**The pane header (sd-pane)** is tmux's `pane-border-format`: a ` 1/2 `
pill (accent on the focused pane, as tmux's is mauve; position among
`panes()` of the tab), the foreground program and its pid; on the right
`pts/3 | PID: <shell pid>`; between them the folder (the last two
directories, as the prompts show it; the whole path on hover) · branch, zoom
pill and agent state, and on hover the split / zoom / close buttons (the
app's `mods/pane/*.svg`; `svg()` paths resolve against the app root, not
the mod). The pids cost nothing: the app keeps every terminal's shell `pid`
and a `foreground: {pid, name, argv, cwd}` from herdr-core's events in each
`terminals()` record. **The tty is not in any record**, so it is one
`ps -o tty= -p <pid>` per shell, on the pane's machine (`exec`'s `on`, from
the address prefix `vps/t7`), cached for good — a terminal's tty never
changes — and never run under `herdr-app check`. Where sd-bar has swapped its
terminal into the pane (`shared("sd-bar.shown")`), the header describes that
one. Herdr's `sheet-pane` (Apache-2.0) is what it follows for colours on a
program's own background. In a git repository (Herdr gives the pane a
`branch`) the branch is followed by the working tree in **muted** colours
(each ansi slot mixed 35% toward the header's background): the prompts'
marks with counts, `^ahead vbehind +staged *modified ?untracked !conflicted`,
then the lines changed against HEAD, `+added -deleted`; the tooltip spells
them out. Herdr's records carry no git status, so that is one `sh` script —
`git status --porcelain=2 --branch` and `git diff HEAD --numstat`
(`--cached` on an unborn branch), `--no-optional-locks`, fsmonitor off — per
**folder** on the pane's machine, shared by every pane in it (`GIT`, keyed
`machine|folder`), fetched at most every 8s (20s remote, three times that
after a run over 1.5s) by a 3s timer, and only for a pane in the shown tab
(`focused().tab`) of a window in front. A change of the pane's foreground
pid (a command finished) fetches at once, so a commit shows when it is made.
`parseGit` / `gitMarks` are exported for tests.

**The sidebar (sd-side)** is soft cards in place of Herdr's two lists
(Spaces, then Agents), after the sidebar of
[herdr-nightglass](https://github.com/PickleHik3/herdr-nightglass) (MIT): a
card per machine (tinted in its colour: this computer the accent, others
ansi 4/6/2/3/5). This computer goes by its **own name**, not Herdr's
"This computer": `scutil --get LocalHostName` on a Mac (the name in System
Settings → General → Sharing), else `hostname -s` / `uname -n` up to the
first dot. One `sh` per app run, by the first copy of the mod to start
(`readLocalName` in `lib.js`, never under `herdr-app check`), kept in
`shared("sd-side.host")` for the board and the picker and in localStorage,
so a restart draws it at once; "This computer" until then and wherever none
can be read. The picker still finds it by "this computer"; Herdr's own
screens (Settings → Machines, its sidebar) keep Herdr's name. In each
card a **capsule** per space — a band with an initial chip in the space's
colour (Herdr's own `shared("space.colors")`, else ansi
5/4/6/2/3; never red, which is "needs you"), the name and branch — then a
**row per terminal**: status mark, title, how long in that state (agents
only). The title is the tab's own name when someone renamed the tab and it
is one terminal (`tabTitle()`; a name Herdr gave it after its program does
not count, as in the tab bar), else the pane's name, the agent's live title,
a shell's folder, the program. The terminal's id (`t7`, the address `hc`
takes, and a link in any terminal's output) is only in the row's tooltip:
as a chip on every row it read as noise. A tab with more than one
pane is one box, "N panes" (and the tab's name) on top; a tab with no
terminal (a mod's) is one row with its name. The focused row is filled with its space's colour, a
waiting one red, and both get a second line: what it asks (read by the
board, below), else its folder (the last two directories, as everywhere;
the whole path is in the tooltip and the picker searches it) and branch. A
capsule goes red while an
agent in it waits, green when one has finished. On top, one line names the
agent that has waited longest (then the latest done) and goes there on
click, else "All clear" with the counts; it ends with the **board button**
and a red count of who waits. With more than one machine, tiles (All, then
each, three a row) pick which cards show, and a machine's tile (or its
card's heading) also goes there: to the space last shown on it
(`last-space` in localStorage, noted as the shown space changes), which
brings back that space's own last tab (the app keeps one per space), else
to its space where something changed last. All, and the machine already
shown, only filter; with a machine picked, the pick follows the shown space
to another machine (an agent opened from the top line, `prefix+;`), so its
card stays in view. Hover: × closes a row (Herdr's
`pane.close`), + and × on a band are a new tab and closing the space (which
Herdr asks about first); a chevron folds a capsule (kept in localStorage).
Right-click opens the app's own menus (sheet-side's space popup, the `menu`
mod's tab menu, in a split box the pane menu), so rename, colour and close
are Herdr's. Settled tabs are left out, unless an agent there needs you
("N tabs put away"). It calls `setAgentOrder` with the cards' order (only
when it changes), so `prefix+a` walks agents top to bottom. Clicking a row
or a band also brings the terminals back over the board or a git view. Time
in a state is the agent's `since`, else the core's `status_ms`, else the
tab's `changed_at`, else when the mod first saw it so. Marks are static but
for a waiting one, which pulses for its first 10 s only (a loop redraws the
whole window). Machine stats come from Power Tools' machine-stats
(`shared("machine-stats")`, figures older than 3 min ignored) as bars in a
card at the bottom, for the picked machine or the focused space's; nothing
is read here, and the only timers are a 30s redraw for the ages and the
task lists' (below). The rows carry no task line (it was there, and
repeated the panel). Below the cards, the **Tasks panel**:
every agent in the tab you are in (the focused pane's first), each as the
Plans panel draws a plan — a card with its state pill, a bar, done / total,
then every task (#id, mark, words, "after #n"; a click shows its
description). On a tab with no agent it says so and is otherwise empty; for
an agent that is not Claude Code it says lists are read for Claude Code. The
line above it drags (its share of the height, 15–80%, kept in localStorage;
a double click puts back 42%), and its header folds it to one line. Under
it, while music plays, sd-radio's line (see `## sd-radio`). Under 120px
wide (the sidebar button's rail) it is the board button over a column of
space chips. Data, colours and marks are `lib.js`, shared with the board.

**The agents board** is sd-side again, `props {role: "board"}`, in the
`sd-board` block of the `sd-work` stack, after nightglass's board (itself
after jkuepker/herdr-layouts', MIT): every agent on every machine in four
columns — **Needs you** (longest waiting first), **Working**, **Done**,
**Idle** (latest change first) — over the terminals. The sidebar's board
button, sd-bar's **agents** button in the tab bar and `prefix+A`
(sd-prefix's `board`) show it and take it away;
opening a card, the Terminals button, or focus moving to another pane
(sd-bar's `follow()`, as for the git views) bring the terminals back. A card:
a bar in its column's colour, machine (with more than one) and space, how
long, the title, for a waiting one an "ASKS YOU" box, `branch · folder`,
Answer / Open (`agent.focus`), Dismiss for a finished one (into Idle until
it finishes again; `shared("sd-side.dismissed")`, so every copy agrees),
the program's icon and name. The question is the lowest line of the
agent's screen that ends in "?", read with `hc read` for at most 8 waiting
agents every 5s, **only while the board is on screen and the window
visible**, into `shared("sd-side.questions")`, which the sidebar's rows
quote too. Chips filter by machine when more than one has agents. Settings
→ Look → Agents board (`board`, a switch whose "off" `set` hides the block)
turns it off; that option is also what keeps SD listed without sd-side,
as `sidebar` is (see **A missing mod**).

**Agent task lists** (sd-side `tasks.js` + `task-data.js`): a Claude Code
agent's card on the board carries the list it keeps with its Task tools
(TaskCreate / TaskUpdate), after the Plans panel of FBisca/herdr-app-mods
(no licence: the look only, no code): a bar with a segment per task
(one bar past 24) coloured by state, done / total, then the tasks — ✓ done,
◐ in progress (in its `activeForm` words while the agent works), ■ while
the agent waits on you, ◑ stopped, ○ ready, a dim ○ "after #n" for one whose
`blockedBy` is not done — folded past 8 lines (Power Tools' `windowed`), a
task's description on a click. Open by default on Working and Needs you
cards; the bar's row folds it. The reader is after Power Tools'
spaces-sidebar (`task-data.js` / `tasks.js`, Apache-2.0), Claude Code only
(no Codex or TodoWrite lists). Facts it rests on:

- Claude Code writes `${CLAUDE_CONFIG_DIR:-~/.claude}/sessions/<pid>.json`
  (`sessionId`) and one file per task in `tasks/<sessionId>/<n>.json`. The
  pid is the terminal's `foreground.pid` (`terminals()`), else a child of it
  (one `ps`). One `sh` per machine (`exec`'s `on`) every 4s, for the agents
  working or waiting, those in the tab you are in, and any not read since a few seconds
  into its present state (a turn's last updates land just before it ends,
  often between two reads) — all Claude Code agents while the board is on
  screen — only while the window shows; a `cksum` of the files is the stamp, so an
  unchanged list costs that. Every copy of the mod ticks; the first due one
  reads (`shared("sd-side.tasks-at")`), and the lists are
  `shared("sd-side.tasks")`.
- **The files are the whole session's list**, not the one being worked on:
  ids run on across every batch (this session's dir held 44 finished tasks
  from earlier work under the 4 new ones). Claude Code's own rule is that a
  task made once every earlier one is done starts a new list, but the files
  have no creation time: every update rewrites the file (birth time = mtime,
  measured). A **pending** task was never rewritten, so its mtime is when it
  was made, and tasks are made in id order. So `listStart` starts a list at
  a task when everything before it is done and it was made (its own mtime
  if pending, else a pending later task's) no earlier than they last
  changed; with no pending task left it keeps the start found before, and
  with none ever (a list read for the first time once all but the last
  started) it shows the whole file, folded.
- Claude Code may delete the files once every task is done (Power Tools
  replays the transcript then); a list whose files go, in the same session,
  is kept with every task done. Another session in the terminal starts
  afresh.
- **The start found before carries over only within one list** (`keptStart`):
  same session, no clear seen since, and the task at that id still has the
  subject it had. Once the files go, a new list in the same session can
  number from 1 again: a folder deleted whole loses its `.highwatermark`,
  which is what otherwise keeps ids running on. An old start of 3 then cut
  the new list's first two tasks off, so it showed 0/5 instead of 2/7. A
  clear between two reads shows up as a different task at that id.

**Go to… (`prefix+f`, `prefix+w`)** is sd-side a third time, `props {role:
"pick"}`, opened by sd-prefix's `pick` as a popup (`at: "top"`), so it needs
no layout and no link of its own. Herdr's own picker (`mods/picker`, still
on `Ctrl+Shift+K` / `Cmd+P`) lists tabs by `name`, which for a tab nobody
renamed is its **position** (`Model::tab_name`: "1", "2"), while the tab bar
draws the program or the agent's live title there, and it names only agents
beside a tab — so a tab running nvim read as "1" and nothing else. The SD
picker has a line per terminal on every machine, grouped like the sidebar
(machine › space heading, then each tab's terminals; a mod's tab by its
name; tabs put away too, `snapshot({all: true})`), named as the sidebar
names it, with the program beside the title, its state mark, branch and
folder (for a waiting agent the question instead) and how long. Typing
filters on all of it plus tab, space, machine, state words (`waiting`,
`needs you`, `done`…) and the id: every word must match, a hit at the start
of the title first. Arrows or `Ctrl+n` / `Ctrl+p` move (no app binding
takes those), Enter goes (`openRow`, so the terminals come back over the
board or a git view), Esc closes; it opens on the focused pane, and ends
with New tab / New space (on each machine). It is three quarters of the
window wide (`width: 0.75`, a share: a mod cannot read the window's size,
and the 680px it had cut long titles).
**Herdr Power Tools** ([stefanoginella/herdr-powertools](https://github.com/stefanoginella/herdr-powertools),
Apache-2.0): four of its mods. **git-panel** (commit graph, branches,
stage, commit, fetch / pull / push; palette "Git: …"; in SD only the
full-size git view) opens
**git-diff**, the full side-by-side diff, as a pane beside the terminals
(J/K files, S side by side, W whole file, V viewed, H history, O editor);
**spaces-sidebar** is the Spaces list with folders and per-space branches
(hidden behind sd-side; Sidebar → Herdr's shows it);
**machine-stats** is headless and feeds sd-side's (and spaces-sidebar's)
CPU / RAM / disk rows. `herdr-app/powertools` (bash 3.2) installs them: one shallow `git
fetch --depth 1` of the pinned commit (`PIN`) into
`$OPT_DIR/herdr-powertools`, `herdr-app/powertools.patch` applied once
(`git apply --reverse --check` says whether it already is), each mod linked
into the app's `mods/` (one that is not our link is left alone), then
sd-layout. The Linux and macOS installers run it (`install_herdr_powertools`,
under `--skip-herdr`) only where the app is installed; it can also be run by
itself. `./install.sh` never does (it only links, and this fetches), so
sd-layout ends with one line naming the script whenever a Power Tools mod is
missing — without it a Mac that ran only `./install.sh` gets the thin
header and keeps the app's own Changes and Spaces with no word why. New
mods need `prefix+r`; a rewritten sd.json does not (the app watches it, and
an outside edit wins over its own unsaved copy). The patch is small and
marked (first line of each changed .js file), and every helper is in two new
files, each the same in both mods. `sd-nvim.js`: git-panel's and git-diff's
`edit()` send the file, at the changed line, to sd-bar's big nvim when the
layout has sd-bar, instead of splitting a powertools `file-editor` pane
(which is not installed); git-panel's `pane()` sends a diff to the
full-size diff view; git-diff's `shown()` counts that view. `sd-keys.js`:
the keys above and the `?` card, one call at the top of each view's
`on_key_down`. git-panel's `mod.json` also gains `"focusable": true` and
its command loop a `focus` (it took no keyboard at all), and a press in
its graph focuses it. A checkout
with an older patch is reset and patched again by the script. Bumping `PIN` means
reading the change and re-making the patch. Facts it rests on:

- Mod icons are `mods/<name>/x.svg` from the app root, so a mod must live at
  exactly `mods/<name>/` — hence a link per mod, never a copy elsewhere.
- **Their settings come from `layoutOptions()`** when no
  `powertools-settings` mod publishes `shared("powertools.features")`, and a
  layout declares options of kind `switch` (boolean) or `choice` (string).
  So sd-layout declares three, shown in Settings → Look: `machine_stats`
  (on), `stats_interval` (10 / 30 / 60 s) and `container_discovery` — Docker
  Compose / DDEV scans — **off**, since it runs docker and ddev every 15s per
  machine and a chip-design box has neither.
- What each costs, all of it paused while the app is in the background or
  the panel hidden, and backed off when a read is slow: git-panel reads git
  every 15s (8s remote), its `gh` look-ups every 60s; git-diff looks again
  every 2s (8s remote), for the shown diff only; machine-stats one shell
  collector per machine every interval (`nvidia-smi` / `macmon` where
  present); spaces-sidebar ref-only `git` reads for a space when something
  there changes, and `hc machine ls` every 15s. Agent task lists (a 4s log
  read) run only with agents listed under their spaces, which this layout
  does not do.

**Themes** are the five of `## Rex`, as app theme files
(`{background, foreground, selection, cursor, ansi[16], colors.accent}`),
generated by the same `rex/gen-themes` from the same palettes (mocha from
`rex/themes/sd-catppuccin-mocha`, i.e. `ghostty/config`'s colours), so its
`--check` covers them. Two more are the app's alone. **SD Monokai
Catppuccin** (`sd-monokai-catppuccin`) is nvim's default scheme
(`nvim/colors/sd-monokai-catppuccin.lua`) as an app theme: its terminal
colours follow Monokai Pro's structure (ansi 4 is the orange slot, peach
here; 5 the purple, mauve; 6 the cyan, sky) over Catppuccin Mocha on nvim's
darker `#13131d`, and its panels are the scheme's own darks — chrome
`#0d0d15` (nvim's dark1), canvas `#08080c` — with cards raised to nvim's
CursorLine `#232433`, so the sidebar's soft cards sit a step above the
chrome as nvim's floats do; mauve accent, peach `solid`, states sky /
red / green / overlay2. **SD Pastel** (`sd-pastel`) is bright pastels
FILLED into the window after the LCARS layout of jkuepker/herdr-layouts — the sidebar and
bars a violet slate (`chrome` #3a3556) rather than near-black, a pastel
orange accent with dark text on it, the states as LCARS colours them
(working blue, needs-you red, done gold, idle violet). An app theme's
`colors` can set ANY resolved token (herdr-app `src/settings.rs`
`resolve()`: chrome, canvas, surface, popover, raised, hover, selected,
border, input, foreground, muted, dim, accent, accent_foreground, solid,
solid_foreground, ring and the four states), so these two (`APP_SCHEMES`
in gen-themes) set them all, and
`--check` holds them to floors on the chrome too (text 7:1, muted 4.5,
dim 3, states 3, dark text on the accent and on each of ansi 1-6 7:1,
which is what sd-side's filled chips and rows need). They join the app's theme list; `install.sh` sets
`theme` = `sd-catppuccin-mocha` and `font` = `MesloLGS Nerd Font` in
`settings.json` **only where the file has none** (jq, else python3, merged
like Claude Code's settings.json): the app writes that file itself, so it is
never linked, and a choice made in Settings is never overwritten. A layout
that sets its own theme (the shipped `terminals`, `win98`) keeps it.

**Notes for the app's agents** (`herdr-app/agent-notes.md`). The app
rewrites `AGENTS.md` in its home on every start: its guide for an agent
asked to change Herdr, which says to edit `keys.json`, layouts and mods in
place. Here that edits a link into this repo (an agent's key change lands
in the generated `keys.json`, which `gen-keys` overwrites and whose
`--check` then fails the smoke test) or a file a script rewrites
(`layouts/sd.json` after `sd-layout --force`). The guide also has agents
read `AGENTS.local.md`, which Herdr never writes, and keep their notes about
the machine there. So `install.sh` appends a block to that file once,
between `<!-- >>> sd-dotfiles >>> -->` markers (`ensure_rc_block` with
markdown markers; the person's lines kept), naming the checkout and
pointing at `herdr-app/agent-notes.md`: what in the home is whose (keys →
the `GROUPS` table in `gen-keys`, mods → `herdr-app/mods`, Power Tools →
`powertools.patch`, themes → `rex/gen-themes`, SD → `sd-layout`), how to
check (`gen-keys --check`, `gen-themes --check`, `herdr-app check`, the
smoke test), that `ctrl-alt-shift-escape` moves the `keys.json` link aside
(`./install.sh` puts it back), and to commit only when asked. A block, not
a link: a linked `AGENTS.local.md` would put an agent's machine notes in
the repo, as herdr's own writes into `config.toml` once did. The notes
themselves live in the repo, so a pull updates them with no install.

`herdr-app-cs` prints `cheatsheet.txt`; `prefix+alt+c` shows it in the
popup, `prefix+?` the whole table. No equivalent in the app, so not bound:
tmux's synchronize-panes, break-pane, pad / watch / sysmon and paste buffers,
and the TUI's plugins (reviewr, spreader).

## Rex (`rex/`)

[Rex](https://www.superlogical.com/rex) (Superlogical, built on libghostty) is
a terminal with its own multiplexer: tabs, splits and sessions live in Rex's
server, so restarting the app brings them back, and it tracks agent state as
herdr does. `rex/init.lua` is its config, linked file-level to
`${XDG_CONFIG_HOME:-~/.config}/rex/init.lua` (where Rex's server reads it).
Rex for Mac loads it in its **bundled** server and runs every action there, on
the Mac, even for a session on a remote host; API calls go to the server that
owns the session. Rex does not watch the file: `rex config reload` (or
`prefix+r`). `rex config check` catches unparseable keys; a misspelled ACTION
is only a warning in the client, so `rex keymap` is the authority on what
loaded. Rex runs **Lua 5.1** (`io.popen`/`os.execute` raise; `rex.exec`
instead).

**It was written from Rex's docs, not against a running Rex** — the container
cannot run it. What was checked offline: the file parses under lua5.1 (the
smoke test repeats that wherever `luac` exists), and loaded under a stub `rex`
table every key parses per the documented syntax, every action name is in the
Mac actions reference, no key is both a binding and a sequence prefix, and
Alt+hjkl and the custom actions behave as below. Before trusting a change, run
`rex config check` and `rex keymap` on the Mac.

The first load on the real Mac (2026-12) reported exactly one unknown action
and accepted everything else: **Rex's docs run ahead of the app**, and
`client.key_hints.show` is in the Mac actions reference but not in the
installed Rex, so `prefix+?` opens our own `sd_cheatsheet` instead. An unknown
action costs that key and a warning at load, nothing more. Rex reports a
`pbind` problem at the `rex.bind` line inside `pbind`, once per prefix ("2
problems in init.lua", `init.lua:125`), so the line number never says which
call: grep for the action name. Prefer an action the app already has, or one
of ours, to a newly documented one. Passing the load is not proof either:
`pane.view_activity` ("View Activity…") loaded without a warning, had no
entry in that Rex's command palette, and did nothing on `prefix+a`, so that
key runs `client.sidebar.activity.toggle` — the palette's "Show Activity",
the app's own `Cmd+.`. Matching a palette entry by its default shortcut is
the way to find the action name behind it: `rex keymap` without `--request`
lists only the config file's bindings, not the app's.

**Keys mirror tmux and herdr**, same rule as herdr's config: tmux wins where
they disagree, herdr's key where tmux has none, nothing invented that neither
has. `pbind(key, action, args)` binds a key behind BOTH prefixes
(`ctrl+space>…` and `ctrl+b>…`, sequences in Rex's terms), as tmux has both.
Facts the file rests on:

- **A key is a binding or a sequence prefix, never both**; the newer one wins
  and the client warns. So Rex owns `Ctrl+b` and `Ctrl+Space` outright, like
  tmux: `prefix Ctrl+b` / `prefix Ctrl+Space` send them through
  (`pane.send_key`) — a tmux or herdr inside a Rex pane, readline's
  back-char, nvim-cmp. It is also why tmux's `g` table (`g d f` getdotfiles)
  wins over herdr's `prefix+g` navigator: `g` cannot be both.
- **Keys are written unshifted**: `|` is `shift+[Backslash]`, `&` `shift+7`,
  `$` `shift+4`, `:` `shift+;`. `?` is `shift+[Slash]` because a bare `/` is
  also what separates a mode from its key (`resize/left`); the bracketed W3C
  code names are the documented way to write a key unambiguously.
- **Load time vs later**: `rex.client.*`, `rex.session.*` and `rex.block.*`
  fail while the file loads and work only inside an action, a key function
  or an event handler. Rex SETTINGS (Option as Alt, theme, font) cannot be
  set from the config at all — only by client actions — hence the custom
  action `sd_setup` ("SD: Apply dotfiles settings"), which queues them with
  `rex.client.queue`. Run it from the command palette, **not** `rex do`: the
  CLI is a client of its own, so the settings would have no app to land on.
- **Modes cannot run Lua functions**, only actions, so the resize mode
  (`rex.mode("resize", { exclusive = true })`, entered with herdr's
  `prefix+R`) binds `pane.resize` / `pane.balance` / `client.mode.exit`.
  Exclusive: an unbound key does nothing rather than typing into the pane.

**Alt+hjkl** is the third implementation of the seamless navigator (tmux's
`is_vim`, herdr's `herdr-nav`). Each of `alt+h/j/k/l` is a Lua function
binding: it asks the focused terminal for its foreground process
(`rex.block.call("com.superlogical.terminal", "process", {})` →
`foreground.name`, the file it runs — a full path on macOS — and
`foreground.argv0`, which a program may rewrite into a whole command line, so
both are cut to a basename) and, for `nvim` / `nvimdiff`, **returns false**,
which is Rex's documented way to hand the key on to the terminal. Anything
else gets `pane.focus` (wrap on, Rex's default and tmux's). nvim-only, as the
other two; a failed process call focuses a pane, so the key never goes dead;
a tmux or herdr in the pane gets Rex pane focus (the outer multiplexer owns
Alt+hjkl). The nvim half is `core/navigate.lua`: at the edge split, with no
`$TMUX` and no `$HERDR_PANE_ID` but a `$REX_BLOCK`, it runs
`$REX_BIN_DIR/rex focus <dir> --wrap`. Returning false passes the key on **as
pressed**, so Option must send Alt (`sd_setup`), or nvim receives `˙`.

**Popups** (`prefix+T` scratch shell, `alt+g` lazygit, `alt+d` getdotfiles,
`alt+c` this cheatsheet, `e` scrollback in `$EDITOR`) are floating layers:
`rex.session.new_layer{ bounds = {x, y, w, h} as window fractions,
focus = true, layout = rex.layout.block{ flavor = shell, options = { command =
argv } } }`, which close when the command exits. Shell snippets run as
`sh -c SCRIPT sh ARG`, so a path arrives as `$1` and is never spliced into
script text. The config file's own path comes from `REX_CONFIG`, else the
chunk's `debug.getinfo` source when absolute, else the XDG default; getdotfiles
and the theme import `readlink` it into the repo. The commands run on the
focused session's machine, so these popups assume a local session.

**No fzf tab picker.** One was built (`prefix+f` → fzf over the session's
tabs, with a `rex capture` preview) and removed: Rex documents a window in
`rex.session.view` only as far as `.label`, the ids had to be guessed, and
on the real Mac it failed in a tab with split panes. Nobody has a working
one to borrow either (2026-12): sesh drives Rex sessions through fzf, but its
`sesh window` is tmux-only, and resh / sex are session managers too. So
`prefix+f` is Rex's own Go to Anything (`pane.go_to`, also `Cmd+P`), which
already lists sessions, tabs, panes and agents.

**Themes** live in `rex/themes/`, Ghostty theme files, which Rex imports AND
selects in one step (`client.theme.import`); an imported one also joins
Rex's own theme list. `sd-catppuccin-mocha` is exactly ghostty/config's
colour lines (nvim's yellow cursor included), so the two terminals draw
alike; the smoke test fails when they differ, and `sd_setup` imports it
(falling back to Rex's own "Catppuccin Mocha" when the file cannot be found
— so re-running `sd_setup` puts Mocha back over a picked theme). The other
four are the dark-pastel set, **generated** by `rex/gen-themes` (python3;
edit the palettes there, never the files): the repo's palettes on each
scheme's darkest background — Crust (catppuccin on crust `#11111b`, magenta
= mauve), Midnight (tokyonight on night's `bg_dark1` `#0c0e14`), Deep Ocean
(material `#0f111a`), Dragon (kanagawa dragon on `dragonBlack0` `#0d0c0c`).
Brights 9-14 are the accents lightened 18% toward white, the cursor is each
scheme's own yellow, and `--check` (run by the smoke test) fails a stale
file or a colour under its contrast floor (text 7:1, accents 4.5, palette 8
3, fg on the selection 4.5). `sd_theme` ("SD: Theme…", `prefix+alt+t`) is a
`rex.ui.pick` over the `THEMES` list in init.lua, or takes `name=`; it
refuses an id not in that list, and the smoke test checks every listed id
has a file.

**Ghostty picks from the same files** with `bin/ghostty-theme NAME` (POSIX
sh, on PATH through `shell/env.sh`). Ghostty has no command that sets a theme
or reloads, and `ghostty/config`'s own colour lines win over any `theme =`
line, so the switch is an include: `ghostty/config` ends with `config-file =
?~/.config/ghostty/theme.local` (`?` = optional; Ghostty expands `~/` there
and reads every include after the whole file, so the include's colours win),
and the script writes that file as a marker line plus one `config-file =` the
absolute path of `rex/themes/sd-NAME`, found from its own location. The
inner include deliberately has no `?`: after the repo moves, Ghostty reports
the missing file rather than quietly falling back to Mocha. `mocha` deletes
the file, since ghostty/config's colours ARE that theme (the smoke test keeps
them equal). A theme.local without the marker line is someone else's and is
refused, not overwritten. The script never signals Ghostty — the GTK app
reloads on SIGUSR2, but an app without that handler dies of it — so it prints
the reload key, `Cmd+Shift+,` / `Ctrl+Shift+,`. Not tested against a real
Ghostty here (the container has none); the include rules come from its
source.

**The prefix indicator is Rex's sequence-hint pill and nothing else.**
After `Ctrl+b` / `Ctrl+Space`, Rex shows the keys that can follow
(`client.setting.terminal.keyboard.sequence_hints`, which `sd_setup` turns
on). A coloured border or tab while a prefix waits cannot be built: the
config file gets no events (`rex.on` works only in `rex do` scripts), a
pending sequence emits none anyway, and the only workaround — rebuilding
both prefixes as a once-mode whose every binding is a custom action that
also resets a recoloured `active_border_color` — would rewrite a global
setting on every keypress and leave it stuck coloured after `Esc` or an
unbound key. tmux needs nothing: catppuccin's session pill turns red on
`client_prefix`.

**PATH**: Rex starts its terminals with `$REX_BIN_DIR` first and asks startup
files that reorder PATH to put it back. `shell/env.sh` does, after the
Homebrew move — which otherwise pushes it back on macOS, where Perl's Rex
deploy tool is also called `rex`.

No Rex equivalent, so not bound: synchronize-panes, tmux-pad/watch/sysmon, the
paste-buffer pickers, tmux's status bar and clock, open-file-under-cursor, the
herdr plugins, and detach (Rex's server keeps the sessions). `rex-cs` prints
the cheatsheet with the `-- ` leader stripped, `^`-anchored for herdr-cs's
reason: the `prefix+alt+c` popup's script contains the words "REX
CHEATSHEET".

## Claude Code status line (`claude/`)

`claude/statusline.sh` is Claude Code's `statusLine` command: Claude Code runs
it after each assistant message (debounced 300 ms) with the session as JSON on
stdin, and every line it prints is a row under the input box. Two rows, each
a prompt-tc capsule on the left and one pushed to the right edge: what and
where on the left, how much on the right, so the gauges of both rows stack
in one column, as a right-hand prompt does (the right capsule's arrows point
left, U+E0B2). Row 1: agent (when Claude Code sends one) ▶ model (+ effort,
fast mode, output style) ▶ directory ▶ git (branch, `^ahead vbehind`,
`+staged *modified ?untracked !conflicted` file counts, then the uncommitted
`+added -removed` lines against HEAD) · · · context window (bar, %, tokens).
Row 2: session name (when there is one) · · · session (cost, wall time, lines
Claude wrote) ◀ plan rate limits (5h / 7d, with the reset countdown past
70%). A second row with nothing in it is left out. The directory is the
prompts' own: the last two directories (`…/mods/sd-side`).

**It is a third front end to the prompt engine**, beside bash and zsh: it
sources `shell/theme.sh` + `shell/prompt.sh` (~2 ms) and defines the two
per-front-end hooks itself — `__sd_color_escape` as raw SGR,
`__sd_prompt_escape` as identity — so palettes, glyphs, `__sd_git_find`,
`__sd_git_head_name`, the compact path and `__tc_colorize_flags` are the
prompt's own, never copies. It finds the checkout by following the
`~/.claude/statusline.sh` link with plain `readlink` in a loop (no `-f` on old
BSD). The scheme comes from `SD_PROMPT_SCHEME`, which `__sd_set_scheme` and
`__tc_set_scheme` now **export**, so a `claude` started from a shell inherits
that shell's palette; `SD_STATUSLINE_SCHEME` overrides, and an unknown name
falls back to `default`.

**Git runs in the background, and that is load-bearing.** Claude Code cancels
a run still going when the next update arrives, so a status line that waits on
`git status` in a big repo never draws at all. The script starts a detached
job (`GIT_OPTIONAL_LOCKS=0 git status --porcelain=2 --branch` + `git diff HEAD
--numstat`, the latter `--cached` on an unborn branch) that writes one line to
`${XDG_CACHE_HOME:-~/.cache}/sd-statusline/<root with / as %>`, and waits for
it at most `SD_STATUSLINE_GIT_WAIT` tenths of a second (default 5) — an
ordinary repo comes out fresh, a slow one draws the previous result (`…` when
there is none yet). A refresh starts when there is no cache, when the
transcript is newer than `<cache>.stamp` (a new message: Claude may have
edited files), or after `SD_STATUSLINE_GIT_TTL` seconds (15). One job per repo:
a `<cache>.lock` dir holding the job's pid, taken over when `kill -0` says the
job is gone (killed with the run that started it). The job goes round again,
up to three passes, while the transcript is newer than its own stamp, so a
message landing mid-`git` is not left showing a stale count.
`SD_GIT_PROMPT_UNTRACKED` is honoured, as in the prompt.

- **Parsing**: jq (`@sh`, so the `eval` only ever assigns) → python3 `-I`
  with the same quoting → bash regex for model, directory and context %.
  Both real parsers are generated from ONE field list (`__sl_fields`), so they
  cannot disagree. jq is not in any installer; macOS 15+ ships
  `/usr/bin/jq` and python3 is near-universal.
- **Width**: `LC_ALL=C` inside the script so `${#s}` counts bytes, minus UTF-8
  continuation bytes = characters; jq / python / git get the caller's locale
  back explicitly. Every glyph the script draws is one column, but data is
  not — a session renamed with an emoji, a directory in Japanese — so
  `__sl_width` counts characters whose lead byte is `E3`–`ED` (U+3000–U+D7FF:
  CJK, kana, Hangul) or `F0` (U+10000+: emoji) as two, which is a heuristic
  but never touches our own glyphs (Nerd Font PUA is `EE`/`EF`/`F3`).
  `__sl_cut` shortens free text (session, agent, branch) to N columns by
  walking whole characters, since a byte cut in this locale could split one.
  Control bytes are stripped from every JSON string, so data can never draw
  escapes.
- **Narrow panes**: the budget is `COLUMNS - 4` (Claude Code's own advice; it
  sets `COLUMNS`), and the right capsule ends exactly there: the gap between
  the sides is the budget less both (at least 2). Without `COLUMNS` the
  sides are joined by two spaces. Each row is rebuilt at give-up levels until
  both sides fit, least useful first — row 1 (0–9): extras, tokens (the %
  says it), line delta, agent → 12 cols + half the bar, path → basename,
  counts → prompt-tc's bare flags, long branch → 14 cols + the bar (the %
  stays), directory + agent, the model. Row 2 (0–8): countdowns, wall time,
  lines written, session name → 14 cols, the 7d limit, the cost, the limits,
  session name. The session name goes LAST: in a narrow tmux/herdr split it
  is what tells one Claude pane from the next; the context % is row 1's
  last. Fits 40 columns.
- **Session name** is `session_name`: absent until Claude titles the
  conversation or you `/rename` it (or start with `--name`). The agent is
  `agent.name`, present with `--agent` or agent settings.
- **Context %** is Claude Code's own `context_window.used_percentage`, which
  (since 2.1.336) is of the auto-compact window, not the model's full window.
  It is null before the first reply and right after `/compact`; then the
  script computes input tokens over the window size, else shows 0.
- **Always exit 0**: a non-zero exit or empty output blanks the row. Without
  `shell/` it prints `model  dir` uncoloured.

**install.sh** links the script file-level (`~/.claude` is Claude Code's own
state dir — sessions, history, credentials) and `ensure_claude_statusline`
sets `statusLine` = `{type: command, command: "~/.claude/statusline.sh"}` (the
absolute path when `CLAUDE_CONFIG_DIR` is set). A settings.json that already
has a `statusLine` — this one or anyone's — is never touched; a missing or
empty one is written; any other is merged with jq, else python3 (indent 2),
and written back with `cat tmp > file` so a symlinked settings.json stays a
link. No tool, or JSON that does not parse: it prints the line to add by hand.
Windows' `install.ps1` does not link it (Claude Code would run it through Git
Bash there; untested).

Test by hand: `echo '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"'"$PWD"'"},"context_window":{"used_percentage":42}}' | COLUMNS=80 claude/statusline.sh`.

**Themes** (`claude/themes/sd-*.json`): Claude Code's own UI in each prompt
scheme — SD Default / Catppuccin / Monokai Pro / Tokyonight / Material /
Kanagawa / Cyberdream. A custom theme is a JSON file in `~/.claude/themes/`
(`$CLAUDE_CONFIG_DIR/themes` when set — verified: a temp config dir's themes
show in the first-run picker), with `name` (the `/theme` label), `base` (the
built-in preset unlisted tokens fall through to; ours is `dark`) and
`overrides` (token → colour). `/theme` lists them after the built-ins and
stores `custom:<slug>`; install.sh links the files one by one and never picks
one, so a theme made with "New custom theme…" stays out of the repo and the
choice stays yours. Claude Code watches that directory, so a regenerated file
applies to a running session; a directory that did not exist at startup needs
one restart.

- **Generated, never hand-edited**: `claude/gen-themes` (python3) holds one
  palette per scheme (bg, surfaces, border, muted, fg and ten accents — the
  nvim colorschemes' own values, as `shell/theme.sh`'s are) and derives the
  rest: shimmers 35% toward white, diffs the green/red washed over bg at
  22% / 10% dimmed / 42% word-level, message backgrounds faint tints (mauve
  for yours, peach for `!` commands, sky for `#` memory). Default is mocha
  with every accent dimmed 70% toward bg, like the prompt's default.
  Monokai Pro has no pink or lavender, so those are blends of its neighbours.
- **Unknown tokens and bad colours are ignored without a word**, so the
  generator carries the documented token list (`TOKENS`, from
  code.claude.com/docs/en/terminal-config) and asserts it emits exactly
  those. Mapping: `claude` / `merged` / the usage meter = mauve, `suggestion`
  = blue, `permission` = lavender, `remember` / `ide` = sky, `planMode` =
  teal, `autoAccept` = pink, `bashBorder` / `fastMode` = peach, subagent and
  ultrathink colours = the same-named accents.
- **Contrast is checked**: text ≥ 7:1, `inactive` ≥ 3.5, every accent that
  marks something ≥ 3, `promptBorder` ≥ 2, each against its own scheme's bg.
  `--check` fails on that or on a committed file that differs from what the
  generator writes; the smoke test runs it.
- **In a detached tmux Claude Code drew 256 colours**, `COLORTERM=truecolor`
  and `FORCE_COLOR=3` included (outside tmux the same run drew the exact
  hex), so each colour may be quantised in tmux. Not measured with a real
  client attached through `.tmux.conf`'s `terminal-overrides
  ",xterm-256color:RGB"`; the palettes still read either way.
- Terminal only: the desktop and mobile apps take a theme from a plugin mod
  (`$.theme.set`), a different format, not done here.

## Claude Code sidebar mod (`claude/mods/sd-sidebar`)

A Claude Code **mod** (a plugin whose `hooks/register.tsx` hooks the
engine's events and render sites; Claude Code 2.1.353's mod API, written
from its bundled `plugin-authoring` skill and checked against a real
session in tmux). It draws a pane, `SD`, beside the conversation with what
the status line has no room for:

- **Art**: `SD` in six rows of block letters (`ART`), one theme colour a
  row (`ART_COLORS`: autoAccept, claude, permission, suggestion, remember,
  planMode), so it follows `/theme`. Left out under 30 columns and inline.
- **Header**: model (`Opus 5.5`), effort, the session's state (`◐` and this
  turn's stopwatch while busy, `■` and what it waits for, `○ idle`), then
  this turn's cost, else the last turn's time and cost, else the session's
  age.
- **Gauges**: context, the 5-hour and 7-day limits as bars coloured by
  level (60% warning, 80% error), the reset countdown past 70%, the session's
  cost, and a **Compact now** button at 80% context (`$.session.compact()`).
  Context is of the **auto-compact window**, as the status line's
  `used_percentage` is: `$.session.usage()`'s `context.percent` is of the
  model's whole window, which read 13% beside the status line's 33%. So the
  mod asks `usage({ breakdown: 'summary' })` (a local estimate, no request)
  at start and when the model changes, and divides by its
  `breakdown.rawMaxTokens` (`toGauges`); the line reads `42% 84k/200k`.
  Checked: with `CLAUDE_CODE_AUTO_COMPACT_WINDOW=400000` both said 4%.
- **Agents**: `$.agent.list()` as a tree (`parentId`), the working ones first
  and oldest first, five finished ones newest first and "+N earlier". A
  working agent's current step (its `label`) is a dim `│` line under it.
  Enter or a click opens a row: description, model, tokens, age and a **View
  transcript** button (`$.ui.view({ agentId })`). `agent.list()` keeps a
  finished subagent only until the engine drops its task, which left "No
  agents yet." after every turn, so the mod keeps each row it has seen
  (`mergeAgents`, 100 at most, the oldest finished go first); one dropped
  while still marked active takes the status `agent.report` gave it
  (`completed`, `failed`, `stopped` → killed), else completed.
- **Tasks**: the list Claude keeps with TaskCreate / TaskUpdate, read from
  `${CLAUDE_CONFIG_DIR:-~/.claude}/tasks/<sessionId>/*.json` (the same files
  sd-side reads, with the same rule for where the current list starts,
  ported as `listStart`) and kept current between reads from the TaskCreate /
  TaskUpdate calls themselves (`tool.call`). Past 8 the finished head folds
  to one line. Enter opens a task: its description.
- **Git** in the prompts' marks (`^1 *2 ?1` …) and `+added -deleted`
  against HEAD, and **files** edited this session (Edit / Write /
  NotebookEdit calls), newest first; Enter on one types `@path ` into the
  prompt.

Toggled by **`ctrl+x s`** (`ui.key`) or **`/side`** (`open`, `close`, no word
toggles). It opens at start unless it was closed last time (`$.store`, kept
across sessions). Three more hooks: while the sidebar is open the status line
keeps only its first row (the second is what the sidebar shows); with it
closed, a band above the prompt says when context or the 5-hour limit passes
80% (Compact now / Hide, hidden until the next 5% step); and **replies keep
to 110 columns** on a terminal wider than that.

**Keys in the pane.** `ctrl+x tab` (the engine's `abovePrompt:focus`) or a
click gives the pane the keyboard, and Esc gives it back. The engine moves
the focus ring itself with ↓ / ↑ and Tab, presses with Enter, scrolls with
PgUp / PgDn / Home / End and resizes with `ctrl+x ←` / `→`. A `ui.key` hook
on `{ component: 'Pane', requestId }` adds `j` / `k`, passed on as the
engine's own `pane:scrollDown` / `pane:scrollUp` (`next({ ...e, action })`,
so they move exactly as ↓ / ↑); `g` / `G`, the first and last row
(`$.ui.focus` on a key the last render left in `live.ring`, else
`pane:top` / `pane:bottom`); `a` / `t` / `f`, the first row of the agents,
tasks or files (`live.sections`; a toast when there is none); and `?`, a
card with every key (`helpKeys(toggleKey)`, then `HELP_ROWS`: what Enter
does on each kind of row) in place of the sections. While it is up `?`,
`q` and Esc close it and any other letter is kept. The mapping is the pure
`paneKey()`. The footer is a `? keys` button and what to press next, which
follows `e.props.isFocused`.

**The look** (`look`: `neon`, `theme`, `plain`). Each section — session
(model and effort as its title, the state and turn cost, the gauges), git
(the branch as its title), agents, tasks, files, and the key card's two —
is a `borderStyle="round"` frame in its own colour with its title a filled
pill on the top border, after prismantis's bubbles and the nvim config's
neon popups. `neon` is the cyberdream palette (`NEON` in `hooks/model.ts`:
sky, orange, magenta, green, yellow, blue, purple), titles in its dark
`#16181a`; `theme` the same frames in `/theme` keys (`THEMED`: remember,
bashBorder, autoAccept, success, warning, suggestion, claude), titles in
`inverseText`; `plain` the unframed headings, as before. Under 30 columns
it is always plain. An empty agents or tasks list is the frame alone, "none
yet" / "none" on its border. `frameTitle` fits a title to the border (the
extra goes first) and `taskLine` cuts a task row to the frame, since the
engine does not cut a row inside a `Button`. Two engine facts the title
rests on, both found in tmux:

- **A `position="absolute"` Box paints over what comes before it**, never
  after: as a frame's first child its rows painted over the title.
- **A bordered Box clips its children to inside the border**, so a title
  at `top={-1}` inside the frame never shows. The title is therefore a
  sibling AFTER the frame, in a plain wrapper Box, at `top={0} left={2}`:
  `╭─ AGENTS  2 working ─…╮`.

Options (`userConfig`, shown in `/config` as "Toggle key · sd-sidebar",
"Reply width", "Sidebar width", "Open at start", "Look", and stored under
settings.json's `pluginConfigs["sd-sidebar"]`): `toggleKey` (`ctrl+x s`),
`proseWidth` (110; 0 turns it off), `width` (44, the dock's columns),
`autoOpen` (true), `look` (`neon`; a string, since `userConfig` takes no
`enum` — the validator refuses one — and anything else reads as neon). One
session can try a look with `claude --settings
'{"pluginConfigs":{"sd-sidebar":{"options":{"look":"plain"}}}}'`.

**Loading.** `install.sh` (`ensure_claude_mods`) adds every `claude/mods/*`
folder to `env.CLAUDE_CODE_PLUGIN_DIRS` in `~/.claude/settings.json`: Claude
Code reads plugin folders from `--plugin-dir` or from that variable, in the
process environment or that file's `env` block (never a project's settings).
The mods load in place, so a pull reaches them and an interactive session
reloads a mod when its files change. Other folders in the list are kept; an
entry ending in `/claude/mods/<one of ours>` from elsewhere (a checkout that
moved) is replaced; `~/…` when the checkout is under `$HOME`; jq, else
python3; `--no-claude-settings` skips it. `getdotfiles` names a mod the list
does not have (a pull brought it), matched by name.

Facts it rests on, each found the hard way:

- **A chord Claude Code binds never reaches a mod**, in any context: the
  first default was `ctrl+x d`, which is the permission prompt's "deny
  blocked command", so the hook heard nothing, at the prompt or anywhere.
  A chord that ends in a letter and that nothing binds arrives as one `key`,
  spelled whole (`ctrl+x s`). Claude Code's own table binds `ctrl+x` with b,
  a, r, y, o, d, p, m, h and x somewhere; s, e, i, l, v and g were checked
  to arrive. A new `toggleKey` must be a free one.
- **Fullscreen vs. the main screen.** In fullscreen (the default under
  tmux too, in 2.1.353) the pane docks on the right; the engine refuses an
  open nobody asked for on a terminal under 144 columns, so "open at start"
  is quietly skipped on a narrow one. With `CLAUDE_CODE_NO_FLICKER=0` it
  sits inline above the prompt, in three columns from 90 columns up. Under
  30 columns every section is one line.
- **Reply width is padding, not width**: a `Box` with `width` around the
  engine's own `AssistantMessage` node is refused ("engine node under a Box
  with prop width"), so it is `paddingRight = columns - (110 + 2)` (the 2 is
  the reply's `● ` gutter). A reply holding a fenced code line or a table
  wider than 110 keeps the whole width (`needsFullWidth`), since one render
  hook sees the reply as one node and a wrapped table is unreadable. A
  table is measured **as drawn** (`tableWidth`: each column at its widest
  cell, a space either side and a rule between — the engine and prismantis
  box it alike), since its markdown can fit when the box does not. Checked
  by resuming a hand-made transcript: prose lines end at 112, a 140-column
  code line's reply runs full width.
- **A mod that draws the reply itself** (prismantis, see `## prismantis`)
  lays it out for `e.viewport`, and **`next()` may not change the
  viewport** ("next() passed an argument with a changed viewport (the
  envelope is the engine's …)": the hook is skipped), so it cannot be told
  the padded width, and padding squeezed its 117-column table into 110
  with every row broken. Instead the hook reads `next.trace` after
  `await next(e)`: it ends short of the `engine` entry when a link beneath
  answered itself (`drawnByMod`), and then `modNeedsFullWidth` decides — a
  mermaid fence always keeps the width (its picture is laid out to the
  viewport), the rest is measured 2 columns tighter for the mod's frame.
  Prose-only replies stay padded, bubble and all. **Which mod is outer
  matters**, and was checked rather than read: with prismantis installed
  from its marketplace and sd-sidebar from `CLAUDE_CODE_PLUGIN_DIRS`,
  sd-sidebar is outer. Both in that variable, the first listed is outer;
  prismantis first never calls `next` for a reply it draws, so the 110
  limit is lost. Don't list prismantis there.
- **`$` may only be passed to a function declared at the top level of the
  file** (or imported from the mod's own files); `claude plugin validate`
  refuses anything else, which is why every helper taking `$` and the state
  they share (`live`, `dirty`, `taskCache`, `config`) are module-level.
  Observer hooks end in `.catch((_$, e, next) => next(e))`, as the validator
  asks of a hook that could gate.
- **`h` is the JSX factory** (a global): a local variable named `h` breaks
  every element in its scope ("h is not a function"). The header's state is
  `hd`.
- **A letter the pane does not take goes to the prompt**: with the pane
  focused, a printable key no hook keeps leaves the pane and is typed into
  the prompt, so a stray Enter after it sends a prompt. A `ui.key` hook
  that returns `{}` without calling `next` keeps the key, and the pane keeps
  the keyboard; that is what the card's swallowed letters are.
- **The test kit cannot raise `ui.key`** and has no `$.state`, so the keys
  are tested as `paneKey()` and the card through its footer button; the
  keys themselves were checked in tmux.
- The engine draws nothing the mod does not ask for: one `$.clock.every`
  (1 s) does all the polling, and only while the pane shows. Agents every
  2 s and tasks every 5 s while an agent works; git (`--no-optional-locks`,
  fsmonitor off, 4 s timeout) after a Bash call or an edit, at most every
  3 s, and every 20 s; the ages redraw each second during a turn and every
  15 s otherwise.

**Checks.** `claude plugin validate claude/mods/sd-sidebar` and
`claude plugin test claude/mods/sd-sidebar` (35 tests: `tests/model.test.ts`
for the pure parts in `hooks/model.ts`, `tests/sidebar.test.tsx` mounting the
pane, band, status line and reply under the test kit's stubbed engine); the
smoke test runs both where `claude` is installed. Claude Code writes its type
declarations into `.claude-plugin/types/` (gitignored) whenever it loads the
mod, and the mod's `tsconfig.json` extends the one it writes there, so
`npx tsc -p claude/mods/sd-sidebar` type-checks it after one load. The
state's shape is declared in `types/index.d.ts` (`PluginState`).

## prismantis (`claude/prismantis`)

[prismantis](https://github.com/NahumLitvin/prismantis) (MIT) is a Claude
Code mod that redraws the transcript — mermaid diagrams as pictures, tables
and code in colour, prompts and replies as chat bubbles, 18 themes — and
it is **not ours**: it is a marketplace plugin, fetched and pinned like
Power Tools, never vendored. Unlike them it needs no patch, so Claude
Code's own plugin manager keeps it (`plugins/cache/prismantis/…` in the
config dir). `claude/prismantis` (POSIX sh) is the whole of the support:

- `install` (the default): where prismantis is not installed, `claude
  plugin marketplace add 'NahumLitvin/prismantis#<PIN>' --scope user`, then
  `claude plugin install prismantis@prismantis --scope user`. Installed,
  on or off, it is left as it is, so **an installer run never turns back
  on one the person turned off**. Needs Claude Code 2.1.287+ (checked from
  `claude --version`); no `claude`, it says so and exits 0.
- `on` / `off`: `claude plugin enable` / `disable` (user scope), which
  sets `enabledPlugins["prismantis@prismantis"]` in settings.json. New
  sessions follow; an open one needs **`/reload-plugins`** (checked: there
  is no `/reload`). `/plugin` in a session does the same; for one session
  only, `claude --settings '{"enabledPlugins":{"prismantis@prismantis":false}}'`
  (checked). prismantis's own `enabled` option (`/config`) is a third way.
- `status`; `update` moves the pin; `remove` uninstalls it and its
  marketplace. The shell has a `prismantis` function for the script
  (`shell/aliases.sh`).
- The tool installers run it (`install_prismantis`, `--skip-prismantis`),
  only where `claude` is on PATH. `./install.sh` and `getdotfiles` never
  do: it fetches.

Facts it rests on, each checked against a scratch `CLAUDE_CONFIG_DIR`:

- **The pin is the marketplace's `ref`**: the release tag's own
  `marketplace.json` points at a release archive pinned by sha256. Claude
  Code reports the archive's version, which runs one behind the tag
  (`v0.55.1` installs `0.55.0`, `v0.54.0` `0.53.1`).
- **Declaring it is not installing it**: a settings.json with only
  `extraKnownMarketplaces` + `enabledPlugins` (what `marketplace add` and
  `install` write) installs nothing, not even through `claude plugin
  list`; hence the CLI calls.
- **Removing the marketplace uninstalls the plugin**, and `marketplace
  add` refuses a source that differs from the settings entry ("its source
  doesn't match its extraKnownMarketplaces entry"). So `update` edits the
  entry's `ref` to PIN (jq, else python3, written back with `cat` so a
  linked settings.json stays a link), adds the marketplace again (it now
  matches), then `claude plugin update`. On or off survives it.
- `claude plugin list --json` prints one key per line, so the state is
  read with awk, no jq needed.
- Its `diagramHints` option (on by default) adds about 630 tokens to every
  prompt; left at prismantis's default, and the README says where to turn
  it off.
- How it sits with sd-sidebar's 110-column replies: see **A mod that draws
  the reply itself** under `## Claude Code sidebar mod`.

## sd-radio (`bin/sd-radio`)

Music in the background while you work: `sd-radio play [NAME|URL]`,
`play PLAYLIST TRACK`, `toggle`, `next` / `prev`, `shuffle [on|off]`,
`stop`, `volume [+N|-N|N]`, `now [--tmux]`, `status`, `list` (an fzf picker
on a terminal), `search WORDS`, `tracks`, `items`, `ui` (the player), `-h`.
POSIX sh (dash, macOS `/bin/sh`), on PATH through
`shell/env.sh`'s `bin/`. It starts **mpv** detached and talks to it over
mpv's JSON IPC socket, so the music keeps playing when the terminal, the
tmux popup or herdr's command shell that started it is gone. mpv and yt-dlp
come from the tool installers' `--with-radio` (see `## Installation`);
without mpv it prints the platform's install line and exits 1.

**Stations** come from two files, one `NAME URL` a line, `#` comments, under
three headings that say what a link is: **`[radio]`** (a stream),
**`[playlists]`**, **`[songs]`** (one song). The heading decides, not the
link, so a service whose links look like nothing we know needs no code; a
line above any heading is sorted by its link (`guess` in `AWK_LIB`), which is
what keeps an older private file working, and a heading that is not one of
the three is named on stderr with its file and line (`list` and the players
show it) and its links are guessed.
**Public**: `radio/stations` in the repo — every machine has it, and so
does anyone, since the repo is public on GitHub, so nothing personal:
radio streams (Radio Swiss Jazz, SomaFM's Sonic Universe and Groove Salad)
and public YouTube playlists and songs, without YouTube's `&si=` share
token, which ties a link to whoever shared it (the smoke test checks). A
song's link also loses its `&list=` / `&index=`, so it is that song alone;
the playlist is a line of its own. sd-radio
finds it from its own place, `../radio/stations` (following a link to the
script; `cd … && pwd -P` resolves the tmux and herdr config links it is
called through), so a pull reaches it and nothing is linked;
`SD_RADIO_PUBLIC` names another file, empty for none. **Private**:
`${XDG_CONFIG_HOME:-~/.config}/sd-radio/stations`, per machine and never in
git — personal YouTube Music playlists, a work-only list. The first use
writes it with comments and the empty headings (and the three streams only
when there is no public list). Merged by one awk (`station_lines`, `NAME URL
SOURCE KIND`): by kind, then the public ones in their order, then the private
ones; a private name the public list has plays its own URL in that place (the
same URL stays public), and `-NAME` alone hides that public one on this
machine. `list` puts `  private` after a private one, which the terminal
player and the Herdr app's show as a tag. A private file exactly as an older
sd-radio wrote it (its `cksum`, `OLD_STATIONS`: the one with the three
streams, and the one without headings) is written again the new way. `play
NAME` takes the exact name, else the one station whose name contains it
(two matches is an error, not a guess); `play` alone, and `toggle` with
nothing playing, start the first station, a `[radio]` one; a URL or a file
path plays as given. `volume` takes 0-100, `+N` / `-N` from where
it is, and alone prints it; the player writes it to `volume` in the
runtime dir, and the next player starts at it (`--volume`), so a station
change keeps it.

**What follows a song.** All of `[songs]` is one queue: starting one writes
them to `queue.m3u` (and `queue.names`, NAME URL, for the status script) in
the runtime dir and mpv plays that from the one asked for (`--playlist=`,
`--playlist-start=`), round and round (`--loop-playlist=inf`), so the state's
`station` follows from song to song; `coltrane-12h` is last there for that
reason. A playlist goes round too: by its link, which yt-dlp expands
(`yes-playlist` has to be set: mpv's hook passes `--no-playlist` otherwise),
or, from one of its songs (`play NAME TRACK`, a number or a URL), as the same
kind of queue from the songs read before. `next` / `prev` step through
either; on a stream, where mpv answers that there is no next entry, they go to
the next / previous `[radio]` station only. mpv 0.37 skips an entry that does
not play, and stops when none does, so a dead list cannot spin.

**Shuffle** (`shuffle`, `z` in the players) is on or off for all lists, kept
in `shuffle` in the runtime dir for the next player like the volume; a
running one hears it as a script-message and the Lua script does it:
`playlist-shuffle`, then the current song moved to the front, so it goes on
and every other one follows, and `playlist-unshuffle` for the order back. A
playlist's link is one entry until yt-dlp has read it, so the script mixes at
the first `start-file` with more than one, and one started from its top (not
from a song) then starts anywhere.

**The songs in the playlists** (`tracks`): `yt-dlp --flat-playlist` lists
each playlist's titles and URLs into `${XDG_CACHE_HOME:-~/.cache}/sd-radio/
<url>.tracks`, `TITLE<TAB>URL` a line, private and deleted videos left out.
Only a player that opens runs it, for the playlists last read over a day ago
(`--all`: every one), one run at a time (`lock/`, a folder with fixed file
names, taken over when its pid is gone or after an hour), and a playlist that
cannot be read keeps the songs it had. The same run then asks for the
**titles of your own songs**, `songs.titles` beside them: only those that no
playlist names and that have none yet, once and for good, a yt-dlp per song
(a few seconds each on YouTube) so that each shows as it comes and a run cut
short keeps them. A song that cannot be read is named (`could not read NAME: …`)
and asked for again next time: what yt-dlp cannot read, mpv cannot play.
**`items`** is all there is to play for
the players, tab separated, `KIND NAME URL SOURCE TITLE N`: the stations (N
the number in the list, for a playlist how many songs), then a `track` line
per song of a playlist; an own song has its title from a playlist it is in
too, else from `songs.titles`. **`item_filter`** is the search over it: every word must match,
the ones in the name or title first, then the songs of a playlist whose name
has them. radio-data.js's `filterItems` is the same rule for the app, and the
smoke test compares the two; change both.

**YouTube** goes through mpv's ytdl hook, so it needs yt-dlp (checked
before anything is stopped: a link it cannot play leaves the music that is
on). `SD_RADIO_COOKIES_BROWSER=chrome` (or safari, firefox) adds
`--ytdl-raw-options-append=cookies-from-browser=chrome`: yt-dlp reads
that browser's YouTube login itself, at each play. **Caveat:** yt-dlp is a
third-party YouTube client, which Google does not allow and may act on, so
use a browser (or profile) signed in **only** to the personal account you
mean. Nothing names an account, and no cookie file is ever written. yt-dlp
needs a JavaScript runtime for YouTube; it finds deno itself, and node only
when told, so with no deno and a node, sd-radio adds `js-runtimes=node`.

**Where audio plays**: on the machine that runs the script. A tmux or herdr
key runs it where that tmux / herdr runs (in an ssh session, the remote
box); Rex runs its actions on the Mac even for a remote session; the
Herdr app's key runs it on this computer.

**`now` is for status bars**, so it is fast and silent: shell builtins
only, about 1.5 ms under dash, and nothing on stdout with exit 1 when
nothing plays (herdr clears a failed tab-bar entry; tmux draws nothing).
That works because the player writes the line, not `now`: each play writes
`status.lua` into the runtime dir and hands it to mpv (`--script`, options
via `--script-opts-append`, one `key=value` each), and the script rewrites
`now` and `now.tmux` (every `#` doubled, a trailing space) whenever the
title or pause state changes, and removes them when mpv quits. The line is
a Nerd Font music / pause glyph and the title: the stream's `icy-title`
(its first ` - ` an en dash), else mpv's media title, else the station
name, cut to `SD_RADIO_WIDTH` (40) columns with `…`, CJK and emoji counted
as two. The same script writes `state` (`state=playing|paused`, `title`,
`station`, `kind`, `url`, `volume`, `track`, `tracks`, `shuffle`), only when
its text changes, which `status` prints after a `dir=` line (the runtime dir)
— or `state=stopped` and `shuffle`.
`status` changes nothing in the dir (no chmod): the Herdr app watches it,
and a write would wake it again.

**The player** (`sd-radio ui`) is a terminal popup: what plays, the station,
paused, volume, n/total, shuffle; then three tabs, **Radio**, **Playlists**
and **Songs** (your own, then every song inside the playlists), each with its
count (`›` the selection, 1-9, `●` the one playing). It opens on the tab of
what plays. Tab / Shift+Tab, h / l or ← / → change tab; `/` searches all three
as you type (Enter plays and shows it in its tab, Esc back); j / k (↓ / ↑,
Ctrl+n / Ctrl+p), Ctrl+d / Ctrl+u, PgDn / PgUp and g / G move; Enter or 1-9
(of the tab) play. Space play / pause (plays the selection when stopped), n /
p next / previous, z shuffle, s stop, + / - volume by 5, q / Esc closes; the
music goes on. The playlists are read in the background as it opens
("reading the titles…"), their songs appearing as they come. Plain sh:
`stty -icanon min 0 time 10` and one `dd` byte at a time, so it redraws every
second with no key; an ESC reads two more bytes at `time 1` (arrows), and an
EXIT trap gives the terminal back. The lists are `items` in a variable and
one awk draws a screen, so 1,500 songs type and scroll without a lag; that
awk counts columns itself, for awks that see bytes (mawk) and characters
(gawk, macOS). Every action runs the script again, so an error is a line in
the player, never its end. Without a terminal it says so and exits 1.

- **Runtime dir** `${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/sd-radio-$USER`,
  made mode 700 and refused if it is a link or not ours (it may be in
  /tmp). It holds the socket, `pid`, the `now` files, `station` and
  `mpv.log`; a player that dies at once reports the log's last line.
- **IPC client**: socat, else perl's `IO::Socket::UNIX` (a Mac has perl
  and nc but no socat), else nc (`-N` where its help lists it, else `-w
  1`, which waits out the timeout); `SD_RADIO_IPC` forces one. A command
  counts only when mpv answers `"error":"success"`; a socket nobody answers
  is a dead player and is cleaned up — mpv leaves its socket file behind.
- **Alive** = the pid file's process exists and, on Linux, `/proc/<pid>/stat`
  (read with builtins) does not say zombie: `kill -0` succeeds on one, and
  a detached player is adopted by init, which in a container may reap it
  late. Without that check every `stop` waited its full 2 s here, and a
  killed player still showed in `now`. macOS has no /proc; launchd reaps
  at once.
- **Detached** with `setsid`, else perl's `POSIX::setsid` (macOS), else
  nohup. `stop` asks mpv to quit, waits up to 2 s, then TERMs it.
- **PATH**: an app started from the Dock, or herdr's command shell, may
  have a bare PATH, so it adds `/opt/homebrew/bin`, `/usr/local/bin` and
  `~/.local/bin`.
- **Stations checked by hand**: Radio Swiss Jazz moved to
  `stream.srg-ssr.ch/srgssr/rsj/mp3/128`; SomaFM answers 403 to curl's
  user agent but plays in mpv. Played end to end against mpv 0.37 on Linux.

**Keys** — the same toggle everywhere, plus the line in the status bars:
tmux `prefix M-m` (`run-shell -b`; a failure shows in `display-message`)
and `#(… now --tmux)` in mauve before the clock pill, through
`~/.config/tmux/scripts/../../bin`, the scripts link (tmux runs `#()` only
for an attached client, at `status-interval`); herdr `prefix+alt+m` and a
`tab_bar_right` command entry every 5 s, through the config link as
getdotfiles does; the Herdr app `prefix+alt+m` (sd-prefix's `radio`, a
toast with what it said); Rex `prefix+alt+m` (`sd_radio`, "SD: Radio play
/ pause"). **`prefix Alt+p` is the player** in all four: tmux
`display-popup -E` (76x26, or 95% of a smaller client: tmux opens nothing,
and says nothing, for a popup larger than the terminal; it takes M-p from
tmux's default "previous window with an alert"), herdr a `popup` command at 60% (percentages, which
every herdr takes), Rex `sd_radio_player` ("SD: Radio player", a layer),
the Herdr app its own (below). Each cheatsheet has a RADIO block.

**In the Herdr app** the player is sd-side a fourth time, `props {role:
"radio"}`, a popup from sd-prefix's `player` (580x580): a card with what
plays and the station, ⏮ ⏯ ⏭ ■, shuffle (tinted when on) and a volume bar
with − / + buttons, then the tabs, a search field and the lines (a private
one tagged), a click plays one; the terminal player's keys, all in `key()`,
which leaves letters to the search field while it has the keyboard. It draws
200 rows and more as the selection gets there. On opening it reads `items`,
then runs `tracks` (5 min at most) and reads `items` again every 2 s until it
ends, the selection staying on its line. At the bottom
of the sidebar, under the Tasks panel, a line `♪ Artist – Title` while
music is on (nothing when stopped): ⏯ on it, ⏮ ⏭ on hover, a click opens
the player. Both run the `bin/sd-radio` of the checkout sd-side is linked
from (`readlink` of the mod in the app home), on this computer. **Nothing
polls**: they read `status` once, then `watchFolder` the runtime dir it
names and read again only when `state` or `pid` changes (150 ms after, as
the file is renamed into place); the result is `shared("sd-radio.state")`.
`radio-data.js` is the pure part (`parseStatus`, `parseItems`,
`filterItems`, `isPlaying`, `where`, `titleOf`), which the smoke test runs
under node against what the script prints, and
`tests/herdr-app/sd-side-radio.mjs` drives the player itself with stand-ins
for the app's modules. The icons are Lucide strokes in `mods/sd-side/`.

**Not done, on purpose**: Spotify and Apple Music (their streams are
copy-protected; possible later through spotify_player's Spotify Connect,
or AppleScript to Music.app), searching all of YouTube, and remote control
from a phone.

## Critical tmux format rule

**Never use `#[fg=color,bg=color]` multi-attribute style tags inside `#{?cond,true,false}`
ternary expressions.** The comma inside the brackets terminates the ternary arm — the parser
sees it as the next argument. Use separate sequential `#[fg=...]#[bg=...]` tags instead.

## Shell (bash + zsh) / git

bash and zsh are **one setup with two front ends**. Everything they share is
written once, to the subset both run identically (no arrays; no `local path`,
`status` or `prompt`, which are zsh specials; substring offsets spelled
`${v:$i:1}`), and sourced by both:

| file | what |
|---|---|
| `shell/env.sh` | `SD_OS`, PATH (Homebrew on macOS, `~/.local/bin`, the repo's `bin/`), `EDITOR`/`VISUAL` (first of nvim / vim / vi installed), `RIPGREP_CONFIG_PATH`, `PAGER` — every shell, interactive or not; prints nothing |
| `shell/theme.sh` | the seven palettes, and the helpers that make bat + fzf follow the active scheme |
| `shell/prompt.sh` | the prompt engine: cached async git segment, compact path (the last two directories, `…/dir3/dir4`; `SD_PROMPT_PATH_DIRS` / `_LEAD_DIRS` / `_MARKER`, read at every prompt and never assigned at source time, so `source ~/.bashrc` applies a new default), the sd / tc / minimal / maximus layouts |
| `shell/aliases.sh` | every alias and cheatsheet command |
| `fzf/fzf.sh` | fzf colours, layout, previews, the `FZF CHEATSHEET`, fzf-git.sh |

The entry points are `bash/.bash_rc` and `zsh/.zshrc`. What stays per-shell is
only what is tied to the line editor (readline `bind` vs zle widgets) or the
prompt syntax: `.bash_aliases` / `.zsh_aliases` (the vi-mode commands),
`.bash_prompt*` / `.zsh_prompt` (escape tokens, the hook, the three commands),
`fzf.bash` / `fzf.zsh` (the Ctrl+R widget). `.zshrc` also makes zsh behave like
the bash it replaces: `bindkey -e` explicitly (zsh picks vi mode by itself when
`$EDITOR` contains "vi", and nvim-zsh exports `EDITOR=nvim`),
`interactive_comments` + `no_nomatch`, Home/End/Delete keys, bash's history
model (`INC_APPEND_HISTORY`, no `SHARE_HISTORY`), then `compinit -i` with
Homebrew's site-functions on fpath, zsh-abbrev-alias, and
zsh-autosuggestions + zsh-syntax-highlighting (the latter **last** — it wraps
every widget that exists when it loads), each found in sd-tools, Homebrew or
the distro path, each optional. **Parity is tested, not hoped for**:
`tests/prompt-parity.sh` renders all 350 prompt × scheme × repo-state
combinations, plus prompt-maximus at six widths and prompt-zen at four, in
both shells and requires byte-identical output (prompt-zen's right side on a
line of its own, bash's column checked against its width) — and fails if
either one ever executes the fixture's malicious branch name
(`$(touch PWNED)` / `%n` / backticks).

- `shell/aliases.sh` — the shared aliases, including `tmux-cs` (print tmux
  cheatsheet), `git-cs` (print git aliases), `getdotfiles` (pull this repo);
  the cheatsheet one-liners stick to POSIX classes and BSD-safe sed (see
  `## macOS`). Each `abbrev-alias` entry expands on space where the plugin is
  loaded and is a plain alias otherwise. `bash/.bash_aliases` adds
  `nvim-bash` / `emacs-bash`: per-shell vi editing mode (nvim as `$EDITOR`,
  live I/N mode pill at the start of the prompt's last line via readline's
  show-mode-in-prompt — the only mechanism that updates on Esc/i mid-edit)
  and its undo. The active prompt is left as-is: the pill works on all five
  prompts, recolored to the active scheme's green/mauve roles —
  `__nvim_bash_rebind` reads the `__tc_fg_*` / `__sd_c_*` vars and
  the prompt commands call it after scheme switches (a no-op
  unless the shell is in vi mode). zsh's twin is `nvim-zsh` / `emacs-zsh` in
  `zsh/.zsh_aliases` — a `keymap-select` hook (`add-zle-hook-widget`)
  rebuilds and redraws the prompt, since zsh has no show-mode-in-prompt — and `nvim-bash` works there
  too, for the muscle memory
- `bash/.bash_prompt` / `.bash_prompt_tc` / `.bash_prompt_minimal` /
  `.bash_prompt_maximus` / `.bash_prompt_zen` (zsh: all five in
  `zsh/.zsh_prompt`) — five prompt styles, switched with the `prompt-sd` /
  `prompt-tc` / `prompt-minimal` / `prompt-maximus` / `prompt-zen` shell
  functions. All take an optional color-scheme
  argument (`-h` lists them: default, catppuccin, monokai-pro, tokyonight,
  material, kanagawa, cyberdream — palettes mirroring the nvim colorschemes).
  Switching a scheme also re-themes the rest of the shell: a matching
  **BAT_THEME** is exported (`__sd_apply_bat_theme` in `shell/theme.sh`, called
  from both scheme setters), so bat, the fzf Ctrl+T / fzf-git previews, and
  delta follow the prompt scheme; and the **fzf chrome** is recolored
  (`__sd_apply_fzf_colors` — recomposes FZF_DEFAULT_OPTS from fzf.sh's
  layout half + a per-scheme color block; no-op if fzf.sh wasn't sourced,
  and default/catppuccin/unknown schemes fall back to the mocha block).
  Both helpers run only at scheme-switch time — zero per-prompt cost. The .tmTheme files are installed by the Linux and macOS installers
  (`install_bat_themes`, commit-pinned into `$(bat --config-dir)/themes` +
  `bat cache --build`); a missing file — and the `default` scheme — falls back
  to bat's built-in `ansi` (follows the terminal palette), and monokai-pro
  maps to the built-in "Monokai Extended" (no free Monokai Pro tmTheme
  exists).
  The minimal prompt (`user ~/path [branch|flags] ❯`, green/red ❯ by exit
  status) borrows everything from `shell/prompt.sh` — the `__sd_c_*` palette
  (schemes shared with prompt-sd), compact-path builder, and cached async git
  segment — and supports the nvim-bash vi mode pill.
  **prompt-zen** is the smallest, with no user, host or directory: `+2 *3 ?1 ❯`
  on the left (file counts: staged, modified, untracked, `!` conflicted) and
  the branch with `^ahead vbehind` at the right edge, in prompt-sd's palette;
  outside a repository it is the `❯` alone.
  The counts are a third line of the same async git cache (`__sd_git_parse_status`
  writes `staged modified untracked conflicted ahead behind`; a cache an older
  prompt.sh wrote has no such line and is refreshed at once), so it runs no
  git of its own. `__zen_build_prompt` puts the left side in
  `__sd_prompt_value` and the right in `__sd_prompt_rvalue` with its width
  **counted** (the branch glyph is one column though three bytes in the C
  locale). zsh draws the right side as `RPROMPT` (`__sd_rprompt_ours`, so
  leaving zen clears only its own); bash has no right prompt, so it rides at
  the **start** of PS1 as one zero-width `\[ESC7 CSI<col>G … ESC8\]` block
  — absolute column, so readline's vi pill in front moves nothing, with the
  colours' own `\[ \]` stripped since readline does not nest them. Where
  bash differs: typed text that reaches the branch draws over it (zsh hides
  it). Too narrow for both sides, or `$COLUMNS` unknown, and the branch moves
  to the front of the left side (`main ^1 +2 ❯`) — decided in shared code,
  so both shells agree.
  **prompt-maximus** is prompt-tc's capsules (palettes via `__tc_set_scheme`,
  git via `__tc_git_segment`, ❯ via `__tc_prompt_char`) over three lines —
  user@host · OS + version · kernel · shell + version / arch · CPU model ·
  cores (`6P+6E` on Apple Silicon) · RAM / time · history · dir · git. The
  machine cannot change while a shell is open, so `__max_collect` reads it
  **once**, on the first prompt maximus draws, and every prompt after only
  joins saved strings (~0.9 ms vs prompt-tc's ~0.6 ms in bash): Linux reads
  `/etc/os-release`, `/proc/meminfo` and the first 40 lines of `/proc/cpuinfo`
  with the shell's own `read` (lscpu only on Arm, which has no `model name`),
  macOS asks `sw_vers` and `sysctl` — the Apple Silicon core split in a
  `sysctl` call of its own, since an Intel Mac lacks those keys and a missing
  key drops its output line. Every field is optional: an empty one leaves its
  pill out. The shell's version comes from `$BASH_VERSION`/`$ZSH_VERSION`,
  never `$SHELL`. In a narrow window (`__max_fit`, arithmetic on `$COLUMNS`)
  each line gives up only what shortens it: line 1 the kernel, then the OS
  version; line 2 the CPU model; line 3 the history number. Its width
  estimate uses `$USER`, not `\u`/`%n`, so bash and zsh decide alike. The
  OS logos are `__tc_OS_*` in `shell/theme.sh` (Ubuntu, Debian, Fedora,
  CentOS, RHEL/Rocky/Alma, SUSE/SLES, Arch, Alpine, Mint, Gentoo, Manjaro,
  NixOS, Raspbian, Apple, FreeBSD, Android/Termux, else Tux). The parity
  renderers call `__max_collect` themselves and pin only the shell version,
  so what each shell COLLECTED is compared too.
  They are functions, not aliases — bash-abbrev-alias's
  space-key expansion would swallow arguments, and a function name that
  collides with a live alias alias-expands at parse time (hence `function`
  keyword + scrubbing of stale alias/abbrev/function names on source)
- `fzf/fzf.sh` — fzf config shared by both shells (sourced by `fzf/fzf.bash` /
  `fzf/fzf.zsh` after fzf's own `--bash` / `--zsh` bindings, or the packaged
  key-bindings files on fzf < 0.48; fzf has no config file, it's all `FZF_*`
  env vars): catppuccin mocha colors with the mauve accent +
  peach match-highlight, rounded borders/reverse layout matching the tmux
  popups, fd/rg-backed default command, bat/tree previews for `Ctrl+T`/`Alt+C`,
  tmux-popup pickers via `FZF_TMUX_OPTS`. Its `FZF CHEATSHEET` comment block is
  printed by the `fzf-cs` alias (same sed-extraction pattern as `tmux-cs`).
  **Ctrl+R is a custom widget** (`__sd_fzf_history_file` in `fzf.bash`, a zle
  widget in `fzf.zsh`, each bound after fzf's own so it wins): it searches the
  history FILE (newest-first, deduped), not the in-memory list — paired in bash
  with a per-prompt `history -a` inside
  `__sd_prompt_command`/`__tc_prompt_command` (it must live *inside* them:
  prompt-sd/prompt-tc overwrite PROMPT_COMMAND wholesale, so anything chained
  in .bash_rc would be clobbered), in zsh with `INC_APPEND_HISTORY`. The bash
  widget needs bash 4 (`READLINE_LINE`), so under macOS's 3.2 fzf's own Ctrl+R
  stays. Net effect: Ctrl+R finds every shell's
  commands instantly, while up-arrow/`!N` stay per-shell, never interleaved.
  **fzf-git.sh** (junegunn) is sourced at the end when present — `Ctrl+G
  <key>` pickers (plain key or Ctrl+key both bound) for git objects
  (Files/Branches/Tags/Hashes/Stashes/
  Remotes/refLogs/Worktrees/Each-ref, `Ctrl+G ?` lists them) that paste the
  pick onto the command line. Installed by the tool installers into
  `~/.somyadashora/sd-tools/fzf-git/` (commit-pinned, same pattern as
  abbrev-alias — not vendored). Its `_fzf_git_fzf` wrapper is redefined
  (upstream's documented hook) to size the tmux popup like FZF_TMUX_OPTS and
  drop the hardcoded blue label so the mauve accent wins; it handles bash vi
  mode itself, so it coexists with nvim-bash / nvim-zsh
- `rg/ripgreprc` — ripgrep defaults (rg has no default config location — only
  read because `shell/env.sh` exports `RIPGREP_CONFIG_PATH` pointing here):
  `--smart-case`, an `sv` type (`rg -tsv` = SV/Verilog + `.f` filelists),
  long-line truncation, catppuccin colors (peach match / mauve path). Applies
  to every rg run incl. inside tools; opt out per-run with `--no-config`.
  Its `RG CHEATSHEET` comment block is printed by the `rg-cs` alias
- `git/git-aliases.gitconfig` — git aliases; `install.sh` includes it (and
  `delta.gitconfig`) from `~/.gitconfig`
- `git/delta.gitconfig` — delta pager config (side-by-side, line numbers),
  included the same way. Hyperlinks live in a named `[delta "hyper"]` feature
  that the pager enables only when `less` >= 566 — older less can't pass
  OSC 8 through `-R`, so links would leak as literal `8;;file://…` text
  (stray semicolons) across the diff. Deliberately sets **no** `syntax-theme`:
  delta falls back to `BAT_THEME`, which the prompt schemes export — so diff
  syntax colors follow the active prompt scheme. `core.pager` and
  `interactive.diffFilter` are **fallback-guarded** (`command -v delta … ||
  exec less`/`cat`): on machines without delta (e.g. Termux before
  `pkg install git-delta`, which install-termux-tools.sh now includes)
  `git diff` / `git add -p` still work with plain less/cat instead of dying
  with "cannot run delta"
- `lazygit/config.yml` — lazygit theme (catppuccin mocha, mauve accent — matches
  the nvim accent) + density settings (command log hidden, narrower side panel,
  Nerd Font icons). Font size itself is terminal-owned; lazygit can't set it.
  The nvim `<leader>lg` float opens at full editor size (plugins/lazygit.lua).
  **lazygit writes this file** whenever it finds a key it has renamed or
  moved (`migrateUserConfig` in its `pkg/config/app_config.go`): it
  re-encodes the whole file, which drops the blank lines and the comment
  alignment, and since the file is a link into this repo, that is a change
  in the checkout after the first `lazygit`. So keys live where the newest
  lazygit wants them (`authorColors` under `gui.theme`, since 0.66 — an older
  lazygit ignores it there and colours authors its own way). When it happens
  again, `git diff` on the file shows which key moved.

## Sublime Text

`sublime/` IS Sublime's `Packages/User` (whole-dir symlink — same pattern as
`nvim/`), so edits made in Sublime's settings UI land directly in the repo.
Contents: `Preferences.sublime-settings` (gruvbox theme, Monocyanide scheme,
100-col rulers), `Default (Linux).sublime-keymap` (AlignTab, Terminus, SV
goto-driver/declaration on `alt+a`/`alt+d`), `SystemVerilog.sublime-settings`
(SystemVerilog plugin: completions, `clk`/`rst_n` names, instance prefix),
`Package Control.sublime-settings` (package list — Package Control installs
from it on a fresh machine; no LSP/GitSavvy — language-server and git
workflows live in nvim, not Sublime), Terminus/Makefile settings + a Terminus
python build. Machine-local
files plugins write into `Packages/User` are kept out of git by
`sublime/.gitignore`. Sublime Text itself is not installed by the installers —
only the config is managed here.

## Keyboard (`keyboard/`)

ZMK config for a Parix Sofle MX 58 (2 encoders, nice!nano v2 per half,
wireless). The build target is **`nice_nano@2.0.0/nrf52840/zmk`, not
`nice_nano_v2`** — since Zephyr 4.1 ZMK uses Zephyr board variants (board
`nice_nano`, revision `2.0.0` = the v2, `/zmk` variant), and the old flat name
fails at cmake with "Invalid BOARD" before anything compiles. **Not a dotfile** — `install.sh` ignores it, there is nothing to
symlink. It lives in this repo rather than its own because ZMK's reusable build
workflow takes `config_path` / `build_matrix_path` inputs, so the mandated
`config/` + `build.yaml` structure works fine in a subdirectory.
`.github/workflows/zmk-sofle.yml` calls that workflow and is `paths:`-filtered
to `keyboard/**` — this repo is pushed constantly for nvim work and a
Zephyr build is minutes. ZMK source is **commit-pinned** in `west.yml`
AND in the workflow's `uses:` ref (bump both together) — same rule as the
pinned bat themes / fzf-git installs.

**ZMK Studio cannot import or export keymap files** (planned upstream, not
implemented). It edits the live device over USB. The trap: once Studio saves
anything, `sofle.keymap` is ignored forever until *Restore Stock Settings* is
run from the Studio UI — two sources of truth and the device silently prefers
the other one. This repo is the source of truth; Studio is a scratchpad, and a
change that earns its place gets written back into `sofle.keymap`. Studio also
cannot define combos, tune hold-tap timings, add macros, or create layers
devicetree did not declare, which is most of what this keymap is — two
`status = "reserved"` layers exist so it can at least add one without a
reflash.

Layout: `base` / `nav` (left thumb) / `media` (right thumb) / `adj` (both, via
conditional-layers). The design target is **"the TKL you already know"** — the
user came from a TKL — so base is unshifted QWERTY in TKL positions with TKL's
bottom-row order, NAV keeps the TKL nav island as a 3-wide island (Ins/Home/PgUp
over Del/End/PgDn, in the three rightmost columns, so PgUp sits directly above
PgDn; PrtSc/ScrLk/Pause dropped), NAV's arrows are the TKL **inverted-T** rather
than hjkl (base-layer hjkl are already hjkl for vim; these arrows are for
browsers and dialogs, where the TKL shape is the muscle memory), and MEDIA is
F1-F12 straight across the number row, with brightness/volume/prev-next
up/down pairs in the two columns under F11/F12 (MUTE on `L`, play/pause on `.`). **Six columns per half cannot hold a
TKL's right-side overflow** (`[ ] \` after P, `=` after `-`), so they are
**combos on base** rather than exiles to a held layer. That buys back the two
TKL keys worth most in muscle memory: **BSPC in the top-right corner** (where a
TKL has it) and `-`/`_` right after P — `_` stays a single keypress, which
matters when every SystemVerilog identifier is snake_case. The combos are
`;`+`'` → `[`, `/`+corner → `]`, `L`+`;` → `=`, and `,`+`.` → `\`; Shift
composes for free (`[` and `{` are one HID key). **None of the first three
carries `require-prior-idle-ms`**, and that omission is load-bearing: the guard
makes a combo refuse mid-burst, which would break `]d]d]d` through this repo's
~20 `[x`/`]x` nvim mappings, and `==`/`<=`/`!=`, which is most lines of RTL.
It is safe to drop only because `;'`, `/]` and `l;` are pairs you never
actually type — unlike `,.`/`jk`/`qw`, which keep theirs. The residual risk is
a single-letter variable `l` before a semicolon; that is the pair to change
first. NAV keeps `[ ] \ =` on 9/0/8/- as a fallback; NAV's left half is empty (transparent). NAV+Y / NAV+P are tmux copy mode / paste
macros (`Ctrl+Space` then `[` / `]`), and U / I / O are prefix `k` / `j` /
`z` (previous window / next window / zoom). **NAV+RET is ADJ** via `&mo MEDIA`,
not `&mo ADJ` — ZMK's conditional-layer listener deactivates the then-layer
whenever its if-layers aren't all on, even if a `&mo` turned it on. Don't "fix" any of this by shuffling QWERTY. The two keys between the halves are
the **encoder push-buttons**, not normal keys: easy to hit while turning the
knob, so they only ever get things harmless to fire by accident (mute,
play/pause) — never a typing key.

**GACS home-row mods** (`A`=GUI `S`=Alt `D`=Ctrl `F`=Shift, mirrored) keep the
daily chords layer-free — `Alt+hjkl` (nvim splits and tmux panes as one
seamless space) is a left-hand hold plus a right-hand tap. The `Ctrl+b` prefix
(tmux and herdr) is the **exception**: `b` is a left-half key, so a left
home-row Ctrl and `b` are the same hand and the cross-hand guard refuses the
hold — it types `db`. Press it with either bottom-row corner Ctrl. That is
precisely why `.tmux.conf` keeps **two** prefixes: `Ctrl+Space` is home-row
reachable because Space is a right thumb (and is the both-Spaces combo
outright), so it is `prefix`, with `Ctrl+b` kept as `prefix2`.
Two settings carry that and are the first thing to touch if mods misfire: a
**cross-hand guard** (`hold-trigger-key-positions`, so a same-hand roll like
`sd` types letters) and `require-prior-idle-ms = 150` (no mod mid-burst) —
raise the latter before touching `tapping-term-ms`.

**The bottom-row corners are Ctrl, not Shift**, and that is the other half of
the home-row-mod story rather than a preference. Home-row Ctrl lives on `D`
behind the cross-hand guard, so it can only ever fire with a right-hand key —
which makes every **left-hand** Ctrl chord physically impossible: `<C-d>`/`<C-u>`
scroll, `<C-w>` windows, `<C-r>` redo, `<C-v>` blockwise, `<C-a>`/`<C-x>`
increment, `<C-e>`/`<C-y>`, this config's `<C-g>`/`<C-q>`, and the `Ctrl+b`
prefix above. A guard-free Ctrl in the corner is the fix (swapped: `RCTRL` bottom-left,
`LCTRL` bottom-right); right-hand
Ctrl chords were always fine via the left home-row one. Shift moves down a row
onto the **thumb keys** (second from the outside), which is also where a plain Shift is still
wanted — `require-prior-idle-ms` means the home-row one refuses to fire
mid-burst, so capitals typed at speed need a real key. The right corner is a
plain `&kp LCTRL` — it carried `]` as a mod-tap's tap half until `]` became the
`/`+corner combo, and with no tap half there is nothing to arbitrate and no
tapping-term latency on a modifier. (If a symbol ever returns there, do **not**
use stock `&mt`: its `hold-preferred` default turns a lingered tap into the
modifier. The keymap records the working shape.) Backspace is `&bspc_del`, a
mod-morph giving Delete under Shift, on the right thumb **and** in the TKL
top-right corner. **Thumbs, outside in:** left GUI/Shift/Alt/Space/NAV, right
MEDIA/Shift/BSPC/Space/Enter — Space on both thumbs (nvim leader), NAV
innermost-left and MEDIA outermost-right, still opposite halves for ADJ. Both Shift keys pressed together are a **`&caps_word` combo**: the
SystemVerilog key, since `UVM_INFO`/`SCREAMING_PARAMS` are most of what gets
typed here and caps-word's continue-list already carries `UNDERSCORE`. Both Space thumbs together send `Ctrl+Space`.

**`j`+`k` → Esc and `h`+`j` → Enter are
hardware combos**, not an nvim mapping, so it also escapes in nvim-bash vi mode
and in a bare `vi` on a box you don't control.

**Encoders are per-layer**, and which knob is the good one on a layer is
decided by **which thumb holds that layer**: NAV is a left thumb, so the right
hand is free and the right knob is the comfortable one; MEDIA is a right
thumb, so it is the mirror — the left knob is the comfortable one there.
Getting that backwards is what had brightness on media's busy-hand knob and a
pointless copy of base's volume on its free one.

| layer | left knob | right knob |
|---|---|---|
| base | volume (MUTE on the button beside it) | page scroll — **+Ctrl** = browser tabs, **+Alt** = window switcher |
| nav | pane / split walk (`Alt+l`/`Alt+h`) | tmux window next/prev |
| media | screen brightness | track next/prev (play/pause on the button beside it) |
| adj | volume, page scroll — deliberately still base's, so a knob does the same thing while you fumble for both thumbs |

One rule holds across all of it: **clockwise is "next"**, at four widening
scopes — page, browser tab, OS window, tmux window. NAV's pair displaced
nothing: `Ctrl+Tab` was browser tabs, which `Ctrl` + the base knob already
does, and word-wise cursor is `Ctrl` + NAV's own arrows (its left half is
transparent, so the base home-row mods show through). NAV's left knob sends
the SAME `Alt+l`/`Alt+h` as the seamless navigator, so one knob walks tmux or
herdr panes, nvim splits and toggleterm buffers as a single space.

The right knob there is the one thing that does not spin freely. `&inc_dec_kp`
is `zmk,behavior-sensor-rotate-`**`var`**, which only parameterises `&kp`; a
knob that fires anything else needs the plain zero-cell
`zmk,behavior-sensor-rotate`, which takes two arbitrary bindings — here
`tmux_win`, wrapping the existing `tmux_next`/`tmux_prev` macros. And a tmux
window change is a **sequence**, not a chord: the prefix is not held, so every
detent is prefix-tap then `j` — ~4 HID events plus macro waits against one
event for a keycode knob. Deliberate clicks are fine; a hard spin runs the
behaviour queue (`CONFIG_ZMK_BEHAVIOR_QUEUE_SIZE`, 64) behind your hand and
past that drops events. The escape hatch, if it ever annoys, is a root-table
`bind -n M-n next-window` in `.tmux.conf`, which makes it one keycode like the
left knob.

**Alt + knob = Alt+Tab** (`alt_tab` macro + the `alt-tab` layer). A held
modifier composes with a knob for free — the encoder's `&kp` never clears what
is already down, so Ctrl+knob has always been Ctrl+PgUp/PgDn. Changing *what*
the knob sends based on a held mod is the part ZMK cannot express:
`sensor-bindings` are per-layer only and there is no mod-aware variant. So the
**left thumb Alt is a macro**, not `&kp LALT` — it presses Alt *and* `&mo
SWITCH`, the same `macro_press`/`macro_pause_for_release` shape as `nav_rgb`.
The layer is `&trans` on all 60 keys, so the key is still exactly Alt
(Alt+hjkl, Alt+letter, a bare tap); its only content is
`&inc_dec_kp TAB LS(TAB)` on both knobs. Alt staying **held by the thumb across
detents** is the whole point — that is what keeps the OS switcher open so the
knob walks the window list; `&kp LA(TAB)` on the knob would press and release
Alt per detent and merely ping-pong between two windows. Three consequences:
the home-row Alts (`S`, and RALT on `L`) are hold-taps, not this macro, so the
knob stays PgUp/PgDn under them; the layer sits at index 4, above NAV/MEDIA, so
Alt+NAV+knob is the switcher rather than NAV's own knobs; and the left OLED
names the highest active layer, so holding Alt now reads `alt-tab` instead of
`base` (no way to hide a layer from that widget). It took the first of the two
reserved Studio slots so BASE/NAV/MEDIA/ADJ stay at 0-3 and
`conditional_layers` is untouched — one spare slot left. A home-row mod's
`hold-trigger-key-positions` guard, incidentally, can never be satisfied by a
knob (a detent is a sensor event, not a key position), so a home-row mod only
reaches the knob via the 200 ms `tapping-term-ms` timeout — the corner Ctrls
are the reliable ones for Ctrl+knob.
`&studio_unlock` is on ADJ+`U`. **Bootloader has a single-half escape hatch**: on NAV, the two ends of the
left half's number row together (`` ` ``+`5`) bootloader the LEFT half, and
the right half's number row (`6`+BSPC, the two ends) does the right. The left one is
load-bearing — NAV is a left thumb and both keys are left-half, so it is local
to the central and works with the right half flat, unpaired, or on different
firmware, which is exactly when you need it and exactly when ADJ (NAV+MEDIA,
thumbs on opposite halves) is unreachable. This board's reset button is sealed
in the case, so that gap was the difference between reflashing and being
stuck. The right-half combo still needs pairing and always will: a ZMK
peripheral never runs the keymap, it only forwards key positions to the
central, so it cannot rescue itself with a keypress. Also **bootloader is two
keys, `ADJ+B` (left) and `ADJ+N` (right), on purpose**: `&bootloader` is declared
`BEHAVIOR_LOCALITY_EVENT_SOURCE`, so the central forwards it back to the half
the key physically sits on instead of running it itself — one key could only
ever reflash one side, and pressing the wrong one looks like nothing happened
(that half reboots into a bootloader with no USB attached and drops off BLE).

Encoders need `CONFIG_EC11=y` in `sofle.conf` (the stock shield ships it
commented out). RGB underglow is deliberately **off**: binding `&rgb_ug` without
`CONFIG_ZMK_RGB_UNDERGLOW=y` is a hard build failure, so the config and the
bindings must be turned on together or not at all. `build.yaml` also builds
`settings_reset` — flash it to a half to wipe BT pairings and Studio-saved
state, then flash the real firmware back.

**Per-key RGB** — the LEDs are SK6812MINI-E (addressable, WS2812 protocol), so
they are driven by ZMK's **underglow** subsystem, NOT its backlight one
(ZMK "backlight" = single-colour array that cannot dim individual LEDs).
`chain-length` is **29 per half**, overridden from `sofle.keymap`; the stock
shield says 36 and calls it arbitrary, but 36 is a fully populated Sofle RGB
(29 per-key + 6 underglow + 1 indicator) and this build is per-key only.
**ZMK cannot do per-key addressing, a typing heatmap, or reactive lighting** —
verified in `rgb_underglow.c`, and there are exactly four whole-chain effects
(solid/breathe/spectrum/swirl). So a layer indicator can only be the whole
board changing colour: the NAV/MEDIA keys are macros that set a catppuccin hue
alongside `&mo`, visible on the solid effect only, and ADJ gets none (a
conditional layer has no key to hang a macro on). Controls live on MEDIA's left
hand. **Battery is the real constraint**: 29 LEDs/half at full white is ~1.7A
against a 1000mAh cell, so the LEDs start OFF, cap at 50% brightness, and die
on idle; `CONFIG_ZMK_RGB_UNDERGLOW_AUTO_OFF_USB=y` (commented) is the
LEDs-only-on-USB switch. The LED rail and the OLED are the SAME rail (P0.13),
so `CONFIG_ZMK_RGB_UNDERGLOW_EXT_POWER` is **`n`** — at the stock `y` the
underglow driver cuts that rail on idle and the wake path never restores it
(it re-applies the pre-idle LED state, which is off), so the OLEDs die 30s
after every boot and stay dead. `n` costs the strip's quiescent draw forever,
which is now the biggest battery item; there is no third option, since one
rail feeds both. The rail's state persists across reflashes — the setting outlives the
firmware that wrote it — so `keyboard/display/ext_power_boot.c` forces the rail
on from the top of `zmk_display_status_screen()`, the first point `main()`
reaches after `settings_load()` has applied the stale value (a `SYS_INIT` is too
early; every init level runs before `main()`). It runs unconditionally, so the
dark-OLED state cannot be re-entered. The SSD1306's own init happens in the
Zephyr driver at `POST_KERNEL`, before `main()`, so a rail cut during
`settings_load` may still brown the panel out on the FIRST boot after flashing
(zmk#674, no re-init path); leave it powered a minute for the 60s settings
debounce and power-cycle once, after which the saved state is ON and every boot
is clean. **ADJ+EPTOG** (`&ext_power EP_TOG`, on `P`) remains a manual
within-session switch that no longer survives a reboot.

**OLED displays** — both halves run a 128x32 SSD1306. What each half may show
is ZMK's decision, not a preference: every interesting widget is
`depends on ZMK_SPLIT_ROLE_CENTRAL`, since a peripheral never runs the keymap.
So the LEFT half gets layer name / battery / output / WPM and the RIGHT half
is allowed only a battery readout and a connection icon — which is why it gets
the SD wordmark instead. Layer names come from `display-name` per layer and are
capped at **9 chars** (`layer_status.c` formats into a `char text[14]` after a
3-byte glyph and a space). The custom screen lives in `keyboard/display/` and
is compiled because `keyboard/` is a **Zephyr module** (`zephyr/module.yml`) —
deliberately there and not at the repo root, which is the only place ZMK's
workflow auto-detects one; it works because `self.path: keyboard` already makes
this the manifest repo, and the manifest repo is a west project. `keyboard/Kconfig`
is load-bearing: choosing `STATUS_SCREEN_CUSTOM` silently drops the four status
widgets, the mono theme, the fonts and the LVGL heap size (all properties of
`STATUS_SCREEN_BUILT_IN`), and the build still succeeds while rendering nothing.
The logo is a generated LVGL I1 bitmap (`scripts/gen-logo`), format copied from
ZMK's nice_view art since each LVGL major version spells it differently.

**Printable diagrams** — `keymap.svg` (print this), `keymap.png`, and
`keymap.txt` (`sofle-cs` prints it) are all **generated** from `sofle.keymap` by
`scripts/gen-keymap-art`, so they cannot drift from the firmware. `keymap.txt`
is **pure 7-bit ASCII on purpose** — box-drawing glyphs and `▽` are East Asian
*Ambiguous* width, so a Nerd Font or CJK locale renders them double-wide and
the grid shears; the generator asserts ASCII-ness and per-group column width
before writing. Regenerate
after every keymap change; the outputs are committed so reading them needs
nothing installed (generating needs `keymap-drawer`, plus `librsvg2-bin` for the
PNG only). Every key on every layer **but base** carries the base-layer legend
in its bottom-left corner, small and muted (stamped by the generator, styled by
the config): a layer sheet is a picture of the same keys, and on NAV most of the
board is `▽`, so the corner is what tells you which physical key you are
looking at. Bottom-left is the free corner — shifted is top-centre, hold
bottom-centre, and no layer but base has holds. **Combo boxes are sized per
combo**, legends stacked as on a key (shifted above, tap below): keymap-drawer
gives every box one size, wide enough for the longest legend (`CAPSWRD`) and so
far too wide for `[`, and both visible faults came out of that — an oversized
box covered a neighbouring key's legend (`/` + the bottom-right corner sat on
that corner's `RCTRL`) while a box short enough to avoid that had its own two
legends collide (`=` over `+` as a `±` blob). Each box now takes its own width
and drops the top row when it has no shifted face, so the widest one between
two keys reaches 18px in where the nearest key legend stops 14px short. The
trap: keymap-drawer draws the box RECT from the per-combo size but places the
legends inside it from the CONFIG `combo_h`, so those two must agree —
`combo_h` is the two-legend height and the generator only shrinks below it.
`keymap-drawer.yaml` works around **two CSS properties Chrome implements and
librsvg (the PNG renderer) does not**, which is every rendering bug this sheet
has ever had. `paint-order` puts a fat white halo behind layer headers and the
footer; librsvg paints that stroke straight OVER the glyphs, so the text comes
out invisible or as a blob — the config drops the stroke for both (the footer
was invisible in every PNG until `text.footer` was added to the rule that
already named `text.label`). `dominant-baseline` is how keymap-drawer centres a
tap legend and hangs a shifted one off the key's top edge; librsvg ignores the
property outright (measured: `middle`/`hanging`/`central`/`auto` all land on the
alphabetic baseline), so top legends drew ENTIRELY ABOVE the key — the
text-outside-the-box. There is no renderer-neutral CSS for it, so the config
pins every legend to the alphabetic baseline and `gen-keymap-art` redoes the
vertical placement with `dy`, **hung on the first `<tspan>`** when there is one:
librsvg applies a parent `<text>`'s `dy` once per tspan where browsers apply it
once, so a parent `dy` would re-split a two-line legend. It bails if
keymap-drawer stops emitting those baselines (that would mean it fixed this
itself and the offsets now double up). Also `key_h` is the whole scale for a
`zmk_keyboard:` layout — keys come out square and `key_w` is ignored — and the
stock 56 left a key narrower than a 7-char legend, which is what made `CAPSWRD`
spill over the edge; and the footer is one unwrapped, unmeasured right-aligned
line, so the generator checks it fits. Its
`raw_binding_map` renames behaviors that would otherwise print as devicetree
node names (`&studio_unlock` → `UNLOCK`) or overflow `keymap.txt`'s 7-char cell
(`&nav_rgb` → `NAV`, else it truncates to `&nav_r>`), and gives a mod-morph the
shifted face it has no way to infer (`&bspc_del` → `{t: BSPC, s: DEL}`), while `zmk_keycode_map`
spells out the **shifted faces** so every key prints its second legend keycap
style (keymap-drawer knows `&kp LBRC` is `{`, but not that `&kp COMMA` also
shows `<`) — **keep both in sync when adding a macro or punctuation key**. Encoders:
keymap-drawer has no concept of them, so `gen-keymap-art` reads each layer's
`sensor-bindings` and draws the clockwise (↻) / counter-clockwise (↺) action
above each encoder push-button in the SVG/PNG (`draw_knobs`, words from
`KNOB_WORDS` — add an entry when a knob gets a new keycode, or it prints raw);
`keymap.txt` lists them per layer. That text sits in the empty column between
the halves with nothing to clip against, so `check_knob_width` measures every
line against the real gap (taken from the drawn key positions, not assumed —
the encoder button is more than a key pitch from the half beside it) and fails
the run rather than let one print across a neighbouring legend.

A layer that is all `&trans` with its content in the knobs gets **no sheet of
its own**: `FOLDED` in the generator names it, and its knob pair is drawn
under base's in a muted style prefixed with the key you hold (`ALT ↻ NEXT
WIN`), in `keymap.txt` as a second `hold ALT  left … right …` line. `alt-tab`
is the case it exists for — a page of transparent glyphs carrying two lines of
text is clutter, and it costs a fifth of the page budget.

**The sheet is an A4 page, not an image.** `fit_a4` sets the SVG's size in
**millimetres**, which is what makes a user unit a physical length: A4
portrait, 10mm margin, content centred, so printing is Print-at-100% instead
of a scaling dialog — bare user units are why it used to print as a narrow
strip down the middle of the paper. Legend size on paper is
`page ÷ content`, so the ONLY real lever is layers per page: four at
1180×1828 is slightly taller than A4's proportions, height-limited, and puts
the 14px legends at **6.0pt**. `outer_pad_h` (22, down from the stock 56)
bought the last 10% of that and is the first thing to trade; `fit_a4` asserts
the result stays above `MIN_LEGEND_PT` (5.8) so a new full-size layer fails
the build instead of silently shrinking the sheet past readable. If it fires,
the fix is a second sheet — two layers on A4 landscape reach ~7.4pt — not a
smaller floor. The PNG is the same page rendered at `PNG_DPI` (200), so it is
A4 too.

Flashing is a USB mass-storage copy, so it **cannot happen from a Codespace**:
download the `sofle-firmware` artifact locally, double-tap reset, drag the
matching `.uf2` onto the `NICENANO` drive. Both halves, every keymap change.
Details in `keyboard/README.md`.

## Useful aliases (from `shell/aliases.sh`)

```bash
tmux-cs       # print tmux keybinding cheatsheet
git-cs        # print git aliases
fzf-cs        # print fzf keybindings/syntax cheatsheet
rg-cs         # print ripgrep usage cheatsheet
vim-cs        # print the plain-vim (~/.vimrc) cheatsheet
herdr-cs      # print the herdr cheatsheet (keys + plugin usage)
rex-cs        # print the Rex cheatsheet (the tmux/herdr keys, as Rex binds them)
herdr-app-cs  # print the Herdr app cheatsheet (herdr-app/cheatsheet.txt, generated)
hdr / hdrl / hdra  # herdr / herdr session list / herdr session attach
sofle-cs      # print the Sofle keymap (generated ASCII diagram, all layers)
getdotfiles   # bin/getdotfiles: pull this repo; reports a file left in conflict,
              # a herdr config.toml herdr cannot load, a Herdr app
              # mod / theme the pull brought that install.sh has not linked,
              # or a Claude Code mod it does not load yet; then refreshes
              # Claude Code's herdr skills
nvim-zsh      # vi editing mode in THIS zsh, with an I/N pill (emacs-zsh undoes;
              # nvim-bash / emacs-bash are the bash versions, and work in zsh too)
prompt-check  # verify Nerd Font glyphs render correctly
italic-check  # print an upright/italic pair — does this terminal really
              # slant italics, or fake and clip them? (no probe exists)
watch-ps PROC # live one-process dashboard in the CURRENT terminal (no tmux):
              # ps tree + CPU/RAM/disk-I/O vitals in plain words under watch -d
              # -n 1. Target by pid/name, or no arg = newest process you own
prismantis on|off  # Claude Code's prismantis mod, for new sessions (an open
              # one: /reload-plugins); status, update; claude/prismantis -h
ghostty-theme NAME  # Ghostty's theme on this machine: crust / midnight /
              # deep-ocean / dragon / mocha (no arg lists them); then Cmd+Shift+,
sd-radio play|toggle|next|prev|shuffle|stop|volume|now|list|search|ui  # music in
              # the background (mpv); prefix + Alt+m toggles it, prefix +
              # Alt+p the player, in tmux, herdr, the Herdr app and Rex
```
