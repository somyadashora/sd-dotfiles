#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR

# macOS installer for this dotfiles/Neovim setup.
#
# Homebrew installs the tools (installers/Brewfile, one entry at a time); this
# script adds what Homebrew does not carry: the zsh/bash abbreviation plugins,
# fzf-git.sh, the bat themes, tmux's plugins and terminfo, the SystemVerilog
# language servers and herdr's plugins. Safe to re-run: every step checks
# before it acts, and a second run only upgrades what is outdated.
#
# Written for macOS's own /bin/bash 3.2, because that is what runs it on a new
# Mac: no associative arrays, no ${x,,}, no mapfile, and no "${arr[@]}" of an
# array that may be empty (an unbound-variable error under set -u before 4.4).

# Refuse to run sourced. This script exits on a fatal error, and an `exit` in a
# sourced script kills the shell that sourced it — which from the outside looks
# exactly like the terminal dying on its own. (The transcript redirection in
# start_transcript would outlive the run too.) Checked BEFORE `set -e`, so the
# shell that sourced it is not left with -e — and killed by this very return.
if (return 0 2>/dev/null); then
  printf 'Run this script, do not source it: bash installers/install-macos-tools.sh\n' >&2
  return 2
fi

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
OPT_DIR="${OPT_DIR:-$HOME/.somyadashora/sd-tools}"
VERSION_DIR="${OPT_DIR}/.versions"
BREWFILE="${BREWFILE:-$SCRIPT_DIR/Brewfile}"
BREWFILE_RADIO="${BREWFILE_RADIO:-$SCRIPT_DIR/Brewfile.radio}"
FORCE=0
SKIP_CASKS=0
SKIP_HERDR=0
SKIP_PRISMANTIS=0
SKIP_RUSTUP=0
WITH_RADIO=0
NO_LOG=0
LOG_FILE="${LOG_FILE:-$OPT_DIR/install-macos-tools.log}"
# The option loop below shifts the script's positional parameters, so `$@` is
# empty by the time main runs. Snapshot the invocation for the log header here.
SD_ARGV="$*"

usage() {
  cat <<'USAGE'
Usage: bash installers/install-macos-tools.sh [options]

Options:
  --force        Re-fetch everything this script downloads itself (plugins,
                 themes, language servers) even when it is current. Homebrew
                 packages are upgraded whenever they are outdated, with or
                 without it.
  --skip-casks   Do not install the casks in the Brewfile (fonts, Ghostty).
  --skip-herdr   Do not install herdr, its plugins or the Herdr app's powertools.
  --skip-rustup  Do not bootstrap Rust/cargo via rustup; the two herdr plugins
                 that build from source are then skipped.
  --skip-prismantis
                 Do not install the prismantis mod for Claude Code.
  --with-radio   Also install what bin/sd-radio plays with: the entries of
                 installers/Brewfile.radio (mpv, yt-dlp).
  --no-log       Do not write a transcript of this run to LOG_FILE.
  -h, --help     Show this help.

Environment overrides:
  BIN_DIR    Directory for command symlinks. Default: ~/.local/bin
  OPT_DIR    Directory for downloaded tool payloads. Default: ~/.somyadashora/sd-tools
  BREWFILE   The package list. Default: installers/Brewfile
  BREWFILE_RADIO  The --with-radio list. Default: installers/Brewfile.radio
  LOG_FILE   Transcript of the run. Default: $OPT_DIR/install-macos-tools.log

Homebrew itself is installed first if it is missing (it asks for your
password once, and brings the Xcode Command Line Tools with it).
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force) FORCE=1 ;;
    --skip-casks) SKIP_CASKS=1 ;;
    --skip-herdr) SKIP_HERDR=1 ;;
    --skip-prismantis) SKIP_PRISMANTIS=1 ;;
    --skip-rustup) SKIP_RUSTUP=1 ;;
    --with-radio) WITH_RADIO=1 ;;
    --no-log) NO_LOG=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# log / ok / warn / die, sections and the closing summary: lib/report.sh,
# shared with the Linux and Termux installers and install.sh.
# shellcheck source=lib/report.sh
. "$SCRIPT_DIR/lib/report.sh"
have() { command -v "$1" >/dev/null 2>&1; }

require_macos() {
  [[ "$(uname -s)" == "Darwin" ]] || die "This script is for macOS only (Linux: install-linux-tools.sh)."
}

# Everything below uses only plain curl/git — no GitHub API, no tokens, the
# same rule as install-linux-tools.sh (api.github.com 403s when rate-limited).

latest_tag() {
  # `releases/latest` on the plain website 302-redirects to
  # `releases/tag/<TAG>`, resolved with a HEAD request. Prints nothing on
  # failure so callers can warn-and-skip under set -e.
  local repo=$1 final
  final=$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
    "https://github.com/${repo}/releases/latest" 2>/dev/null) || true
  case "$final" in
    */releases/tag/*) printf '%s\n' "${final##*/}" ;;
  esac
}

latest_commit() {
  local repo=$1 branch=${2:-master}
  git ls-remote "https://github.com/${repo}" "refs/heads/${branch}" 2>/dev/null | cut -f1 || true
}

strip_v() { printf '%s' "${1#v}"; }
extract_version() { grep -Eo '[0-9]+([.][0-9]+)+' | head -n 1; }

# version_ge A B — A >= B, compared field by field as numbers. Done in bash
# rather than with `sort -V`, which not every macOS sort has.
version_ge() {
  local a=$1 b=$2 x y
  while [[ -n "$a" || -n "$b" ]]; do
    x=${a%%.*}; y=${b%%.*}
    case "$a" in *.*) a=${a#*.} ;; *) a="" ;; esac
    case "$b" in *.*) b=${b#*.} ;; *) b="" ;; esac
    x=${x//[^0-9]/}; y=${y//[^0-9]/}
    x=${x:-0}; y=${y:-0}
    if (( 10#$x > 10#$y )); then return 0; fi
    if (( 10#$x < 10#$y )); then return 1; fi
  done
  return 0
}

needs_update() {
  local label=$1 command_name=$2 latest=$3 latest_version installed_version
  # The installer-managed binary in BIN_DIR first (see install-linux-tools.sh).
  local PATH="$BIN_DIR:$PATH"
  latest_version=$(strip_v "$latest")
  [[ "$FORCE" == 1 ]] && return 0
  have "$command_name" || return 0
  installed_version=$("$command_name" --version </dev/null 2>/dev/null | extract_version || true)
  if [[ -z "$installed_version" ]]; then
    warn "Could not detect ${label} version; reinstalling."
    return 0
  fi
  if version_ge "$installed_version" "$latest_version"; then
    ok "${label} is current (${installed_version})."
    return 1
  fi
  log "Updating ${label}: ${installed_version} -> ${latest_version}"
  RP_WAS=$installed_version
  return 0
}

needs_exact_tag_update() {
  local label=$1 command_name=$2 latest_tag_value=$3
  local PATH="$BIN_DIR:$PATH"
  [[ "$FORCE" == 1 ]] && return 0
  have "$command_name" || return 0
  if "$command_name" --version </dev/null 2>&1 | grep -Fq "$latest_tag_value"; then
    ok "${label} is current (${latest_tag_value})."
    return 1
  fi
  return 0
}

tmpdir() { mktemp -d "${TMPDIR:-/tmp}/sd-macos-tools.XXXXXX"; }
prepare_dirs() { mkdir -p "$BIN_DIR" "$OPT_DIR" "$VERSION_DIR"; }

download() {
  local url=$1 output=$2
  log "Downloading ${url}"
  curl -fsSL -o "$output" "$url"
}

link_binary() {
  local target=$1 name=$2
  mkdir -p "$BIN_DIR"
  ln -sfn "$target" "$BIN_DIR/$name"
}

# `</dev/null`: a just-downloaded binary that finds a terminal to read from can
# sit on it forever instead of answering.
test_binary() { "$1" --version </dev/null >/dev/null 2>&1; }

# Run herdr away from this terminal — see sandbox_run in install-linux-tools.sh
# for why (herdr is a multiplexer: one that claims the controlling tty, or
# signals the shell's process group, closes the window and the scrollback).
# macOS has neither `setsid` nor `timeout`, so the same three guarantees come
# from the perl that ships with it: alarm() for the timeout (it survives exec),
# setsid() for a session with no controlling terminal, and no stdin.
sandbox_run() {
  local timeout_seconds=$1
  shift
  if have setsid && setsid -w true >/dev/null 2>&1; then
    if have timeout; then
      setsid -w timeout -k 10 "$timeout_seconds" "$@" </dev/null
    else
      setsid -w "$@" </dev/null
    fi
  elif have perl; then
    perl -MPOSIX -e 'alarm(shift @ARGV); POSIX::setsid(); exec { $ARGV[0] } @ARGV or exit 127' \
      "$timeout_seconds" "$@" </dev/null
  else
    "$@" </dev/null
  fi
}

# Terminal scrollback is not evidence you can rely on: a window that closes
# takes it along. The log file is still there afterwards.
start_transcript() {
  [[ "$NO_LOG" == 1 ]] && return 0
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || return 0
  printf '\n===== %s | %s =====\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" \
    >> "$LOG_FILE" 2>/dev/null || return 0
  # The terminal gets the colours; the file gets the same lines without them.
  # LC_ALL=C: BSD sed in a UTF-8 locale dies on a byte that is not valid
  # UTF-8, which any tool's output may hold, and tee and this script with it.
  exec > >(tee >(LC_ALL=C sed "s/${RP_ESC}\[[0-9;]*m//g" >> "$LOG_FILE")) 2>&1
  log "Transcript of this run: $(rp_tilde "$LOG_FILE")"
}

# Make cargo available, bootstrapping a Rust toolchain via rustup when it is
# missing (into ~/.cargo and ~/.rustup, no sudo). Non-zero if cargo still
# cannot be found afterwards.
ensure_cargo() {
  have cargo && return 0
  # shellcheck source=/dev/null
  [[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"
  have cargo && return 0
  [[ "$SKIP_RUSTUP" == 1 ]] && return 1
  log "Bootstrapping Rust/cargo via rustup (no sudo, into ~/.cargo and ~/.rustup)"
  if ! curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
      | sh -s -- -y --no-modify-path --profile minimal; then
    warn "rustup bootstrap failed."
    return 1
  fi
  # shellcheck source=/dev/null
  [[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"
  have cargo
}

# ─── Xcode Command Line Tools + Homebrew ──────────────────────────────────────

# The compiler nvim-treesitter builds parsers with, `make` for
# telescope-fzf-native, and Apple's git. Homebrew's own installer installs
# them when it runs, so this only matters on a Mac that has Homebrew already.
check_xcode_clt() {
  if xcode-select -p >/dev/null 2>&1; then
    ok "Xcode Command Line Tools are already installed."
    return 0
  fi
  warn "Xcode Command Line Tools are missing; opening Apple's installer."
  xcode-select --install >/dev/null 2>&1 || true
  warn "Finish that dialog, then re-run this script. (nvim-treesitter cannot compile parsers without them.)"
  return 1
}

find_brew() {
  local candidate
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [[ -x "$candidate" ]] && { printf '%s\n' "$candidate"; return 0; }
  done
  command -v brew 2>/dev/null
}

ensure_homebrew() {
  local brew
  brew=$(find_brew) || true
  if [[ -n "$brew" ]]; then
    ok "Homebrew is already installed ($brew)."
    return 0
  fi
  # The documented install command. It is interactive (sudo password, RETURN
  # to confirm) on purpose: stdin stays this terminal.
  log "Installing Homebrew (asks for your password; installs the Xcode Command Line Tools too)"
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  brew=$(find_brew) || true
  [[ -n "$brew" ]] || die "Homebrew did not install; see the output above."
  ok "Installed Homebrew ($brew)."
}

# What `brew shellenv` sets, for the rest of this run (run in the main shell,
# not a step: a step's subshell would forget it). By hand rather than eval'ing
# shellenv, whose output depends on which shell brew thinks it is talking to.
use_homebrew() {
  local brew prefix
  brew=$(find_brew) || true
  [[ -n "$brew" ]] || return 1
  prefix=$(cd "$(dirname "$brew")/.." && pwd)
  export HOMEBREW_PREFIX="$prefix"
  export PATH="$prefix/bin:$prefix/sbin:$PATH"
  # One `brew update` (its own step) instead of one per install.
  export HOMEBREW_NO_AUTO_UPDATE=1
  export HOMEBREW_NO_ENV_HINTS=1
}

brew_update() {
  log "Updating Homebrew's package index"
  brew update
}

# The Brewfile's `brew "x"` / `cask "x"` lines as "kind name".
# brewfile_entries FILE — "brew NAME" / "cask NAME", one a line.
brewfile_entries() {
  sed -n -E 's/^[[:space:]]*(brew|cask)[[:space:]]+"([^"]+)".*/\1 \2/p' "$1"
}

# brew_version formula|cask NAME — the installed version, for the report.
brew_version() {
  brew list "--$1" --versions "$2" 2>/dev/null | awk 'NR == 1 { print $NF }' || true
}

# A formula Homebrew may know under another name. tree-sitter's CLI moved
# from `tree-sitter` to its own `tree-sitter-cli` formula; on a Homebrew that
# predates the split, the old name still carries the CLI.
formula_fallback() {
  case "$1" in
    tree-sitter-cli) echo tree-sitter ;;
  esac
}

brew_formula() {
  local name=$1 alt
  if ! brew info --formula "$name" >/dev/null 2>&1; then
    alt=$(formula_fallback "$name")
    if [[ -n "$alt" ]] && brew info --formula "$alt" >/dev/null 2>&1; then
      log "Homebrew has no formula ${name}; installing ${alt} instead."
      name=$alt
    else
      die "Homebrew has no formula named ${name}."
    fi
  fi
  if brew list --formula "$name" >/dev/null 2>&1; then
    if [[ -n "$(brew outdated --formula --quiet "$name" 2>/dev/null)" ]]; then
      RP_WAS=$(brew_version formula "$name")
      RP_WAS=${RP_WAS:-older}
      log "Upgrading ${name}"
      brew upgrade --formula "$name"
      ok "Upgraded ${name} $(brew_version formula "$name")."
    else
      ok "${name} is current."
    fi
    return 0
  fi
  log "Installing ${name}"
  brew install --formula "$name"
  ok "Installed ${name} $(brew_version formula "$name")."
}

font_present() {  # a glob under the user's or the system's font folder
  local f
  for f in "$HOME"/Library/Fonts/$1 /Library/Fonts/$1; do
    [[ -e "$f" ]] && return 0
  done
  return 1
}

# Casks whose app or font is already there from somewhere else (a download, a
# font installed by hand). `brew install --cask` refuses to overwrite those —
# it is not an error worth reporting, so it is checked for first.
cask_present_elsewhere() {
  case "$1" in
    ghostty) [[ -d /Applications/Ghostty.app ]] ;;
    font-meslo-lg-nerd-font) font_present 'MesloLGS*Nerd*' || font_present 'MesloLGS NF*' ;;
    font-sauce-code-pro-nerd-font) font_present 'SauceCodePro*Nerd*' ;;
    *) return 1 ;;
  esac
}

brew_cask() {
  local name=$1
  if brew list --cask "$name" >/dev/null 2>&1; then
    if [[ -n "$(brew outdated --cask --quiet "$name" 2>/dev/null)" ]]; then
      RP_WAS=$(brew_version cask "$name")
      RP_WAS=${RP_WAS:-older}
      log "Upgrading ${name}"
      brew upgrade --cask "$name"
      ok "Upgraded ${name} $(brew_version cask "$name")."
    else
      ok "${name} is current."
    fi
    return 0
  fi
  if cask_present_elsewhere "$name"; then
    ok "${name} is already installed (outside Homebrew); leaving it."
    return 0
  fi
  log "Installing ${name}"
  brew install --cask "$name"
  ok "Installed ${name} $(brew_version cask "$name")."
}

# ─── Pieces Homebrew does not carry ───────────────────────────────────────────

# zsh-abbrev-alias, from the library the three installers share. The other two
# zsh plugins come from the Brewfile, so only abbrev-alias is fetched here.
install_zsh_plugins() {
  local lib="$SCRIPT_DIR/lib/zsh-plugins.sh"
  [[ -f "$lib" ]] || die "Missing ${lib} (run this script from the repo checkout)."
  # shellcheck source=lib/zsh-plugins.sh
  . "$lib"
  sd_install_zsh_plugins --abbrev-only
}

# Same files, paths and markers as install-linux-tools.sh, so bash/.bash_rc
# and fzf/fzf.sh find them at one path on every platform.
install_abbrev_alias() {
  local sha marker dest url
  sha=$(latest_commit momo-lab/bash-abbrev-alias master)
  [[ -n "$sha" ]] || { warn "Could not resolve bash-abbrev-alias commit; skipping."; return 0; }
  marker="$VERSION_DIR/abbrev-alias"
  dest="$OPT_DIR/abbrev-alias/abbrev-alias.plugin.bash"
  if [[ "$FORCE" != 1 && -f "$marker" && "$(cat "$marker")" == "$sha" && -f "$dest" ]]; then
    ok "bash-abbrev-alias is current (${sha:0:7})."
    return 0
  fi
  url="https://raw.githubusercontent.com/momo-lab/bash-abbrev-alias/${sha}/abbrev-alias.plugin.bash"
  log "Installing bash-abbrev-alias (${sha:0:7})"
  mkdir -p "$OPT_DIR/abbrev-alias"
  curl -fsSL -o "$dest" "$url" || { warn "Download failed for bash-abbrev-alias; skipping."; return 0; }
  [[ -f "$marker" ]] && RP_WAS=$(cut -c1-7 "$marker")
  printf '%s\n' "$sha" > "$marker"
  ok "Installed bash-abbrev-alias (${sha:0:7})."
}

install_fzf_git() {
  local sha marker dest url
  sha=$(latest_commit junegunn/fzf-git.sh main)
  [[ -n "$sha" ]] || { warn "Could not resolve fzf-git.sh commit; skipping."; return 0; }
  marker="$VERSION_DIR/fzf-git"
  dest="$OPT_DIR/fzf-git/fzf-git.sh"
  if [[ "$FORCE" != 1 && -f "$marker" && "$(cat "$marker")" == "$sha" && -f "$dest" ]]; then
    ok "fzf-git.sh is current (${sha:0:7})."
    return 0
  fi
  url="https://raw.githubusercontent.com/junegunn/fzf-git.sh/${sha}/fzf-git.sh"
  log "Installing fzf-git.sh (${sha:0:7})"
  mkdir -p "$OPT_DIR/fzf-git"
  curl -fsSL -o "$dest" "$url" || { warn "Download failed for fzf-git.sh; skipping."; return 0; }
  [[ -f "$marker" ]] && RP_WAS=$(cut -c1-7 "$marker")
  printf '%s\n' "$sha" > "$marker"
  ok "Installed fzf-git.sh (${sha:0:7})."
}

# One .tmTheme per prompt color scheme — the same five, from the same pinned
# sources, as install-linux-tools.sh (see the comment there).
install_bat_themes() {
  local themes_dir spec repo branch path file name sha marker url changed=0
  have bat || { warn "bat not on PATH; skipping bat themes."; return 0; }
  themes_dir="$(bat --config-dir)/themes"
  mkdir -p "$themes_dir"
  for spec in \
    'catppuccin/bat|main|themes/Catppuccin Mocha.tmTheme|Catppuccin Mocha.tmTheme' \
    'folke/tokyonight.nvim|main|extras/sublime/tokyonight_storm.tmTheme|tokyonight_storm.tmTheme' \
    'obergodmar/kanagawa-tmTheme|master|Kanagawa.tmTheme|Kanagawa.tmTheme' \
    'scottmckendry/cyberdream.nvim|main|extras/textmate/cyberdream.tmTheme|cyberdream.tmTheme' \
    'chriskempson/base16-textmate|master|Themes/base16-material-palenight.tmTheme|base16-material-palenight.tmTheme'
  do
    IFS='|' read -r repo branch path file <<< "$spec"
    name=${file%.tmTheme}
    sha=$(latest_commit "$repo" "$branch")
    [[ -n "$sha" ]] || { warn "Could not resolve ${repo} commit; skipping bat theme ${name}."; continue; }
    marker="$VERSION_DIR/bat-theme-${name// /-}"
    if [[ "$FORCE" != 1 && -f "$marker" && "$(cat "$marker")" == "$sha" && -f "$themes_dir/$file" ]]; then
      ok "bat theme ${name} is current (${sha:0:7})."
      continue
    fi
    url="https://raw.githubusercontent.com/${repo}/${sha}/${path// /%20}"
    log "Installing bat theme ${name} (${sha:0:7})"
    curl -fsSL -o "$themes_dir/$file" "$url" || { warn "Download failed for bat theme ${name}; skipping."; continue; }
    [[ -f "$marker" ]] && RP_WAS=$(cut -c1-7 "$marker")
    printf '%s\n' "$sha" > "$marker"
    ok "Installed bat theme ${name} (${sha:0:7})."
    changed=1
  done
  # Kanagawa's gutter fix-up, as on Linux (invisible line numbers otherwise).
  if [[ -f "$themes_dir/Kanagawa.tmTheme" ]] \
      && grep -A1 '<key>gutterForeground</key>' "$themes_dir/Kanagawa.tmTheme" | grep -q '#2A2A37'; then
    sed -i.sd-bak '/<key>gutterForeground<\/key>/{n;s/#2A2A37/#54546D/;}' "$themes_dir/Kanagawa.tmTheme" \
      && rm -f "$themes_dir/Kanagawa.tmTheme.sd-bak"
    changed=1
  fi
  if [[ "$changed" == 1 ]]; then
    bat cache --build >/dev/null
    log "Rebuilt bat's theme cache."
  fi
}

# tmux's default-terminal is tmux-256color, and macOS's ncurses (5.7) has no
# entry for it: nvim, less and htop inside tmux would fall back to a dumb
# terminal or refuse to start. Compile Homebrew ncurses' entry into
# ~/.terminfo with the SYSTEM tic, whose output the system curses reads.
# That tic stores numbers in 16 bits, so `pairs#0x10000` (65536) is lowered
# to the 32767 it can hold — 256 colors need nowhere near that many pairs.
install_terminfo() {
  local infocmp tmp
  if /usr/bin/infocmp tmux-256color >/dev/null 2>&1; then
    ok "terminfo tmux-256color is already known."
    return 0
  fi
  infocmp="${HOMEBREW_PREFIX:-/opt/homebrew}/opt/ncurses/bin/infocmp"
  [[ -x "$infocmp" ]] || die "No Homebrew ncurses to take tmux-256color from (brew install ncurses)."
  tmp=$(tmpdir)
  log "Compiling terminfo tmux-256color into ~/.terminfo"
  "$infocmp" -x tmux-256color > "$tmp/tmux-256color.src"
  sed -E 's/pairs#[0-9a-fA-Fx]+/pairs#32767/' "$tmp/tmux-256color.src" > "$tmp/tmux-256color.fixed"
  mkdir -p "$HOME/.terminfo"
  /usr/bin/tic -x -o "$HOME/.terminfo" "$tmp/tmux-256color.fixed"
  rm -rf "$tmp"
  /usr/bin/infocmp tmux-256color >/dev/null 2>&1 || die "tic ran but tmux-256color is still unknown."
  ok "Installed terminfo tmux-256color."
}

# TPM, then every @plugin in ~/.tmux.conf — headless, so tmux is themed the
# first time it starts instead of after a prefix+I. TPM's installer talks to
# a tmux server; it gets a private one (its own socket, `-f /dev/null`) rather
# than the default, because loading ~/.tmux.conf would run tmux-continuum's
# auto-restore and bring back the last saved sessions just to kill them. TPM
# reads the @plugin lines from ~/.tmux.conf itself; the one thing it takes
# from the server is TMUX_PLUGIN_MANAGER_PATH, which the `tpm` script would
# have set while loading the config, so it is set here the way tpm sets it.
install_tpm() {
  local tpm_dir="$HOME/.tmux/plugins/tpm" plugins_dir="$HOME/.tmux/plugins/"
  local sock socket rc=0 had=0
  [[ -f "$HOME/.tmux/plugins/tmux/catppuccin.tmux" ]] && had=1
  # tpm's own rule: a tmux.conf under XDG_CONFIG_HOME moves the plugins too.
  if [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/tmux.conf" ]]; then
    plugins_dir="${XDG_CONFIG_HOME:-$HOME/.config}/tmux/plugins/"
  fi
  if [[ -d "$tpm_dir/.git" ]]; then
    log "Updating TPM"
    git -C "$tpm_dir" pull --ff-only --quiet || warn "Could not update TPM; keeping the current checkout."
  else
    log "Installing TPM (Tmux Plugin Manager)"
    mkdir -p "$HOME/.tmux/plugins"
    git clone --quiet https://github.com/tmux-plugins/tpm "$tpm_dir" </dev/null \
      || die "Could not clone TPM."
  fi
  have tmux || { warn "tmux not on PATH; plugins install on first start with prefix+I."; return 0; }
  if [[ ! -f "$HOME/.tmux.conf" ]]; then
    warn "$HOME/.tmux.conf is missing (run ./install.sh); plugins install on first start with prefix+I."
    return 0
  fi
  sock="sd-install-$$"
  tmux -L "$sock" -f /dev/null new-session -d -s sd-install </dev/null \
    || { warn "Could not start a private tmux server; plugins install on first start with prefix+I."; return 0; }
  # Every failure from here on still reaches the kill-server below.
  tmux -L "$sock" set-environment -g TMUX_PLUGIN_MANAGER_PATH "$plugins_dir" || rc=$?
  socket=$(tmux -L "$sock" display-message -p '#{socket_path}' 2>/dev/null) || socket=""
  [[ -n "$socket" ]] || socket="${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$sock"
  log "Installing tmux plugins"
  (( rc != 0 )) || TMUX="$socket,0,0" "$tpm_dir/bin/install_plugins" </dev/null || rc=$?
  tmux -L "$sock" kill-server 2>/dev/null || true
  [[ -S "$socket" ]] && rm -f "$socket"
  (( rc == 0 )) || die "TPM could not install every plugin (prefix+I in tmux retries)."
  if (( had )); then ok "tmux plugins already installed."; else ok "Installed tmux plugins."; fi
}

# Verible's release carries one macOS build, made on Apple Silicon. On an
# Intel Mac it does not run, and this step says so and skips (nvim's Mason can
# still install verible there).
install_verible() {
  local tag asset url tmp archive root target tool
  tag=$(latest_tag chipsalliance/verible)
  [[ -n "$tag" ]] || { warn "Could not resolve the latest Verible release; skipping."; return 0; }
  needs_exact_tag_update verible verible-verilog-ls "$tag" || return 0
  asset="verible-${tag}-macOS.tar.gz"
  url="https://github.com/chipsalliance/verible/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive" || { rm -rf "$tmp"; die "Download failed: ${url}"; }
  tar -xzf "$archive" -C "$tmp"
  root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  if [[ -z "$root" || ! -x "$root/bin/verible-verilog-ls" ]]; then
    rm -rf "$tmp"
    die "Verible archive layout was not recognized."
  fi
  if ! test_binary "$root/bin/verible-verilog-ls"; then
    rm -rf "$tmp"
    warn "Verible's macOS build does not run on this Mac ($(uname -m)); skipping."
    return 0
  fi
  target="$OPT_DIR/verible-$tag"
  rm -rf "$target"
  mv "$root" "$target"
  for tool in "$target/bin"/*; do
    [[ -x "$tool" && -f "$tool" ]] || continue
    link_binary "$tool" "$(basename "$tool")"
  done
  rm -rf "$tmp"
  ok "Installed Verible ${tag}."
}

# slang-server's macOS asset (slang-server-macos.tar.gz, built on Apple
# Silicon) holds the binary at the archive root. nvim runs it from
# ~/.local/bin/slang-server, so it is linked there like on Linux.
install_slang_server() {
  local tag version asset url tmp archive target
  tag=$(latest_tag hudson-trading/slang-server)
  [[ -n "$tag" ]] || { warn "Could not resolve the latest slang-server release; skipping."; return 0; }
  needs_update slang-server slang-server "$tag" || return 0
  version=$(strip_v "$tag")
  asset="slang-server-macos.tar.gz"
  url="https://github.com/hudson-trading/slang-server/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive" || { rm -rf "$tmp"; die "Download failed: ${url}"; }
  tar -xzf "$archive" -C "$tmp"
  if [[ ! -x "$tmp/slang-server" ]]; then
    rm -rf "$tmp"
    die "slang-server archive layout was not recognized."
  fi
  if ! test_binary "$tmp/slang-server"; then
    rm -rf "$tmp"
    warn "slang-server's macOS build does not run on this Mac ($(uname -m)); skipping."
    return 0
  fi
  target="$OPT_DIR/slang-server-$version"
  mkdir -p "$target"
  mv "$tmp/slang-server" "$target/slang-server"
  link_binary "$target/slang-server" slang-server
  rm -rf "$tmp"
  ok "Installed slang-server ${version}."
}

# herdr_has_plugin ID — is ID in `herdr plugin list`? The list is read whole
# and THEN matched: under pipefail, `herdr plugin list | grep -q ID` fails
# whenever grep finds ID before herdr has written its last line (herdr dies
# on the closed pipe), so whichever plugin is listed first read as missing on
# every run — and was reinstalled each time.
herdr_has_plugin() {
  local list
  list=$(sandbox_run 60 herdr plugin list 2>/dev/null) || true
  case "$list" in *"$1"*) return 0 ;; esac
  return 1
}

# The four plugins herdr/config.toml binds keys for, REF-PINNED — the same
# list, tags and checks as install-linux-tools.sh (see the comment there:
# `--yes` is load-bearing, and success is read from `herdr plugin list`, not
# $?). navigator and spreader build with cargo, hence ensure_cargo first.
install_herdr_plugins() {
  local entry repo ref id plugin_log missing=""
  local log_dir="$OPT_DIR/herdr-logs"
  have herdr || { warn "herdr not on PATH; skipping herdr plugins."; return 0; }
  ensure_cargo || warn "No cargo: herdr-navigator and herdr-spreader cannot build (--skip-rustup?)."
  mkdir -p "$log_dir"
  for entry in \
    'thanhdat77/herdr-navigator|v0.3.6|herdr-navigator' \
    'ChmaraX/herdr-nvim|v1.0.0|chmarax.herdr-nvim' \
    'persiyanov/herdr-reviewr|v0.36.2|persiyanov.reviewr' \
    'yuk1ty/herdr-spreader|v0.2.1|herdr-spreader'
  do
    IFS='|' read -r repo ref id <<< "$entry"
    if [[ "$FORCE" != 1 ]] && herdr_has_plugin "$id"; then
      ok "herdr plugin ${id} already installed."
      continue
    fi
    log "Installing herdr plugin ${id} (${ref})"
    plugin_log="$log_dir/${id}.log"
    sandbox_run 1800 herdr plugin install "$repo" --ref "$ref" --yes \
      >"$plugin_log" 2>&1 || true
    if herdr_has_plugin "$id"; then
      ok "Installed herdr plugin ${id}."
    else
      missing="${missing} ${id}"
      warn "herdr plugin ${id} did not install; last lines of ${plugin_log}:"
      tail -n 15 "$plugin_log" 2>/dev/null | sed 's/^/    /' >&2 || true
    fi
  done
  if [[ -n "$missing" ]]; then
    warn "herdr plugins not installed:${missing} (their keybindings stay inert)."
  fi
}

# Herdr Power Tools for the Herdr app (git panel + full diff, spaces sidebar,
# machine stats): herdr-app/powertools fetches it at its pinned commit, patches
# it, links the mods and updates the SD layout. Only where the app is here.
install_herdr_powertools() {
  if ! have herdr-app && [[ ! -d /Applications/Herdr.app && ! -d "$HOME/Applications/Herdr.app" ]]; then
    ok "No Herdr app here; skipping its powertools mods (herdr-app/powertools adds them later)."
    return 0
  fi
  OPT_DIR="$OPT_DIR" bash "$SCRIPT_DIR/../herdr-app/powertools"
}

# prismantis, the Claude Code mod that draws replies (diagrams, coloured
# tables and code, chat bubbles): claude/prismantis adds its marketplace at
# the pinned release and installs it, only where Claude Code is installed and
# prismantis is not. One found installed is left as it is, on or off.
install_prismantis() {
  if ! have claude; then
    ok "No Claude Code here; skipping prismantis (claude/prismantis adds it later)."
    return 0
  fi
  sh "$SCRIPT_DIR/../claude/prismantis"
}

# zsh/.zshrc runs `compinit -i`, which silently SKIPS completion directories
# that group or others can write — and Homebrew's share/zsh is group-writable
# when Homebrew was set up for more than one user, so every brew tool's
# completions would vanish without a word. Homebrew's documented fix.
fix_zsh_completion_dirs() {
  local prefix=${HOMEBREW_PREFIX:-}
  [[ -n "$prefix" && -d "$prefix/share/zsh" ]] || return 0
  if [[ ! -O "$prefix/share/zsh" ]]; then
    warn "$prefix/share/zsh belongs to another user; if zsh completions are missing, run: compaudit"
    return 0
  fi
  chmod go-w "$prefix/share"
  chmod -R go-w "$prefix/share/zsh"
  ok "zsh completion directories are private (compinit will load them)."
}

check_tools() {
  local tool
  local PATH="$BIN_DIR:$PATH"
  for tool in nvim tmux git zsh bash fzf rg fd bat delta lazygit tree-sitter herdr \
      verible-verilog-ls slang-server; do
    if have "$tool"; then
      ok "${tool}: $(command -v "$tool")"
    else
      warn "${tool} is not installed."
    fi
  done
  if [[ "$WITH_RADIO" == 1 ]]; then
    for tool in mpv yt-dlp; do
      if have "$tool"; then ok "${tool}: $(command -v "$tool")"; else warn "${tool} is not installed."; fi
    done
  fi
}

show_next() {
  local shell_now
  shell_now=$(dscl . -read "/Users/$(id -un)" UserShell 2>/dev/null | awk '{print $2}') || shell_now=""
  cat <<EOF_STATUS

Next:
  ./install.sh                   link the configs (if you have not yet)
  open a new Ghostty window      the shell picks everything up there
  nvim                           lazy.nvim installs the plugins on first start

Login shell: ${shell_now:-unknown}. zsh and bash are both set up; to change it,
  chsh -s /bin/zsh

One macOS setting to change by hand: System Settings > Keyboard > Keyboard
Shortcuts > Input Sources — "Select the previous input source" takes
Ctrl+Space, which is tmux's prefix here. Turn it off.
EOF_STATUS
  [[ "$WITH_RADIO" == 1 ]] || printf '\nMusic (bin/sd-radio): run again with --with-radio for mpv and yt-dlp.\n'
}

# Isolate each step: run it in a subshell so any failure — including a `die`
# inside it — skips only that step instead of aborting the whole installer.
# A string, not an array: "${arr[@]}" of an empty array is an error in bash 3.2.
FAILED_STEPS=""
# Not `if ! ( step )`: a command whose status an `if`, `!`, `&&` or `||`
# tests runs with set -e OFF, all the way down through every function it
# calls, so only a step's LAST command could fail it — a `brew install` that
# failed went on to print "Installed mpv". set -e holds in the subshell only
# when nothing tests it, so it runs bare between `set +e` and `set -e`.
run_step() {
  local step=$1 label=$1 rc
  shift
  [[ $# -gt 0 ]] && label="$step $1"
  set +e
  # ${1+"$@"}, not "$@": bash 3.2 calls an empty "$@" unbound under set -u.
  ( set -e; "$step" ${1+"$@"} )
  rc=$?
  set -e
  if (( rc != 0 )); then
    report failed "${label} failed; continuing with the remaining steps." >&2
    FAILED_STEPS="${FAILED_STEPS} ${label// /:}"
  fi
}

# brewfile_install FILE — every entry of FILE, each its own step. fd 3, so a
# brew that reads stdin (a sudo prompt, a confirmation) gets the terminal
# instead of the rest of the list.
brewfile_install() {
  local kind name
  while read -r kind name <&3; do
    [[ "$name" == herdr && "$SKIP_HERDR" == 1 ]] && continue
    case "$kind" in
      brew) run_step brew_formula "$name" ;;
      cask) [[ "$SKIP_CASKS" == 1 ]] || run_step brew_cask "$name" ;;
    esac
  done 3< <(brewfile_entries "$1")
}

main() {
  local have_brew=0
  require_macos
  prepare_dirs
  start_transcript "$0 $SD_ARGV"
  report_file "$OPT_DIR/.install-report.$$"
  log "Detected macOS $(sw_vers -productVersion 2>/dev/null || echo '?')/$(uname -m); payloads go to $(rp_tilde "$OPT_DIR")"

  section "Homebrew"
  run_step check_xcode_clt
  run_step ensure_homebrew
  if use_homebrew; then
    have_brew=1
    run_step brew_update
    brewfile_install "$BREWFILE"
  else
    warn "No Homebrew: skipping every Brewfile package."
  fi

  section "Shell"
  run_step install_zsh_plugins
  run_step install_abbrev_alias
  run_step install_fzf_git
  run_step install_bat_themes
  run_step fix_zsh_completion_dirs

  section "tmux"
  run_step install_terminfo
  run_step install_tpm

  section "SystemVerilog"
  run_step install_verible
  run_step install_slang_server

  section "herdr"
  if [[ "$SKIP_HERDR" == 1 ]]; then
    warn "Skipping herdr, its plugins and the Herdr app powertools (--skip-herdr)."
  else
    run_step install_herdr_plugins
    run_step install_herdr_powertools
  fi

  section "Claude Code"
  if [[ "$SKIP_PRISMANTIS" == 1 ]]; then
    warn "Skipping prismantis (--skip-prismantis)."
  else
    run_step install_prismantis
  fi

  if [[ "$WITH_RADIO" == 1 ]]; then
    section "Radio (--with-radio)"
    if (( have_brew )); then
      brewfile_install "$BREWFILE_RADIO"
    else
      warn "No Homebrew: skipping mpv and yt-dlp."
    fi
  fi

  section "Check"
  check_tools

  report_summary
  if [[ -n "$FAILED_STEPS" ]]; then
    warn "Finished with failed steps:${FAILED_STEPS} (everything else installed)."
  fi
  [[ "$NO_LOG" == 1 ]] || log "Full transcript: $(rp_tilde "$LOG_FILE")"
  show_next
}

main ${1+"$@"}
