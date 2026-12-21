#!/data/data/com.termux/files/usr/bin/sh
# shellcheck shell=dash source-path=SCRIPTDIR

# Termux-only installer for this dotfiles/Neovim setup.
# Uses Termux packages and never uses sudo.
# Compatible with sh and bash (run as: sh install-termux-tools.sh  OR  ./install-termux-tools.sh)

# Refuse to run sourced. This script exits on a fatal error, and an `exit` in a
# sourced script kills the shell that sourced it — in Termux that is the
# session going away, which looks like a crash rather than a failed install.
# Checked BEFORE `set -eu`, so the shell that sourced it is not left with -e
# and then killed by this very return. (A shell where `return` outside a
# function is an error just falls through and behaves as it always did.)
# `(return 0)` alone is not enough: dash -- Termux's sh -- runs a `return` at
# a script's top level as `exit`, so there it succeeds in a script that was
# RUN, and the guard refused every run. A run script's $0 is its own name, a
# sourced one's the shell's; zsh, which gives a sourced file's name as $0,
# says so in ZSH_EVAL_CONTEXT.
sd_sourced=0
if (return 0 2>/dev/null); then
  case ${0##*/} in
    install-termux-tools.sh) ;;
    *) sd_sourced=1 ;;
  esac
  case ${ZSH_EVAL_CONTEXT:-} in *file*) sd_sourced=1 ;; esac
fi
if [ "$sd_sourced" = 1 ]; then
  printf 'Run this script, do not source it: sh install-termux-tools.sh\n' >&2
  return 2
fi

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
FONT_DIR="${FONT_DIR:-$HOME/.termux}"
NERD_FONT_VERSION_FILE="${FONT_DIR}/.meslo-nerd-font-version"
OPT_DIR="${OPT_DIR:-$HOME/.somyadashora/sd-tools}"
LOG_FILE="${LOG_FILE:-$OPT_DIR/install-termux-tools.log}"
FORCE=0
SKIP_FONTS=0
WITH_RADIO=0
NO_LOG=0
TEE_PID=
SED_PID=
# The option loop below shifts the script's positional parameters, so `$@` is
# empty by the time main runs. Snapshot the invocation for the log header here.
SD_ARGV="$*"

usage() {
  cat <<'USAGE'
Usage: sh install-termux-tools.sh [options]

Options:
  --force       Reinstall/update even if a marker says the font is current.
  --skip-fonts  Do not install MesloLGS Nerd Font into ~/.termux/font.ttf.
  --with-radio  Also install what bin/sd-radio plays with: mpv, yt-dlp
                (python-yt-dlp) and socat.
  --no-log      Do not write a transcript of this run to LOG_FILE.
  -h, --help    Show this help.

Environment overrides:
  LOG_FILE      Transcript of the run.
                Default: ~/.somyadashora/sd-tools/install-termux-tools.log

Notes:
  - Installs native Termux packages for nvim, lazygit, fzf, rg, tmux, git,
    fd, tree-sitter, lua-language-server, clang/make, and fontconfig.
  - Installs python + poppler, and pip-installs pyyaml/gdown, so sd-vlsi's
    scripts/fetch-refs.py can rehydrate and extract reference PDFs.
  - slang-server and Verible do not currently have official Android/Termux
    release binaries handled by this script.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --force) FORCE=1 ;;
    --skip-fonts) SKIP_FONTS=1 ;;
    --with-radio) WITH_RADIO=1 ;;
    --no-log) NO_LOG=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# log / ok / warn / die, sections and the closing summary: lib/report.sh,
# shared with the Linux and macOS installers and install.sh.
# shellcheck source=lib/report.sh
. "$SCRIPT_DIR/lib/report.sh"
have() { command -v "$1" >/dev/null 2>&1; }

# Keep a transcript on disk. Terminal scrollback is not evidence you can rely
# on here: Android reclaiming the Termux app mid-`pkg upgrade` takes the
# session and everything printed to it, and a failed step is then unreadable.
# The file survives that.
#
# Written through a FIFO rather than bash's `exec > >(tee ...)`: this file's
# shebang is sh and it is documented as running under either shell, so process
# substitution is not available to it. A FIFO is portable to both.
finish_transcript() {
  [ -n "$TEE_PID" ] || return 0
  # Drop the write end so tee sees EOF and flushes before the shell goes.
  exec >/dev/null 2>&1
  wait "$TEE_PID" 2>/dev/null || true
  [ -z "$SED_PID" ] || wait "$SED_PID" 2>/dev/null || true
  rm -f "$fifo.log"
  TEE_PID=
}

start_transcript() {
  [ "$NO_LOG" = 1 ] && return 0
  have tee || return 0
  have mkfifo || return 0
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || return 0
  fifo="${TMPDIR:-/tmp}/sd-termux-install.$$"
  rm -f "$fifo" "$fifo.log"
  mkfifo "$fifo" 2>/dev/null || return 0
  mkfifo "$fifo.log" 2>/dev/null || { rm -f "$fifo"; return 0; }
  printf '\n===== %s | %s =====\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" \
    >> "$LOG_FILE" 2>/dev/null || { rm -f "$fifo" "$fifo.log"; return 0; }
  # The terminal gets the colours (tee); the file gets the same lines without
  # them (sed, fed by tee's second fifo).
  # LC_ALL=C: a UTF-8 sed dies on a byte that is not valid UTF-8, which any
  # tool's output may hold, and the transcript with it.
  LC_ALL=C sed "s/${RP_ESC}\[[0-9;]*m//g" < "$fifo.log" >> "$LOG_FILE" &
  SED_PID=$!
  tee "$fifo.log" < "$fifo" &
  TEE_PID=$!
  exec > "$fifo" 2>&1
  # That fd is open, so its name is not needed and must not outlive the run.
  # $fifo.log may not be open yet (tee opens it), so finish_transcript
  # removes that one.
  rm -f "$fifo"
  trap finish_transcript EXIT
  log "Transcript of this run: $(rp_tilde "$LOG_FILE")"
}

require_termux() {
  have pkg || die "This script is for Termux only. Use ./install-linux-tools.sh on normal Linux."
  case "${PREFIX:-}" in
    *"/com.termux/"*) ;;
    *) die "This script is for Termux only. Use ./install-linux-tools.sh on normal Linux." ;;
  esac
}

# Everything below uses only plain curl/git — no GitHub API, no tokens.
# If a project moves hosts, only the URLs here need to change.

latest_tag() {
  # `releases/latest` on the plain website 302-redirects to
  # `releases/tag/<TAG>` — same "latest published release" semantics as the
  # API, resolved with a HEAD request. Prints nothing on failure.
  local repo=$1 final
  final=$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
    "https://github.com/${repo}/releases/latest" 2>/dev/null) || true
  case "$final" in
    */releases/tag/*) printf '%s\n' "${final##*/}" ;;
  esac
}

latest_commit() {
  # Plain `git ls-remote` — no GitHub API, so no token/rate-limit trouble.
  # Prints nothing on failure so callers can warn-and-skip under set -e.
  local repo=$1 branch=$2
  git ls-remote "https://github.com/${repo}" "refs/heads/${branch}" 2>/dev/null | cut -f1 || true
}

TERMUX_PACKAGES="neovim lazygit fzf ripgrep tmux zsh git git-delta fd tree-sitter
  sqlite lua-language-server clang make curl tar gzip xz-utils unzip fontconfig
  termux-api python python-pip poppler"
# --with-radio: bin/sd-radio's player, yt-dlp for YouTube links, and socat,
# the fastest way for it to talk to mpv.
RADIO_PACKAGES="mpv python-yt-dlp socat"

pkg_version() { dpkg-query -W -f='${Version}' "$1" 2>/dev/null || true; }

# pkg_report BEFORE PACKAGE... — a line per package, from the versions in
# BEFORE (a file of "name version" lines written before pkg ran): new,
# upgraded from its version there, or current.
pkg_report() {
  local before="$1" p v was
  shift
  have dpkg-query || return 0
  for p in "$@"; do
    v=$(pkg_version "$p")
    was=$(awk -v p="$p" '$1 == p { print $2; exit }' "$before")
    if [ -z "$v" ]; then
      warn "${p} is not installed."
    elif [ -z "$was" ]; then
      ok "Installed ${p} ${v}."
    elif [ "$was" != "$v" ]; then
      RP_WAS=$was
      ok "Upgraded ${p} ${v}."
    else
      ok "${p} is current (${v})."
    fi
  done
}

# pkg_snapshot FILE PACKAGE... — "name version" of each installed one.
pkg_snapshot() {
  local file="$1" p
  shift
  : >"$file"
  have dpkg-query || return 0
  for p in "$@"; do
    printf '%s %s\n' "$p" "$(pkg_version "$p")" >>"$file"
  done
}

install_packages() {
  local before failed=0
  before=$(mktemp "${TMPDIR:-/tmp}/sd-termux-pkgs.XXXXXX")
  # shellcheck disable=SC2086  # a list of package names
  pkg_snapshot "$before" $TERMUX_PACKAGES
  log "Updating Termux repositories and packages"
  # A mirror mid-sync fails these; the install below still works from the
  # package lists already here.
  pkg update -y || warn "pkg update failed; installing from the package lists already here."
  pkg upgrade -y || warn "pkg upgrade failed; the packages already here stay at their versions."

  log "Installing Termux-native tools"
  # Each package is reported whether or not pkg install finished, and the
  # step fails after that if it did not.
  # shellcheck disable=SC2086
  pkg install -y $TERMUX_PACKAGES || failed=1
  # shellcheck disable=SC2086
  pkg_report "$before" $TERMUX_PACKAGES
  rm -f "$before"
  [ "$failed" = 0 ] || return 1
}

install_radio_packages() {
  local before failed=0
  before=$(mktemp "${TMPDIR:-/tmp}/sd-termux-pkgs.XXXXXX")
  # shellcheck disable=SC2086
  pkg_snapshot "$before" $RADIO_PACKAGES
  log "Installing mpv, yt-dlp and socat"
  # shellcheck disable=SC2086
  pkg install -y $RADIO_PACKAGES || failed=1
  # shellcheck disable=SC2086
  pkg_report "$before" $RADIO_PACKAGES
  rm -f "$before"
  [ "$failed" = 0 ] || return 1
  # YouTube's player needs a JavaScript runtime for yt-dlp: deno by default,
  # node where sd-radio sees no deno.
  have deno || have node || warn "yt-dlp needs deno or node for YouTube (pkg install nodejs); stations play without them."
}

# sd-vlsi keeps reference PDFs out of git and rehydrates them from a manifest
# with scripts/fetch-refs.py, which is Python. poppler supplies the three
# binaries that script shells out to: pdftotext (--extract), pdfimages
# (--extract-images) and pdftoppm (--render-pages). pip is a separate Termux
# package from python, hence both above.
install_refs_python_deps() {
  log "Installing Python packages for the sd-vlsi refs pipeline"
  have python3 || die "python3 not found after installing the python package."
  # Neither has a Termux package -- there is no python-pyyaml in
  # termux-packages, and gdown is pip-only. PyYAML has no Android wheel on
  # PyPI and compiles from source, which is what clang above is for.
  python3 -m pip install --upgrade pyyaml gdown
  ok "pyyaml and gdown installed."
}

install_meslo_font() {
  [ "$SKIP_FONTS" = 1 ] && return 0

  local tag version tmp archive font_file
  tag=$(latest_tag ryanoasis/nerd-fonts)
  [ -n "$tag" ] || die "Could not resolve latest Nerd Fonts release."
  version=${tag#v}

  mkdir -p "$FONT_DIR"
  if [ "$FORCE" != 1 ] && [ -f "$NERD_FONT_VERSION_FILE" ] && [ "$(cat "$NERD_FONT_VERSION_FILE")" = "$tag" ]; then
    ok "MesloLGS Nerd Font is current (${version})."
    return 0
  fi

  log "Installing MesloLGS Nerd Font ${version} for Termux"
  [ -f "$NERD_FONT_VERSION_FILE" ] && RP_WAS=$(sed 's/^v//' "$NERD_FONT_VERSION_FILE")
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/termux-font.XXXXXX")
  archive="$tmp/Meslo.tar.xz"
  curl -fsSL -o "$archive" "https://github.com/ryanoasis/nerd-fonts/releases/download/${tag}/Meslo.tar.xz"
  mkdir -p "$tmp/Meslo"
  tar -xJf "$archive" -C "$tmp/Meslo"
  font_file=$(find "$tmp/Meslo" -type f -name 'MesloLGSNerdFontMono-Regular.ttf' | head -n 1)
  [ -n "$font_file" ] || die "Could not find MesloLGSNerdFontMono-Regular.ttf in Nerd Font archive."
  cp "$font_file" "$FONT_DIR/font.ttf"
  printf '%s\n' "$tag" > "$NERD_FONT_VERSION_FILE"
  rm -rf "$tmp"

  if have termux-reload-settings; then
    termux-reload-settings || warn "termux-reload-settings failed; restart Termux to load the font."
  else
    warn "termux-reload-settings not found; restart Termux to load the font."
  fi
  ok "Installed MesloLGS Nerd Font ${version}."
}

show_status() {
  warn "herdr is skipped on Termux: it publishes no Android build, and its own installer refuses Android outright. tmux stays the multiplexer here; herdr/config.toml is still symlinked by install.sh so a synced checkout stays consistent."
  warn "slang-server is skipped on Termux: no official Android/Termux release asset is handled here."
  warn "verible is skipped on Termux: no native Termux package or official Android release asset is handled here."
  warn "termux-api installed — also install the Termux:API companion app (F-Droid/Play Store) for Android clipboard to work in nvim."
}

show_next() {
  cat <<'EOF_STATUS'

Useful checks:
  nvim --version | head -n 1
  lazygit --version
  fzf --version
  rg --version | head -n 1
  fd --version
  tmux -V
  zsh --version
  git --version
  tree-sitter --version
  lua-language-server --version
  pdftotext -v
  python3 -c 'import yaml, gdown; print("refs deps OK")'
EOF_STATUS

  cat <<'EOF_REFS'

sd-vlsi refs pipeline: fetch-refs.py is Python, and Termux has no /usr/bin
for its shebang to resolve against, so call the interpreter explicitly:

  python3 scripts/fetch-refs.py --check
  python3 scripts/fetch-refs.py --extract
EOF_REFS
  [ "$WITH_RADIO" = 1 ] || printf '\nMusic (bin/sd-radio): run again with --with-radio for mpv and yt-dlp.\n'
}

# Same layout as install-linux-tools.sh (OPT_DIR/fzf-git + a commit marker in
# OPT_DIR/.versions), so fzf/fzf.bash finds the script at one path everywhere.
install_fzf_git() {
  local opt_dir sha sha7 marker dest url
  opt_dir="${OPT_DIR:-$HOME/.somyadashora/sd-tools}"
  sha=$(latest_commit junegunn/fzf-git.sh main)
  [ -n "$sha" ] || { warn "Could not resolve fzf-git.sh commit; skipping."; return 0; }
  sha7=$(printf '%.7s' "$sha")
  marker="$opt_dir/.versions/fzf-git"
  dest="$opt_dir/fzf-git/fzf-git.sh"
  if [ "$FORCE" != 1 ] && [ -f "$marker" ] && [ "$(cat "$marker")" = "$sha" ]; then
    ok "fzf-git.sh is current (${sha7})."
    return 0
  fi
  url="https://raw.githubusercontent.com/junegunn/fzf-git.sh/${sha}/fzf-git.sh"
  log "Installing fzf-git.sh (${sha7})"
  mkdir -p "$opt_dir/fzf-git" "$opt_dir/.versions"
  curl -fsSL -o "$dest" "$url" || { warn "Download failed for fzf-git.sh; skipping."; return 0; }
  [ -f "$marker" ] && RP_WAS=$(cut -c1-7 "$marker")
  printf '%s\n' "$sha" > "$marker"
  ok "Installed fzf-git.sh (${sha7})."
}

# zsh-abbrev-alias, zsh-autosuggestions and zsh-syntax-highlighting, from the
# library the three installers share (the pins live there, once).
install_zsh_plugins() {
  lib="$SCRIPT_DIR/lib/zsh-plugins.sh"
  [ -f "$lib" ] || die "Missing ${lib} (run this script from the repo checkout)."
  # shellcheck source=lib/zsh-plugins.sh
  . "$lib"
  sd_install_zsh_plugins --all
}

install_tpm() {
  local tpm_dir="$HOME/.tmux/plugins/tpm"

  if [ -d "$tpm_dir/.git" ]; then
    log "Updating TPM"
    git -C "$tpm_dir" pull --ff-only || warn "Could not update TPM; keeping the current checkout."
  else
    log "Installing TPM (Tmux Plugin Manager)"
    mkdir -p "$HOME/.tmux/plugins"
    git clone https://github.com/tmux-plugins/tpm "$tpm_dir" || die "Could not clone TPM."
  fi

  ok "TPM installed. Open tmux and press Ctrl+b then Shift+I to install all plugins (catppuccin etc)."
}

# Isolate each tool: run the step in a subshell so any failure (including a
# die inside the function) skips only that tool instead of aborting the rest.
FAILED_STEPS=""
# Not `if ! ( step )`: a command whose status an `if`, `!`, `&&` or `||`
# tests runs with set -e OFF, all the way down through every function it
# calls, so only a step's LAST command could fail it — a `brew install` that
# failed went on to print "Installed mpv". set -e holds in the subshell only
# when nothing tests it, so it runs bare between `set +e` and `set -e`.
run_step() {
  step=$1
  shift
  set +e
  ( set -e; "$step" "$@" )
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    report failed "${step} failed; continuing with the remaining steps." >&2
    FAILED_STEPS="${FAILED_STEPS} ${step}"
  fi
}

main() {
  require_termux
  start_transcript "$0 $SD_ARGV"
  mkdir -p "$OPT_DIR"
  report_file "$OPT_DIR/.install-report.$$"
  # Through run_step like everything else: a package that will not install --
  # a mirror mid-sync is the common one -- must not cost the font, TPM and
  # fzf-git steps that do not depend on it.
  section "Termux packages"
  run_step install_packages
  run_step install_refs_python_deps

  section "Shell"
  run_step install_fzf_git
  run_step install_zsh_plugins

  section "tmux"
  run_step install_tpm

  section "Fonts"
  if [ "$SKIP_FONTS" = 1 ]; then
    warn "Skipping MesloLGS Nerd Font (--skip-fonts)."
  else
    run_step install_meslo_font
  fi

  if [ "$WITH_RADIO" = 1 ]; then
    section "Radio (--with-radio)"
    run_step install_radio_packages
  fi

  section "Not on Termux"
  show_status
  report_summary
  [ -n "$FAILED_STEPS" ] && warn "Finished with failed steps:${FAILED_STEPS} (everything else installed)."
  [ "$NO_LOG" = 1 ] || log "Full transcript: $(rp_tilde "$LOG_FILE")"
  show_next
}

main "$@"
