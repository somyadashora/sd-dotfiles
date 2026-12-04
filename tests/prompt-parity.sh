#!/usr/bin/env bash
# Render every prompt × scheme × directory × exit status in bash and in zsh
# and require the two to be byte-identical (they share shell/prompt.sh and
# shell/theme.sh; only the escapes and hooks differ). Also fails if a prompt
# ever EXECUTES the malicious branch name in the test fixture.
#
#   tests/prompt-parity.sh            exit 0 = identical
#   KEEP=1 tests/prompt-parity.sh     keep the two renders for inspection
#
# Needs bash >= 4.4 (${PS1@P}) — on macOS that is Homebrew's bash, not
# /bin/bash 3.2 — plus zsh and git.
set -u
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d "${TMPDIR:-/tmp}/sd-parity.XXXXXX") || exit 1
cleanup() { [ "${KEEP:-0}" = 1 ] || { [ -d "$out" ] && rm -rf -- "$out"; }; }
trap cleanup EXIT

if ! bash -c '(( BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 4) ))'; then
  echo "prompt-parity: needs bash >= 4.4 first on PATH (found $(bash -c 'echo $BASH_VERSION'))" >&2
  exit 2
fi
command -v zsh >/dev/null 2>&1 || { echo "prompt-parity: zsh not found" >&2; exit 2; }

status=0
bash --norc --noprofile -i "$here/render-prompts.bash" >"$out/bash.txt" 2>"$out/bash.err" || status=1
zsh -f -i "$here/render-prompts.zsh" >"$out/zsh.txt" 2>"$out/zsh.err" || status=1
# Interactive shells without a terminal complain about job control; anything
# else on stderr is a real error from the config.
for sh in bash zsh; do
  if grep -v -e 'job control' -e 'terminal process group' "$out/$sh.err" | grep -q .; then
    echo "--- $sh stderr:"; cat "$out/$sh.err"; status=1
  fi
done

cases=$(grep -c '^### ' "$out/bash.txt")
if [ "$cases" -eq 0 ]; then
  echo "prompt-parity: bash rendered nothing" >&2; status=1
elif ! cmp -s "$out/bash.txt" "$out/zsh.txt"; then
  echo "prompt-parity: bash and zsh prompts differ:" >&2
  diff "$out/bash.txt" "$out/zsh.txt" | head -40 | cat -v >&2
  status=1
else
  echo "prompt-parity: $cases prompts identical in bash and zsh"
fi
[ "${KEEP:-0}" = 1 ] && echo "renders kept in $out"
exit "$status"
