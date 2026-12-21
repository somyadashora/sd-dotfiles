#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR

# Linux-only, no-sudo installer for this dotfiles/Neovim setup.
# Installs portable tools into ~/.local/opt/sd-tools and symlinks into ~/.local/bin.

# Refuse to run sourced. This script exits on a fatal error, and an `exit` in a
# sourced script kills the shell that sourced it — which from the outside looks
# exactly like the terminal dying on its own. (The transcript redirection in
# start_transcript would outlive the run too.) Checked BEFORE `set -e`, so the
# shell that sourced it is not left with -e — and killed by this very return.
if (return 0 2>/dev/null); then
  printf 'Run this script, do not source it: ./install-linux-tools.sh\n' >&2
  return 2
fi

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
OPT_DIR="${OPT_DIR:-$HOME/.somyadashora/sd-tools}"
FONT_DIR="${FONT_DIR:-$HOME/.local/share/fonts/MesloNerdFonts}"
VERSION_DIR="${OPT_DIR}/.versions"
# Neovim's official Linux tarballs (neovim/neovim) are built against a recent
# glibc. Hosts with an older glibc get the same versions from
# neovim/neovim-releases, which builds against an older glibc.
NVIM_GLIBC_MIN="${NVIM_GLIBC_MIN:-2.34}"
FORCE=0
SKIP_FONTS=0
SKIP_RUSTUP=0
SKIP_HERDR=0
SKIP_PRISMANTIS=0
SKIP_TMUX=0
WITH_RADIO=0
NO_LOG=0
# tmux: the host's own is kept when it is at least TMUX_MIN; below that (or
# missing) TMUX_VERSION is built from source into $OPT_DIR — the release
# Homebrew gives the Mac, so both ends run the same tmux. 3.2 is the oldest
# that runs all of .tmux.conf: display-popup (prefix+T, prefix+?, the
# getdotfiles and fzf popups) and the tmux-line-numbers plugin need it.
TMUX_VERSION="${TMUX_VERSION:-3.6a}"
TMUX_MIN="${TMUX_MIN:-3.2}"
LOG_FILE="${LOG_FILE:-$OPT_DIR/install-linux-tools.log}"
# The option loop below shifts the script's positional parameters, so `$@` is
# empty by the time main runs. Snapshot the invocation for the log header here.
SD_ARGV="$*"

usage() {
  cat <<'USAGE'
Usage: ./install-linux-tools.sh [options]

Options:
  --force       Reinstall tools even when the detected version is current.
  --skip-fonts  Do not install MesloLGS Nerd Font.
  --skip-rustup Do not bootstrap Rust/cargo via rustup when it is needed to
                build the tree-sitter CLI from source.
  --skip-herdr  Do not install herdr, its plugins or the Herdr app's powertools.
  --skip-tmux   Do not build tmux, even when the host's tmux is too old.
  --skip-prismantis
                Do not install the prismantis mod for Claude Code.
  --with-radio  Also install yt-dlp, which bin/sd-radio needs for YouTube, and
                say how to get mpv, which plays the music (it needs your
                distro's package manager, so this script only checks for it).
  --no-log      Do not write a transcript of this run to LOG_FILE.
  -h, --help    Show this help.

Environment overrides:
  BIN_DIR       Directory for command symlinks/binaries. Default: ~/.local/bin
  OPT_DIR       Directory for downloaded tool payloads. Default: ~/.local/opt/sd-tools
  FONT_DIR      Directory for Linux user fonts. Default: ~/.local/share/fonts/MesloNerdFonts
  NVIM_GLIBC_MIN  Min host glibc for official neovim/neovim builds. Older hosts
                  fall back to neovim/neovim-releases. Default: 2.34
  LOG_FILE      Transcript of the run. Default: $OPT_DIR/install-linux-tools.log
  TMUX_MIN      Oldest host tmux that is kept. Default: 3.2
  TMUX_VERSION  tmux built when the host's is older or missing. Default: 3.6a

Notes:
  - This script never uses sudo and never uses system package managers.
  - tmux is built from source into OPT_DIR (needs cc and make) only when the
    host's tmux is missing or older than TMUX_MIN; otherwise the host's stays.
  - TPM and every @plugin in ~/.tmux.conf (catppuccin included) are installed
    without starting your tmux, so run ./install.sh first.
  - git and zsh are checked but not built from source; install them
    separately if your Linux host does not already provide them. zsh's plugins
    (abbrev-alias, autosuggestions, syntax-highlighting) are installed either
    way, so zsh works as soon as it is there.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force) FORCE=1 ;;
    --skip-fonts) SKIP_FONTS=1 ;;
    --skip-rustup) SKIP_RUSTUP=1 ;;
    --skip-herdr) SKIP_HERDR=1 ;;
    --skip-prismantis) SKIP_PRISMANTIS=1 ;;
    --skip-tmux) SKIP_TMUX=1 ;;
    --with-radio) WITH_RADIO=1 ;;
    --no-log) NO_LOG=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# log / ok / warn / die, sections and the closing summary: lib/report.sh,
# shared with the macOS and Termux installers and install.sh.
# shellcheck source=lib/report.sh
. "$SCRIPT_DIR/lib/report.sh"
have() { command -v "$1" >/dev/null 2>&1; }

require_linux() {
  [[ "$(uname -s)" == "Linux" ]] || die "This script is for Linux only."
  if have termux-info || [[ "${PREFIX:-}" == *"/com.termux/"* ]]; then
    die "Termux detected. Use ./install-termux-tools.sh instead."
  fi
}

require_basic_tools() {
  local missing=()
  for tool in curl tar gzip sed grep head chmod find sort; do
    have "$tool" || missing+=("$tool")
  done
  [[ ${#missing[@]} -eq 0 ]] || die "Missing required host tools: ${missing[*]}"
}

# Everything below uses only plain curl/git — no GitHub API, no tokens.
# (api.github.com 403s when rate-limited, and CI/codespace GITHUB_TOKENs are
# repo-scoped and 403 on foreign repos.) If a project moves hosts, only the
# URLs in these helpers/functions need to change.

latest_tag() {
  # `releases/latest` on the plain website 302-redirects to
  # `releases/tag/<TAG>` — same "latest published release" semantics as the
  # API (prereleases/drafts excluded), resolved with a HEAD request. Prints
  # nothing on failure so callers can warn-and-skip under set -e.
  local repo=$1 final
  final=$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
    "https://github.com/${repo}/releases/latest" 2>/dev/null) || true
  case "$final" in
    */releases/tag/*) printf '%s\n' "${final##*/}" ;;
  esac
}

latest_commit() {
  # Plain `git ls-remote` — no GitHub API, so no token/rate-limit trouble
  # (api.github.com 403s when rate-limited, and CI/codespace GITHUB_TOKENs
  # are repo-scoped and 403 on foreign repos). Prints nothing on failure so
  # callers can warn-and-skip instead of dying under set -e.
  local repo=$1 branch=${2:-master}
  git ls-remote "https://github.com/${repo}" "refs/heads/${branch}" 2>/dev/null | cut -f1 || true
}

strip_v() { printf '%s' "${1#v}"; }
extract_version() { grep -Eo '[0-9]+([.][0-9]+)+([+-][A-Za-z0-9._-]+)?' | head -n 1 | sed 's/[+]$//'; }

version_ge() {
  local have_version=$1 need_version=$2
  [[ "$have_version" == "$need_version" ]] && return 0
  [[ "$(printf '%s\n%s\n' "$need_version" "$have_version" | sort -V | head -n 1)" == "$need_version" ]]
}

command_version() {
  local command_name=$1
  case "$command_name" in
    nvim) nvim --version 2>/dev/null | head -n 1 | extract_version ;;
    lazygit) lazygit --version 2>/dev/null | extract_version ;;
    fzf) fzf --version 2>/dev/null | extract_version ;;
    rg) rg --version 2>/dev/null | head -n 1 | extract_version ;;
    fd) fd --version 2>/dev/null | extract_version ;;
    tree-sitter) tree-sitter --version 2>/dev/null | extract_version ;;
    slang-server) slang-server --version 2>/dev/null | extract_version ;;
    tmux) tmux -V 2>/dev/null | extract_version ;;
    # Same reason as sandbox_run: this one runs the INSTALLED herdr, on every
    # subsequent run of this script, before anything else has touched it.
    herdr) sandbox_run 20 herdr --version 2>/dev/null | extract_version ;;
    git) git --version 2>/dev/null | extract_version ;;
    *) "$command_name" --version 2>/dev/null | extract_version ;;
  esac
}

needs_update() {
  local label=$1 command_name=$2 latest=$3 latest_version installed_version
  # Prefer the installer-managed binary in BIN_DIR over whatever else PATH
  # resolves first — a stale manually-installed copy earlier in PATH would
  # otherwise misreport the version and force a re-download every run.
  local PATH="$BIN_DIR:$PATH"
  latest_version=$(strip_v "$latest")
  [[ "$FORCE" == 1 ]] && return 0
  have "$command_name" || return 0
  installed_version=$(command_version "$command_name" || true)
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
  # Same BIN_DIR-first lookup as needs_update (see comment there).
  local PATH="$BIN_DIR:$PATH"
  [[ "$FORCE" == 1 ]] && return 0
  have "$command_name" || return 0
  if "$command_name" --version 2>&1 | grep -Fq "$latest_tag_value"; then
    ok "${label} is current (${latest_tag_value})."
    return 1
  fi
  return 0
}

# Make cargo available, bootstrapping a no-sudo Rust toolchain via rustup when
# it is missing (into ~/.cargo and ~/.rustup). Returns non-zero if cargo still
# cannot be found afterwards.
ensure_cargo() {
  have cargo && return 0
  [[ -f "$HOME/.cargo/env" ]] && source "$HOME/.cargo/env"
  have cargo && return 0
  [[ "$SKIP_RUSTUP" == 1 ]] && return 1
  log "Bootstrapping Rust/cargo via rustup (no sudo, into ~/.cargo and ~/.rustup)"
  if ! curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
      | sh -s -- -y --no-modify-path --profile minimal; then
    warn "rustup bootstrap failed."
    return 1
  fi
  [[ -f "$HOME/.cargo/env" ]] && source "$HOME/.cargo/env"
  have cargo
}

glibc_version() {
  local version=""
  if have getconf; then
    version=$(getconf GNU_LIBC_VERSION 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+' | head -n 1)
  fi
  if [[ -z "$version" ]] && have ldd; then
    version=$(ldd --version 2>/dev/null | head -n 1 | grep -Eo '[0-9]+\.[0-9]+' | head -n 1)
  fi
  printf '%s' "$version"
}

host_arch() {
  case "$(uname -m)" in
    x86_64|amd64) echo x86_64 ;;
    aarch64|arm64) echo arm64 ;;
    armv7l|armv7*) echo armv7 ;;
    i386|i686) echo x86 ;;
    *) uname -m ;;
  esac
}

tmpdir() { mktemp -d "${TMPDIR:-/tmp}/sd-linux-tools.XXXXXX"; }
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

# `</dev/null` matters as much as the exit status here: this runs a binary that
# was on the internet a second ago, and a probe that finds a terminal to read
# from can sit on it forever instead of answering.
test_binary() { "$1" --version </dev/null >/dev/null 2>&1; }

# herdr is the one tool in this script that IS a terminal multiplexer, so it is
# the one tool that can take the terminal down with it — a run that claims this
# terminal as its controlling tty, or signals the process group the shell lives
# in, closes the window and the scrollback along with it, and `run_step`'s
# subshell cannot help with that (it isolates a failing *function*, not a child
# that kills its terminal). So every herdr invocation goes through here: no
# stdin, so it can never sit on a prompt; a hard timeout, so it can never hang
# the installer; and, where `setsid -w` exists, its own session with no
# controlling terminal, which is what puts this terminal out of its reach.
# `-w` is not optional — a bare `setsid` forks and returns 0 immediately, so
# every success check downstream would believe a step that never ran.
SANDBOX_PROBED=0
SANDBOX_SETSID=0
sandbox_run() {
  local timeout_seconds=$1
  shift
  if (( ! SANDBOX_PROBED )); then
    SANDBOX_PROBED=1
    if have setsid && setsid -w true >/dev/null 2>&1; then
      SANDBOX_SETSID=1
    fi
  fi
  local -a cmd=()
  if (( SANDBOX_SETSID )); then cmd+=(setsid -w); fi
  if have timeout; then cmd+=(timeout -k 10 "$timeout_seconds"); fi
  cmd+=("$@")
  "${cmd[@]}" </dev/null
}

# Terminal scrollback is not evidence you can rely on while a step is capable
# of closing the terminal: the window goes and the output goes with it. The log
# file is still there afterwards.
start_transcript() {
  [[ "$NO_LOG" == 1 ]] && return 0
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || return 0
  printf '\n===== %s | %s =====\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" \
    >> "$LOG_FILE" 2>/dev/null || return 0
  # The terminal gets the colours; the file gets the same lines without them.
  # LC_ALL=C: a UTF-8 sed (BSD's) dies on a byte that is not valid UTF-8,
  # which any tool's output may hold, and tee and this script die after it.
  exec > >(tee >(LC_ALL=C sed "s/${RP_ESC}\[[0-9;]*m//g" >> "$LOG_FILE")) 2>&1
  log "Transcript of this run: $(rp_tilde "$LOG_FILE")"
}

skip_incompatible_binary() {
  local label=$1
  local tmp=$2
  warn "Downloaded ${label} binary does not run on this host; keeping existing installation."
  rm -rf "$tmp"
}

install_nvim() {
  local arch=$1 repo glibc tag version asset url tmp archive root target
  repo="neovim/neovim"
  glibc=$(glibc_version)
  if [[ -n "$glibc" ]] && ! version_ge "$glibc" "$NVIM_GLIBC_MIN"; then
    repo="neovim/neovim-releases"
    log "Host glibc ${glibc} < ${NVIM_GLIBC_MIN}; using ${repo} for older-glibc builds."
  elif [[ -z "$glibc" ]]; then
    warn "Could not detect glibc version; using ${repo} (newer-glibc builds)."
  fi
  tag=$(latest_tag "$repo")
  [[ -n "$tag" ]] || die "Could not resolve latest Neovim release."
  needs_update neovim nvim "$tag" || return 0
  case "$arch" in
    x86_64) asset="nvim-linux-x86_64.tar.gz" ;;
    arm64) asset="nvim-linux-arm64.tar.gz" ;;
    *) warn "No Neovim Linux asset for ${arch}; skipping."; return 0 ;;
  esac
  version=$(strip_v "$tag")
  url="https://github.com/${repo}/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  [[ -n "$root" && -x "$root/bin/nvim" ]] || die "Neovim archive layout was not recognized."
  if ! test_binary "$root/bin/nvim"; then
    skip_incompatible_binary neovim "$tmp"
    return 0
  fi
  target="$OPT_DIR/neovim-$version"
  rm -rf "$target"
  mv "$root" "$target"
  link_binary "$target/bin/nvim" nvim
  rm -rf "$tmp"
  ok "Installed neovim ${version}."
}

install_lazygit() {
  local arch=$1 tag version goarch asset url tmp archive target
  tag=$(latest_tag jesseduffield/lazygit)
  [[ -n "$tag" ]] || die "Could not resolve latest lazygit release."
  needs_update lazygit lazygit "$tag" || return 0
  version=$(strip_v "$tag")
  case "$arch" in x86_64) goarch=x86_64 ;; arm64) goarch=arm64 ;; *) warn "No lazygit Linux asset for ${arch}; skipping."; return 0 ;; esac
  asset="lazygit_${version}_linux_${goarch}.tar.gz"
  url="https://github.com/jesseduffield/lazygit/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  [[ -x "$tmp/lazygit" ]] || die "lazygit archive layout was not recognized."
  if ! test_binary "$tmp/lazygit"; then
    skip_incompatible_binary lazygit "$tmp"
    return 0
  fi
  target="$OPT_DIR/lazygit-$version"
  mkdir -p "$target"
  mv "$tmp/lazygit" "$target/lazygit"
  link_binary "$target/lazygit" lazygit
  rm -rf "$tmp"
  ok "Installed lazygit ${version}."
}

install_fzf() {
  local arch=$1 tag version fzf_arch asset url tmp archive target
  tag=$(latest_tag junegunn/fzf)
  [[ -n "$tag" ]] || die "Could not resolve latest fzf release."
  needs_update fzf fzf "$tag" || return 0
  version=$(strip_v "$tag")
  case "$arch" in x86_64) fzf_arch=amd64 ;; arm64) fzf_arch=arm64 ;; armv7) fzf_arch=armv7 ;; *) warn "No fzf Linux asset for ${arch}; skipping."; return 0 ;; esac
  asset="fzf-${version}-linux_${fzf_arch}.tar.gz"
  url="https://github.com/junegunn/fzf/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  [[ -x "$tmp/fzf" ]] || die "fzf archive layout was not recognized."
  if ! test_binary "$tmp/fzf"; then
    skip_incompatible_binary fzf "$tmp"
    return 0
  fi
  target="$OPT_DIR/fzf-$version"
  mkdir -p "$target"
  mv "$tmp/fzf" "$target/fzf"
  link_binary "$target/fzf" fzf
  rm -rf "$tmp"
  ok "Installed fzf ${version}."
}

install_ripgrep() {
  local arch=$1 tag version triple asset url tmp archive root target binary
  tag=$(latest_tag BurntSushi/ripgrep)
  [[ -n "$tag" ]] || die "Could not resolve latest ripgrep release."
  needs_update ripgrep rg "$tag" || return 0
  version=$(strip_v "$tag")
  case "$arch" in
    x86_64) triple=x86_64-unknown-linux-musl ;;
    arm64) triple=aarch64-unknown-linux-gnu ;;
    *) warn "No ripgrep Linux asset for ${arch}; skipping."; return 0 ;;
  esac
  asset="ripgrep-${version}-${triple}.tar.gz"
  url="https://github.com/BurntSushi/ripgrep/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  binary=$(find "$root" -type f -name rg -perm /111 | head -n 1)
  [[ -n "$binary" ]] || die "ripgrep archive layout was not recognized."
  if ! test_binary "$binary"; then
    skip_incompatible_binary ripgrep "$tmp"
    return 0
  fi
  target="$OPT_DIR/ripgrep-$version"
  rm -rf "$target"
  mv "$root" "$target"
  link_binary "$target/rg" rg
  rm -rf "$tmp"
  ok "Installed ripgrep ${version}."
}

install_fd() {
  local arch=$1 tag version triple asset url tmp archive root target binary
  tag=$(latest_tag sharkdp/fd)
  [[ -n "$tag" ]] || die "Could not resolve latest fd release."
  needs_update fd fd "$tag" || return 0
  version=$(strip_v "$tag")
  case "$arch" in
    x86_64) triple=x86_64-unknown-linux-musl ;;
    arm64) triple=aarch64-unknown-linux-musl ;;
    *) warn "No fd Linux asset for ${arch}; skipping."; return 0 ;;
  esac
  asset="fd-${tag}-${triple}.tar.gz"
  url="https://github.com/sharkdp/fd/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  binary=$(find "$root" -type f -name fd -perm /111 | head -n 1)
  [[ -n "$binary" ]] || die "fd archive layout was not recognized."
  if ! test_binary "$binary"; then
    skip_incompatible_binary fd "$tmp"
    return 0
  fi
  target="$OPT_DIR/fd-$version"
  rm -rf "$target"
  mv "$root" "$target"
  link_binary "$target/fd" fd
  rm -rf "$tmp"
  ok "Installed fd ${version}."
}

install_tree_sitter() {
  local arch=$1 tag version asset url tmp archive binary target
  tag=$(latest_tag tree-sitter/tree-sitter)
  [[ -n "$tag" ]] || die "Could not resolve latest tree-sitter release."
  needs_update tree-sitter tree-sitter "$tag" || return 0
  version=$(strip_v "$tag")

  # Prefer the prebuilt binary (no cargo/compiler needed); these ship as a
  # single gzipped executable.
  case "$arch" in
    x86_64) asset="tree-sitter-linux-x64.gz" ;;
    arm64) asset="tree-sitter-linux-arm64.gz" ;;
    armv7) asset="tree-sitter-linux-arm.gz" ;;
    x86) asset="tree-sitter-linux-x86.gz" ;;
    *) asset="" ;;
  esac
  if [[ -n "$asset" ]]; then
    url="https://github.com/tree-sitter/tree-sitter/releases/download/${tag}/${asset}"
    tmp=$(tmpdir); archive="$tmp/$asset"
    download "$url" "$archive"
    gzip -d "$archive"
    binary="${archive%.gz}"
    chmod +x "$binary"
    if test_binary "$binary"; then
      target="$OPT_DIR/tree-sitter-$version"
      mkdir -p "$target"
      mv "$binary" "$target/tree-sitter"
      link_binary "$target/tree-sitter" tree-sitter
      rm -rf "$tmp"
      ok "Installed tree-sitter ${version}."
      return 0
    fi
    skip_incompatible_binary tree-sitter "$tmp"
  fi

  # Fallback: build from source with cargo when no prebuilt binary fits
  # (e.g. host glibc is older than the prebuilt binary requires). Bootstraps
  # rustup if cargo is missing, since a cargo build links against the host's
  # own glibc and runs anywhere.
  if ensure_cargo; then
    log "Installing tree-sitter CLI ${version} with cargo --no-default-features"
    CARGO_INSTALL_ROOT="$HOME/.local" cargo install --locked --no-default-features "tree-sitter-cli@${version}"
    ok "Installed tree-sitter ${version}."
  else
    warn "No usable prebuilt tree-sitter binary for ${arch} and cargo is unavailable; skipping."
  fi
}

install_slang_server() {
  local arch=$1 tag version asset url tmp archive target binary
  local candidates=()
  tag=$(latest_tag hudson-trading/slang-server)
  [[ -n "$tag" ]] || { warn "Could not resolve latest slang-server release; skipping."; return 0; }
  needs_update slang-server slang-server "$tag" || return 0
  version=$(strip_v "$tag")
  # Asset names changed in v0.2.8: linux-x64-gcc.tar.gz -> linux-x64.tar.gz,
  # plus an old-linux build (older glibc) and an arm64 build. Try candidates
  # in order until one both downloads and runs on this host, so upstream
  # renames degrade to the next candidate instead of failing the tool.
  case "$arch" in
    x86_64) candidates=(slang-server-linux-x64.tar.gz slang-server-old-linux-x64-gcc.tar.gz slang-server-linux-x64-gcc.tar.gz) ;;
    arm64)  candidates=(slang-server-linux-arm64.tar.gz) ;;
    *) warn "No slang-server Linux asset for ${arch}; skipping."; return 0 ;;
  esac
  binary=""
  for asset in "${candidates[@]}"; do
    url="https://github.com/hudson-trading/slang-server/releases/download/${tag}/${asset}"
    tmp=$(tmpdir); archive="$tmp/$asset"
    log "Downloading ${url}"
    curl -fsSL -o "$archive" "$url" || { rm -rf "$tmp"; continue; }
    tar -xzf "$archive" -C "$tmp" || { warn "Could not unpack ${asset}."; rm -rf "$tmp"; continue; }
    [[ -x "$tmp/slang-server" ]] || { warn "slang-server archive layout not recognized (${asset})."; rm -rf "$tmp"; continue; }
    if test_binary "$tmp/slang-server"; then
      binary="$tmp/slang-server"
      break
    fi
    warn "slang-server from ${asset} does not run on this host; trying next candidate."
    rm -rf "$tmp"
  done
  [[ -n "$binary" ]] || { warn "No usable slang-server asset for this host; skipping."; return 0; }
  target="$OPT_DIR/slang-server-$version"
  mkdir -p "$target"
  mv "$binary" "$target/slang-server"
  link_binary "$target/slang-server" slang-server
  rm -rf "$tmp"
  ok "Installed slang-server ${version}."
}

install_delta() {
  local arch=$1 tag version triple asset url tmp archive root target binary
  tag=$(latest_tag dandavison/delta)
  [[ -n "$tag" ]] || die "Could not resolve latest delta release."
  needs_update delta delta "$tag" || return 0
  version=$(strip_v "$tag")
  case "$arch" in
    x86_64) triple=x86_64-unknown-linux-musl ;;
    arm64)  triple=aarch64-unknown-linux-gnu ;;
    *) warn "No delta Linux asset for ${arch}; skipping."; return 0 ;;
  esac
  asset="delta-${version}-${triple}.tar.gz"
  url="https://github.com/dandavison/delta/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  binary=$(find "$root" -type f -name delta -perm /111 | head -n 1)
  [[ -n "$binary" ]] || die "delta archive layout was not recognized."
  if ! test_binary "$binary"; then
    skip_incompatible_binary delta "$tmp"
    return 0
  fi
  target="$OPT_DIR/delta-$version"
  rm -rf "$target"
  mv "$root" "$target"
  link_binary "$target/delta" delta
  rm -rf "$tmp"
  ok "Installed delta ${version}."
}

install_bat() {
  local arch=$1 tag version triple asset url tmp archive root target binary
  tag=$(latest_tag sharkdp/bat)
  [[ -n "$tag" ]] || die "Could not resolve latest bat release."
  needs_update bat bat "$tag" || return 0
  version=$(strip_v "$tag")
  case "$arch" in
    x86_64) triple=x86_64-unknown-linux-musl ;;
    arm64)  triple=aarch64-unknown-linux-gnu ;;
    *) warn "No bat Linux asset for ${arch}; skipping."; return 0 ;;
  esac
  asset="bat-${tag}-${triple}.tar.gz"
  url="https://github.com/sharkdp/bat/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  binary=$(find "$root" -type f -name bat -perm /111 | head -n 1)
  [[ -n "$binary" ]] || die "bat archive layout was not recognized."
  if ! test_binary "$binary"; then
    skip_incompatible_binary bat "$tmp"
    return 0
  fi
  target="$OPT_DIR/bat-$version"
  rm -rf "$target"
  mv "$root" "$target"
  link_binary "$target/bat" bat
  rm -rf "$tmp"
  ok "Installed bat ${version}."
}

# One .tmTheme per bash prompt scheme (see __sd_apply_bat_theme in
# bash/.bash_prompt, which maps BAT_THEME to these): catppuccin (mocha),
# tokyonight (storm — the variant the prompt palette mirrors), kanagawa
# (wave), cyberdream, material (base16 palenight port — material styles share
# their accent colors, only backgrounds differ). monokai-pro needs no
# download: it maps to bat's built-in "Monokai Extended" (Monokai Pro itself
# is proprietary, no free tmTheme exists).
install_bat_themes() {
  local themes_dir spec repo branch path file name sha marker url changed=0
  command -v bat >/dev/null 2>&1 || { warn "bat not on PATH; skipping bat themes."; return 0; }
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
    # Plain curl: raw.githubusercontent.com needs no auth, and a scoped
    # GITHUB_TOKEN header can actively break it.
    curl -fsSL -o "$themes_dir/$file" "$url" || { warn "Download failed for bat theme ${name}; skipping."; continue; }
    [[ -f "$marker" ]] && RP_WAS=$(cut -c1-7 "$marker")
    printf '%s\n' "$sha" > "$marker"
    ok "Installed bat theme ${name} (${sha:0:7})."
    changed=1
  done
  # Upstream fix-up (idempotent; runs even when the theme was already
  # current): Kanagawa ships gutterForeground #2A2A37 (sumiInk4) — bat's
  # line numbers render invisible against a dark terminal. Lift just the
  # gutter to sumiInk6 #54546D (what nvim's kanagawa uses for LineNr); the
  # theme's other #2A2A37 use (invisibles) is meant to stay dim.
  if [[ -f "$themes_dir/Kanagawa.tmTheme" ]] \
      && grep -A1 '<key>gutterForeground</key>' "$themes_dir/Kanagawa.tmTheme" | grep -q '#2A2A37'; then
    # -i.bak + rm, not a bare -i: BSD sed (macOS) reads the next word as the
    # backup suffix, so the GNU spelling breaks there; this form works on both.
    sed -i.sd-bak '/<key>gutterForeground<\/key>/{n;s/#2A2A37/#54546D/;}' "$themes_dir/Kanagawa.tmTheme" \
      && rm -f "$themes_dir/Kanagawa.tmTheme.sd-bak"
    changed=1
  fi
  if [[ "$changed" == 1 ]]; then
    bat cache --build >/dev/null
    log "Rebuilt bat's theme cache."
  fi
}

install_abbrev_alias() {
  local sha marker dest url
  sha=$(latest_commit momo-lab/bash-abbrev-alias master)
  [[ -n "$sha" ]] || { warn "Could not resolve bash-abbrev-alias commit; skipping."; return 0; }
  marker="$VERSION_DIR/abbrev-alias"
  dest="$OPT_DIR/abbrev-alias/abbrev-alias.plugin.bash"
  if [[ "$FORCE" != 1 && -f "$marker" && "$(cat "$marker")" == "$sha" ]]; then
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
  if [[ "$FORCE" != 1 && -f "$marker" && "$(cat "$marker")" == "$sha" ]]; then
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

# zsh-abbrev-alias, zsh-autosuggestions and zsh-syntax-highlighting, from the
# library the three installers share (the pins live there, once).
install_zsh_plugins() {
  local lib="$SCRIPT_DIR/lib/zsh-plugins.sh"
  [[ -f "$lib" ]] || die "Missing ${lib} (run this script from the repo checkout)."
  # shellcheck source=lib/zsh-plugins.sh
  source "$lib"
  sd_install_zsh_plugins --all
}

# herdr publishes its own release manifest at herdr.dev/latest.json — the same
# one `herdr update` reads — carrying the version, a download URL per target and
# a SHA-256 per target. Using it keeps this file's rule intact (plain curl, no
# GitHub API, no tokens) AND gets a checksum, which the GitHub-release steps
# above have no equivalent for.
#
# Scoped awk rather than a JSON parser (none is guaranteed on these hosts) and
# rather than a bare grep: the manifest's `notes` field is a long release-notes
# blob on one line that mentions target names in prose, so the search has to be
# confined to the assets/sha256 objects. Same approach as herdr's own installer.
herdr_manifest_field() {
  local manifest=$1 section=$2 target=$3
  printf '%s\n' "$manifest" | awk -v section="\"${section}\"" -v target="\"${target}\"" '
    $0 ~ "^[[:space:]]*" section "[[:space:]]*:" { inside = 1; next }
    inside && /^[[:space:]]*}/ { exit }
    inside && index($0, target) {
      sub(/^.*:[[:space:]]*"/, "")
      sub(/".*$/, "")
      print
      exit
    }'
}

install_herdr() {
  local arch=$1 target manifest version url sha tmp binary dest
  case "$arch" in
    x86_64) target=linux-x86_64 ;;
    arm64)  target=linux-aarch64 ;;
    *) warn "No herdr Linux build for ${arch}; skipping."; return 0 ;;
  esac
  # curl's own message is the whole diagnosis here and used to be thrown away
  # with 2>/dev/null. "Could not reach herdr.dev" is true of an offline laptop,
  # a corporate proxy, and an intercepting TLS middlebox alike, and the fix is
  # different for each -- so keep what curl said, and its exit code, which
  # names the layer that failed.
  local curl_err rc=0
  curl_err=$(mktemp "${TMPDIR:-/tmp}/sd-herdr-curl.XXXXXX")
  manifest=$(curl -fsSL --retry 3 --connect-timeout 10 --max-time 20 \
    "https://herdr.dev/latest.json" 2>"$curl_err") || rc=$?
  if [[ -z "$manifest" ]]; then
    warn "Could not reach https://herdr.dev/latest.json (curl exit ${rc}); skipping herdr."
    if [[ -s "$curl_err" ]]; then
      warn "curl said: $(tr -d '\r' < "$curl_err" | head -n 2 | tr '\n' ' ')"
    fi
    case "$rc" in
      6)  warn "Exit 6 is DNS: herdr.dev did not resolve. Offline, split-horizon DNS, or a network that only reaches the internet through a proxy." ;;
      7)  warn "Exit 7 is connect: DNS resolved but the connection was refused or dropped — a firewall or a proxy sits in between." ;;
      28) warn "Exit 28 is timeout: the link is slow, or a proxy is accepting the connection and never answering." ;;
      35|60|77) warn "Exit ${rc} is TLS: an intercepting proxy's CA is most likely missing from this host's trust store." ;;
      22) warn "Exit 22 is HTTP: herdr.dev answered with an error status. The manifest URL may have moved — check https://herdr.dev/latest.json in a browser." ;;
    esac
    warn "Behind a proxy: export https_proxy=... http_proxy=... (curl honours both) and re-run."
    warn "This costs herdr only — every other tool installs regardless, and --skip-herdr silences the step."
    rm -f "$curl_err"
    return 0
  fi
  rm -f "$curl_err"
  version=$(printf '%s\n' "$manifest" | awk -F '"' '/^[[:space:]]*"version"[[:space:]]*:/ { print $4; exit }')
  url=$(herdr_manifest_field "$manifest" assets "$target")
  sha=$(herdr_manifest_field "$manifest" sha256 "$target")
  if [[ -z "$version" || -z "$url" || ${#sha} -ne 64 ]]; then
    warn "herdr manifest did not describe ${target}; skipping."
    return 0
  fi
  needs_update herdr herdr "$version" || return 0
  tmp=$(tmpdir); binary="$tmp/herdr"
  download "$url" "$binary"
  if have sha256sum; then
    if ! printf '%s  %s\n' "$sha" "$binary" | sha256sum -c --status; then
      warn "herdr checksum did not match the manifest; not installing."
      rm -rf "$tmp"
      return 0
    fi
  else
    warn "sha256sum unavailable; installing herdr without verifying the checksum."
  fi
  chmod +x "$binary"
  # herdr is a recent-glibc Rust build; older hosts (ETX/SLES) fall out here and
  # keep whatever they had, with tmux still doing the multiplexing. This is the
  # first time the downloaded binary is ever run, so it goes through the
  # sandbox rather than test_binary (see sandbox_run).
  if ! sandbox_run 20 "$binary" --version >/dev/null 2>&1; then
    skip_incompatible_binary herdr "$tmp"
    return 0
  fi
  dest="$OPT_DIR/herdr-$version"
  rm -rf "$dest"
  mkdir -p "$dest"
  mv "$binary" "$dest/herdr"
  link_binary "$dest/herdr" herdr
  rm -rf "$tmp"
  ok "Installed herdr ${version}."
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

# The four plugins herdr/config.toml binds keys for. Installed the TPM way —
# herdr manages the checkouts under ~/.config/herdr/plugins, nothing is vendored
# here. herdr-nvim and reviewr download a prebuilt binary; navigator and
# spreader build from source with cargo, so those two need rustup to have run.
# Each is guarded, so a missing cargo or a moved repo costs one plugin, not the
# step — a plugin_action keybinding for a plugin that isn't installed is inert,
# not a config error (verified with `herdr config check`).
#
# Every entry is REF-PINNED, the same rule as the bat themes / fzf-git.sh /
# pinned ZMK source: `herdr plugin install` otherwise takes whatever the default
# branch holds today, and the marketplace is explicitly unreviewed. Bump the tag
# and the plugin's keybindings in herdr/config.toml together.
#
# `--yes` is load-bearing: without it a non-interactive install prints
# "remote plugin install requires --yes when stdin is not interactive" and
# EXITS 0, so the step would report success having installed nothing. That is
# also why success is confirmed against `herdr plugin list` rather than $?.
install_herdr_plugins() {
  local entry repo ref id plugin_log missing=()
  local log_dir="$OPT_DIR/herdr-logs"
  have herdr || { warn "herdr not on PATH; skipping herdr plugins."; return 0; }
  mkdir -p "$log_dir"
  for entry in \
    'thanhdat77/herdr-navigator|v0.3.6|herdr-navigator' \
    'ChmaraX/herdr-nvim|v1.0.0|chmarax.herdr-nvim' \
    'persiyanov/herdr-reviewr|v0.36.2|persiyanov.reviewr' \
    'yuk1ty/herdr-spreader|v0.2.1|herdr-spreader'
  do
    IFS='|' read -r repo ref id <<<"$entry"
    if [[ "$FORCE" != 1 ]] && herdr_has_plugin "$id"; then
      ok "herdr plugin ${id} already installed."
      continue
    fi
    log "Installing herdr plugin ${id} (${ref})"
    # navigator and spreader build with cargo, so the timeout has to allow for
    # a cold compile. Output is kept rather than discarded: a plugin that fails
    # says why here, and this is the only place it says it.
    plugin_log="$log_dir/${id}.log"
    sandbox_run 1800 herdr plugin install "$repo" --ref "$ref" --yes \
      >"$plugin_log" 2>&1 || true
    if herdr_has_plugin "$id"; then
      ok "Installed herdr plugin ${id}."
    else
      missing+=("$id")
      warn "herdr plugin ${id} did not install; last lines of ${plugin_log}:"
      tail -n 15 "$plugin_log" 2>/dev/null | sed 's/^/    /' >&2 || true
    fi
  done
  if (( ${#missing[@]} > 0 )); then
    warn "herdr plugins not installed: ${missing[*]} (their keybindings stay inert)."
    warn "herdr-navigator and herdr-spreader build with cargo — re-run this script once rustup has provided it."
  fi
}

install_verible() {
  local arch=$1 tag asset url tmp archive root target tool
  tag=$(latest_tag chipsalliance/verible)
  [[ -n "$tag" ]] || die "Could not resolve latest Verible release."
  needs_exact_tag_update verible verible-verilog-ls "$tag" || return 0
  case "$arch" in
    x86_64) asset="verible-${tag}-linux-static-x86_64.tar.gz" ;;
    arm64) asset="verible-${tag}-linux-static-arm64.tar.gz" ;;
    *) warn "No Verible Linux asset for ${arch}; skipping."; return 0 ;;
  esac
  url="https://github.com/chipsalliance/verible/releases/download/${tag}/${asset}"
  tmp=$(tmpdir); archive="$tmp/$asset"
  download "$url" "$archive"
  tar -xzf "$archive" -C "$tmp"
  root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  [[ -x "$root/bin/verible-verilog-ls" ]] || die "Verible archive layout was not recognized."
  if ! test_binary "$root/bin/verible-verilog-ls"; then
    skip_incompatible_binary verible "$tmp"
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

install_meslo_font() {
  [[ "$SKIP_FONTS" == 1 ]] && return 0

  local tag version marker url tmp archive
  tag=$(latest_tag ryanoasis/nerd-fonts)
  [[ -n "$tag" ]] || die "Could not resolve latest Nerd Fonts release."
  version=$(strip_v "$tag")
  marker="$VERSION_DIR/meslo-nerd-font"
  if [[ "$FORCE" != 1 && -f "$marker" && "$(cat "$marker")" == "$tag" ]]; then
    ok "MesloLGS Nerd Font is current (${version})."
    return 0
  fi

  log "Installing MesloLGS Nerd Font ${version}"
  [[ -f "$marker" ]] && RP_WAS=$(strip_v "$(cat "$marker")")
  tmp=$(tmpdir); archive="$tmp/Meslo.tar.xz"
  download "https://github.com/ryanoasis/nerd-fonts/releases/download/${tag}/Meslo.tar.xz" "$archive"
  mkdir -p "$tmp/Meslo" "$FONT_DIR"
  tar -xJf "$archive" -C "$tmp/Meslo"
  find "$tmp/Meslo" -type f -name '*.ttf' -exec cp {} "$FONT_DIR" \;
  if have fc-cache; then
    fc-cache -f "$FONT_DIR" || warn "fc-cache could not refresh the font cache; the font shows after the next login."
  else
    warn "fc-cache not found; copied fonts but did not refresh font cache."
  fi
  printf '%s\n' "$tag" > "$marker"
  rm -rf "$tmp"
  ok "Installed MesloLGS Nerd Font ${version}."
}

# tmux — the host's own is kept when it is new enough for .tmux.conf (TMUX_MIN);
# an older one (RHEL 8 ships 2.7, which has no popups and no second status
# line) or none at all gets TMUX_VERSION built from the release tarball into
# $OPT_DIR/tmux-<version>, linked as $BIN_DIR/tmux, which shell/env.sh puts
# ahead of /usr/bin. No sudo, no package manager: libevent is built static
# beside it, and so is ncurses when the host has no curses headers to build
# against. The release tarball ships its generated parser (cmd-parse.c), so
# yacc is not needed — cc and make are. Tarballs are version- AND
# checksum-pinned (bump TMUX_VERSION and its sha256 together). Build output
# goes to $OPT_DIR/tmux-build.log and is tailed when a step fails.
LIBEVENT_VERSION=2.1.12-stable
LIBEVENT_SHA256=92e6de1be9ec176428fd2367677e61ceffc2ee1cb119035037a27d346b0403bb
NCURSES_VERSION=6.5
tmux_sha256() {
  case "$1" in
    3.6a) echo b6d8d9c76585db8ef5fa00d4931902fa4b8cbe8166f528f44fc403961a3f3759 ;;
  esac
}

# check_sha256 FILE SHA — true when FILE matches, or when there is no
# sha256sum to ask (with a warning, as install_herdr does).
check_sha256() {
  [[ -n "$2" ]] || { warn "No pinned checksum for $(basename "$1"); not verified."; return 0; }
  if ! have sha256sum; then
    warn "sha256sum unavailable; $(basename "$1") not verified."
    return 0
  fi
  printf '%s  %s\n' "$2" "$1" | sha256sum -c --status
}

# Can this host compile against its own curses? tmux needs curses.h, term.h
# and setupterm() from libtinfo or libncurses — the -devel package, which a
# locked-down host often lacks even though the library itself is there.
host_has_curses_dev() {
  local tmp=$1 lib
  printf '#include <curses.h>\n#include <term.h>\nint main(void) { return setupterm((char *)0, 1, (int *)0); }\n' \
    > "$tmp/curses-probe.c"
  for lib in tinfo ncurses ncursesw curses; do
    "$CC" "$tmp/curses-probe.c" -o "$tmp/curses-probe" "-l$lib" >/dev/null 2>&1 && return 0
  done
  return 1
}

# build_step LOG NAME CMD... — run CMD with its output in LOG; on failure say
# which step, show the end of LOG, and fail.
build_step() {
  local build_log=$1 name=$2
  shift 2
  printf '\n===== %s: %s\n' "$name" "$*" >> "$build_log"
  if ! "$@" >> "$build_log" 2>&1; then
    warn "tmux build: ${name} failed; last lines of ${build_log}:"
    tail -n 20 "$build_log" 2>/dev/null | sed 's/^/    /' >&2 || true
    return 1
  fi
}

install_tmux() {
  local want=$TMUX_VERSION dest="$OPT_DIR/tmux-$TMUX_VERSION" link="$BIN_DIR/tmux"
  local target="" current="" old="" keep tmp deps jobs build_log="$OPT_DIR/tmux-build.log"
  local need_ncurses=0
  if [[ "$SKIP_TMUX" == 1 ]]; then
    warn "Skipping tmux (--skip-tmux)."
    return 0
  fi
  [[ -L "$link" ]] && target=$(readlink "$link")
  case "$target" in
    "$OPT_DIR"/tmux-*)
      # Ours already: keep it at the pinned version (--force rebuilds it).
      if [[ "$FORCE" != 1 && "$target" == "$dest/bin/tmux" && -x "$target" ]]; then
        ok "tmux is current (${want}, built into ${dest})."
        return 0
      fi
      if [[ -x "$target" ]]; then
        old=$target
        current=$("$target" -V </dev/null 2>/dev/null | extract_version) || true
      fi
      log "Updating tmux: ${current:-unknown} -> ${want} (built into ${dest})"
      RP_WAS=${current:-}
      ;;
    *)
      if [[ -e "$link" ]]; then
        warn "${link} is not one this script built; leaving it ($(command_version tmux || echo unknown))."
        return 0
      fi
      if have tmux; then
        old=$(command -v tmux)
        current=$(command_version tmux || true)
      fi
      if [[ -n "$current" ]] && version_ge "$current" "$TMUX_MIN"; then
        ok "tmux is current (${current}, the host's; >= ${TMUX_MIN} runs all of .tmux.conf)."
        return 0
      fi
      log "tmux ${current:-is missing}${current:+ is older than ${TMUX_MIN}}; building tmux ${want} into ${dest}"
      ;;
  esac
  keep="no tmux"
  [[ -n "$current" ]] && keep="tmux ${current}"

  CC=${CC:-}
  if [[ -z "$CC" ]]; then
    if have cc; then CC=cc; elif have gcc; then CC=gcc; fi
  fi
  if [[ -z "$CC" ]] || ! have make; then
    warn "Building tmux needs a C compiler (cc/gcc) and make; keeping ${keep}."
    return 0
  fi
  tmp=$(tmpdir)
  deps="$tmp/deps"
  jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
  (( jobs > 8 )) && jobs=8
  host_has_curses_dev "$tmp" || need_ncurses=1

  # Everything is fetched and verified before anything is built.
  if ! download "https://github.com/tmux/tmux/releases/download/${want}/tmux-${want}.tar.gz" "$tmp/tmux.tar.gz" ||
     ! download "https://github.com/libevent/libevent/releases/download/release-${LIBEVENT_VERSION}/libevent-${LIBEVENT_VERSION}.tar.gz" "$tmp/libevent.tar.gz"; then
    warn "Could not download the tmux sources; keeping ${keep}."
    rm -rf "$tmp"
    return 1
  fi
  if ! check_sha256 "$tmp/tmux.tar.gz" "$(tmux_sha256 "$want")" ||
     ! check_sha256 "$tmp/libevent.tar.gz" "$LIBEVENT_SHA256"; then
    warn "A tmux source tarball did not match its pinned checksum; not building, keeping ${keep}."
    rm -rf "$tmp"
    return 1
  fi
  if (( need_ncurses )); then
    # No curses headers: build ncurses' terminfo library too. It reads the
    # HOST's terminfo database at run time (the dirs below, plus ~/.terminfo),
    # so it knows the same terminals the host's own programs do.
    log "No curses headers on this host; building ncurses ${NCURSES_VERSION} (static) as well"
    if ! download "https://invisible-island.net/archives/ncurses/ncurses-${NCURSES_VERSION}.tar.gz" "$tmp/ncurses.tar.gz" &&
       ! download "https://ftp.gnu.org/gnu/ncurses/ncurses-${NCURSES_VERSION}.tar.gz" "$tmp/ncurses.tar.gz"; then
      warn "Could not download ncurses; keeping ${keep}."
      rm -rf "$tmp"
      return 1
    fi
    tar -xzf "$tmp/ncurses.tar.gz" -C "$tmp" || { rm -rf "$tmp"; return 1; }
  fi
  tar -xzf "$tmp/tmux.tar.gz" -C "$tmp" && tar -xzf "$tmp/libevent.tar.gz" -C "$tmp" \
    || { rm -rf "$tmp"; return 1; }
  : > "$build_log"

  # Static, so the tmux binary depends on nothing beyond libc; openssl is the
  # one part of libevent tmux never uses and the one most likely to be absent.
  log "Building libevent ${LIBEVENT_VERSION} (static)"
  ( cd "$tmp/libevent-${LIBEVENT_VERSION}" &&
    build_step "$build_log" "libevent configure" ./configure --prefix="$deps" \
      --disable-shared --enable-static --disable-openssl --disable-samples \
      --disable-libevent-regress --disable-debug-mode CC="$CC" &&
    build_step "$build_log" "libevent make" make -j"$jobs" &&
    build_step "$build_log" "libevent install" make install ) || { rm -rf "$tmp"; return 1; }

  if (( need_ncurses )); then
    log "Building ncurses ${NCURSES_VERSION} (static)"
    ( cd "$tmp/ncurses-${NCURSES_VERSION}" &&
      build_step "$build_log" "ncurses configure" ./configure --prefix="$deps" \
        --without-shared --with-normal --with-termlib --without-debug --without-ada \
        --without-cxx --without-cxx-binding --without-manpages --without-progs \
        --without-tests --enable-pc-files --with-pkg-config-libdir="$deps/lib/pkgconfig" \
        --with-default-terminfo-dir=/usr/share/terminfo \
        --with-terminfo-dirs=/etc/terminfo:/lib/terminfo:/usr/share/terminfo:/usr/lib/terminfo \
        CC="$CC" &&
      build_step "$build_log" "ncurses make" make -j"$jobs" libs &&
      build_step "$build_log" "ncurses install" make install.libs install.includes ) \
      || { rm -rf "$tmp"; return 1; }
  else
    log "Using the host's curses library"
  fi

  # pkg-config finds the static libevent (and ncurses) when it exists; the
  # -I/-L pair is what tmux's configure falls back to when it does not. $deps
  # holds only .a files and comes first, so a host libevent cannot win.
  log "Building tmux ${want}"
  rm -rf "$dest"
  ( cd "$tmp/tmux-${want}" &&
    build_step "$build_log" "tmux configure" ./configure --prefix="$dest" \
      CC="$CC" PKG_CONFIG_PATH="$deps/lib/pkgconfig" \
      CPPFLAGS="-I$deps/include -I$deps/include/ncurses" LDFLAGS="-L$deps/lib" &&
    build_step "$build_log" "tmux make" make -j"$jobs" &&
    build_step "$build_log" "tmux install" make install ) || { rm -rf "$tmp" "$dest"; return 1; }
  rm -rf "$tmp"

  if ! "$dest/bin/tmux" -V </dev/null 2>/dev/null | grep -Fq "$want"; then
    warn "The tmux that was built does not run; keeping ${keep}."
    rm -rf "$dest"
    return 1
  fi
  link_binary "$dest/bin/tmux" tmux
  ok "Installed tmux ${want} (${link} -> ${dest}/bin/tmux)."
  # A server that is already running keeps its old version, and the new
  # client does not refuse it: 2.7 and 3.6a speak the same client protocol
  # (version 8), so a plain `tmux` attaches without a word and the session is
  # still drawn by the old tmux. Said, never done: the terminal this script
  # runs in may itself be inside that server.
  if [[ -n "$old" ]] && "$old" ls </dev/null >/dev/null 2>&1; then
    warn "A tmux ${current:-older} server is still running, and a new 'tmux' attaches to it silently."
    warn "  To move to ${want}: save sessions (prefix + Ctrl-s), run '${old} kill-server', then start tmux."
  fi
  return 0
}

# TPM, then every @plugin in ~/.tmux.conf, headless — the macOS installer's
# install_tpm, so tmux is themed the first time it starts instead of after a
# prefix + I. It matters more than it looks: .tmux.conf runs catppuccin by
# path (`run ~/.tmux/plugins/tmux/catppuccin.tmux`), so without the plugins
# the rest of the config loads and the status bar quietly falls back to
# tmux's default green one. TPM's installer asks a tmux server for
# TMUX_PLUGIN_MANAGER_PATH; it gets a private one (its own socket,
# `-f /dev/null`) rather than the default, because loading ~/.tmux.conf would
# run tmux-continuum's auto-restore, and the default socket may be a server
# the user is working in. $BIN_DIR goes first on PATH so TPM's own `tmux`
# calls reach the tmux install_tmux built — the one the shell runs.
install_tpm() {
  local tpm_dir="$HOME/.tmux/plugins/tpm" plugins_dir="$HOME/.tmux/plugins/"
  local PATH="$BIN_DIR:$PATH" sock socket rc=0 had=0
  [[ -f "$HOME/.tmux/plugins/tmux/catppuccin.tmux" ]] && had=1
  # tpm's own rule: a tmux.conf under XDG_CONFIG_HOME moves the plugins too.
  if [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/tmux.conf" ]]; then
    plugins_dir="${XDG_CONFIG_HOME:-$HOME/.config}/tmux/plugins/"
  fi
  have git || die "git is missing; TPM and every tmux plugin are git checkouts."
  if [[ -d "$tpm_dir/.git" ]]; then
    log "Updating TPM"
    git -C "$tpm_dir" pull --ff-only --quiet </dev/null || warn "Could not update TPM; keeping the current checkout."
  else
    log "Installing TPM (Tmux Plugin Manager)"
    mkdir -p "$HOME/.tmux/plugins"
    GIT_TERMINAL_PROMPT=0 git clone --quiet https://github.com/tmux-plugins/tpm "$tpm_dir" </dev/null \
      || die "Could not clone TPM."
  fi
  have tmux || { warn "tmux not on PATH; the plugins install on tmux's first start with prefix + I."; return 0; }
  if [[ ! -f "$HOME/.tmux.conf" ]]; then
    warn "$HOME/.tmux.conf is missing (run ./install.sh); the plugins install on tmux's first start with prefix + I."
    return 0
  fi
  sock="sd-install-$$"
  tmux -L "$sock" -f /dev/null new-session -d -s sd-install </dev/null \
    || { warn "Could not start a private tmux server; the plugins install on tmux's first start with prefix + I."; return 0; }
  # Every failure from here on still reaches the kill-server below.
  tmux -L "$sock" set-environment -g TMUX_PLUGIN_MANAGER_PATH "$plugins_dir" || rc=$?
  socket=$(tmux -L "$sock" display-message -p '#{socket_path}' 2>/dev/null) || socket=""
  [[ -n "$socket" ]] || socket="${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$sock"
  log "Installing tmux plugins"
  (( rc != 0 )) || TMUX="$socket,0,0" "$tpm_dir/bin/install_plugins" </dev/null || rc=$?
  tmux -L "$sock" kill-server 2>/dev/null || true
  [[ -S "$socket" ]] && rm -f "$socket"
  (( rc == 0 )) || die "TPM could not install every plugin (prefix + I in tmux retries)."
  # TPM counts any existing plugin directory as installed, whatever is in it,
  # so check the one file .tmux.conf runs by path.
  [[ -f "$HOME/.tmux/plugins/tmux/catppuccin.tmux" ]] \
    || die "$HOME/.tmux/plugins/tmux/catppuccin.tmux is missing; tmux will show its default status bar."
  if (( had )); then ok "tmux plugins already installed."; else ok "Installed tmux plugins."; fi
}

# --with-radio: what bin/sd-radio plays with. yt-dlp is its standalone
# build (one file with Python inside, so no pip and no sudo), checked against
# the release's own SHA2-256SUMS and linked into BIN_DIR. mpv is only
# checked: it needs the distro's package manager, which this script never
# runs, so a missing one gets the line that installs it.
install_ytdlp() {
  local arch=$1 tag version asset url tmp sum want got dest
  case "$arch" in
    x86_64) asset=yt-dlp_linux ;;
    arm64) asset=yt-dlp_linux_aarch64 ;;
    *) warn "No yt-dlp build for ${arch}; sd-radio plays stations, not YouTube."; return 0 ;;
  esac
  tag=$(latest_tag yt-dlp/yt-dlp)
  [[ -n "$tag" ]] || die "Could not resolve latest yt-dlp release."
  needs_update yt-dlp yt-dlp "$tag" || return 0
  version=$(strip_v "$tag")
  url="https://github.com/yt-dlp/yt-dlp/releases/download/${tag}"
  tmp=$(tmpdir)
  download "$url/$asset" "$tmp/$asset"
  download "$url/SHA2-256SUMS" "$tmp/SHA2-256SUMS"
  want=$(awk -v f="$asset" '$2 == f || $2 == "*" f { print $1; exit }' "$tmp/SHA2-256SUMS")
  if have sha256sum; then sum=sha256sum; elif have shasum; then sum="shasum -a 256"; else sum=""; fi
  [[ -n "$sum" ]] || { rm -rf "$tmp"; die "No sha256sum or shasum to check yt-dlp with."; }
  got=$($sum "$tmp/$asset" | awk '{ print $1 }')
  if [[ -z "$want" || "$want" != "$got" ]]; then
    rm -rf "$tmp"
    die "yt-dlp ${version}: checksum does not match SHA2-256SUMS; not installed."
  fi
  chmod +x "$tmp/$asset"
  if ! test_binary "$tmp/$asset"; then
    skip_incompatible_binary yt-dlp "$tmp"
    return 0
  fi
  dest="$OPT_DIR/yt-dlp-$version"
  rm -rf "$dest"
  mkdir -p "$dest"
  mv "$tmp/$asset" "$dest/yt-dlp"
  link_binary "$dest/yt-dlp" yt-dlp
  rm -rf "$tmp"
  ok "Installed yt-dlp ${version}."
  # YouTube's player needs a JavaScript runtime for yt-dlp: deno by default,
  # node where sd-radio sees no deno (it passes --js-runtimes node).
  have deno || have node || warn "yt-dlp needs deno or node for YouTube, and neither is installed; stations play without them."
}

check_mpv() {
  local hint
  if have mpv; then
    ok "mpv is current ($(mpv --version </dev/null 2>/dev/null | head -n 1 | extract_version || echo installed), the distro's)."
    return 0
  fi
  if have apt-get; then hint="sudo apt install mpv"
  elif have dnf; then hint="sudo dnf install mpv (RHEL and Rocky: from EPEL and RPM Fusion)"
  elif have zypper; then hint="sudo zypper install mpv"
  elif have pacman; then hint="sudo pacman -S mpv"
  else hint="your distro's mpv package"
  fi
  warn "mpv is not installed, and sd-radio needs it: ${hint}"
}

check_existing_only_tools() {
  for tool in git zsh; do
    if have "$tool"; then
      ok "$tool available ($(command_version "$tool" || echo unknown))."
    else
      warn "$tool is missing. This no-sudo script does not build/install $tool from source."
    fi
  done
}

# Isolate each tool: run the step in a subshell so any failure — including
# an explicit `die` inside the function — skips only that tool instead of
# aborting the whole installer (one 404 must never block the tools after it).
FAILED_STEPS=()
# Not `if ! ( step )`: a command whose status an `if`, `!`, `&&` or `||`
# tests runs with set -e OFF, all the way down through every function it
# calls, so only a step's LAST command could fail it — a `brew install` that
# failed went on to print "Installed mpv". set -e holds in the subshell only
# when nothing tests it, so it runs bare between `set +e` and `set -e`.
run_step() {
  local step=$1 rc
  shift
  set +e
  ( set -e; "$step" "$@" )
  rc=$?
  set -e
  if (( rc != 0 )); then
    report failed "${step#install_} failed; continuing with the remaining tools." >&2
    FAILED_STEPS+=("${step#install_}")
  fi
}

main() {
  local arch
  require_linux
  require_basic_tools
  prepare_dirs
  start_transcript "$0 $SD_ARGV"
  report_file "$OPT_DIR/.install-report.$$"
  arch=$(host_arch)
  log "Detected Linux/${arch}; installing into $(rp_tilde "$OPT_DIR") and $(rp_tilde "$BIN_DIR")"

  section "Editors and search"
  run_step install_nvim "$arch"
  run_step install_lazygit "$arch"
  run_step install_fzf "$arch"
  run_step install_ripgrep "$arch"
  run_step install_fd "$arch"
  run_step install_tree_sitter "$arch"
  run_step install_delta "$arch"
  run_step install_bat "$arch"
  run_step install_bat_themes

  section "SystemVerilog"
  run_step install_slang_server "$arch"
  run_step install_verible "$arch"

  section "Shell"
  run_step install_abbrev_alias
  run_step install_fzf_git
  run_step install_zsh_plugins
  run_step check_existing_only_tools

  section "tmux"
  run_step install_tmux
  run_step install_tpm

  section "herdr"
  if [[ "$SKIP_HERDR" == 1 ]]; then
    warn "Skipping herdr, its plugins and the Herdr app powertools (--skip-herdr)."
  else
    run_step install_herdr "$arch"
    run_step install_herdr_plugins
    run_step install_herdr_powertools
  fi

  section "Claude Code"
  if [[ "$SKIP_PRISMANTIS" == 1 ]]; then
    warn "Skipping prismantis (--skip-prismantis)."
  else
    run_step install_prismantis
  fi

  section "Fonts"
  if [[ "$SKIP_FONTS" == 1 ]]; then
    warn "Skipping MesloLGS Nerd Font (--skip-fonts)."
  else
    run_step install_meslo_font
  fi

  if [[ "$WITH_RADIO" == 1 ]]; then
    section "Radio (--with-radio)"
    run_step install_ytdlp "$arch"
    run_step check_mpv
  fi

  report_summary
  if (( ${#FAILED_STEPS[@]} > 0 )); then
    warn "Finished with failed steps: ${FAILED_STEPS[*]} (everything else installed)."
  fi
  [[ "$NO_LOG" == 1 ]] || log "Full transcript: $(rp_tilde "$LOG_FILE")"

  cat <<EOF_STATUS

Make sure this is early in PATH:
  export PATH="$BIN_DIR:\$PATH"

Useful checks:
  nvim --version | head -n 1
  lazygit --version
  fzf --version
  rg --version | head -n 1
  fd --version
  tree-sitter --version
  slang-server --version
  delta --version
  bat --version
  verible-verilog-ls --version
  herdr --version
  herdr plugin list          # navigator / herdr-nvim / reviewr / spreader
  # bash-abbrev-alias: source \$HOME/.somyadashora/sd-tools/abbrev-alias/abbrev-alias.plugin.bash
  # fzf-git.sh: sourced by fzf/fzf.bash from \$HOME/.somyadashora/sd-tools/fzf-git/fzf-git.sh (Ctrl-G pickers)
  # zsh plugins (abbrev-alias, autosuggestions, syntax-highlighting): sourced by zsh/.zshrc from \$HOME/.somyadashora/sd-tools
  bat --list-themes | grep -E 'Catppuccin|tokyonight|Kanagawa|cyberdream|palenight'  # prompt-scheme bat themes
  tmux -V
  git --version
EOF_STATUS
  [[ "$WITH_RADIO" == 1 ]] || printf '\nMusic (bin/sd-radio): run again with --with-radio for yt-dlp and the mpv check.\n'
}

main "$@"
