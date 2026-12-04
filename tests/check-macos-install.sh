#!/bin/bash
# After installers/install-macos-tools.sh and ./install.sh on a Mac: is
# everything really there and working? One ok / FAIL line per item, exit 1 if
# any FAIL. CI runs it after the real installer on a GitHub macOS runner; on
# your own Mac it is the "did that work?" check.
#
#   tests/check-macos-install.sh             everything
#   tests/check-macos-install.sh --no-casks  skip Ghostty + fonts (CI on a
#                                            branch that skipped them)
#   tests/check-macos-install.sh --nvim      also start nvim headless: plugins
#                                            sync, then the SQLite library loads
#
# /bin/bash on purpose — it is the bash every Mac has — so bash 3.2 rules.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd -P)
CASKS=1 NVIM=0
for arg in ${1+"$@"}; do
  case "$arg" in
    --no-casks) CASKS=0 ;;
    --nvim) NVIM=1 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done
[ "$(uname -s)" = Darwin ] || { echo "check-macos-install: macOS only" >&2; exit 2; }

# A shell with no terminal (CI) prints a few things that never reach a real
# one — tests/shell-smoke.sh explains each. Strip them before judging stderr.
esc=$(printf '\033')
real_err() {
  sed "s/${esc}\[[?0-9;]*[a-zA-Z]//g" | grep -vE 'job control|terminal process group|tty pgrp|Inappropriate ioctl|can.t change option: zle' \
    | grep -v '^[[:space:]]*$'
}

fails=0
pass() { printf 'ok    %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
note() { printf '      %s\n' "$*"; }
check() {  # check NAME CMD... — ok when CMD succeeds (its output is dropped)
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then pass "$name"; else fail "$name"; fi
}

OPT_DIR=${OPT_DIR:-$HOME/.somyadashora/sd-tools}
BIN_DIR=${BIN_DIR:-$HOME/.local/bin}
for p in ${HOMEBREW_PREFIX:-} /opt/homebrew /usr/local; do
  if [ -x "$p/bin/brew" ]; then HOMEBREW_PREFIX=$p; break; fi
done
if [ -z "${HOMEBREW_PREFIX:-}" ]; then
  fail "Homebrew (looked in /opt/homebrew and /usr/local)"
  exit 1
fi
export HOMEBREW_PREFIX PATH="$BIN_DIR:$HOMEBREW_PREFIX/bin:$HOMEBREW_PREFIX/sbin:$PATH"
pass "Homebrew at $HOMEBREW_PREFIX ($(uname -m), macOS $(sw_vers -productVersion))"

echo "== commands"
for tool in nvim tmux herdr git lazygit fzf rg fd bat delta tree htop watch pstree \
    tree-sitter sqlite3 magick zsh verible-verilog-ls verible-verilog-format slang-server; do
  if command -v "$tool" >/dev/null 2>&1; then
    pass "$tool  $(command -v "$tool")"
  else
    fail "$tool not on PATH"
  fi
done
# The installer's own fallbacks and floors.
v=$(nvim --version 2>/dev/null | sed -n 's/^NVIM v\([0-9]*\)\.\([0-9]*\).*/\1 \2/p')
set -- $v
if [ "${1:-0}" -gt 0 ] || [ "${2:-0}" -ge 11 ]; then pass "nvim >= 0.11 (${1:-?}.${2:-?})"; else fail "nvim >= 0.11 (got ${1:-?}.${2:-?})"; fi
bv=$("$HOMEBREW_PREFIX/bin/bash" -c 'echo ${BASH_VERSINFO[0]}' 2>/dev/null)
[ "${bv:-0}" -ge 5 ] && pass "Homebrew bash 5 ($bv)" || fail "Homebrew bash 5 (got ${bv:-none})"
check "slang-server answers --version" sh -c 'slang-server --version </dev/null'
check "verible-verilog-ls answers --version" sh -c 'verible-verilog-ls --version </dev/null'

if [ "$CASKS" = 1 ]; then
  echo "== casks"
  check "Ghostty.app" test -d /Applications/Ghostty.app
  for font in 'MesloLG*Nerd*' 'SauceCodePro*Nerd*'; do
    found=$(ls ~/Library/Fonts/$font /Library/Fonts/$font 2>/dev/null | head -n 1)
    [ -n "$found" ] && pass "font $font" || fail "font $font (in ~/Library/Fonts or /Library/Fonts)"
  done
  if [ -x /Applications/Ghostty.app/Contents/MacOS/ghostty ] && [ -f "$HOME/.config/ghostty/config" ]; then
    if out=$(/Applications/Ghostty.app/Contents/MacOS/ghostty +validate-config 2>&1); then
      pass "ghostty +validate-config"
    else
      fail "ghostty +validate-config"; printf '%s\n' "$out" | sed 's/^/      | /'
    fi
  fi
fi

echo "== plugins and themes"
check "zsh-abbrev-alias" test -f "$OPT_DIR/zsh-abbrev-alias/abbrev-alias.plugin.zsh" -a -f "$OPT_DIR/zsh-abbrev-alias/src/abbrev-alias"
check "bash-abbrev-alias" test -f "$OPT_DIR/abbrev-alias/abbrev-alias.plugin.bash"
check "fzf-git.sh" test -f "$OPT_DIR/fzf-git/fzf-git.sh"
check "zsh-autosuggestions (Homebrew)" test -f "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
check "zsh-syntax-highlighting (Homebrew)" test -f "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
# compinit -i silently drops completion dirs it finds group-writable.
insecure=$(zsh -fc 'autoload -U compaudit; compaudit 2>/dev/null')
[ -z "$insecure" ] && pass "compaudit: no insecure completion dirs" || { fail "compaudit lists insecure dirs"; note "$insecure"; }
n=$(bat --list-themes --color=never 2>/dev/null | grep -c -e '^Catppuccin Mocha' -e '^tokyonight_storm' -e '^Kanagawa' -e '^cyberdream' -e '^base16-material-palenight')
[ "$n" = 5 ] && pass "bat sees the 5 scheme themes" || fail "bat sees $n of the 5 scheme themes"
check "terminfo tmux-256color (system infocmp)" /usr/bin/infocmp tmux-256color
for p in tpm tmux tmux-line-numbers tmux-fzf tmux-yank tmux-resurrect tmux-continuum; do
  check "tmux plugin $p" test -d "$HOME/.tmux/plugins/$p"
done
list=$(herdr plugin list </dev/null 2>/dev/null)
for id in herdr-navigator chmarax.herdr-nvim persiyanov.reviewr herdr-spreader; do
  case "$list" in *"$id"*) pass "herdr plugin $id" ;; *) fail "herdr plugin $id" ;; esac
done

echo "== shells (the rc files install.sh wrote)"
if ! grep -q 'zsh/.zshrc' "$HOME/.zshrc" 2>/dev/null; then
  fail ".zshrc has no sd-dotfiles block — run ./install.sh"
else
  out=$(cd "$HOME" && zsh -i -c 'echo "${+functions[_zsh_autosuggest_start]} ${+functions[_zsh_highlight]} ${+functions[abbrev-alias]} ${+functions[fzf-git-files-widget]}"' </dev/null 2>"${TMPDIR:-/tmp}/sd-check.err")
  set -- $out
  [ "${1:-0}" = 1 ] && pass "zsh loads zsh-autosuggestions" || fail "zsh loads zsh-autosuggestions"
  [ "${2:-0}" = 1 ] && pass "zsh loads zsh-syntax-highlighting" || fail "zsh loads zsh-syntax-highlighting"
  [ "${3:-0}" = 1 ] && pass "zsh loads abbrev-alias" || fail "zsh loads abbrev-alias"
  [ "${4:-0}" = 1 ] && pass "zsh loads fzf-git.sh" || fail "zsh loads fzf-git.sh"
  if real_err <"${TMPDIR:-/tmp}/sd-check.err" | grep -q .; then
    fail "zsh startup wrote to stderr:"; real_err <"${TMPDIR:-/tmp}/sd-check.err" | sed 's/^/      | /' | head -n 10
  fi
  rm -f "${TMPDIR:-/tmp}/sd-check.err"
fi
# Homebrew's bash 5 gets the full bash setup (abbrev-alias needs 4.2+);
# /bin/bash 3.2 gets the same minus that, so both must start cleanly.
for b in "$HOMEBREW_PREFIX/bin/bash" /bin/bash; do
  err=$(cd "$HOME" && "$b" -l -i -c 'type prompt-sd >/dev/null' </dev/null 2>&1 >/dev/null | real_err)
  [ -z "$err" ] && pass "$b starts cleanly" || { fail "$b startup:"; printf '%s\n' "$err" | sed 's/^/      | /' | head -n 10; }
done

echo "== tmux"
sock="sdcheck$$"
if tmux -L "$sock" -f /dev/null new-session -d 'sleep 60' 2>/dev/null; then
  out=$(tmux -L "$sock" source-file "$HOME/.tmux.conf" 2>&1)
  [ -z "$out" ] && pass ".tmux.conf sources cleanly, plugins included" || { fail ".tmux.conf:"; printf '%s\n' "$out" | sed 's/^/      | /' | head -n 10; }
  pass "default-terminal: $(tmux -L "$sock" show -gv default-terminal)"
  tmux -L "$sock" kill-server 2>/dev/null
fi
for s in tmux-cpu tmux-ram tmux-disk; do
  out=$("$repo/tmux/scripts/$s" 2>&1)
  [ -n "$out" ] && pass "$s: $out" || fail "$s printed nothing"
done

if [ "$NVIM" = 1 ]; then
  echo "== nvim (headless; first run installs every plugin, so it takes a while)"
  nvim --headless '+Lazy! sync' +qa >/dev/null 2>&1
  # Answers come back on a marked line: plugins still finishing their first
  # start (treesitter parsers downloading, …) print into the same stream.
  # nvim_out MARKER LUA — run LUA, which writes "MARKER=<answer>"; print <answer>.
  nvim_out() {
    nvim --headless -c "lua $2" -c 'qa!' 2>&1 | sed -n "s/^.*$1=//p" | tail -n 1
  }
  out=$(nvim_out SDCHECK_SQLITE 'local ok, err = pcall(require, "sqlite.defs"); io.stdout:write("\nSDCHECK_SQLITE=", tostring(vim.g.sqlite_clib_path), "|", ok and "loaded" or tostring(err):gsub("\n", " "), "\n")')
  case "$out" in
    *"|loaded") pass "sqlite.lua loads libsqlite3 (${out%|*})" ;;
    *) fail "sqlite.lua: ${out:-no answer from nvim}" ;;
  esac
  out=$(nvim_out SDCHECK_CLIP 'io.stdout:write("\nSDCHECK_CLIP=", vim.g.clipboard and vim.g.clipboard.name or "native", "\n")')
  [ "$out" = native ] && pass "nvim clipboard: native (pbcopy)" || fail "nvim clipboard provider: ${out:-no answer from nvim}"
fi

shell_now=$(dscl . -read "/Users/$(id -un)" UserShell 2>/dev/null | awk '{print $2}')
note "login shell: ${shell_now:-unknown}"
echo
if [ "$fails" = 0 ]; then echo "check-macos-install: all checks passed"; else echo "check-macos-install: $fails check(s) failed"; fi
[ "$fails" = 0 ]
