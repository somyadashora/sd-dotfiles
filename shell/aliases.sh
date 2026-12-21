# shellcheck shell=bash
# ──────────────────────────────────────────────────────────────────────────────
#  Aliases and commands shared by bash and zsh
#
#  Sourced by bash/.bash_aliases and zsh/.zsh_aliases. Written to the subset
#  both shells run identically; anything tied to one line editor (readline's
#  `bind`, zle widgets) stays in that shell's own file.
#
#  The abbrev-alias entries expand in place when you type a space —
#  bash-abbrev-alias in bash, zsh-abbrev-alias (the original it ports, same
#  syntax) in zsh — and fall back to plain aliases when the plugin is absent
#  or SD_NO_ABBREV_ALIAS=1.
# ──────────────────────────────────────────────────────────────────────────────

# Set SD_NO_ABBREV_ALIAS=1 to disable abbreviation expansion and use plain alias
if [[ "${SD_NO_ABBREV_ALIAS:-0}" == "1" ]] || ! command -v abbrev-alias >/dev/null 2>&1; then
  abbrev-alias() { alias "$@"; }
fi

# BSD ls (macOS) has no --color; it colors with -G. Probe the flag instead of
# guessing from the OS, so a GNU coreutils ls on a Mac still gets --color.
if ls --color=auto -d . >/dev/null 2>&1; then
  abbrev-alias ll="ls -lrtha --color=auto"
else
  abbrev-alias ll="ls -lrthaG"
fi

abbrev-alias tmux-cs="sed -n '/TMUX CHEATSHEET/,/# split panes/p' \$DOTFILES_DIR/tmux/.tmux.conf | sed '\$d'"

# POSIX classes, not \s: \s is a GNU extension that BSD sed (macOS) reads as a
# literal "s", so the stripping silently does nothing there.
abbrev-alias git-cs="grep -E '^[[:space:]]*[a-z]+[[:space:]]*=' \$DOTFILES_DIR/git/git-aliases.gitconfig | sed -E 's/^[[:space:]]*//; s/[[:space:]]*#.*$//; s/[[:space:]]*=[[:space:]]*/ - /' | sort"

# End the range at the first blank line after the block (the cheatsheet is one
# contiguous comment block), not at a prose comment that may get reworded.
abbrev-alias fzf-cs="sed -n '/FZF CHEATSHEET/,/^\$/p' \$DOTFILES_DIR/fzf/fzf.sh | sed '\$d'"

# The range runs to EOF and quits at the first closing rule — a plain
# /start/,/end/ range would RESTART on the second "VIM CHEATSHEET" (the string
# appears again inside the vimrc's own :VimCS function) and print the rest of
# the file. Inside vim the same block renders in a scratch split via :VimCS.
# Portable sed: BSD sed wants a ; before the closing } of a block, and \? is a
# GNU-only BRE operator, hence -E and a plain ?.
abbrev-alias vim-cs="sed -n '/VIM CHEATSHEET/,\${p;/^\" -\{20,\}\$/q;}' \$DOTFILES_DIR/vim/.vimrc | sed -E 's/^\" ?//' | sed '\$d'"

abbrev-alias rg-cs="sed -n '/RG CHEATSHEET/,/# Case-insensitive/p' \$DOTFILES_DIR/rg/ripgreprc | sed '\$d'"

# Same blank-line-terminated block as fzf-cs, but the start pattern is anchored
# with ^: the config binds Ctrl+b + Alt+c to a popup that prints this same block,
# and that binding's own command line contains the words "HERDR CHEATSHEET". An
# unanchored range would restart there and print the rest of the file (the same
# trap vim-cs works around above).
abbrev-alias herdr-cs="sed -n '/^# HERDR CHEATSHEET/,/^\$/p' \$DOTFILES_DIR/herdr/config.toml | sed '\$d'"

# herdr-cs's shape for Rex's Lua config, anchored for the same reason (its
# Ctrl+b + Alt+c popup carries the words too); the `-- ` comment leader is
# stripped, as vim-cs strips vim's `" `.
abbrev-alias rex-cs="sed -n '/^-- REX CHEATSHEET/,/^\$/p' \$DOTFILES_DIR/rex/init.lua | sed -E 's/^-- ?//' | sed '\$d'"

# The Herdr app's sheet is a whole generated file: herdr-app/gen-keys writes it
# from the same table as the app's Ctrl+b popup.
abbrev-alias herdr-app-cs="cat \$DOTFILES_DIR/herdr-app/cheatsheet.txt"

# The keyboard sheet is a generated file, not a comment block inside a config,
# so this one is a plain cat rather than the sed-extraction the others use.
# Regenerate with keyboard/scripts/gen-keymap-art after a keymap change.
abbrev-alias sofle-cs="cat \$DOTFILES_DIR/keyboard/keymap.txt"

# prismantis on | off | status | update: Claude Code's prismantis mod (replies
# drawn with diagrams, coloured tables, chat bubbles), turned on or off for
# new sessions; /reload-plugins brings an open one along. A function, so the
# word after it is an argument. claude/prismantis --help says the rest.
prismantis() { "$DOTFILES_DIR/claude/prismantis" "$@"; }

# watchtty [TTY]: live process list of a terminal (default: this one). A
# function, not an alias — an alias cannot take the TTY argument. --forest is
# procps-only (Linux); BSD ps (macOS) gets the same list without the tree.
# Declared with `function` + scrub: it used to be an abbrev-alias, and a live
# alias of the same name would alias-expand `watchtty() {` at parse time.
unalias watchtty 2>/dev/null
unset '_abbrev_aliases[watchtty]' 2>/dev/null
function watchtty {
  local t=${1:-$(tty)}
  t=${t#/dev/}
  if ps -f --forest -p $$ >/dev/null 2>&1; then
    watch -d -n 1 "ps -f --forest --tty $t"
  else
    watch -d -n 1 "ps -f -t $t"
  fi
}

# getdotfiles is bin/getdotfiles (on PATH): the pull, plus a plain report when
# it left a file in conflict or herdr's config unloadable.

# herdr session handling. Bare `herdr` already starts-or-attaches the default
# session, so hdr is the one you actually use; the other two are for the case
# where you keep more than one named session around. Deliberately NOT `hd`:
# that is bsdmainutils' hexdump, and shadowing a base tool is exactly what this
# repo doesn't do.
abbrev-alias hdr="herdr"
abbrev-alias hdrl="herdr session list"
abbrev-alias hdra="herdr session attach"

abbrev-alias slang-init="$DOTFILES_DIR/nvim/scripts/slang-init"
abbrev-alias verible-init="$DOTFILES_DIR/nvim/scripts/verible-init"
abbrev-alias init-ai="$DOTFILES_DIR/nvim/scripts/init-ai"

alias bathelp='bat --plain --language=help'
# `function` keyword: some zsh setups alias help=run-help, and an alias would
# expand inside a `help() {` definition at parse time.
function help {
    "$@" --help 2>&1 | bathelp
}

# nvim-reg: print the contents of an nvim register from the shell. Registers
# persist in the shada file when nvim exits, so this shows them from your last
# session. -u NONE skips your config so plugin/startup noise stays out of the
# output; the $(...)+printf gives exactly one trailing newline.
#   NOTE — this reads the shada FILE, not any live nvim. It does not query a
#   running instance's in-memory register. With two nvim instances open, each
#   holding its own value in reg a, nvim-reg shows neither current value — only
#   what was last written to shada (on a prior exit / :wshada). Once both close,
#   nvim merges shada by timestamp, so the reg a from whichever instance wrote
#   most recently (usually the last to quit) wins. To capture a live instance's
#   register first, run :wshada in it (or query it with a --remote-expr call).
# Examples:
#   nvim-reg        # the unnamed register "  (last yank/delete)
#   nvim-reg 0      # the yank register
#   nvim-reg a      # named register a
nvim-reg() {
    local reg="${1:-\"}" val
    val=$(nvim --headless -u NONE -c "echo getreg('$reg')" -c 'q' 2>&1)
    printf '%s\n' "$val"
}

# nvim-regs: dump ALL registers in one go — the `:registers` table (name +
# preview, control chars shown readably), same shada-file semantics as nvim-reg
# above (last saved session, not any live instance). Optional args restrict it to
# specific registers, exactly like :reg does. Examples:
#   nvim-regs        # every register
#   nvim-regs a0"    # only registers a, 0, and the unnamed "
nvim-regs() {
    local out
    out=$(nvim --headless -u NONE -c "echo execute('registers $*')" -c 'q' 2>&1)
    printf '%s\n' "$out"
}

batdiff() {
    git diff --name-only --relative --diff-filter=d -z | xargs -0 bat --diff
}

# watch-ps (a live one-process dashboard in the current terminal) is a script
# in bin/, on PATH via shell/env.sh — it used to be a function exported to
# watch(1)'s subshell with `export -f`, which only bash has.

# watchlast: open the tmux watch window (htop + ps --forest + vitals) for the
# command running in / last fired from this pane — same as prefix+W. Also takes
# a pid or process name, or -g for the newest user process machine-wide.
# watchthis CMD...: launch CMD and watch it from the start (monitors are armed
# with the exact pid, so no discovery guesswork); Ctrl-C still kills CMD.
watchlast() { "$DOTFILES_DIR/tmux/scripts/tmux-watch" "$@"; }
# watchsys: open the system-wide tmux monitor window (htop + RAM hogs +
# bottleneck vitals: load vs cores, PSI stall %, swap/iowait, D-state procs)
# — same as prefix+M. Answers "how much RAM is used / what's slowing us down".
watchsys() { "$DOTFILES_DIR/tmux/scripts/tmux-sysmon" "$@"; }
watchthis() {
    [ $# -gt 0 ] || { echo "usage: watchthis <command...>" >&2; return 1; }
    "$@" &
    local pid=$!
    "$DOTFILES_DIR/tmux/scripts/tmux-watch" "$pid"
    wait "$pid"
}

# __proc_descendants PID -> "PID,child,grandchild,…" (BFS over the process tree);
# used for the tree view when pstree is missing.

# for this: terminfo says what the TERMINAL claims, never whether the FONT has a
# real italic face, and VTE/GNOME Terminal claims support and then synthesises
# the slant from the upright glyphs — which overhangs the character cell and
# gets clipped, eating the tail of a comment in nvim. So print a pair and look.
italic-check() {
  printf '\nItalic rendering test\n'
  printf '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n'
  printf '  upright:  // logic [31:0] data_q; typedef enum { A, B } state_e;\n'
  printf '  \e[3mitalic :  // logic [31:0] data_q; typedef enum { A, B } state_e;\e[0m\n'
  printf '\n'
  printf 'Is the second line really slanted, and is its final semicolon fully\n'
  printf 'drawn? If the lines look identical, or the italic one is smeared or\n'
  printf 'clipped at the right, turn italics off in nvim with <leader>ui\n'
  printf '(remembered for this machine).\n\n'
}

prompt-check() {
  printf '\nNerd Font glyph test\n'
  printf '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n'
  printf '  1. Sharp right arrow  U+E0B0:  \xee\x82\xb0  (should look like ▶)\n'
  printf '  2. Rounded right cap  U+E0B4:  \xee\x82\xb4  (should look like )\n'
  printf '  3. Rounded left  cap  U+E0B6:  \xee\x82\xb6  (should look like )\n'
  printf '  4. Git branch icon    U+E0A0:  \xee\x82\xa0  (should look like a branch)\n'
  printf '\n'
  printf 'Mini prompt preview:\n'
  printf '  \e[38;2;198;160;246m\xee\x82\xb0\e[48;2;198;160;246m\e[38;2;36;39;58m\e[1m user \e[0m'
  printf '\e[48;2;245;169;127m\e[38;2;198;160;246m\xee\x82\xb0\e[38;2;36;39;58m\e[1m ~/path \e[0m'
  printf '\e[48;2;139;213;202m\e[38;2;245;169;127m\xee\x82\xb0\e[38;2;36;39;58m\e[1m  main \e[0m'
  printf '\e[38;2;139;213;202m\xee\x82\xb4\e[0m'
  printf '\n\n'
  printf 'If boxes/? appear: the glyph is missing from your font.\n'
  printf 'Items 2+3 (rounded) need a FULL Nerd Font, not just MesloLGS NF.\n'
  printf '\n'
  printf 'Recommended fonts with full coverage:\n'
  printf '  • JetBrainsMono Nerd Font  (nerdfonts.com)\n'
  printf '  • FiraCode Nerd Font\n'
  printf '  • Hack Nerd Font\n'
  printf '\n'
  printf 'VS Code setting:  terminal.integrated.fontFamily → "JetBrainsMono Nerd Font"\n'
  printf 'Terminal: TERM_PROGRAM=%s  TERM=%s\n\n' "${TERM_PROGRAM:-?}" "${TERM:-?}"
}
