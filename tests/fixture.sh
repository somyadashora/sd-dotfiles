# shellcheck shell=sh
# Shared test fixture: a throwaway $HOME holding git repos in known states, so
# the prompt renderers (bash and zsh) can be compared byte for byte.
#
#   . tests/fixture.sh   → exports SD_FIX (root), HOME, XDG_CACHE_HOME, USER,
#                          and creates:
#     $HOME/clean                     a clean repo on branch main
#     $HOME/dirty                     staged + modified + untracked, 1 ahead
#     $HOME/dirty/a/b/c/d/e           a deep dir inside it (path compaction)
#     $HOME/plain                     not a repo
#     $HOME/evil                      a branch whose NAME is prompt syntax:
#                                     $(…) that creates $HOME/PWNED if run,
#                                     zsh's %n, and backticks
#
# Sourced, never executed. POSIX sh so either shell can load it.
SD_FIX=$(mktemp -d "${TMPDIR:-/tmp}/sd-fixture.XXXXXX")
export SD_FIX
export HOME="$SD_FIX/home"
export XDG_CACHE_HOME="$SD_FIX/cache"
export USER=tester
export GIT_CONFIG_GLOBAL="$SD_FIX/gitconfig"
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CACHE_HOME"
git config --global user.name tester
git config --global user.email tester@example.invalid
git config --global init.defaultBranch main
git config --global advice.detachedHead false

(
  set -e
  cd "$HOME"
  git init -q --bare upstream.git
  git clone -q upstream.git clean 2>/dev/null
  cd clean
  echo one > file.txt
  git add file.txt
  git commit -qm one
  git push -q origin main 2>/dev/null
  cd "$HOME"
  git clone -q upstream.git dirty 2>/dev/null
  cd dirty
  echo two >> file.txt
  git commit -qam two                 # 1 ahead of origin/main
  echo staged > staged.txt
  git add staged.txt                  # + staged
  echo three >> file.txt              # * modified
  echo new > untracked.txt            # ? untracked
  mkdir -p a/b/c/d/e
  mkdir -p "$HOME/plain"
  cd "$HOME"
  git init -q evil
  cd evil
  git commit -q --allow-empty -m init
  # shellcheck disable=SC2016  # the $ and ` are the point: they must stay text
  git checkout -q -b 'evil-$(cd;touch${IFS}PWNED)-%n-`id`'
)
