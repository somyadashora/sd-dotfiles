# shellcheck shell=bash disable=SC2154  # roles + tokens are set by the sourcing shell
# ──────────────────────────────────────────────────────────────────────────────
#  Prompt engine — shared by bash and zsh
#
#  Sourced by bash/.bash_prompt and zsh/.zsh_prompt (interactive shells only),
#  after shell/theme.sh. Everything that decides WHAT the three prompts show
#  lives here, once: the cheap git segment, the compact path, and the sd / tc /
#  minimal layouts. What differs between the shells is supplied by their own
#  prompt file before any of this runs:
#
#    __sd_tok_user/char/time/hist/nl  prompt escapes: \u \$ \t \! \n in bash,
#                                     %n %(!.#.$) %* %! <newline> in zsh
#    __sd_tok_shell                   the shell's own name (bash / zsh): the
#                                     one thing the prompts may draw differently
#    __sd_c_* __tc_* __sd_c_reset     colors, wrapped by __sd/__tc_wrap_colors
#    __sd_prompt_escape               makes a string literal in the prompt
#                                     (bash: \ $ ` — zsh: %)
#
#  The builders leave their result in __sd_prompt_value; the shell's hook
#  copies it into PS1 / PROMPT. Written to the bash ∩ zsh subset: no arrays,
#  no `local path`/`status`/`prompt` (zsh specials), ${v:$i:1} offsets.
#
#  Keep this prompt cheap for very large repos:
#    - find the repo by walking parent directories instead of `git rev-parse`
#    - read `.git/HEAD` directly instead of `git symbolic-ref`
#    - refresh expensive `git status` data asynchronously into a small cache
# ──────────────────────────────────────────────────────────────────────────────

# Current unix time into __sd_epoch_value without forking where the shell can
# avoid it: $EPOCHSECONDS (bash 5, zsh with zsh/datetime loaded), then bash
# 4.2's printf %(…)T, then date(1).
__sd_epoch() {
  if [[ -n ${EPOCHSECONDS+x} ]]; then
    __sd_epoch_value=$EPOCHSECONDS
  else
    printf -v __sd_epoch_value '%(%s)T' -1 2>/dev/null || __sd_epoch_value=$(date +%s)
  fi
}

# How long cached git status flags are trusted before a background refresh.
: "${SD_GIT_PROMPT_CACHE_TTL:=15}"

# Controls the expensive untracked-file part of `git status`.
# Set `export SD_GIT_PROMPT_UNTRACKED=no` before sourcing this file for
# maximum speed in very large repos.
: "${SD_GIT_PROMPT_UNTRACKED:=normal}"

# How much of a deep directory the prompts (and the Claude status line) show:
# the last SD_PROMPT_PATH_DIRS directories (2), after the first
# SD_PROMPT_PATH_LEAD_DIRS (0), with SD_PROMPT_PATH_MARKER (…) for what is
# left out. Unset means the default, applied at every prompt, so setting one
# (before or after sourcing, or in a running shell) applies at the next prompt.
#   ~/dir1/dir2/dir3/dir4  -> …/dir3/dir4
#   ~/dir1/dir2            -> ~/dir1/dir2       (not deeper: shown whole)
# Example with lead=2 and dirs=2:
#   ~/dir1/dir2/dir3/dir4/dir5 -> ~/dir1/dir2/…/dir4/dir5
# These used to be SD_PROMPT_PATH_TOP_DIRS / _BOTTOM_DIRS, assigned 2 and 2
# when this file was sourced; a shell that sourced that version still holds
# them, so they are no longer read: `source ~/.bashrc` picks up the change.

# Small bit of shell state used to avoid recomputing paths every prompt.
__sd_git_prompt_last_root=""
__sd_git_prompt_cache_file=""
__sd_git_prompt_segment_value=""
__sd_git_repo_root=""
__sd_git_dir=""
__sd_git_head_value=""
__sd_git_status_flags=""
__sd_prompt_path_value=""
__sd_prompt_escaped_value=""

__sd_git_find() {
  # Locate the current git work tree without invoking git.  This avoids the
  # cost of `git rev-parse --is-inside-work-tree` on every prompt.
  __sd_git_repo_root=""
  __sd_git_dir=""

  local dir="$PWD" git_entry git_dir
  while :; do
    if [[ -d "$dir/.git" ]]; then
      __sd_git_repo_root="$dir"
      __sd_git_dir="$dir/.git"
      return 0
    fi

    if [[ -f "$dir/.git" ]]; then
      # Worktrees/submodules use a `.git` file that points at the real git dir.
      IFS= read -r git_entry < "$dir/.git" || return 1
      git_entry=${git_entry#gitdir: }
      if [[ "$git_entry" == /* ]]; then
        git_dir="$git_entry"
      else
        git_dir="$dir/$git_entry"
      fi
      git_dir=$(cd -P -- "$git_dir" 2>/dev/null && pwd) || return 1
      __sd_git_repo_root="$dir"
      __sd_git_dir="$git_dir"
      return 0
    fi

    [[ "$dir" == "/" ]] && return 1
    dir=${dir%/*}
    [[ -z "$dir" ]] && dir="/"
  done
}

__sd_git_head_name() {
  # Read the branch/detached-HEAD name directly from `.git/HEAD` instead of
  # running `git symbolic-ref` or `git rev-parse` in the foreground.
  __sd_git_head_value=""

  local git_dir=$1 head ref
  [[ -r "$git_dir/HEAD" ]] || return 1
  IFS= read -r head < "$git_dir/HEAD" || return 1

  case "$head" in
    "ref: refs/heads/"*)
      __sd_git_head_value=${head#ref: refs/heads/}
      ;;
    "ref: refs/"*)
      ref=${head#ref: refs/}
      __sd_git_head_value=$ref
      ;;
    "")
      return 1
      ;;
    *)
      __sd_git_head_value=${head:0:7}
      ;;
  esac
}

__sd_git_cache_file_for_root() {
  # Keep one tiny cache file per repo root.  The cksum key makes cache names
  # stable and avoids unsafe path characters in filenames.
  local repo_root=$1 cache_dir key

  if [[ "$repo_root" == "$__sd_git_prompt_last_root" && -n "$__sd_git_prompt_cache_file" ]]; then
    return 0
  fi

  cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/bash-git-prompt"
  mkdir -p "$cache_dir" 2>/dev/null || return 1

  if command -v cksum >/dev/null 2>&1; then
    key=$(printf '%s' "$repo_root" | cksum)
    key=${key%% *}
  else
    key=${repo_root//\//_}
    key=${key// /_}
  fi

  __sd_git_prompt_last_root=$repo_root
  __sd_git_prompt_cache_file="$cache_dir/${USER:-user}.${key}.status"
}

__sd_git_parse_status() {
  # Parse porcelain-v2 status once in the background and reduce it to compact
  # prompt flags: + staged, * modified, ? untracked, ^ ahead, v behind
  # (__sd_git_parsed_flags), and to the counts behind them, "staged modified
  # untracked conflicted ahead behind" (__sd_git_parsed_counts, prompt-zen's).
  # A conflicted file sets both + and *, as it always has.
  local status_line=$1 line ahead=0 behind=0 staged=0 modified=0 untracked=0 conflicted=0 x y flags=""

  while IFS= read -r line; do
    case "$line" in
      "# branch.ab "*)
        line=${line#"# branch.ab "}
        ahead=${line%% *}
        behind=${line#* }
        ahead=${ahead#+}
        behind=${behind#-}
        ;;
      u*)
        conflicted=$((conflicted + 1))
        ;;
      [12]*)
        x=${line:2:1}
        y=${line:3:1}
        [[ "$x" != "." ]] && staged=$((staged + 1))
        [[ "$y" != "." ]] && modified=$((modified + 1))
        ;;
      "? "*)
        untracked=$((untracked + 1))
        ;;
    esac
  done <<< "$status_line"
  [[ "$ahead" =~ ^[0-9]+$ ]] || ahead=0
  [[ "$behind" =~ ^[0-9]+$ ]] || behind=0

  (( staged + conflicted > 0 )) && flags+="+"
  (( modified + conflicted > 0 )) && flags+="*"
  (( untracked > 0 )) && flags+="?"
  (( ahead > 0 )) && flags+="^${ahead}"
  (( behind > 0 )) && flags+="v${behind}"

  __sd_git_parsed_flags=$flags
  __sd_git_parsed_counts="$staged $modified $untracked $conflicted $ahead $behind"
}

__sd_git_refresh_status_async() {
  # Run the only expensive operation (`git status`) in the background.  The
  # prompt never waits for this; it keeps showing the previous cached result.
  local repo_root=$1 cache_file=$2 now=$3

  (
    local lock tmp untracked_mode status_line
    lock="${cache_file}.lock"

    (
      if mkdir "$lock" 2>/dev/null; then
        # `mkdir` is used as a cheap lock so repeated prompts do not launch a
        # pile of concurrent `git status` processes for the same repository.
        trap 'rmdir "$lock"' EXIT

        case "${SD_GIT_PROMPT_UNTRACKED:-normal}" in
          no|normal|all) untracked_mode=${SD_GIT_PROMPT_UNTRACKED:-normal} ;;
          *) untracked_mode=normal ;;
        esac

        status_line=$(GIT_OPTIONAL_LOCKS=0 git -C "$repo_root" status --porcelain=2 --branch --untracked-files="$untracked_mode" 2>/dev/null) || exit
        __sd_git_parse_status "$status_line"
        __sd_epoch; now=$__sd_epoch_value

        # Write to a temp file and atomically rename it so the foreground
        # prompt never reads a partially-written cache.
        tmp="${cache_file}.$$.$RANDOM.tmp"
        printf '%s\n' "$now" "$__sd_git_parsed_flags" "$__sd_git_parsed_counts" > "$tmp" && mv "$tmp" "$cache_file"
      fi
    ) >/dev/null 2>&1 &
  ) >/dev/null 2>&1
}

__sd_git_status_flags_cached() {
  # Read cached status flags immediately.  If the cache is missing or stale,
  # trigger a background refresh and return without blocking the prompt.
  __sd_git_status_flags=""
  __sd_git_status_counts=""

  local repo_root=$1 cache_file cache_time flags counts now ttl
  __sd_git_cache_file_for_root "$repo_root" || return 1
  cache_file=$__sd_git_prompt_cache_file

  __sd_epoch; now=$__sd_epoch_value
  ttl=${SD_GIT_PROMPT_CACHE_TTL:-30}
  [[ "$ttl" =~ ^[0-9]+$ ]] || ttl=30

  if [[ -r "$cache_file" ]]; then
    # Cache format: unix timestamp, compact flag string, then the counts
    # (see __sd_git_parse_status). A cache an older prompt.sh wrote has no
    # counts line: it is refreshed now, and read as flags only until then.
    {
      IFS= read -r cache_time || cache_time=0
      IFS= read -r flags || flags=""
      IFS= read -r counts || counts=""
    } < "$cache_file"
    [[ "$cache_time" =~ ^[0-9]+$ ]] || cache_time=0
    [[ -n "$counts" ]] || cache_time=0
    __sd_git_status_flags=$flags
    __sd_git_status_counts=$counts
  else
    # First prompt in a repo shows `…` until the async refresh populates cache.
    cache_time=0
    __sd_git_status_flags="…"
  fi

  if (( ttl > 0 && (now < cache_time || now - cache_time >= ttl) )); then
    __sd_git_refresh_status_async "$repo_root" "$cache_file" "$now"
  fi
}

__sd_git_colorize_flags() {
  # Give every status flag its own color, git/lazygit-style:
  #   + staged    green   (git: staged changes are green)
  #   * modified  red     (git: unstaged changes are red)
  #   ? untracked peach   (new-but-harmless; soft, not alarming)
  #   ^N ahead    cyan
  #   vN behind   magenta
  # Digits after ^/v inherit that flag's color. Colors come from the active
  # scheme (__sd_set_scheme). Result in __sd_git_flags_colored; the caller
  # restores its base color afterwards.
  __sd_git_flags_colored=""

  local flags=$1 i ch cur=""

  for ((i = 0; i < ${#flags}; i++)); do
    ch=${flags:$i:1}
    case "$ch" in
      '+') cur=$__sd_c_staged ;;
      '*') cur=$__sd_c_mod ;;
      '?') cur=$__sd_c_untr ;;
      '^') cur=$__sd_c_ahead ;;
      'v') cur=$__sd_c_behind ;;
    esac
    __sd_git_flags_colored+="${cur}${ch}"
  done
}

__sd_git_prompt_segment() {
  # Compose only the git portion of the sd/minimal prompts.  Branch name is
  # live; dirty status is cached so large repositories do not make every
  # prompt sluggish.
  __sd_git_prompt_segment_value=""

  __sd_git_find || return
  __sd_git_head_name "$__sd_git_dir" || return
  __sd_git_status_flags_cached "$__sd_git_repo_root"

  # Dirty base is a muted tone, not a warning color: a repo mid-work is the
  # normal state, so it should sit quietly; the per-flag colors carry the
  # detail and the clean color still pops when everything is committed.
  # Both come from the active scheme (__sd_set_scheme).
  local c_reset=$__sd_c_reset c_clean=$__sd_c_clean c_dirty=$__sd_c_dirty
  local branch flags=$__sd_git_status_flags

  # A branch name is repo data, not prompt syntax: git allows $ and ` in
  # names (bash would run `$(...)` from one) and % (zsh's escape character).
  __sd_prompt_escape "$__sd_git_head_value"
  branch=$__sd_prompt_escaped_value

  if [[ "$flags" == "…" ]]; then
    printf -v __sd_git_prompt_segment_value ' %s[%s|…]%s' "$c_dirty" "$branch" "$c_reset"
  elif [[ -z "$flags" ]]; then
    printf -v __sd_git_prompt_segment_value ' %s[%s|clean]%s' "$c_clean" "$branch" "$c_reset"
  else
    # Dirty: base (brackets/branch/pipe) stays muted; each flag gets its own
    # color, then the base color is restored for the closing bracket.
    __sd_git_colorize_flags "$flags"
    printf -v __sd_git_prompt_segment_value ' %s[%s|%s%s]%s' \
      "$c_dirty" "$branch" "$__sd_git_flags_colored" "$c_dirty" "$c_reset"
  fi
}

__sd_prompt_path_segment() {
  # Build a compact path for deep directories: SD_PROMPT_PATH_LEAD_DIRS
  # directories from the top, SD_PROMPT_PATH_DIRS from the bottom,
  # SD_PROMPT_PATH_MARKER between them (see the top of this file).
  #   lead=0 dirs=2:  ~/dir1/dir2/dir3/dir4      -> …/dir3/dir4
  #   lead=2 dirs=2:  ~/dir1/dir2/dir3/dir4/dir5 -> ~/dir1/dir2/…/dir4/dir5
  # If the path is not deeper than top+bottom, it is shown in full. With no
  # top directories the ~ or / goes too: the marker already says "cut".
  #
  # Components are peeled off with ${x#*/} rather than split into an array:
  # same result in both shells (counts match `IFS=/ read -a`, including an
  # empty component from a `//`), no 0- vs 1-based indexing to get wrong.
  __sd_prompt_path_value=""

  local cwd=$PWD prefix rest count display top_dirs bottom_dirs top_path bottom_path tmp idx mark

  top_dirs=${SD_PROMPT_PATH_LEAD_DIRS:-0}
  bottom_dirs=${SD_PROMPT_PATH_DIRS:-2}
  mark=${SD_PROMPT_PATH_MARKER-…}
  [[ "$top_dirs" =~ ^[0-9]+$ ]] || top_dirs=0
  [[ "$bottom_dirs" =~ ^[0-9]+$ ]] || bottom_dirs=2

  if [[ "$cwd" == "$HOME" ]]; then
    display="~"
  else
    if [[ "$cwd" == "$HOME"/* ]]; then
      prefix="~"
      rest=${cwd#"$HOME"/}
    else
      prefix="/"
      rest=${cwd#/}
    fi

    count=0 tmp=$rest
    while [[ -n "$tmp" ]]; do
      count=$((count + 1))
      [[ "$tmp" == */* ]] || break
      tmp=${tmp#*/}
    done

    if (( top_dirs + bottom_dirs > 0 && count > top_dirs + bottom_dirs )); then
      # Deep path: keep configurable directories from the top and near $PWD.
      top_path="" tmp=$rest
      for ((idx = 0; idx < top_dirs && idx < count; idx++)); do
        top_path+="/${tmp%%/*}"
        tmp=${tmp#*/}
      done

      # Skip all but the last bottom_dirs components (count > bottom_dirs
      # here, so at least one is skipped) and keep the remainder whole.
      tmp=$rest
      for ((idx = 0; idx < count - bottom_dirs; idx++)); do
        tmp=${tmp#*/}
      done
      bottom_path=""
      (( bottom_dirs > 0 )) && bottom_path="/${tmp%/}"

      if [[ -z "$top_path" ]]; then
        display="${mark}${bottom_path}"
      elif [[ "$prefix" == "~" ]]; then
        display="~${top_path}/${mark}${bottom_path}"
      else
        display="${top_path}/${mark}${bottom_path}"
      fi
    elif [[ "$prefix" == "~" ]]; then
      # shellcheck disable=SC2088  # a literal ~ is the display
      display="~/${rest}"
    elif [[ -n "$rest" ]]; then
      display="/${rest}"
    else
      display="/"
    fi
  fi

  # The bare text too, for prompts that measure it (prompt-zen).
  __sd_prompt_path_text=$display
  __sd_prompt_escape "$display"
  __sd_prompt_path_value=$__sd_prompt_escaped_value
}

# Short host for the prompts: a Codespace's name minus its random suffix,
# else the hostname (bash's $HOSTNAME; zsh only has $HOST). $1 = full|short.
__sd_prompt_host() {
  local h="${CODESPACE_NAME%-*}"
  if [[ -z "$h" ]]; then
    h=${HOSTNAME:-${HOST:-}}
    [[ "$1" == short ]] && h=${h%%.*}
  fi
  __sd_prompt_host_value=$h
}

# ── prompt-sd: ● user@host:~/path [branch|flags] $ ───────────────────────────
__sd_build_prompt() {
  # Preserve the previous command's exit code in the prompt, then append the
  # fast git segment if the current directory is inside a repo.
  local last_status=${1:-0}

  # Colors come from the active scheme (__sd_set_scheme).
  local c_reset=$__sd_c_reset

  local rc_segment=""
  if [[ $last_status -eq 0 ]]; then
    rc_segment="${__sd_c_ok}●${c_reset} "
  else
    rc_segment="${__sd_c_err}X${last_status}${c_reset} "
  fi

  __sd_git_prompt_segment
  __sd_prompt_path_segment
  __sd_prompt_host full

  __sd_prompt_value="${rc_segment}${__sd_c_user}${__sd_tok_user}${c_reset}@${__sd_c_host}${__sd_prompt_host_value}${c_reset}:${__sd_c_path}${__sd_prompt_path_value}${c_reset}${__sd_git_prompt_segment_value} ${__sd_tok_char} "
}

# ── prompt-minimal: user ~/path [branch|flags] ❯ ─────────────────────────────
__mini_build_prompt() {
  local last_status=${1:-0} c_reset=$__sd_c_reset

  __sd_prompt_path_segment
  __sd_git_prompt_segment

  local char
  if (( last_status == 0 )); then
    char="${__sd_c_ok:-}❯${c_reset} "
  else
    char="${__sd_c_err:-}❯${c_reset} "
  fi

  __sd_prompt_value="${__sd_c_user:-}${__sd_tok_user}${c_reset} ${__sd_c_path:-}${__sd_prompt_path_value}${c_reset}${__sd_git_prompt_segment_value} ${char}"
}

# ── prompt-zen: …/dir +2 *3 ?1 ❯ · · ·  main ^1 ──────────────────────────
# Where you are and what the working tree holds, on the left; the branch, and
# how far it is from its upstream, at the right edge. No user, no host.
#   +N staged · *N modified · ?N untracked · !N conflicted   (files)
#   ^N ahead · vN behind                                      (commits)
# The counts come from the same cached background `git status` as every other
# prompt, so drawing one costs no git run. The left side goes in
# __sd_prompt_value, the right in __sd_prompt_rvalue (its width in
# __sd_prompt_rvalue_width): zsh draws it as RPROMPT, bash as a zero-width
# block at the end of the line (bash/.bash_prompt_zen). When the two sides
# would not fit in $COLUMNS, or $COLUMNS is unknown, the branch joins the
# left side instead and __sd_prompt_rvalue stays empty.
__zen_mark() {  # COUNT SIGN COLOR: append "+2" to the marks, when COUNT > 0
  [[ "$1" =~ ^[1-9][0-9]*$ ]] || return 0
  if [[ -n "$__zen_marks_text" ]]; then
    __zen_marks+=" " __zen_marks_text+=" "
  fi
  __zen_marks+="$3$2$1" __zen_marks_text+="$2$1"
}

__zen_build_prompt() {
  local last_status=${1:-0} c_reset=$__sd_c_reset
  local right="" right_w=0 left_git="" branch bc char w cols
  local st=0 m=0 u=0 c=0 a=0 b=0
  __sd_prompt_rvalue="" __sd_prompt_rvalue_width=0
  __zen_marks="" __zen_marks_text=""

  __sd_prompt_path_segment
  if __sd_git_find && __sd_git_head_name "$__sd_git_dir"; then
    __sd_git_status_flags_cached "$__sd_git_repo_root"
    if [[ "$__sd_git_status_flags" == "…" ]]; then
      __zen_marks="${__sd_c_dirty}…" __zen_marks_text="…"
    elif [[ -n "$__sd_git_status_counts" ]]; then
      read -r st m u c a b <<< "$__sd_git_status_counts"
      __zen_mark "$st" + "$__sd_c_staged"
      __zen_mark "$m" "*" "$__sd_c_mod"
      __zen_mark "$u" "?" "$__sd_c_untr"
      __zen_mark "$c" "!" "$__sd_c_err"
    elif [[ -n "$__sd_git_status_flags" ]]; then
      # A cache from before the counts: its flags, until the refresh lands.
      __sd_git_colorize_flags "$__sd_git_status_flags"
      __zen_marks=$__sd_git_flags_colored __zen_marks_text=$__sd_git_status_flags
    fi

    # The branch sits quietly in the muted dirty tone while files are
    # changed, and takes the clean colour when nothing is.
    bc=$__sd_c_dirty
    [[ -z "$__zen_marks_text" ]] && bc=$__sd_c_clean
    __sd_prompt_escape "$__sd_git_head_value"
    branch=$__sd_prompt_escaped_value
    # Widths are counted, not measured: the glyph is one column, though it
    # is three bytes to a shell running in the C locale.
    right="${bc}${__tc_GIT:+$__tc_GIT }${branch}"
    right_w=${#__sd_git_head_value}
    [[ -n "${__tc_GIT:-}" ]] && right_w=$((right_w + 2))
    if [[ "$a" =~ ^[1-9][0-9]*$ ]]; then
      right+=" ${__sd_c_ahead}^${a}" right_w=$((right_w + 2 + ${#a}))
    fi
    if [[ "$b" =~ ^[1-9][0-9]*$ ]]; then
      right+=" ${__sd_c_behind}v${b}" right_w=$((right_w + 2 + ${#b}))
    fi
    right+=$c_reset
  fi

  if (( last_status == 0 )); then
    char="${__sd_c_ok:-}❯${c_reset} "
  else
    char="${__sd_c_err:-}❯${c_reset} "
  fi

  if [[ -n "$right" ]]; then
    # path, " marks", " ❯ " — and the right side needs a column of its own
    # before it and leaves the last one empty, as zsh's RPROMPT does.
    w=$(( ${#__sd_prompt_path_text} + 2 ))
    [[ -n "$__zen_marks_text" ]] && w=$(( w + 1 + ${#__zen_marks_text} ))
    cols=${COLUMNS:-0}
    [[ "$cols" =~ ^[0-9]+$ ]] || cols=0
    if (( cols > 0 && w + 1 + right_w + 1 <= cols )); then
      __sd_prompt_rvalue=$right __sd_prompt_rvalue_width=$right_w
    else
      left_git=" $right"
    fi
  fi

  __sd_prompt_value="${__sd_c_path:-}${__sd_prompt_path_value}${c_reset}"
  [[ -n "$__zen_marks" ]] && __sd_prompt_value+=" ${__zen_marks}${c_reset}"
  __sd_prompt_value+="${left_git} ${char}"
}

# ── prompt-tc: the TypeCraft two-line capsule prompt ─────────────────────────
# Give every status flag its own color, mirroring the default prompt's scheme
# in dim mocha: + staged green, * modified red, ? untracked peach, ^N ahead
# sky, vN behind mauve (digits inherit their arrow's color). Result in
# __tc_flags_colored; the caller restores its base color afterwards.
__tc_colorize_flags() {
  __tc_flags_colored=""
  local flags=$1 i ch cur=""
  for ((i = 0; i < ${#flags}; i++)); do
    ch=${flags:$i:1}
    case "$ch" in
      '+') cur=$__tc_fg_green ;;
      '*') cur=$__tc_fg_red ;;
      '?') cur=$__tc_fg_peach ;;
      '^') cur=$__tc_fg_sky ;;
      'v') cur=$__tc_fg_mauve ;;
    esac
    __tc_flags_colored+="${cur}${ch}"
  done
}

# The git part of prompt-tc's capsules, shared with prompt-maximus. The pill
# stays dark; clean/dirty shows in the TEXT color only: base accent pink =
# clean, teal = dirty or still pending, with per-flag colors after the branch
# name and the base color restored for the trailing pad. Sets __tc_has_git
# (0/1), __tc_git_fg and __tc_git_label (icon + branch + flags).
__tc_git_segment() {
  local branch flags
  __tc_has_git=0 __tc_git_fg="" __tc_git_label=""
  __sd_git_find 2>/dev/null || return 0
  __sd_git_head_name "$__sd_git_dir" 2>/dev/null
  __sd_git_status_flags_cached "$__sd_git_repo_root" 2>/dev/null
  __sd_prompt_escape "$__sd_git_head_value"
  branch=$__sd_prompt_escaped_value
  flags="$__sd_git_status_flags"
  __tc_has_git=1
  if [[ -n "$flags" && "$flags" != $'\xe2\x80\xa6' && "$flags" != "..." ]]; then
    __tc_git_fg="$__tc_fg_teal"
  else
    __tc_git_fg="$__tc_fg_pink"
  fi
  __tc_git_label="${__tc_GIT} ${branch}"
  if [[ -n "$flags" ]]; then
    if [[ "$flags" == $'\xe2\x80\xa6' || "$flags" == "..." ]]; then
      __tc_git_label+="  ${flags}"
    else
      __tc_colorize_flags "$flags"
      __tc_git_label+="  ${__tc_flags_colored}${__tc_git_fg}"
    fi
  fi
}

# The ❯ after the last capsule: green after a command that succeeded, red
# after one that failed. Into __tc_char.
__tc_prompt_char() {
  if (( ${1:-0} == 0 )); then
    __tc_char="${__tc_fg_green}${__tc_B}❯${__tc_R} "
  else
    __tc_char="${__tc_fg_red}${__tc_B}❯${__tc_R} "
  fi
}

__tc_build_prompt() {
  local last_status=${1:-0}

  # ── path ──────────────────────────────────────────────────────────────────
  __sd_prompt_path_segment
  local pth="$__sd_prompt_path_value"

  # ── git ───────────────────────────────────────────────────────────────────
  __tc_git_segment

  # ── line 1: user@host + shell + directory ─────────────────────────────────
  #
  #   (  user@host   zsh ▶   ~/path )
  #   ^— rounded left cap      ^— rounded right cap

  # Same host trick as prompt-sd: strip codespaces' random name suffix;
  # otherwise plain short hostname.
  __sd_prompt_host short
  local cs_host=$__sd_prompt_host_value

  # Rounded left cap + Seg 1: user icon + user@host + terminal icon + the
  # shell's name [mauve user · gray @ · blue host · peach shell, all on the
  # crust pill] — which shell this is, since bash and zsh look alike here.
  local p="${__tc_R}${__tc_fg_s0}${__tc_CAP_L}${__tc_bg_s0}${__tc_fg_mauve}${__tc_B}${__tc_USR}  ${__sd_tok_user}${__tc_fg_gray}@${__tc_fg_blue}${cs_host}"
  p+="  ${__tc_fg_peach}${__tc_SH}  ${__sd_tok_shell} "

  # Inner arrow (crust → mantle) + Seg 2: folder icon + path [dim green]
  p+="${__tc_bg_s1}${__tc_fg_s0}${__tc_ARR}${__tc_fg_green}${__tc_B} ${__tc_DIR}  ${pth} "
  p+="${__tc_R}${__tc_fg_s1}${__tc_CAP_R}${__tc_R}"

  # ── line 2: time + git status + prompt character ──────────────────────────
  #
  #   (  HH:MM ▶   branch flags ) ❯     (time capsule + ❯ when not in git)
  __tc_prompt_char "$last_status"

  # Rounded left cap + time [gray on crust — HH:MM:SS] + history number [sky —
  # N as shown recalls that command with !N]
  local line2="${__tc_fg_s0}${__tc_CAP_L}${__tc_bg_s0}${__tc_fg_gray}${__tc_B}${__tc_CLK}  ${__sd_tok_time} ${__tc_fg_sky}${__tc_HIS} ${__sd_tok_hist} "
  if (( __tc_has_git )); then
    # Inner arrow (crust → mantle) + the git seg (__tc_git_segment)
    line2+="${__tc_bg_s1}${__tc_fg_s0}${__tc_ARR}${__tc_git_fg}${__tc_B} ${__tc_git_label} "
    line2+="${__tc_R}${__tc_fg_s1}${__tc_CAP_R}${__tc_R} "
  else
    line2+="${__tc_R}${__tc_fg_s0}${__tc_CAP_R}${__tc_R} "
  fi
  line2+="${__tc_char}"

  __sd_prompt_value="${p}${__sd_tok_nl}${line2}"
}

# ── prompt-maximus: who + software / hardware / where ────────────────────────
#
#   (  user@host ▶  macOS 26.1 ▶  Darwin 25.1.0 ▶  zsh 5.9 )
#   (  arm64 ▶ Apple M3 Pro ▶ 12 cores (6P+6E) ▶ 36 GB )
#   (  HH:MM:SS  N ▶   ~/path ▶  branch flags ) ❯
#
# prompt-tc's capsules, palettes and git segment, plus the machine the shell
# is on. Those facts cannot change while a shell is open, so __max_collect
# reads them ONCE — the first time prompt-maximus draws — and every prompt
# after that only joins saved strings: no command runs per prompt beyond
# what prompt-tc runs. Linux reads /etc/os-release, /proc/meminfo and
# /proc/cpuinfo with the shell's own `read`, plus `uname` and `getconf`;
# macOS asks `uname`, `sw_vers` and `sysctl`. The other prompts never pay.

# __max_short_cpu MODEL — the CPU's name without the noise, into
# __max_cpu_value: "Intel(R) Xeon(R) Gold 6338 CPU @ 2.00GHz" → "Intel Xeon
# Gold 6338", "AMD EPYC 7763 64-Core Processor" → "AMD EPYC 7763". Word by
# word, so it needs neither arrays nor a sed. The marks are quoted because
# zsh reads a bare (R) in a pattern as a group matching "R".
__max_short_cpu() {
  local s=$1 w out=""
  s=${s//"(R)"/}; s=${s//"(r)"/}; s=${s//"(TM)"/}; s=${s//"(tm)"/}
  s=${s%% @*}
  while [[ -n "$s" ]]; do
    w=${s%% *}
    if [[ "$s" == *" "* ]]; then s=${s#* }; else s=""; fi
    case "$w" in
      ""|CPU|Processor|*-Core|*-core) ;;
      *) out="${out:+$out }$w" ;;
    esac
  done
  __max_cpu_value=$out
}

# __max_fmt_ram MIB — total memory as people say it, into __max_ram_value:
# "36 GB", "1.5 TB". Binary units, as Activity Monitor and free(1) count.
__max_fmt_ram() {
  local mib=${1:-0} gib tenths
  gib=$(( (mib + 512) / 1024 ))
  if (( gib >= 1024 )); then
    tenths=$(( (gib * 10 + 512) / 1024 ))
    if (( tenths % 10 == 0 )); then
      __max_ram_value="$(( tenths / 10 )) TB"
    else
      __max_ram_value="$(( tenths / 10 )).$(( tenths % 10 )) TB"
    fi
  else
    __max_ram_value="$gib GB"
  fi
}

# __max_os_release — Linux's own name for itself, from /etc/os-release:
# __max_os (short: "Ubuntu", "SLES", "RHEL"), __max_os_ver, __max_os_icon.
__max_os_release() {
  local file l key val id="" name="" ver=""
  for file in /etc/os-release /usr/lib/os-release; do
    [[ -r "$file" ]] && break
  done
  if [[ -r "$file" ]]; then
    while IFS= read -r l || [[ -n "$l" ]]; do
      key=${l%%=*} val=${l#*=}
      val=${val#\"} val=${val%\"} val=${val#\'} val=${val%\'}
      case "$key" in
        ID) id=$val ;;
        NAME) name=$val ;;
        VERSION_ID) ver=$val ;;
      esac
    done < "$file"
  fi
  __max_os_icon=$__tc_OS_TUX
  case "$id" in
    ubuntu)         name=Ubuntu  __max_os_icon=$__tc_OS_UBUNTU ;;
    debian)         name=Debian  __max_os_icon=$__tc_OS_DEBIAN ;;
    raspbian)       name=Raspbian __max_os_icon=$__tc_OS_RPI ;;
    fedora)         name=Fedora  __max_os_icon=$__tc_OS_FEDORA ;;
    centos)         name=CentOS  __max_os_icon=$__tc_OS_CENTOS ;;
    rhel)           name=RHEL    __max_os_icon=$__tc_OS_REDHAT ;;
    rocky)          name=Rocky   __max_os_icon=$__tc_OS_REDHAT ;;
    almalinux)      name=Alma    __max_os_icon=$__tc_OS_REDHAT ;;
    sles|sled|sle*) name=$(printf '%s' "$id" | tr '[:lower:]' '[:upper:]') __max_os_icon=$__tc_OS_SUSE ;;
    opensuse*)      __max_os_icon=$__tc_OS_SUSE ;;
    arch)           name=Arch    __max_os_icon=$__tc_OS_ARCH ;;
    alpine)         name=Alpine  __max_os_icon=$__tc_OS_ALPINE ;;
    linuxmint)      name=Mint    __max_os_icon=$__tc_OS_MINT ;;
    gentoo)         name=Gentoo  __max_os_icon=$__tc_OS_GENTOO ;;
    manjaro)        name=Manjaro __max_os_icon=$__tc_OS_MANJARO ;;
    nixos)          name=NixOS   __max_os_icon=$__tc_OS_NIXOS ;;
    *)              name=${name% GNU/Linux} name=${name% Linux} ;;
  esac
  __max_os=${name:-Linux} __max_os_ver=$ver
}

# __max_collect — read the machine once. Every field may come back empty on
# a system that will not say (an unreadable /proc, a VM without a CPU name);
# the builder leaves out what is empty instead of printing a blank pill.
__max_collect() {
  local kname="" krel="" karch="" l n=0 key val brand="" ncpu="" mem="" p0="" p1="" out v rest
  read -r kname krel karch <<< "$(uname -srm 2>/dev/null)"
  __max_os="" __max_os_ver="" __max_os_icon=$__tc_OS_TUX
  __max_kernel="" __max_arch=$karch __max_cpu="" __max_cores="" __max_ram=""

  if [[ "$kname" == Darwin ]]; then
    __max_os=macOS __max_os_icon=$__tc_OS_APPLE
    __max_os_ver=$(sw_vers -productVersion 2>/dev/null)
    __max_kernel="Darwin $krel"
    # The three keys every Mac has, then the Apple Silicon core split in a
    # call of its own: a key an Intel Mac lacks drops its line, and must not
    # shift the others.
    out=$(sysctl -n hw.ncpu hw.memsize machdep.cpu.brand_string 2>/dev/null)
    { IFS= read -r ncpu; IFS= read -r mem; IFS= read -r brand; } <<< "$out"
    out=$(sysctl -n hw.perflevel0.physicalcpu hw.perflevel1.physicalcpu 2>/dev/null)
    { IFS= read -r p0; IFS= read -r p1; } <<< "$out"
    [[ "$mem" =~ ^[0-9]+$ ]] && __max_fmt_ram "$(( mem / 1048576 ))" && __max_ram=$__max_ram_value
  else
    if [[ "${SD_OS:-}" == termux || "${PREFIX:-}" == */com.termux/* ]]; then
      __max_os=Android __max_os_icon=$__tc_OS_ANDROID
      __max_os_ver=$(getprop ro.build.version.release 2>/dev/null)
    elif [[ "$kname" == Linux ]]; then
      __max_os_release
    else
      __max_os=$kname
      [[ "$kname" == FreeBSD ]] && __max_os_icon=$__tc_OS_FREEBSD
    fi
    __max_kernel="${kname}${krel:+ ${krel%%-*}}"
    ncpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null)
    if [[ -r /proc/meminfo ]]; then
      while read -r key val rest; do
        [[ "$key" == MemTotal: ]] && break
      done < /proc/meminfo
      [[ "$val" =~ ^[0-9]+$ ]] && __max_fmt_ram "$(( val / 1024 ))" && __max_ram=$__max_ram_value
    fi
    # x86 names the CPU in its first few lines; stop there instead of
    # reading one block per core (thousands of lines on a big server).
    if [[ -r /proc/cpuinfo ]]; then
      while IFS= read -r l && (( n < 40 )); do
        n=$(( n + 1 ))
        case "$l" in
          "model name"*) brand=${l#*: }; break ;;
        esac
      done < /proc/cpuinfo
    fi
    # Arm Linux has no "model name": lscpu knows the core's name.
    if [[ -z "$brand" ]] && command -v lscpu >/dev/null 2>&1; then
      brand=$(LC_ALL=C lscpu 2>/dev/null | sed -n 's/^Model name:[[:space:]]*//p' | head -n 1)
    fi
  fi

  if [[ "$ncpu" =~ ^[0-9]+$ ]]; then
    __max_cores="$ncpu cores"
    if [[ "$p0" =~ ^[0-9]+$ && "$p1" =~ ^[0-9]+$ ]] && (( p1 > 0 )); then
      __max_cores+=" (${p0}P+${p1}E)"
    fi
  fi
  if [[ -n "$brand" ]]; then
    __max_short_cpu "$brand"
    __sd_prompt_escape "$__max_cpu_value"; __max_cpu=$__sd_prompt_escaped_value
  fi
  # Prompt data, not prompt syntax: os-release is a file anyone could edit.
  __sd_prompt_escape "$__max_os";     __max_os=$__sd_prompt_escaped_value
  __sd_prompt_escape "$__max_os_ver"; __max_os_ver=$__sd_prompt_escaped_value
  __sd_prompt_escape "$__max_kernel"; __max_kernel=$__sd_prompt_escaped_value
  __sd_prompt_escape "$__max_arch";   __max_arch=$__sd_prompt_escaped_value

  # "5.2.21(1)-release" / "5.9" → "5.2" / "5.9", from the shell's own variable.
  v=${ZSH_VERSION:-${BASH_VERSION:-}}
  rest=${v#*.}
  __max_shell_ver="${v%%.*}.${rest%%[!0-9]*}"
  __max_ready=1
}

# One capsule, segment by segment: the rounded caps at its ends, the sharp
# arrow between segments, and the two pill shades taking turns so each
# segment reads as a block of its own. __max_cap_open, then __max_seg TEXT
# for each segment, then __max_cap_close; the capsule is in __max_line.
__max_cap_open() {
  __max_line="${__tc_R}${__tc_fg_s0}${__tc_CAP_L}${__tc_bg_s0}" __max_shade=0 __max_first=1
}
__max_seg() {
  if (( __max_first )); then
    __max_first=0
  elif (( __max_shade == 0 )); then
    __max_line+="${__tc_bg_s1}${__tc_fg_s0}${__tc_ARR} " __max_shade=1
  else
    __max_line+="${__tc_bg_s0}${__tc_fg_s1}${__tc_ARR} " __max_shade=0
  fi
  __max_line+="${__tc_B}$1"
}
__max_cap_close() {
  if (( __max_shade == 0 )); then
    __max_line+="${__tc_R}${__tc_fg_s0}${__tc_CAP_R}${__tc_R}"
  else
    __max_line+="${__tc_R}${__tc_fg_s1}${__tc_CAP_R}${__tc_R}"
  fi
}

# __max_fit HOST PATH-TEXT — what to leave out so each line fits $COLUMNS.
# Each line gives up only what shortens IT: line 1 the kernel, then the OS
# version; line 2 the CPU model; line 3 the history number. Sets
# __max_no_kernel / __max_no_osver / __max_no_cpu / __max_no_hist to 1 for
# what goes. Widths are counted from the text (an icon is one cell, a
# segment's arrow and padding a few more); no usable $COLUMNS means nothing
# is left out. Arithmetic only.
__max_fit() {
  local cols=${COLUMNS:-0} w git=0
  __max_no_kernel=0 __max_no_osver=0 __max_no_cpu=0 __max_no_hist=0
  [[ "$cols" =~ ^[0-9]+$ ]] && (( cols > 0 )) || return 0
  w=$(( 2 + ${#USER} + 1 + ${#1} + 4 + ${#__sd_tok_shell} + ${#__max_shell_ver} + 7 + ${#__max_os} + 6 ))
  (( ${#__max_os_ver} )) && w=$(( w + 1 + ${#__max_os_ver} ))
  (( ${#__max_kernel} )) && w=$(( w + ${#__max_kernel} + 6 ))
  if (( w > cols && ${#__max_kernel} )); then
    __max_no_kernel=1 w=$(( w - ${#__max_kernel} - 6 ))
  fi
  (( w > cols && ${#__max_os_ver} )) && __max_no_osver=1
  w=$(( 2 + ${#__max_arch} + 4 + ${#__max_cores} + 3 + ${#__max_ram} + 3 ))
  (( ${#__max_cpu} && w + ${#__max_cpu} + 3 > cols )) && __max_no_cpu=1
  (( __tc_has_git )) && git=$(( ${#__sd_git_head_value} + ${#__sd_git_status_flags} + 8 ))
  (( 2 + 12 + ${#2} + 6 + git + 2 + 8 > cols )) && __max_no_hist=1
  return 0
}

__max_build_prompt() {
  local last_status=${1:-0} os t lines
  [[ -n "${__max_ready:-}" ]] || __max_collect

  __sd_prompt_path_segment
  __tc_git_segment
  __tc_prompt_char "$last_status"
  __sd_prompt_host short
  __max_fit "$__sd_prompt_host_value" "$__sd_prompt_path_value"

  # ── line 1: who + software ────────────────────────────────────────────────
  # [mauve user · gray @ · blue host] [pink OS logo + name + version]
  # [gray kernel] [peach shell + version]
  __max_cap_open
  __max_seg "${__tc_fg_mauve}${__tc_USR}  ${__sd_tok_user}${__tc_fg_gray}@${__tc_fg_blue}${__sd_prompt_host_value} "
  os=$__max_os
  (( __max_no_osver )) || [[ -z "$__max_os_ver" ]] || os+=" $__max_os_ver"
  [[ -n "$os" ]] && __max_seg "${__tc_fg_pink}${__max_os_icon}  ${os} "
  (( __max_no_kernel )) || [[ -z "$__max_kernel" ]] || __max_seg "${__tc_fg_gray}${__tc_COG}  ${__max_kernel} "
  __max_seg "${__tc_fg_peach}${__tc_SH}  ${__sd_tok_shell} ${__max_shell_ver} "
  __max_cap_close
  lines=$__max_line

  # ── line 2: hardware ──────────────────────────────────────────────────────
  # [sky chip + arch] [mauve CPU model] [green cores] [peach RAM]
  __max_cap_open
  __max_seg "${__tc_fg_sky}${__tc_CHIP}  ${__max_arch} "
  (( __max_no_cpu )) || [[ -z "$__max_cpu" ]] || __max_seg "${__tc_fg_mauve}${__max_cpu} "
  [[ -n "$__max_cores" ]] && __max_seg "${__tc_fg_green}${__max_cores} "
  [[ -n "$__max_ram" ]] && __max_seg "${__tc_fg_peach}${__max_ram} "
  __max_cap_close
  lines+="${__sd_tok_nl}${__max_line}"

  # ── line 3: where — prompt-tc's time + git, with the directory between ───
  __max_cap_open
  t="${__tc_fg_gray}${__tc_CLK}  ${__sd_tok_time} "
  (( __max_no_hist )) || t+="${__tc_fg_sky}${__tc_HIS} ${__sd_tok_hist} "
  __max_seg "$t"
  __max_seg "${__tc_fg_green}${__tc_DIR}  ${__sd_prompt_path_value} "
  (( __tc_has_git )) && __max_seg "${__tc_git_fg}${__tc_git_label} "
  __max_cap_close
  lines+="${__sd_tok_nl}${__max_line} ${__tc_char}"

  __sd_prompt_value=$lines
}

# ── -h text of the prompt commands (same wording in both shells) ─────────────
__sd_prompt_sd_help() {
  printf 'Usage: prompt-sd [scheme]\n\nSchemes:\n'
  printf '  %-12s %s\n' \
    "default"     "256-color classic (blue user, purple path) — most portable" \
    "catppuccin"  "catppuccin mocha pastels" \
    "monokai-pro" "monokai pro classic accents" \
    "tokyonight"  "tokyonight storm blue/cyan family" \
    "material"    "material deep-ocean accents" \
    "kanagawa"    "kanagawa wave muted zen accents" \
    "cyberdream"  "cyberdream neon (the loud one)"
  printf '\nCurrent scheme: %s. prompt-tc switches to the TypeCraft prompt.\n' \
    "${__sd_scheme:-default}"
}

__tc_prompt_tc_help() {
  printf 'Usage: prompt-tc [scheme]\n\nSchemes:\n'
  printf '  %-12s %s\n' \
    "default"     "near-black pills · dimmed catppuccin-mocha pastels" \
    "catppuccin"  "catppuccin mocha · surface pills, full pastel accents" \
    "monokai-pro" "monokai pro classic · charcoal pills, monokai accents" \
    "tokyonight"  "tokyonight storm · navy pills, blue/cyan family" \
    "material"    "material deep-ocean · blue-black pills, material accents" \
    "kanagawa"    "kanagawa wave · sumi-ink pills, muted zen accents" \
    "cyberdream"  "cyberdream · neon accents on near-black (the loud one)"
  printf '\nCurrent scheme: %s. prompt-sd switches back to the plain prompt.\n' \
    "${__tc_scheme:-default}"
}

__mini_prompt_minimal_help() {
  printf 'Usage: prompt-minimal [scheme]\n\n'
  printf 'Minimal one-line prompt: user, directory, git info, ❯.\n'
  printf 'Shares prompt-sd'\''s color schemes — prompt-sd -h lists them.\n'
  printf 'Current scheme: %s\n' "${__sd_scheme:-default}"
}

__zen_prompt_zen_help() {
  printf 'Usage: prompt-zen [scheme]\n\n'
  printf 'The smallest prompt: directory and the working tree on the left, the\n'
  printf 'branch at the right edge. No user, no host.\n'
  printf '  …/dir/sub +2 *3 ?1 !1 ❯                              main ^1 v2\n'
  printf '  + staged · * modified · ? untracked · ! conflicted files\n'
  printf '  ^ commits ahead of upstream · v behind\n'
  printf 'In a window too narrow for both sides the branch moves left.\n'
  printf 'Shares prompt-sd'\''s color schemes — prompt-sd -h lists them.\n'
  printf 'Current scheme: %s\n' "${__sd_scheme:-default}"
}

__max_prompt_maximus_help() {
  printf 'Usage: prompt-maximus [scheme]\n\n'
  printf 'Three-line prompt: who and what software, what hardware, where.\n'
  printf '  user@host · OS + version · kernel · shell + version\n'
  printf '  arch · CPU model · cores · RAM\n'
  printf '  time · history number · directory · git ❯\n'
  printf 'In a narrow window each line gives up what makes it fit: the kernel, then\n'
  printf 'the OS version; the CPU model; the history number. The machine is read\n'
  printf 'once per shell.\n'
  printf 'Shares prompt-tc'\''s color schemes — prompt-tc -h lists them.\n'
  printf 'Current scheme: %s\n' "${__tc_scheme:-default}"
}
