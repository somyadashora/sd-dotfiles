# sd-nvim · Somya Dashora's dotfiles

> Personal **Neovim, tmux, bash/zsh and git** configuration — tuned for **VLSI /
> SystemVerilog** development, but comfortable for general coding too. Runs on
> Linux, macOS and Termux; the Neovim config also on Windows.

A single `install.sh` symlinks everything into place. Neovim greets you with a
custom start screen (colours re-rolled on every launch) that doubles as an
onboarding cheat-card, and there's a full keymap cheatsheet a `<leader>fH` away.

```text
               ███████╗██████╗       ███╗   ██╗██╗   ██╗██╗███╗   ███╗
               ██╔════╝██╔══██╗      ████╗  ██║██║   ██║██║████╗ ████║
               ███████╗██║  ██║ ████ ██╔██╗ ██║██║   ██║██║██╔████╔██║
               ╚════██║██║  ██║ ████ ██║╚██╗██║╚██╗ ██╔╝██║██║╚██╔╝██║
               ███████║██████╔╝      ██║ ╚████║ ╚████╔╝ ██║██║ ╚═╝ ██║
               ╚══════╝╚═════╝       ╚═╝  ╚═══╝  ╚═══╝  ╚═╝╚═╝     ╚═╝

                     « nVim for Chip Design - by Somya Dashora »

                          Saturday, 20 Jun 2026   |   12:43
  codespace@codespaces-687c24   |   Linux x86_64   |   2 cores  8 GB   |  nvim 0.12

                 󰈞  Find file              <leader>ff               f
                 󰋚  Recent files           <leader>fr               r
                 󰊄  Live grep              <leader>fs               g
                    File explorer          <leader>ee               e
                 󰋗  Cheatsheet (all keys)  <leader>fH               H
                 󰘬  Quickfix :cdo help     <leader>qh               Q
                 󰒲  Plugins (Lazy)                                   l
```

---

## What's inside

| Path              | What it is                                                            |
|-------------------|----------------------------------------------------------------------|
| `nvim/`           | Neovim config (lazy.nvim, one file per plugin) → `~/.config/nvim`     |
| `vim/`            | plugin-free `~/.vimrc` for large logs & run dirs (companion to nvim)  |
| `tmux/`           | tmux config + status-bar scripts → `~/.tmux.conf`, `~/.config/tmux`   |
| `herdr/`          | [herdr](https://github.com/herdrdev/herdr) agent multiplexer config   |
| `rex/`            | [Rex](https://www.superlogical.com/rex) terminal keys (tmux/herdr's) |
| `shell/`          | what bash and zsh share: PATH/env, prompts, colour schemes, aliases   |
| `bash/`           | bash's half: readline bindings, the four prompt commands              |
| `zsh/`            | zsh's half: zle bindings, completion, autosuggestions/highlighting    |
| `fzf/`            | fzf colours/layout/previews (shared) + each shell's Ctrl+R widget     |
| `claude/`         | Claude Code status line, themes and sidebar mod → `~/.claude`        |
| `git/`            | git aliases + [delta](https://github.com/dandavison/delta) pager      |
| `ghostty/`        | [Ghostty](https://ghostty.org) terminal config (macOS and Linux)      |
| `ai/`             | AI-agent skills (RTL coding/style, code review) + the nvim tour MCP  |
| `bin/`            | `getdotfiles`, `ghostty-theme`, `sd-radio`, `watch-ps` (on PATH)      |
| `installers/`     | tool installers for Linux, macOS (Homebrew), Termux & Windows         |
| `tests/`          | bash/zsh prompt parity, install smoke test, macOS install check       |
| `install.sh`      | symlinks everything into your home directory, hooks up rc files + git |
| `install.ps1`     | Windows: junctions/copies `nvim/` into `%LOCALAPPDATA%\nvim`          |

## Requirements

- **Neovim ≥ 0.11** (uses the `vim.lsp.config()` API)
- **tmux ≥ 3.2**, **git**, and **zsh or bash** (both fully set up — same
  prompts, schemes, aliases and fzf keys; macOS's stock `/bin/bash` 3.2 works,
  minus the space-expanding abbreviations, which need bash ≥ 4.2)
- A **[Nerd Font](https://www.nerdfonts.com/)** for the icons/glyphs
- Optional: [`herdr`](https://github.com/herdrdev/herdr) (agent multiplexer;
  Linux/macOS only — no Android build)
- Optional: `ripgrep` + `fd` (Telescope), `lazygit`, and for SystemVerilog
  [`verible`](https://github.com/chipsalliance/verible) /
  [`slang`](https://github.com/MikePopoloski/slang)

## Quick start

```bash
git clone <this-repo> ~/nvim-configs && cd ~/nvim-configs

./install.sh                             # links + ~/.bashrc / ~/.zshrc / ~/.gitconfig
bash installers/install-linux-tools.sh   # CLI tools on a standard Linux box
bash installers/install-termux-tools.sh  # …or on Termux (Android)
bash installers/install-macos-tools.sh   # …or on a Mac (Homebrew)
```

Add `--with-radio` to a tool installer for [sd-radio](#sd-radio)'s player
(mpv, yt-dlp); it is not part of the basic install.

On Linux, a tmux older than 3.2 (or none) is replaced by tmux 3.6a built from
source into `~/.somyadashora/sd-tools` — no sudo, needs `cc` and `make`.
The Linux and macOS installers also install the tmux plugins (TPM,
catppuccin, …) listed in `~/.tmux.conf`, which is why `./install.sh` goes
first. On Termux, press `prefix + I` once inside tmux instead.

`install.sh` backs up any real file it would overwrite to `*.backup`, and is
idempotent (a second run changes nothing). It prints a section per part, a
mark per line (`+` new, `↻` replaced, `!` to do by hand; what was already
in place is one count per section, `./install.sh -v` lists it) and a total;
the tool installers print the same way (`+` new, `↑` updated, `·` up to
date, `✗` failed). It links:

```
nvim/               → ~/.config/nvim
vim/.vimrc          → ~/.vimrc
tmux/.tmux.conf     → ~/.tmux.conf
tmux/scripts/       → ~/.config/tmux/scripts
lazygit/config.yml  → lazygit's config dir (macOS: ~/Library/Application Support/lazygit)
ghostty/config      → ~/.config/ghostty/config
herdr/config.toml   → ~/.config/herdr/config.toml
claude/statusline.sh → ~/.claude/statusline.sh
claude/themes/*.json → ~/.claude/themes/  (one link per theme)
claude/mods/*       → loaded by Claude Code from here (settings.json's env)
sublime/            → Sublime Text's Packages/User
```

and appends a marked `# >>> sd-dotfiles >>>` block to `~/.bashrc` and
`~/.zshrc` (plus `~/.bash_profile` on macOS, whose terminals start login
shells, and `~/.zshenv`, which stops Ubuntu's global zshrc from running a
second compinit), includes the git alias + delta files from `~/.gitconfig`,
and points Claude Code's `statusLine` in `~/.claude/settings.json` at the
linked script (merged in; a statusLine you already have is left alone).
`--no-shell-rc` / `--no-gitconfig` / `--no-claude-settings` leave those files
alone.

### macOS

```bash
git clone <this-repo> ~/.somyadashora/sd-dotfiles && cd ~/.somyadashora/sd-dotfiles
./install.sh                             # first: the tool installer reads ~/.tmux.conf
bash installers/install-macos-tools.sh   # Homebrew + everything in installers/Brewfile
tests/check-macos-install.sh --nvim      # optional: is it all really there?
```

The installer installs Homebrew if it is missing (it asks for your password
once), then everything in [`installers/Brewfile`](installers/Brewfile) —
Neovim, tmux, herdr, zsh plugins, the CLI tools, the Nerd Fonts and Ghostty —
plus what Homebrew doesn't carry: tmux plugins, the `tmux-256color` terminfo
(where the macOS release lacks it), bat themes, fzf-git, verible and
slang-server. Re-run it
any time; `--force` updates everything, `--skip-casks` leaves fonts and
Ghostty alone. Every run appends a transcript to
`~/.somyadashora/sd-tools/install-macos-tools.log`.

Two things to do by hand, once:

- **System Settings › Keyboard › Keyboard Shortcuts › Input Sources** — turn
  off "Select the previous input source". It takes `Ctrl+Space`, which is the
  tmux prefix here.
- Open **Ghostty** (`ghostty/config` is already linked). zsh is the macOS
  login shell and is fully set up; `chsh -s /bin/zsh` if yours was changed.

### Windows (Neovim only)

```powershell
git clone <this-repo> $env:USERPROFILE\sd-dotfiles
cd $env:USERPROFILE\sd-dotfiles
.\install.ps1                              # junction nvim\ -> %LOCALAPPDATA%\nvim
.\install.ps1 -Copy                        # …or copy the files instead of linking
.\installers\install-windows-tools.ps1     # CLI tools (nvim, rg, fd, lazygit, …) via Scoop
```

`install.ps1` is the Windows counterpart to `install.sh` for the Neovim config.
It creates a directory junction (no admin rights / Developer Mode needed), backs
up any existing real config to `*.backup`, and is idempotent. tmux/bash aren't
applicable on Windows.

`install-windows-tools.ps1` mirrors `install-linux-tools.sh`: a no-admin,
user-local install via [Scoop](https://scoop.sh) (bootstrapped if missing). It
pulls neovim, git, lazygit, fzf, ripgrep, fd, bat, delta, tree-sitter, a C
compiler (gcc), and the Meslo Nerd Font, plus a best-effort GitHub-release fetch
of Verible (and slang-server, if a Windows build exists). `-Force` updates
everything; `-SkipFonts` / `-SkipCompiler` skip those. Open a new terminal
afterward so `~\scoop\shims` is on PATH.

---

## Neovim

Leader is `<Space>`. Press it and [which-key](https://github.com/folke/which-key.nvim)
shows every group with a readable label (`c → +Cursor`, `t → +Terminal`, …).

**Highlights**

- 🖥️ **Floating/split terminals** (toggleterm) under `<leader>t`, with a
  distinct dark-but-funky background so the terminal never blends into the
  editor — cycle 7 catppuccin themes live with `<leader>tc`.
- 🎛️ **SystemVerilog LSP** with two interchangeable servers — `verible` and
  `slang` — switchable on the fly via `:UseVerible` / `:UseSlang`. Slang adds
  driver/load **cone tracing** (`<leader>vd` / `<leader>vl`).
- 🔭 **Telescope** everywhere, with extras like `<C-q>` → quickfix and
  `<C-y>` → yank marked entries to a register.
- 🧰 **Quickfix workflow** — nvim-bqf marking, list-stack navigation, batch
  `:cdo`/`:cfdo` helpers, and [Trouble](https://github.com/folke/trouble.nvim)
  for fancy viewing.
- 🗂️ **Sessions, folds (ufo), git (gitsigns + lazygit), marks, surround,
  align, multi-cursor** and a styler-driven per-filetype colour theme.
- 📇 **`<leader>fH` cheatsheet** — an NvChad-style colourful card grid of every
  keymap; **`<leader>qh`** opens a focused `:cdo`/`:cfdo` reference.

**Snippet — the live-cyclable terminal themes** (`nvim/lua/somya/plugins/toggleterm.lua`)

```lua
-- Dark, catppuccin-accented terminal backgrounds. <leader>tc cycles them and
-- recolours every open terminal live, so the shell always stands out.
local schemes = {
  { name = "mint",     bg = "#15241f", accent = "#94e2d5" }, -- Teal (default)
  { name = "espresso", bg = "#2c211a", accent = "#fab387" }, -- Peach
  { name = "purple",   bg = "#2a1d3d", accent = "#cba6f7" }, -- Mauve
  { name = "rose",     bg = "#2b1a26", accent = "#f5c2e7" }, -- Pink
  { name = "lavender", bg = "#1f1d3a", accent = "#b4befe" }, -- Lavender
  { name = "maroon",   bg = "#2c1a1d", accent = "#eba0ac" }, -- Maroon
  { name = "gold",     bg = "#262214", accent = "#f9e2af" }, -- Yellow
}
```

### An agent's changes, as a tour

Ask Claude Code, Codex or OpenCode to make a change "and show it to me in
nvim" (or to put them in the quickfix list), and it
lists them in your open nvim in the order to read them, each with a
one-line note:

- `]a` / `[a`: the next / previous change, with `Step 3 of 9  <note>`
- `<C-i>` / `<C-o>`: the same changes through the jumplist (`<C-o>` from the
  first goes back to where you were)
- `<leader>il`: the whole tour in Trouble, in step order (1/20, 2/20, …,
  not grouped by file) · `<leader>in`: this change's note ·
  `<leader>ic`: clear it

The agent's half is an MCP server in this repo (`ai/nvim-mcp/sd-nvim-mcp`,
python3, nothing to install); `./install.sh` registers it with each of the
three that is installed (`ai/nvim-mcp/install`, `--remove` to undo,
`--no-mcp` to skip). It finds the nvim open on the changed files' project.

The same server gives the agent three tools that read code with your nvim's
tree-sitter parsers (no nvim needs to be open for these):

- `nvim_outline`: a file's or folder's structure with line ranges. For
  SystemVerilog: modules, parameters, ports, instances, always blocks (by
  label), generate blocks, assertions, functions, typedefs. The agent reads
  a big file's outline first, then only the lines it needs.
- `nvim_ts_query`: find code by syntax, e.g. every instance of `fifo`.
- `nvim_ts_tree`: the syntax tree of a few lines, which names the node types
  a query is written in.

### Per-project tooling

Run these once at a project root (aliased in `.bash_aliases`):

| Command        | What it sets up                                                       |
|----------------|----------------------------------------------------------------------|
| `slang-init`   | `.slang/server.json` + `.f` filelist; `-t TOP` enables cone tracing  |
| `verible-init` | `verible.filelist` + a `.verible_format` flagfile (and `--rules`)     |
| `init-ai`      | copies the `ai/skills/` into `<project>/.claude/skills/`              |

---

## tmux

Prefix is `Ctrl+Space`, with `Ctrl+b` as a second prefix (on macOS, free
`Ctrl+Space` from the input-source shortcut first — see above). The status bar shows the session and Bangalore
time + weather; `prefix + S` toggles a second row with CPU/RAM/disk and a San
Jose clock. Custom scripts in `tmux/scripts/` feed those widgets.

**Snippet — cached weather widget** (`tmux/scripts/tmux-weather`)

```sh
#!/bin/sh
# Fetch weather from wttr.in with a 30-minute cache. Usage: tmux-weather <city>
CITY="${1:-Bangalore}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/tmux/weather-$(echo "$CITY" | tr ' /+' '___')"
mkdir -p "$(dirname "$CACHE")"

# Refresh only if the cache is missing or older than 30 minutes
if [ -z "$(find "$CACHE" -mmin -30 2>/dev/null)" ]; then
    RESULT=$(curl -sf --max-time 5 "wttr.in/${CITY}?format=2" | tr -d '\r\n')
    [ -n "$RESULT" ] && printf '%s' "$RESULT" > "$CACHE"
fi
cat "$CACHE" 2>/dev/null | tr -d '\r\n' || echo "?"
```

> **tmux format gotcha:** never put a `#[fg=a,bg=b]` multi-attribute style tag
> *inside* a `#{?cond,true,false}` ternary — the comma terminates the arm. Use
> separate sequential `#[fg=...]#[bg=...]` tags instead.

Print the full keybinding cheatsheet any time with `tmux-cs`.

---

## herdr

[herdr](https://github.com/herdrdev/herdr) is a second multiplexer kept for the
one thing tmux can't do: it recognises coding agents (Claude Code, Codex,
Copilot, Devin, …) running in its panes and shows each one's state — **blocked /
working / done / idle** — in a sidebar, so a pane waiting on you is visible
without cycling windows. Panes survive detach on their own.

It **coexists with tmux** rather than replacing it: tmux stays the general
multiplexer and keeps everything herdr has no concept of (`synchronize-panes`,
the pad/watch/sysmon windows, the paste-buffer pickers). herdr is what you
launch to run agents in.

The config keeps **tmux's keys** wherever both tools have the concept, so there
is one muscle memory — same `Ctrl+b` prefix, `|` and `-` to split, `Alt+hjkl`
between panes (and, exactly as in tmux, between nvim's splits when nvim is in
the pane), `prefix + c/n/p/j/k/,/&` for tabs, `prefix + d` to detach. Where
tmux and stock herdr disagree, tmux wins. `Ctrl+b Ctrl+b` sends the prefix
through when herdr is running inside a tmux pane.

Four plugins are keybound and installed by the Linux installer: a fuzzy
navigator on `prefix + f` (herdr's tmux-fzf), an nvim sidebar, a diff reviewer
that sends line comments back to the agent, and a tmuxinator-style layout tool
whose YAML lives in this repo at `herdr/spreader.yaml`.

herdr's colours follow the terminal it runs in: its sidebar, tabs and borders
use the terminal's own palette (herdr's built-in `terminal` theme), so picking
Crust, Midnight, Deep Ocean or Dragon in Rex (`Ctrl+b Alt+t`) recolours herdr
too, and so does `ghostty-theme` in Ghostty (Mocha until you pick another).
The accent is the palette's magenta: each scheme's purple, and pink in Mocha.

```bash
herdr            # start or attach; agents keep running after you detach
herdr-cs         # print the cheatsheet — keys plus how each plugin is used
herdr config check   # validate herdr/config.toml
```

Inside herdr, `Ctrl+b + ?` lists every active binding and `Ctrl+b + Alt+c` shows
the same cheatsheet in a popup. There is no Android build, so tmux remains the
multiplexer on Termux.

---

## Rex

[Rex](https://www.superlogical.com/rex) is a terminal with its own multiplexer —
tabs, splits and sessions held by Rex's server, so they come back as they were
when the app restarts — and it shows each coding agent's state, as herdr does.
`rex/init.lua` (linked to `~/.config/rex/init.lua`) gives it **the same keys
as tmux and herdr**: both prefixes (`Ctrl+Space` and `Ctrl+b`), `|` / `-` to
split, `c n p j k 1-9 , &` for tabs, `x z ; [ ] ?`, herdr's `Shift+R` resize
mode and `a` / `b` for agents, the scratch-shell, lazygit and getdotfiles
popups, and `Alt+hjkl` between panes — into nvim's splits when nvim is in the
pane, and back out at nvim's edge. Rex's own `Cmd` shortcuts all stay.
Rex for Mac is a download from its site (macOS 15 or later); there is no
Homebrew cask, so the macOS installer leaves it to you.

```bash
rex-cs               # print the Rex cheatsheet (Ctrl+b Alt+c: the same, in a popup)
rex config check     # check rex/init.lua after editing it
rex config reload    # Rex does not watch the file (Ctrl+b r does the same)
rex keymap           # every binding Rex actually loaded
```

Once on a new Mac, run **"SD: Apply dotfiles settings"** from Rex's command
palette (`Cmd+Shift+P`): Option as Alt (needed for `Alt+hjkl`), the key-hint
popup after a prefix, MesloLGS Nerd Font 14 and Ghostty's Catppuccin Mocha
colours. Like Ghostty, `Ctrl+Space` also needs macOS's "Select the previous
input source" shortcut turned off. A tmux or herdr inside a Rex pane gets its
prefix with `Ctrl+b Ctrl+b`, as herdr does inside tmux. That key-hint popup
is also how you know a prefix is waiting: after `Ctrl+b` Rex shows a pill of
the keys that can follow, and `Esc` cancels (tmux shows the same thing by
turning its session pill red).

**Themes**: `Ctrl+b Alt+t` (or "SD: Theme…" in the palette) picks one of five.
Catppuccin Mocha is Ghostty's colours; the other four are the repo's own
palettes on each scheme's darkest background, pastels on near-black:

| Theme | Palette | Background |
|---|---|---|
| SD Crust | catppuccin mocha (mauve accent) | `#11111b` |
| SD Midnight | tokyonight | `#0c0e14` |
| SD Deep Ocean | material | `#0f111a` |
| SD Dragon | kanagawa dragon, the softest, most muted | `#0d0c0c` |

They are generated by `rex/gen-themes` (edit the palettes there; `--check`
also holds every colour to a contrast floor). They are plain Ghostty theme
files, and Ghostty picks from the same five:

```bash
ghostty-theme            # list them, the current one marked
ghostty-theme midnight   # switch; then reload Ghostty with Cmd+Shift+,
ghostty-theme mocha      # back to ghostty/config's own colours
```

Ghostty has no command that sets a theme, so `ghostty-theme` writes
`~/.config/ghostty/theme.local`, one line that includes the theme file, and
`ghostty/config` includes that file last, so its colours win. The choice
stays on that machine and nothing tracked changes.
The prompt keeps its own colours: pair a theme with its prompt scheme
(`prompt-tc tokyonight` with Midnight, and so on) for a full match.

---

## sd-radio

Music in the background while you work, from any terminal:

```bash
sd-radio play            # the first station (or: play giant-steps, play <URL>)
sd-radio toggle          # pause / resume — also prefix + M-m in tmux,
                         # prefix+alt+m in herdr, the Herdr app and Rex
sd-radio next | prev | shuffle | stop | list | volume +5
sd-radio search coltrane # stations, playlists and songs, also inside playlists
sd-radio ui              # the player — also prefix + Alt+p in tmux, herdr,
                         # the Herdr app (with buttons) and Rex
sd-radio now             # "Artist – Title", for the tmux status bar and herdr's tab bar
```

It runs [mpv](https://mpv.io) detached, so closing the terminal doesn't stop
the music, and the sound comes out of the machine that runs it (over ssh,
the remote one). The player has three tabs (**Radio**, **Playlists**,
**Songs**), and `/` searches all of them. Songs has your own, then every song
inside your playlists: `sd-radio` reads those with yt-dlp once a day, when the
player opens, and the titles of your own songs once. Your songs play as one list, round and round, from the one you
pick; a song inside a playlist is followed by the rest of that playlist; `z`
shuffles either.

What there is to play is in two files, `NAME URL` a line under the heading
that says what the link is:

```ini
[radio]
swiss-jazz       https://stream.srg-ssr.ch/srgssr/rsj/mp3/128
[playlists]
clocked-by-jazz  https://www.youtube.com/playlist?list=...
[songs]
giant-steps      https://www.youtube.com/watch?v=...
```

`radio/stations` in this repo is the **public** list every machine gets (the
repo is public, so nothing personal), and `~/.config/sd-radio/stations` each
machine's **private** one, never in git, for your own playlists. The private
ones come after the public ones; one with a public name replaces it, and a
line `-NAME` hides it on that machine. YouTube and YouTube Music links play
through yt-dlp; `SD_RADIO_COOKIES_BROWSER=chrome` lets it use that browser's
YouTube login (for your own playlists). yt-dlp is a third-party YouTube client, so
use a browser signed in **only** to the account you mean; no cookies are
copied anywhere. Spotify and Apple Music are not supported (copy-protected).

Install the player with `--with-radio` on any tool installer, or
`brew install mpv yt-dlp` / `sudo apt install mpv`.

## Shell (bash & zsh) & git

bash and zsh get the same setup: four prompt styles, seven colour schemes
that also re-theme bat, delta and fzf, the same aliases and cheatsheets, fzf
on `Ctrl+T` / `Alt+C` / `Ctrl+R` (history from every shell, live). Everything
they share lives once in `shell/` and `fzf/fzf.sh`; `bash/` and `zsh/` hold
only what is tied to readline or zle. zsh adds fish-style autosuggestions and
syntax highlighting when the plugins are installed (the Linux, macOS and
Termux installers all install them). `EDITOR` and `VISUAL` are nvim (vim, then
vi, where it isn't installed), so git commits, `Ctrl+X Ctrl+E`, herdr's
scrollback key and Claude Code's `Ctrl+G` all open nvim; zsh still starts in
emacs keys (`nvim-zsh` is the way into vi mode).

```bash
prompt-sd [scheme]       # / prompt-tc / prompt-minimal / prompt-maximus / prompt-zen
prompt-sd -h             #   schemes: default catppuccin monokai-pro tokyonight
                         #            material kanagawa cyberdream
prompt-maximus           # prompt-tc plus the machine: OS, kernel, shell,
                         #   arch, CPU, cores, RAM (read once per shell)
prompt-zen               # the smallest: no dir, file counts (+2 *3 ?1) and ❯
                         #   left, the branch (^ahead vbehind) at the right edge
nvim-zsh / nvim-bash     # vi editing mode with an I/N pill (emacs-zsh undoes)
tmux-cs                  # print the tmux keybinding cheatsheet
herdr-cs                 # print the herdr cheatsheet (keys + plugin usage)
rex-cs                   # print the Rex cheatsheet (the same keys, in Rex)
git-cs                   # print the git aliases
getdotfiles              # pull this repo; says so if the pull left a file broken
prismantis on | off      # Claude Code's prismantis mod, for new sessions
prompt-check             # verify Nerd Font glyphs render correctly
```

Git aliases live in `git/git-aliases.gitconfig` and the delta pager in
`git/delta.gitconfig`; `install.sh` includes both from `~/.gitconfig`. The
pager falls back to plain `less` where delta isn't installed.

### Claude Code status line

`claude/statusline.sh` draws two rows of prompt-tc capsules under Claude
Code's input box, in the same palettes (it follows the scheme of the shell you
started `claude` from; `SD_STATUSLINE_SCHEME` overrides it):

```
(  reviewer ▶ ✱ Opus · high ▶  ~/sd-dotfiles/nvim ▶  main ^1 +2 *3 ?1   +120 -14 )
(  sv-lint fixes ▶ ⏲ ▰▰▰▱▱▱▱▱▱▱ 31% 62k/200k ▶ $1.24   14m   +156 -23 ▶ ⏳ 5h 23% 7d 41% )
```

Row 1 is the agent (when the session runs as one), the model (plus effort),
the directory and git: branch, ahead/behind, staged / modified / untracked /
conflicted files and the uncommitted line delta. Row 2 is the session's name
(when it has one), the context window used, the session's cost, time and
lines written, and the plan's rate limits. In a narrow split the session name
is the last thing to go, since it is what tells one Claude pane from another. Git status runs in the background, so a
big repo never stalls it; in a narrow pane it drops detail instead of
wrapping. jq or python3 reads the JSON (without either it still shows model,
directory, git and context).

### Claude Code themes

Claude Code's own UI gets a theme per prompt scheme: **SD Default**, **SD
Catppuccin**, **SD Monokai Pro**, **SD Tokyonight**, **SD Material**, **SD
Kanagawa** and **SD Cyberdream**. Pick one with `/theme` (they are listed
after the built-in ones, marked `custom`). Each recolours the spinner and
assistant accent (the scheme's mauve/purple), body and hint text, the input
box and mode borders, success / error / warning, diffs and the transcript's
message backgrounds, the usage meter, and the subagent and ultrathink colours.
`claude/gen-themes` writes the files from one palette table, blending the
shimmer, diff and background shades, and checks each palette's contrast;
edit the table, run it, commit both (`claude/gen-themes --check` is in the
smoke test). These are terminal themes: the Claude desktop and mobile apps
draw their own colours.

### Claude Code sidebar

`claude/mods/sd-sidebar` is a Claude Code mod: a sidebar beside the
conversation with what the status line has no room for. `ctrl+x s` (or
`/side`) shows and hides it, and it remembers which you chose.

```
███████╗██████╗
██╔════╝██╔══██╗
███████╗██║  ██║
╚════██║██║  ██║
███████║██████╔╝
╚══════╝╚═════╝

╭─ Opus 5.5  high ─────────────────────────╮
│ ◐ 1:12  $0.18 this turn                  │
│ ctx   ████████░░░░░░░░░░░░ 42% 84k/200k  │
│ 5h    ███████████████░░░░░ 75% ⟳1h29m    │
│ 7d    ██░░░░░░░░░░░░░░░░░░ 12%           │
│ cost  $1.25                              │
╰──────────────────────────────────────────╯

╭─ GIT  main ──────────────────────────────╮
│ ^1 *1 ?1 +4 -2                           │
╰──────────────────────────────────────────╯

╭─ AGENTS  1 working · 1 done ─────────────╮
│ ◐ Explore Find the cache code 1m         │
│ │ Reading src/cache.ts                   │
│ └ ✓ general-purpose Check the tests      │
╰──────────────────────────────────────────╯

╭─ TASKS  1/3 ─────────────────────────────╮
│ ████████░░░░░░░░░░░░░░░░                 │
│ ✓ #1 Write the mod                       │
│ ◐ #2 Testing it                          │
│ ○ #3 Ship it after #2                    │
╰──────────────────────────────────────────╯

╭─ FILES  2 ───────────────────────────────╮
│ src/cache.ts ×3                          │
│ ~/notes.md                               │
╰──────────────────────────────────────────╯

? keys · ctrl+x tab focus · ctrl+x s hide
```

- **Agents** as a tree, subagents under the agent that started them, with
  what each is doing now. Enter (or a click) on one shows its description,
  model, tokens and a button to open its transcript. Finished ones stay
  listed for the whole session.
- **Tasks**: the list Claude keeps with its task tools, as it is worked on.
  Enter on one shows its description.
- **Gauges**: context (of the window Claude Code compacts at, as the status
  line counts it), the 5-hour and 7-day limits (with the time to reset
  past 70%), the session's cost and this turn's time and cost.
- **Git** in the prompt's marks, and the **files** edited this session:
  Enter on one puts `@path` in the prompt.
- At 80% context or 80% of the 5-hour limit it says so once, and with the
  sidebar closed a band above the prompt offers **Compact now**.
- **Replies are kept to 110 columns** on a wide terminal, which is easier
  to read. A reply with a code block or table wider than that (a table
  measured as drawn, borders and all) keeps the full width, so neither
  wraps; with prismantis (below), so does one with a diagram.

**Keys.** `ctrl+x tab` moves into the sidebar and Esc back to the prompt.
In it, `j` / `k` (or ↓ / ↑) walk the rows, `g` / `G` go to the first and
last, `a`, `t` and `f` jump to the agents, tasks and files, Enter opens a
row, PgUp / PgDn scroll and `ctrl+x ←` / `→` make it wider or narrower. `?`
shows them all on a card (Esc or `q` closes it), and the line at the bottom
says what to press next.

**Look.** Each section sits in a rounded frame of its own neon colour (the
cyberdream palette: cyan session, orange git, magenta agents, green tasks,
yellow files), its title a filled pill on the top border, after
prismantis's chat bubbles. In `/config` (search sd-sidebar), **Look** takes
`neon`, `theme` (the same frames in your `/theme`'s colours, which suits a
light theme) or `plain` (no frames, as before). A pane under 30 columns is
always plain.

In fullscreen it docks on the right; with `CLAUDE_CODE_NO_FLICKER=0` it sits
above the prompt, in three columns. `install.sh` adds the mod to
`~/.claude/settings.json` (`env.CLAUDE_CODE_PLUGIN_DIRS`), so it loads from
this checkout and a pull updates it. Change the key, the reply width (0
turns it off), the sidebar's width, its look or opening at start in
`/config`: search for sd-sidebar.

### prismantis (Claude Code replies, drawn)

[prismantis](https://github.com/NahumLitvin/prismantis) (MIT) is a Claude
Code mod that redraws the transcript: mermaid diagrams drawn as pictures,
tables and code in colour, your prompts and Claude's replies as chat
bubbles, and 18 themes. The tool installers install it where Claude Code is
(`--skip-prismantis` leaves it out); on a machine that has only pulled,
`claude/prismantis` installs it. It comes from its own marketplace, pinned
to a release, and Claude Code keeps the copy: nothing of it is in this repo.

**On and off:**

```bash
prismantis off       # Claude Code draws replies itself again
prismantis on
prismantis status    # installed? which version? on or off?
```

That is for new sessions; in one already open, run `/reload-plugins`. In a
session, `/plugin` can turn it off and on too.
For one session only: `claude --settings
'{"enabledPlugins":{"prismantis@prismantis":false}}'`. An installer run
never turns it back on.

In a session: `/prismantis demo` shows what it draws, `/prismantis setup`
picks a theme and styles (catppuccin-mocha by default, as the repo's
accent), `/prismantis theme kanagawa-wave` switches the theme. Its options
are in `/config` (search for prismantis). One of them, **Diagram hints**,
adds about 630 tokens to every prompt so the model knows diagrams draw
here; turn it off there if that matters more than the diagrams.
`prismantis update` moves it to the release this checkout pins, and
`claude/prismantis remove` takes it out.

---

## Repo layout

```
nvim/
  init.lua                      # → somya.core + somya.lazy
  lua/somya/core/               # options, keymaps (leader = <Space>)
  lua/somya/plugins/            # one file per plugin (lazy specs)
  lua/somya/plugins/lsp/        # mason + lspconfig
  lua/somya/cheatsheet.lua      # :Cheatsheet / :QfHelp windows
  scripts/                      # slang-init, verible-init, init-ai, nvim-clip
vim/
  .vimrc                        # zero-plugin vim: big-file mode, log nav, tail
tmux/
  .tmux.conf
  scripts/                      # status-bar widgets (Linux + macOS)
shell/                          # bash ∩ zsh: env.sh prompt.sh theme.sh aliases.sh
bin/                            # getdotfiles, ghostty-theme, sd-radio, watch-ps
bash/  zsh/  fzf/               # each shell's own half, fzf config
claude/
  statusline.sh                 # Claude Code status line (prompt-tc capsules)
  themes/  gen-themes           # Claude Code /theme themes, one per prompt scheme
  mods/sd-sidebar/              # Claude Code mod: sidebar, replies at 110 columns
  prismantis                    # install the prismantis mod; turn it on / off
ghostty/config                  # terminal config
herdr/
  config.toml                   # keys mirror tmux; cheatsheet block at the top
  spreader.yaml                 # workspace layout for the herdr-spreader plugin
rex/
  init.lua                      # Rex keys = tmux + herdr's; cheatsheet at the top
  gen-themes                    # writes the pastel themes from the palettes
  themes/                       # Ghostty theme files Rex imports: Ghostty's
                                # mocha + Crust, Midnight, Deep Ocean, Dragon
git/  ai/skills/  installers/  tests/
```

### Tests

```bash
tests/prompt-parity.sh           # every prompt × scheme × repo state: bash == zsh, byte for byte
tests/shell-smoke.sh             # install.sh into a temp HOME, drive bash + zsh, tmux, scripts
tests/check-macos-install.sh     # after the macOS installer: is everything there and working
```

CI runs the first two on Linux and macOS (the latter under Apple's
`/bin/bash` 3.2 too) and the full macOS install on a clean runner.

See [`CLAUDE.md`](CLAUDE.md) for a deeper architectural tour.

## Credits

Built on the excellent [lazy.nvim](https://github.com/folke/lazy.nvim),
[catppuccin](https://github.com/catppuccin), and the many plugin authors linked
above. Personal config — use freely, no warranty.
