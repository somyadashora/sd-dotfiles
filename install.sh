#!/bin/bash

# Dotfiles install script
# This script creates symlinks from your home directory to the dotfiles in this
# repository, hooks the shell rc files and git config up to them, and does the
# same on Linux and macOS. Safe to re-run: every step checks before it acts.
#
#   ./install.sh                        everything
#   ./install.sh -v                     also list what was already in place
#   ./install.sh --no-shell-rc          leave ~/.bashrc / ~/.zshrc alone
#   ./install.sh --no-gitconfig         leave ~/.gitconfig alone
#   ./install.sh --no-claude-settings   leave ~/.claude/settings.json alone
#   ./install.sh --no-herdr-skills      write no Claude Code skills for herdr
#   ./install.sh --no-mcp               register no MCP server with the coding agents
#
# Each line is a mark: + new, ↻ replaced (a file moved aside to .backup, or
# a link that pointed elsewhere), · already in place (one count a section,
# unless -v), ! to do by hand. Colour on a terminal, NO_COLOR turns it off.
#
# Runs under macOS's /bin/bash 3.2, so: no associative arrays, no ${x,,}.

set -e

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DO_SHELL_RC=1
DO_GITCONFIG=1
DO_CLAUDE=1
DO_HERDR_SKILLS=1
DO_MCP=1
RP_VERBOSE=0
for arg in "$@"; do
    case "$arg" in
        -v|--verbose)   RP_VERBOSE=1 ;;
        --no-shell-rc)  DO_SHELL_RC=0 ;;
        --no-gitconfig) DO_GITCONFIG=0 ;;
        --no-claude-settings) DO_CLAUDE=0 ;;
        --no-herdr-skills) DO_HERDR_SKILLS=0 ;;
        --no-mcp) DO_MCP=0 ;;
        -h|--help)      sed -n '3,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "install.sh: unknown option '$arg' (see --help)" >&2; exit 2 ;;
    esac
done

case "$(uname -s)" in
    Darwin) OS=macos ;;
    *)      OS=linux ;;
esac

# $DOTFILES_DIR spelled relative to $HOME when it lives there, so the lines
# written into rc files keep working if the home directory moves (git expands
# the ~ in include.path itself).
# shellcheck disable=SC2088
case "$DOTFILES_DIR" in
    "$HOME"/*) DOTFILES_DIR_RC="\$HOME/${DOTFILES_DIR#"$HOME"/}" DOTFILES_DIR_GIT="~/${DOTFILES_DIR#"$HOME"/}" ;;
    *)         DOTFILES_DIR_RC="$DOTFILES_DIR" DOTFILES_DIR_GIT="$DOTFILES_DIR" ;;
esac

# How it speaks: lib/report.sh, shared with the tool installers — marks,
# sections and the closing count. "Already in place" lines are folded into
# one count a section (RP_FOLD) unless -v.
# shellcheck source=installers/lib/report.sh
. "$DOTFILES_DIR/installers/lib/report.sh"
RP_FOLD=1

# create_symlink SOURCE TARGET — TARGET links to SOURCE. A file there is kept
# as TARGET.backup; a link to anywhere else is replaced.
create_symlink() {
    local source=$1 target=$2 shown old
    shown="$(rp_tilde "$target") → ${source#"$DOTFILES_DIR"/}"

    if [ -L "$target" ] && [ "$(readlink "$target")" = "$source" ]; then
        report already "$shown"
        return
    fi

    if [ -e "$target" ] && [ ! -L "$target" ]; then
        mv "$target" "$target.backup"
        ln -s "$source" "$target"
        report replaced "$shown (the old one is kept as $(rp_tilde "$target").backup)"
        return
    elif [ -L "$target" ]; then
        old=$(readlink "$target")
        rm "$target"
        ln -s "$source" "$target"
        report replaced "$shown (it linked to $(rp_tilde "$old"))"
        return
    fi

    ln -s "$source" "$target"
    report new "$shown"
}

# show_output — what sd-layout and herdr-skills print, as marks: what they
# wrote is new, what they rewrote updated, what was there already in place,
# what needs a hand to do, and anything else a plain line. Fed with < <(…),
# never a pipe: a function at the end of a pipe runs in a subshell, and the
# counts would go with it.
show_output() {
    local line first
    while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] || continue
        line=${line#"Herdr app: "}
        line=${line//"$HOME"\//\~/}
        first=$(printf '%s' "${line%"${line#?}"}" | tr '[:lower:]' '[:upper:]')
        line=$first${line#?}
        case $line in
            *"already there"* | *": up to date"* | "Claude Code skill "*": no "*" installed" | \
            "MCP server "*": no "*" installed")
                report already "$line" ;;
            "Wrote "*) report new "$line" ;;
            "Updated "*) report updated "$line" ;;
            *"not linked yet"* | *"Power Tools "* | "No "*" yet."* | *"is not JSON"* | *"printed nothing"* | \
            *"add by hand"*)
                report todo "$line" ;;
            *) report log "$line" ;;
        esac
    done
}

# ensure_rc_block FILE PATTERN TEXT [OPEN CLOSE] — append TEXT to FILE between
# marker lines, unless FILE already mentions PATTERN (a hand-written source
# line from an older setup counts: it is never duplicated or rewritten).
# OPEN / CLOSE: the markers, for a file that is not shell (markdown's are
# HTML comments).
ensure_rc_block() {
    local file=$1 pattern=$2 text=$3
    local open=${4:-"# >>> sd-dotfiles >>>"} close=${5:-"# <<< sd-dotfiles <<<"}
    if [ -f "$file" ] && grep -qF "$pattern" "$file"; then
        report already "$(rp_tilde "$file") ($pattern)"
        return
    fi
    {
        [ -s "$file" ] && echo
        echo "$open"
        printf '%s\n' "$text"
        echo "$close"
    } >> "$file"
    report new "$(rp_tilde "$file"): added the sd-dotfiles block ($pattern)"
}

# add_git_include FILE — include FILE from ~/.gitconfig unless an include of
# the same repo file (any spelling of the path) is already there.
add_git_include() {
    local rel=$1
    if git config --global --get-all include.path 2>/dev/null | grep -qF "$rel"; then
        report already "git config includes $rel"
        return
    fi
    git config --global --add include.path "$DOTFILES_DIR_GIT/$rel"
    report new "git config includes $rel"
}

# ensure_claude_statusline — point Claude Code's statusLine at the linked
# script, unless settings.json already has a statusLine (ours or anyone's: a
# choice already made is never overwritten). A missing file is written; an
# existing one is merged with jq, else python3, and written back through any
# symlink. Neither, or JSON that does not parse: say what to add by hand.
ensure_claude_statusline() {
    local file="$CLAUDE_DIR/settings.json" cmd tmp
    if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
        cmd="$CLAUDE_DIR/statusline.sh"
    else
        # shellcheck disable=SC2088  # Claude Code runs it in a shell, which expands ~
        cmd="~/.claude/statusline.sh"
    fi
    if [ -f "$file" ] && grep -q '"statusLine"' "$file"; then
        if grep -qF "\"$cmd\"" "$file" || grep -qF "\"$CLAUDE_DIR/statusline.sh\"" "$file"; then
            report already "$(rp_tilde "$file"): statusLine"
        else
            report todo "$(rp_tilde "$file") has a statusLine of its own, so it is left as it is."
            report_more "To use this one, set statusLine.command to $cmd"
        fi
        return
    fi
    if [ ! -s "$file" ]; then
        printf '{\n  "statusLine": {\n    "type": "command",\n    "command": "%s"\n  }\n}\n' \
            "$cmd" > "$file"
        report new "$(rp_tilde "$file"): statusLine (a new file)"
        return
    fi
    tmp="$file.sd-dotfiles.$$"
    if command -v jq >/dev/null 2>&1 &&
        jq --arg c "$cmd" '. + {statusLine: {type: "command", command: $c}}' "$file" > "$tmp" 2>/dev/null; then
        :
    elif command -v python3 >/dev/null 2>&1 && python3 - "$file" "$cmd" > "$tmp" 2>/dev/null <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    d = json.load(f)
d["statusLine"] = {"type": "command", "command": sys.argv[2]}
print(json.dumps(d, indent=2))
PY
    then
        :
    else
        rm -f "$tmp"
        report todo "Could not add the statusLine to $(rp_tilde "$file") (no jq or python3, or it is not valid JSON)."
        report_more "Add by hand:  \"statusLine\": { \"type\": \"command\", \"command\": \"$cmd\" }"
        return
    fi
    cat "$tmp" > "$file" && rm -f "$tmp"
    report new "$(rp_tilde "$file"): statusLine"
}

# ensure_claude_mods — have Claude Code load this repo's mods (claude/mods/*)
# in every session. A folder outside a command line reaches it only through
# CLAUDE_CODE_PLUGIN_DIRS, read from the process or from settings.json's
# `env` block, so it goes there. What the list already holds stays where it
# is; an entry for one of our mods from elsewhere (a checkout that moved)
# gives way to this checkout's. Written as ~/… when the checkout is under
# $HOME, as the git include is. jq, else python3, as for the status line.
ensure_claude_mods() {
    local file="$CLAUDE_DIR/settings.json" d p rest names="" want="" cur="" new="" missing="" tmp
    for d in "$DOTFILES_DIR"/claude/mods/*/; do
        [ -f "$d.claude-plugin/plugin.json" ] || continue
        d=${d%/}
        names="$names:${d##*/}"
        # shellcheck disable=SC2088  # Claude Code expands the ~ itself
        case "$d" in "$HOME"/*) d="~/${d#"$HOME"/}" ;; esac
        want="$want${want:+:}$d"
    done
    [ -n "$want" ] || return 0
    if [ -s "$file" ]; then
        if command -v jq >/dev/null 2>&1; then
            cur=$(jq -r '.env.CLAUDE_CODE_PLUGIN_DIRS // ""' "$file" 2>/dev/null) || cur="?"
        elif command -v python3 >/dev/null 2>&1; then
            cur=$(python3 -c 'import json, sys
print(json.load(open(sys.argv[1])).get("env", {}).get("CLAUDE_CODE_PLUGIN_DIRS", ""))' "$file" 2>/dev/null) || cur="?"
        else
            cur="?"
        fi
        if [ "$cur" = "?" ]; then
            report todo "Could not add the Claude Code mods to $(rp_tilde "$file") (no jq or python3, or it is not valid JSON)."
            report_more "Add by hand:  \"env\": { \"CLAUDE_CODE_PLUGIN_DIRS\": \"$want\" }"
            return
        fi
    fi
    rest=$want
    while [ -n "$rest" ]; do
        p=${rest%%:*}
        case "$rest" in *:*) rest=${rest#*:} ;; *) rest="" ;; esac
        case ":$cur:" in *":$p:"*) ;; *) missing="$missing $p" ;; esac
    done
    if [ -z "$missing" ]; then
        report already "$(rp_tilde "$file"): Claude Code mods (env.CLAUDE_CODE_PLUGIN_DIRS)"
        return
    fi
    # Keep every entry but one naming a mod of ours from another place.
    rest=$cur
    while [ -n "$rest" ]; do
        p=${rest%%:*}
        case "$rest" in *:*) rest=${rest#*:} ;; *) rest="" ;; esac
        p=${p%/}
        [ -n "$p" ] || continue
        case "${p%/*}" in
            */claude/mods) case "$names:" in *":${p##*/}:"*) continue ;; esac ;;
        esac
        case ":$want:" in *":$p:"*) continue ;; esac
        new="$new${new:+:}$p"
    done
    new="$new${new:+:}$want"
    if [ ! -s "$file" ]; then
        printf '{\n  "env": {\n    "CLAUDE_CODE_PLUGIN_DIRS": "%s"\n  }\n}\n' "$new" > "$file"
        report new "$(rp_tilde "$file"): Claude Code loads the mods in claude/mods (a new file)"
        return
    fi
    tmp="$file.sd-dotfiles.$$"
    if command -v jq >/dev/null 2>&1 &&
        jq --arg v "$new" '.env = ((.env // {}) + {CLAUDE_CODE_PLUGIN_DIRS: $v})' "$file" > "$tmp" 2>/dev/null; then
        :
    elif command -v python3 >/dev/null 2>&1 && python3 - "$file" "$new" > "$tmp" 2>/dev/null <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    d = json.load(f)
d.setdefault("env", {})["CLAUDE_CODE_PLUGIN_DIRS"] = sys.argv[2]
print(json.dumps(d, indent=2))
PY
    then
        :
    else
        rm -f "$tmp"
        report todo "Could not add the Claude Code mods to $(rp_tilde "$file")."
        report_more "Add by hand:  \"env\": { \"CLAUDE_CODE_PLUGIN_DIRS\": \"$new\" }"
        return
    fi
    cat "$tmp" > "$file" && rm -f "$tmp"
    report new "$(rp_tilde "$file"): Claude Code loads the mods in claude/mods (env.CLAUDE_CODE_PLUGIN_DIRS)"
}

# ensure_herdr_app_settings — the Herdr app's settings.json gets this repo's
# theme and the prompt's Nerd Font, each only when it has none: Herdr writes
# the file itself (Settings), so it is merged, never linked, and a choice
# already made is never overwritten. jq, else python3; neither, or JSON that
# does not parse: say what to add by hand.
ensure_herdr_app_settings() {
    local file="$HERDR_APP_DIR/settings.json" tmp missing=""
    local theme="sd-catppuccin-mocha" font="MesloLGS Nerd Font"
    if [ -s "$file" ]; then
        grep -q '"theme"' "$file" || missing="$missing theme"
        grep -q '"font"' "$file" || missing="$missing font"
        if [ -z "$missing" ]; then
            report already "$(rp_tilde "$file"): theme, font"
            return
        fi
    else
        printf '{\n  "theme": "%s",\n  "font": "%s"\n}\n' "$theme" "$font" > "$file"
        report new "$(rp_tilde "$file"): the sd-dotfiles theme and font (a new file)"
        return
    fi
    tmp="$file.sd-dotfiles.$$"
    if command -v jq >/dev/null 2>&1 &&
        jq --arg t "$theme" --arg f "$font" '{theme: $t, font: $f} + .' "$file" > "$tmp" 2>/dev/null; then
        :
    elif command -v python3 >/dev/null 2>&1 && python3 - "$file" "$theme" "$font" > "$tmp" 2>/dev/null <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    d = json.load(f)
d.setdefault("theme", sys.argv[2])
d.setdefault("font", sys.argv[3])
print(json.dumps(d, indent=2))
PY
    then
        :
    else
        rm -f "$tmp"
        report todo "Could not add$missing to $(rp_tilde "$file") (no jq or python3, or it is not valid JSON)."
        report_more "Add by hand:  \"theme\": \"$theme\", \"font\": \"$font\""
        return
    fi
    cat "$tmp" > "$file" && rm -f "$tmp"
    report new "$(rp_tilde "$file"):$missing"
}

printf '%sInstalling sd-dotfiles%s from %s\n' "$RP_C_TITLE" "$RP_C_OFF" "$(rp_tilde "$DOTFILES_DIR")"

# Shell rc files: bash and zsh each source their entry point, which pulls in
# the shared shell/ layer. Written as a marked block (idempotent); an
# existing hand-written `source …/bash/.bash_rc` line is left as it is.
section "Shell"
if [ "$DO_SHELL_RC" = 1 ]; then
    ensure_rc_block "$HOME/.bashrc" "bash/.bash_rc" \
"export DOTFILES_DIR=\"$DOTFILES_DIR_RC\"
source \"\$DOTFILES_DIR/bash/.bash_rc\""
    ensure_rc_block "$HOME/.zshrc" "zsh/.zshrc" \
"export DOTFILES_DIR=\"$DOTFILES_DIR_RC\"
source \"\$DOTFILES_DIR/zsh/.zshrc\""
    # Ubuntu's /etc/zsh/zshrc runs a compinit of its own before ~/.zshrc
    # unless ~/.zshenv says not to. zsh/.zshrc runs compinit itself (with -i,
    # after putting Homebrew's completions on fpath), so the global one only
    # doubles the startup cost — and, when any completion dir is group-
    # writable, asks "Ignore insecure directories?" in every new shell.
    # Everywhere else the variable means nothing.
    ensure_rc_block "$HOME/.zshenv" "skip_global_compinit" \
'skip_global_compinit=1  # zsh/.zshrc runs compinit itself (see install.sh)'
    # A bash LOGIN shell (what macOS terminals start) reads ~/.bash_profile and
    # never ~/.bashrc unless told to. Linux distros already ship that line in
    # ~/.profile, so only macOS gets it.
    if [ "$OS" = macos ]; then
        ensure_rc_block "$HOME/.bash_profile" ".bashrc" \
'[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"'
    fi
else
    report warn "Left ~/.bashrc, ~/.zshrc and ~/.zshenv alone (--no-shell-rc)."
fi

# Git: aliases + the delta pager config (which falls back to less/cat when
# delta is missing, so including it is safe on any machine).
section "Git"
if [ "$DO_GITCONFIG" != 1 ]; then
    report warn "Left ~/.gitconfig alone (--no-gitconfig)."
elif ! command -v git >/dev/null 2>&1; then
    report todo "No git here: run ./install.sh again once it is installed, for its aliases and delta."
else
    add_git_include "git/git-aliases.gitconfig"
    add_git_include "git/delta.gitconfig"
fi

section "Editors"
# Neovim configuration
mkdir -p "$HOME/.config"
create_symlink "$DOTFILES_DIR/nvim" "$HOME/.config/nvim"

# Vim configuration (the plugin-free ~/.vimrc for logs / run dirs — the
# companion to nvim/, not a copy of it). Machine-specific overrides belong in
# ~/.vimrc.local, which the vimrc sources and this repo never touches.
create_symlink "$DOTFILES_DIR/vim/.vimrc" "$HOME/.vimrc"

# Lazygit configuration (only the config file — lazygit writes state.yml
# next to it, which must stay local and out of the repo). lazygit's own answer
# for where that is wins; without lazygit yet, its platform default: macOS
# puts it under ~/Library/Application Support unless XDG_CONFIG_HOME is set.
LAZYGIT_DIR=""
if command -v lazygit >/dev/null 2>&1; then
    LAZYGIT_DIR=$(lazygit --print-config-dir 2>/dev/null | tail -n 1) || LAZYGIT_DIR=""
    case "$LAZYGIT_DIR" in /*) ;; *) LAZYGIT_DIR="" ;; esac
fi
if [ -z "$LAZYGIT_DIR" ]; then
    if [ -n "${XDG_CONFIG_HOME:-}" ]; then
        LAZYGIT_DIR="$XDG_CONFIG_HOME/lazygit"
    elif [ "$OS" = macos ]; then
        LAZYGIT_DIR="$HOME/Library/Application Support/lazygit"
    else
        LAZYGIT_DIR="$HOME/.config/lazygit"
    fi
fi
mkdir -p "$LAZYGIT_DIR"
create_symlink "$DOTFILES_DIR/lazygit/config.yml" "$LAZYGIT_DIR/config.yml"

# Sublime Text configuration: the whole sublime/ dir becomes Packages/User,
# so settings edited inside Sublime land straight in the repo. Machine-local
# files plugins drop there are filtered by sublime/.gitignore. Prefers the
# ST4 dir, falls back to ST3, and pre-creates the ST4 path if Sublime hasn't
# run yet (Sublime picks it up on first launch). macOS keeps it under
# ~/Library/Application Support; the keymap there is "Default (OSX)".
if [ "$OS" = macos ]; then
    SUBLIME_CONFIG="$HOME/Library/Application Support/Sublime Text"
    if [ ! -d "$SUBLIME_CONFIG" ] && [ -d "$HOME/Library/Application Support/Sublime Text 3" ]; then
        SUBLIME_CONFIG="$HOME/Library/Application Support/Sublime Text 3"
    fi
else
    SUBLIME_CONFIG="$HOME/.config/sublime-text"
    if [ ! -d "$SUBLIME_CONFIG" ] && [ -d "$HOME/.config/sublime-text-3" ]; then
        SUBLIME_CONFIG="$HOME/.config/sublime-text-3"
    fi
fi
mkdir -p "$SUBLIME_CONFIG/Packages"
create_symlink "$DOTFILES_DIR/sublime" "$SUBLIME_CONFIG/Packages/User"

section "Terminals and multiplexers"
# Tmux configuration
create_symlink "$DOTFILES_DIR/tmux/.tmux.conf" "$HOME/.tmux.conf"
mkdir -p "$HOME/.config/tmux"
create_symlink "$DOTFILES_DIR/tmux/scripts" "$HOME/.config/tmux/scripts"

# Ghostty: read from ~/.config/ghostty/config on macOS and Linux alike.
# File-level, like lazygit: Ghostty may keep other files beside it.
mkdir -p "$HOME/.config/ghostty"
create_symlink "$DOTFILES_DIR/ghostty/config" "$HOME/.config/ghostty/config"

# herdr configuration. File-level symlinks, not the whole dir: herdr keeps
# installed plugin checkouts, per-plugin config and runtime state under
# ~/.config/herdr/plugins/, none of which belongs in the repo — same reasoning
# as lazygit's config.yml above. herdr edits config.toml in place for a few
# settings (theme, sound, toasts), and those writes are textual key upserts, so
# they land in the repo as a normal diff without disturbing the rest of the file.
mkdir -p "$HOME/.config/herdr"
create_symlink "$DOTFILES_DIR/herdr/config.toml" "$HOME/.config/herdr/config.toml"

# The herdr-spreader layout, at the path that plugin reads
# (`herdr plugin config-dir herdr-spreader`). Pre-creating the directory means
# the link works before the plugin is ever installed.
mkdir -p "$HOME/.config/herdr/plugins/config/herdr-spreader"
create_symlink "$DOTFILES_DIR/herdr/spreader.yaml" \
    "$HOME/.config/herdr/plugins/config/herdr-spreader/config.yaml"

# Rex (the terminal + multiplexer): its server reads
# $XDG_CONFIG_HOME/rex/init.lua, else ~/.config/rex/init.lua. File-level, like
# herdr's: the directory is Rex's, the file is ours. Rex does not watch it —
# `rex config reload` (or Ctrl+b r) after a change.
REX_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
mkdir -p "$REX_DIR"
create_symlink "$DOTFILES_DIR/rex/init.lua" "$REX_DIR/init.lua"

# The Herdr app (the desktop app, herdrdev/herdr-app — not the herdr TUI
# above). Its home is $HERDR_APP_HOME, else $XDG_CONFIG_HOME/herdr-app, else
# ~/.config/herdr-app, on macOS too. What goes there (see herdr-app/):
#   keys.json         herdr-app/keys.json, keys.macos.json on a Mac (both
#                     written by herdr-app/gen-keys). File-level; Herdr watches
#                     it, so a change applies at once. Herdr's own keys.json,
#                     if it had written one, is kept as keys.json.backup.
#   mods/sd-*         directory links: the Ctrl+b popup, Alt+hjkl, open in nvim,
#                     the nvim / lazygit buttons, the nvim-tree explorer, the
#                     tmux-style pane header. Herdr reads mods at start:
#                     Ctrl+b r restarts it. (Herdr Power Tools' mods are
#                     fetched, not linked from here: herdr-app/powertools,
#                     which the tool installers run.)
#   themes/sd-*.json  the five terminal themes (rex/gen-themes), file by file
#   settings.json     the theme and font, only where none is set (merged)
#   layouts/sd.json   the SD layout, written once from Herdr's own main.json by
#                     herdr-app/sd-layout — after Herdr has started once; an
#                     older SD gains the blocks it lacks (the old file kept),
#                     and uses the Power Tools mods exactly where installed
#   AGENTS.local.md   a marked block pointing agents at herdr-app/agent-notes.md
#                     (below)
section "Herdr app"
HERDR_APP_DIR="${HERDR_APP_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/herdr-app}"
mkdir -p "$HERDR_APP_DIR/mods" "$HERDR_APP_DIR/themes"
herdr_app_keys=keys.json
[ "$OS" = macos ] && herdr_app_keys=keys.macos.json
create_symlink "$DOTFILES_DIR/herdr-app/$herdr_app_keys" "$HERDR_APP_DIR/keys.json"
for mod in "$DOTFILES_DIR"/herdr-app/mods/sd-*; do
    [ -d "$mod" ] || continue
    create_symlink "$mod" "$HERDR_APP_DIR/mods/${mod##*/}"
done
for theme in "$DOTFILES_DIR"/herdr-app/themes/*.json; do
    [ -e "$theme" ] || continue
    create_symlink "$theme" "$HERDR_APP_DIR/themes/${theme##*/}"
done
ensure_herdr_app_settings
# AGENTS.local.md: the app's guide for agents (its AGENTS.md, rewritten on
# every start) has them read this file, and keep their notes about the
# machine in it; Herdr never writes it. So it is not a link, which would put
# an agent's notes in the repo, but a block appended once, pointing at the
# repo's herdr-app/agent-notes.md: which files here are links or generated,
# and what to change instead. The person's own lines stay as they are.
ensure_rc_block "$HERDR_APP_DIR/AGENTS.local.md" "herdr-app/agent-notes.md" \
"This Herdr app was set up by sd-dotfiles, the person's dotfiles repository
at $DOTFILES_DIR_GIT. Its keys.json, sd-* mods and sd-* themes are links into
that repository, or files its scripts write. Before changing keys, layouts,
themes or mods, read $DOTFILES_DIR_GIT/herdr-app/agent-notes.md: it says
which file to change instead. Notes about this machine go outside this block." \
    "<!-- >>> sd-dotfiles >>> -->" "<!-- <<< sd-dotfiles <<< -->"
if command -v python3 >/dev/null 2>&1; then
    show_output < <(python3 "$DOTFILES_DIR/herdr-app/sd-layout" 2>&1)
else
    report todo "No python3, so no SD layout (herdr-app/sd-layout writes it)."
fi

# Claude Code: the status line (claude/statusline.sh — prompt-tc's capsules
# over model, directory, git changes and the context window). A file-level
# link, like lazygit's: ~/.claude is Claude Code's own state directory
# (sessions, history, credentials), none of which belongs in the repo.
# CLAUDE_CONFIG_DIR, when set, is where Claude Code keeps it instead.
section "Claude Code"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
mkdir -p "$CLAUDE_DIR"
create_symlink "$DOTFILES_DIR/claude/statusline.sh" "$CLAUDE_DIR/statusline.sh"
if [ "$DO_CLAUDE" = 1 ]; then
    ensure_claude_statusline
fi
# Claude Code mods (claude/mods/*: sd-sidebar, a sidebar of agents, tasks,
# context and limits, git and files, and replies kept to a readable width),
# loaded from this checkout through settings.json's env block, so a pull
# reaches every session and a running one reloads them on its own.
if [ "$DO_CLAUDE" = 1 ]; then
    ensure_claude_mods
fi
# Claude Code's terminal themes: one per prompt scheme (claude/themes/sd-*.json,
# written by claude/gen-themes). Claude Code lists every file in its themes
# directory in /theme. Linked file by file, so a theme made with /theme's
# "New custom theme…" stays in that directory and out of the repo. Picking one
# is left to /theme.
mkdir -p "$CLAUDE_DIR/themes"
for theme in "$DOTFILES_DIR"/claude/themes/*.json; do
    [ -e "$theme" ] || continue
    create_symlink "$theme" "$CLAUDE_DIR/themes/${theme##*/}"
done
# Claude Code skills for herdr, the Herdr app and herdr-core (hc), each
# written from that program's own `--skill` (claude/herdr-skills), so it
# matches the version installed here; nothing for a program that is not.
# getdotfiles runs it again after a pull, which follows a Herdr update.
if [ "$DO_HERDR_SKILLS" = 1 ]; then
    show_output < <("$DOTFILES_DIR/claude/herdr-skills" 2>&1)
fi

# The change tour in Neovim (ai/nvim-mcp): the MCP server registered with
# each coding agent installed here (Claude Code, Codex, OpenCode), at its
# place in this checkout, so a pull updates it with nothing to run.
if [ "$DO_MCP" = 1 ]; then
    section "Coding agents"
    show_output < <("$DOTFILES_DIR/ai/nvim-mcp/install" 2>&1)
fi

report_summary
echo
echo "Open a new terminal (or: exec \$SHELL -l) to load the shell config."
echo "Tools: bash installers/install-$([ "$OS" = macos ] && echo macos || echo linux)-tools.sh  (add --with-radio for bin/sd-radio's player)"