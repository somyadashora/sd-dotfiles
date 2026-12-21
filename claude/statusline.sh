#!/usr/bin/env bash
# shellcheck disable=SC2154  # palettes, glyphs and git helpers come from shell/
# ──────────────────────────────────────────────────────────────────────────────
#  Claude Code status line, drawn in prompt-tc's capsules
#
#  Claude Code runs this after each assistant message (debounced 300 ms), with
#  the session as JSON on stdin; every line printed is one row under the input
#  box. install.sh links it to ~/.claude/statusline.sh and points settings.json's
#  statusLine at it.
#
#    (  reviewer ▶ ✱ Opus · high ▶  …/mods/sd-side ▶  main *3 ?1   +120 -14 )      ( ⏲ ▰▰▰▱▱▱▱▱▱▱ 31% 62k/200k )
#    (  statusline work )                                           ( $1.24   14m   +156 -23 ◀ ⏳ 5h 23% 7d 41% )
#
#  Each row is a capsule on the left and one pushed to the right edge: what
#  and where on the left, how much on the right, so both rows' gauges stack.
#  Row 1: agent (when there is one) · model (+ effort, fast mode, output
#  style) · directory (the last two, as the prompts show it) · git — branch,
#  ^ahead vbehind, +staged *modified ?untracked !conflicted FILES, then the
#  uncommitted line delta against HEAD; on the right, context used (of the
#  auto-compact window, as Claude Code reports it).
#  Row 2: session name (when there is one); on the right, session cost, wall
#  time, lines Claude wrote · plan rate limits, when Claude Code sends them.
#
#  It is a third front end to the prompt engine, as bash and zsh are the other
#  two: palettes, glyphs, the git-root finder, the HEAD reader and the compact
#  path are shell/theme.sh's and shell/prompt.sh's own. The scheme follows the
#  prompt's (SD_PROMPT_SCHEME, exported by prompt-tc / prompt-sd [scheme]) when
#  Claude Code was started from such a shell; SD_STATUSLINE_SCHEME overrides.
#
#  Git status is the one slow thing, and a status line that waits on it never
#  draws in a big repo: Claude Code cancels a run still going when the next
#  update arrives. So `git status` + `git diff --numstat` run in a detached
#  background job that writes a small cache, and this script waits for it at
#  most SD_STATUSLINE_GIT_WAIT tenths of a second (default 5) — enough for an
#  ordinary repo to come out fresh, after which it draws the previous result.
#  The cache is refreshed when the transcript is newer than the last refresh
#  began (a new message — Claude may have edited files) or it is older than
#  SD_STATUSLINE_GIT_TTL seconds (default 15).
#
#  Narrow panes: anything that does not fit in $COLUMNS - 4 (Claude Code's own
#  advice) is dropped, least useful first, instead of wrapping; the right
#  capsule ends on that column. With no COLUMNS the sides are two spaces apart.
#
#  Test by hand:
#    echo '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"'"$PWD"'"},
#           "context_window":{"used_percentage":42}}' | claude/statusline.sh
#
#  Written for bash 3.2: on a Mac, `env bash` may well be /bin/bash.
# ──────────────────────────────────────────────────────────────────────────────

# Byte semantics for this shell, so width counting (below) and printf's %.2f
# behave the same in every locale. Child processes get the caller's LC_ALL
# back explicitly ($__sl_lc), so jq / python read the JSON as UTF-8.
__sl_lc=${LC_ALL-}
LC_ALL=C
__sl_ctl=$'[\001-\037\177]'   # control bytes: never let data draw escapes
__sl_cont=$'[\200-\277]'      # UTF-8 continuation bytes: not a column each
# Lead bytes of characters that take TWO columns: U+3000-U+D7FF (CJK, kana,
# Hangul) and U+10000-U+3FFFF (emoji). A heuristic by design — every glyph
# this script draws itself is one column, so it only ever touches data (a
# session renamed with an emoji, a directory in Japanese).
__sl_wide=$'[\343-\355\360]'
__sl_narrow=$'[!\343-\355\360]'

# ── where the repo is ────────────────────────────────────────────────────────
# Follow the ~/.claude/statusline.sh symlink back to the checkout. readlink
# without -f (BSD has no -f before macOS 12.3), one level at a time.
__sl_src=${BASH_SOURCE[0]:-$0}
case $__sl_src in */*) ;; *) __sl_src=./$__sl_src ;; esac
while [[ -L $__sl_src ]]; do
  __sl_t=$(readlink "$__sl_src") || break
  case $__sl_t in
    /*) __sl_src=$__sl_t ;;
    *)  __sl_src=${__sl_src%/*}/$__sl_t ;;
  esac
done
__sl_repo=${__sl_src%/*}/..

# ── the session JSON ─────────────────────────────────────────────────────────
IFS= read -r -d '' __sl_json || :

# One field per line: shell variable (j_<name>) and JSON path. Both parsers
# below are generated from this list, so they cannot disagree.
__sl_fields='session session_name
model model.display_name
model_id model.id
dir workspace.current_dir
cwd cwd
transcript transcript_path
effort effort.level
fast fast_mode
style output_style.name
agent agent.name
wt worktree.name
wt2 workspace.git_worktree
pr pr.number
ctx_pct context_window.used_percentage
ctx_in context_window.total_input_tokens
ctx_size context_window.context_window_size
cost cost.total_cost_usd
dur cost.total_duration_ms
ladd cost.total_lines_added
ldel cost.total_lines_removed
rl5 rate_limits.five_hour.used_percentage
rl5_at rate_limits.five_hour.resets_at
rl7 rate_limits.seven_day.used_percentage
rl7_at rate_limits.seven_day.resets_at'

__sl_parse() {
  local v p prog="" spec=""
  while read -r v p; do
    [[ -n $v ]] || continue
    prog+="j_$v=\\(.$p // \"\") "
    spec+="$v $p;"
    eval "j_$v="
  done <<EOF
$__sl_fields
EOF
  # jq: @sh quotes every interpolated value, so the eval below only ever
  # assigns. `// ""` turns null — and false, which nothing here needs — to "".
  if command -v jq >/dev/null 2>&1 &&
     v=$(LC_ALL=$__sl_lc jq -r "@sh \"$prog\"" <<<"$__sl_json" 2>/dev/null) && [[ -n $v ]]; then
    eval "$v"
    return 0
  fi
  # python3: the same list, the same quoting.
  if command -v python3 >/dev/null 2>&1 && v=$(LC_ALL=$__sl_lc python3 -I -c '
import json, sys
try:
    d = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace"))
except Exception:
    sys.exit(1)
out = []
for spec in sys.argv[1].split(";"):
    if not spec:
        continue
    name, path = spec.split(" ")
    cur = d
    for key in path.split("."):
        cur = cur.get(key) if isinstance(cur, dict) else None
    if cur is None or cur is False:
        cur = ""
    elif cur is True:
        cur = "true"
    out.append("j_%s=\x27%s\x27" % (name, str(cur).replace("\x27", "\x27\\\x27\x27")))
sys.stdout.buffer.write((" ".join(out) + "\n").encode("utf-8"))
' "$spec" <<<"$__sl_json" 2>/dev/null) && [[ -n $v ]]; then
    eval "$v"
    return 0
  fi
  # Neither: pull out the three things worth showing with bash's own regex.
  # (The first "used_percentage" is context_window's: Claude Code writes that
  # object before rate_limits.)
  local re='"display_name"[[:space:]]*:[[:space:]]*"([^"]*)"'
  [[ $__sl_json =~ $re ]] && j_model=${BASH_REMATCH[1]}
  re='"current_dir"[[:space:]]*:[[:space:]]*"([^"]*)"'
  [[ $__sl_json =~ $re ]] && j_dir=${BASH_REMATCH[1]}
  re='"used_percentage"[[:space:]]*:[[:space:]]*([0-9.]+)'
  [[ $__sl_json =~ $re ]] && j_ctx_pct=${BASH_REMATCH[1]}
  return 0
}
__sl_parse
j_model=${j_model:-${j_model_id:-Claude}}
j_dir=${j_dir:-$j_cwd}
j_wt=${j_wt:-$j_wt2}
j_model=${j_model//$__sl_ctl/} j_effort=${j_effort//$__sl_ctl/} j_session=${j_session//$__sl_ctl/}
j_agent=${j_agent//$__sl_ctl/} j_style=${j_style//$__sl_ctl/} j_wt=${j_wt//$__sl_ctl/}

# ── the prompt engine ────────────────────────────────────────────────────────
# shellcheck source=/dev/null
if ! { source "$__sl_repo/shell/theme.sh" && source "$__sl_repo/shell/prompt.sh"; } 2>/dev/null; then
  # A checkout without shell/: still say something useful, uncoloured.
  printf '%s  %s\n' "$j_model" "${j_dir//$__sl_ctl/}"
  exit 0
fi
# This front end's escape forms: raw SGR, and data needs no prompt escaping.
__sd_color_escape() { __sd_color_escape_value=$'\e['"$1"m; }
__sd_prompt_escape() { __sd_prompt_escaped_value=$1; }
__sd_init_fixed_colors
__tc_set_scheme "${SD_STATUSLINE_SCHEME:-${SD_PROMPT_SCHEME:-default}}" 2>/dev/null ||
  __tc_set_scheme default

# Glyphs of our own (Font Awesome 4, in every Nerd Font since v2), as UTF-8
# byte escapes because bash 3.2 has no $'\u…':
#   U+F069 asterisk (model) · U+F0E4 tachometer (context) · U+F0D0 magic (lines
#   Claude wrote) · U+F121 code (uncommitted line delta) · U+F252 hourglass
#   (rate limits) · U+F09B github (PR) · U+F126 code-fork (worktree) · U+F0E7
#   bolt (fast mode) · U+F21B user-secret (agent) · U+F086 comments (session
#   name) · U+25B0/U+25B1 bar cells
__sl_MODEL=$'\xef\x81\xa9'  __sl_CTX=$'\xef\x83\xa4'   __sl_MAGIC=$'\xef\x83\x90'
__sl_SESSION=$'\xef\x82\x86'
__sl_CODE=$'\xef\x84\xa1'   __sl_LIMIT=$'\xef\x89\x92' __sl_PR=$'\xef\x82\x9b'
__sl_FORK=$'\xef\x84\xa6'   __sl_FAST=$'\xef\x83\xa7'  __sl_AGENT=$'\xef\x88\x9b'
__sl_FULL=$'\xe2\x96\xb0'   __sl_EMPTY=$'\xe2\x96\xb1'
__sl_ARR_L=$'\xee\x82\xb2'  # U+E0B2, prompt-tc's arrow turned round

# ── small helpers ────────────────────────────────────────────────────────────
# Integer part of a JSON number ("23.5" -> 23, "" -> 0), into __sl_v.
__sl_int() {
  __sl_v=${1%%.*}
  [[ $__sl_v =~ ^[0-9]+$ ]] || __sl_v=0
}
# Rounded percentage, into __sl_v.
__sl_pct() {
  __sl_v=0
  [[ $1 =~ ^[0-9]+(\.[0-9]+)?$ ]] && printf -v __sl_v '%.0f' "$1"
}
# 950 / 62k / 1.2M, into __sl_v.
__sl_tokens() {
  local n t
  __sl_int "$1"; n=$__sl_v
  if (( n >= 1000000 )); then
    t=$(( (n + 50000) / 100000 ))
    if (( t % 10 )); then __sl_v="$((t / 10)).$((t % 10))M"; else __sl_v="$((t / 10))M"; fi
  elif (( n >= 1000 )); then
    __sl_v="$(( (n + 500) / 1000 ))k"
  else
    __sl_v=$n
  fi
}
# Seconds as 45s / 14m / 2h05m, into __sl_v.
__sl_dur() {
  local s=$1
  if (( s < 60 )); then __sl_v="${s}s"
  elif (( s < 3600 )); then __sl_v="$((s / 60))m"
  else printf -v __sl_v '%dh%02dm' $((s / 3600)) $((s % 3600 / 60)); fi
}
# Columns $1 takes, into __sl_v: a column per character, two per wide one.
__sl_width() {
  local p=${1//$__sl_cont/} w
  w=${p//$__sl_narrow/}
  __sl_v=$(( ${#p} + ${#w} ))
}
# $1 cut to at most $2 columns, ending in … when cut, into __sl_v. Walks
# whole characters: a byte cut (this shell is LC_ALL=C) could split one.
__sl_cut() {
  local s=$1 max=$2 out="" w=0 cw i=0 j n=${#1}
  __sl_width "$s"
  (( __sl_v <= max )) && { __sl_v=$s; return 0; }
  while (( i < n )); do
    j=$((i + 1))
    # shellcheck disable=SC2053,SC2254  # both ARE patterns: byte classes
    while (( j < n )) && [[ ${s:j:1} == $__sl_cont ]]; do j=$((j + 1)); done
    # shellcheck disable=SC2254
    case ${s:i:1} in $__sl_wide) cw=2 ;; *) cw=1 ;; esac
    (( w + cw > max - 1 )) && break
    out+=${s:i:j-i} w=$((w + cw)) i=$j
  done
  __sl_v="${out}…"
}
# The colour for a fill level: calm under half, warm under 80%, then red.
__sl_level_fg() {
  if (( $1 >= 80 )); then __sl_v=$__tc_fg_red
  elif (( $1 >= 50 )); then __sl_v=$__tc_fg_peach
  else __sl_v=$__tc_fg_green; fi
}

# A capsule line is built segment by segment: __sl_put COLOR TEXT appends to
# the segment being built, __sl_seg closes it. Segments alternate between the
# two pills; __sl_capsule joins them with prompt-tc's caps and arrows. Widths
# are counted on the plain text (__sl_width).
__sl_cur="" __sl_curp=""
__sl_put() { __sl_cur+="$1$2"; __sl_curp+=$2; }
__sl_seg() {
  if [[ -n $__sl_cur ]]; then
    __sl_width "$__sl_curp"
    __sl_txt[${#__sl_txt[@]}]=$__sl_cur
    __sl_wid[${#__sl_wid[@]}]=$__sl_v
  fi
  __sl_cur="" __sl_curp=""
}
# $1 = right for a capsule on the right edge: its arrows point left (◀).
__sl_capsule() {
  local i n=${#__sl_txt[@]} bg fg prev="" prevbg=""
  __sl_out="" __sl_outw=0
  (( n )) || return 0
  __sl_out="$__tc_R$__tc_fg_s0$__tc_CAP_L" __sl_outw=1
  for ((i = 0; i < n; i++)); do
    if (( i % 2 )); then bg=$__tc_bg_s1 fg=$__tc_fg_s1; else bg=$__tc_bg_s0 fg=$__tc_fg_s0; fi
    if (( i )) && [[ ${1-} == right ]]; then
      __sl_out+="$prevbg$fg$__sl_ARR_L$bg$__tc_B "
      __sl_outw=$((__sl_outw + 2))
    elif (( i )); then
      __sl_out+="$bg$prev$__tc_ARR$__tc_B "
      __sl_outw=$((__sl_outw + 2))
    else
      __sl_out+="$bg$__tc_B"
    fi
    __sl_out+="${__sl_txt[i]} "
    __sl_outw=$((__sl_outw + __sl_wid[i] + 1))
    prev=$fg prevbg=$bg
  done
  __sl_out+="$__tc_R$prev$__tc_CAP_R$__tc_R"
  __sl_outw=$((__sl_outw + 1))
}

# ── git, refreshed in the background ─────────────────────────────────────────
# Cache: one line, "epoch staged modified untracked conflicted ahead behind
# has-upstream added removed". `<cache>.stamp` marks when the refresh that
# wrote it began. Optional locks off, like the prompt's own refresh: Claude
# runs git in the same repo at the same time.
__sl_git_job() {
  local root=$1 cache=$2 tr=$3 lock=$4 pass=0 st num line x y a r rest tmp
  local s m u c ah be up add del um=${SD_GIT_PROMPT_UNTRACKED:-normal}
  case $um in no|normal|all) ;; *) um=normal ;; esac
  while (( pass++ < 3 )); do
    : > "$cache.stamp" || break
    st=$(LC_ALL=$__sl_lc GIT_OPTIONAL_LOCKS=0 git -C "$root" status --porcelain=2 --branch --untracked-files="$um" 2>/dev/null) || break
    s=0 m=0 u=0 c=0 ah=0 be=0 up=0 add=0 del=0
    while IFS= read -r line; do
      case $line in
        '# branch.upstream '*) up=1 ;;
        '# branch.ab '*)
          line=${line#'# branch.ab +'}
          ah=${line%% *} be=${line##*-}
          ;;
        [12]' '*)
          x=${line:2:1} y=${line:3:1}
          [[ $x != . ]] && s=$((s + 1))
          [[ $y != . ]] && m=$((m + 1))
          ;;
        'u '*) c=$((c + 1)) ;;
        '? '*) u=$((u + 1)) ;;
      esac
    done <<<"$st"
    # Lines changed against HEAD, staged and not; an unborn branch has no HEAD,
    # so there it is the staged diff alone. Binary files count no lines.
    num=$(LC_ALL=$__sl_lc GIT_OPTIONAL_LOCKS=0 git -C "$root" diff HEAD --numstat 2>/dev/null) ||
      num=$(LC_ALL=$__sl_lc GIT_OPTIONAL_LOCKS=0 git -C "$root" diff --cached --numstat 2>/dev/null)
    while read -r a r rest; do
      [[ $a =~ ^[0-9]+$ && $r =~ ^[0-9]+$ ]] || continue
      add=$((add + a)) del=$((del + r))
    done <<<"$num"
    __sd_epoch
    tmp="$cache.$RANDOM$RANDOM.tmp"
    printf '%s %s %s %s %s %s %s %s %s %s\n' "$__sd_epoch_value" \
      "$s" "$m" "$u" "$c" "${ah:-0}" "${be:-0}" "$up" "$add" "$del" > "$tmp" &&
      mv -f "$tmp" "$cache"
    # A message that landed while git ran may mean files changed under it:
    # go round again rather than leave a result that is already old.
    [[ -n $tr && -f $tr && $tr -nt $cache.stamp ]] || break
  done
  rm -rf "$lock"
}

# Sets __sl_git (0/1), __sl_branch, __sl_g_* from the cache, __sl_g_pending
# (1 = no result yet).
__sl_git_read() {
  local x
  __sl_g_s=0 __sl_g_m=0 __sl_g_u=0 __sl_g_c=0 __sl_g_ah=0 __sl_g_be=0
  __sl_g_up=0 __sl_g_add=0 __sl_g_del=0 __sl_g_t=0 __sl_g_pending=1
  [[ -r $1 ]] || return 0
  read -r __sl_g_t __sl_g_s __sl_g_m __sl_g_u __sl_g_c __sl_g_ah __sl_g_be \
    __sl_g_up __sl_g_add __sl_g_del x < "$1" || return 0
  for x in t s m u c ah be up add del; do
    eval "[[ \$__sl_g_$x =~ ^[0-9]+\$ ]] || __sl_g_$x=0"
  done
  __sl_g_pending=0
}

__sl_git_status() {
  __sl_git=0
  [[ -n $j_dir ]] && cd -- "$j_dir" 2>/dev/null || return 0
  __sd_git_find 2>/dev/null || return 0
  __sd_git_head_name "$__sd_git_dir" 2>/dev/null || return 0
  __sl_git=1
  __sl_branch=${__sd_git_head_value//$__sl_ctl/}

  local root=$__sd_git_repo_root dir cache lock need=0 ttl wait pid i
  dir="${XDG_CACHE_HOME:-$HOME/.cache}/sd-statusline"
  [[ -d $dir ]] || mkdir -p "$dir" 2>/dev/null || return 0
  cache="$dir/${root//\//%}"
  lock="$cache.lock"
  __sl_git_read "$cache"

  ttl=${SD_STATUSLINE_GIT_TTL:-15}
  [[ $ttl =~ ^[0-9]+$ ]] || ttl=15
  if (( __sl_g_pending )); then
    need=1
  elif [[ -n $j_transcript && -f $j_transcript && $j_transcript -nt $cache.stamp ]]; then
    need=1
  else
    __sd_epoch
    (( __sd_epoch_value - __sl_g_t >= ttl || __sd_epoch_value < __sl_g_t )) && need=1
  fi
  (( need )) || return 0

  # One refresh per repo at a time. A lock whose job is gone (killed with the
  # run that started it) is stale and taken over.
  if [[ -d $lock ]]; then
    pid=""
    read -r pid < "$lock/pid" 2>/dev/null
    if [[ -z $pid ]] || ! kill -0 "$pid" 2>/dev/null; then rm -rf "$lock"; fi
  fi
  if mkdir "$lock" 2>/dev/null; then
    __sl_git_job "$root" "$cache" "$j_transcript" "$lock" </dev/null >/dev/null 2>&1 &
    printf '%s\n' "$!" > "$lock/pid" 2>/dev/null
  fi
  wait=${SD_STATUSLINE_GIT_WAIT:-5}
  [[ $wait =~ ^[0-9]+$ ]] || wait=5
  for ((i = 0; i < wait * 2; i++)); do
    [[ -d $lock ]] || break
    sleep 0.05
  done
  __sl_git_read "$cache"
}

# ── the two sides of a row ───────────────────────────────────────────────────
# A row is a capsule on the left and one on the right edge: what and where on
# the left, how much on the right (context, money and time, limits), so the
# gauges of both rows stack in one column. __sl_side closes a side; the right
# capsule runs right to left (◀ arrows), as a right-hand prompt does.
__sl_side() {
  if [[ $1 == left ]]; then
    __sl_capsule; __sl_left=$__sl_out __sl_leftw=$__sl_outw
  else
    __sl_capsule right; __sl_right=$__sl_out __sl_rightw=$__sl_outw
  fi
  __sl_txt=() __sl_wid=()
}
# Columns the row takes with the narrowest gap: what the give-up loop tests.
__sl_need() {
  __sl_v=$((__sl_leftw + __sl_rightw))
  [[ -n $__sl_left && -n $__sl_right ]] && __sl_v=$((__sl_v + 2))
}
# The row, the right side pushed to the edge of the budget, into __sl_v.
# Unknown width (no COLUMNS): two spaces between, nothing pushed.
__sl_join() {
  local gap=0 pad
  if [[ -n $__sl_right ]]; then
    if (( __sl_known )); then
      gap=$((__sl_budget - __sl_leftw - __sl_rightw))
    elif [[ -n $__sl_left ]]; then
      gap=2
    fi
    [[ -n $__sl_left ]] && (( gap < 2 )) && gap=2
    (( gap < 0 )) && gap=0
  fi
  printf -v pad '%*s' "$gap" ''
  __sl_v=$__sl_left$pad$__sl_right
}

# Context used, as a bar: $1 = cells (0: the percentage alone), $2 = 1 to add
# the token counts.
__sl_ctx_seg() {
  local cells=$1 full i bar="" rest="" fg
  __sl_level_fg "$__sl_ctx"; fg=$__sl_v
  if (( cells )); then
    full=$(( (__sl_ctx * cells + 50) / 100 ))
    (( full > cells )) && full=$cells
    for ((i = 0; i < cells; i++)); do
      if (( i < full )); then bar+=$__sl_FULL; else rest+=$__sl_EMPTY; fi
    done
    __sl_put "$fg" "$__sl_CTX  $bar"
    __sl_put "$__tc_fg_gray" "$rest"
    __sl_put "$fg" " $__sl_ctx%"
  else
    __sl_put "$fg" "$__sl_CTX  $__sl_ctx%"
  fi
  if (( $2 )) && [[ -n $__sl_ctx_tok ]]; then
    __sl_put "$__tc_fg_gray" " $__sl_ctx_tok"
  fi
  __sl_seg
}

# ── row 1: agent ▶ model ▶ directory ▶ git  ···  ◀ context ─────────────────────
# $1 = how much to give up: 1 the model's extras, 2 the token counts (the %
# says it), 3 the line delta, 4 the agent name's tail and half the bar, 5 the
# path (to its last component), 6 the counts (prompt-tc's bare flags
# instead), 7 a long branch name's tail and the bar (the % stays), 8 the
# directory and the agent, 9 the model: in a pane that narrow the context
# left matters more than a name you chose yourself.
__sl_row1() {
  local lvl=$1 f dirty branch=$__sl_branch_long cells=10
  __sl_txt=() __sl_wid=()

  # The agent the session runs as (--agent, or the agent setting).
  if [[ -n $__sl_agent_long ]] && (( lvl < 8 )); then
    if (( lvl < 4 )); then f=$__sl_agent_long; else f=$__sl_agent_short; fi
    __sl_put "$__tc_fg_peach" "$__sl_AGENT  $f"
    __sl_seg
  fi

  if (( lvl < 9 )); then
    __sl_put "$__tc_fg_mauve" "$__sl_MODEL  $j_model"
    if (( lvl < 1 )); then
      [[ -n $j_effort ]] && __sl_put "$__tc_fg_gray" " · $j_effort"
      [[ $j_fast == true ]] && __sl_put "$__tc_fg_peach" " $__sl_FAST"
      [[ -n $j_style && $j_style != default ]] && __sl_put "$__tc_fg_gray" "  $j_style"
    fi
    __sl_seg
  fi

  if [[ -n $__sl_path ]] && (( lvl < 8 )); then
    if (( lvl < 5 )); then
      __sl_put "$__tc_fg_green" "$__tc_DIR  $__sl_path"
    else
      __sl_put "$__tc_fg_green" "$__tc_DIR  $__sl_base"
    fi
    __sl_seg
  fi

  if (( __sl_git )); then
    dirty=$((__sl_g_s + __sl_g_m + __sl_g_u + __sl_g_c))
    if (( __sl_g_pending || dirty )); then f=$__tc_fg_teal; else f=$__tc_fg_pink; fi
    (( lvl >= 7 )) && branch=$__sl_branch_short
    __sl_put "$f" "$__tc_GIT $branch"
    if (( lvl < 1 )); then
      [[ -n $j_wt ]] && __sl_put "$__tc_fg_gray" "  $__sl_FORK $j_wt"
      [[ -n $j_pr ]] && __sl_put "$__tc_fg_sky" "  $__sl_PR #$j_pr"
    fi
    if (( __sl_g_pending )); then
      __sl_put "$f" "  …"
    elif (( lvl < 6 )); then
      (( __sl_g_ah )) && __sl_put "$__tc_fg_sky" " ^$__sl_g_ah"
      (( __sl_g_be )) && __sl_put "$__tc_fg_mauve" " v$__sl_g_be"
      (( __sl_g_s )) && __sl_put "$__tc_fg_green" " +$__sl_g_s"
      (( __sl_g_m )) && __sl_put "$__tc_fg_red" " *$__sl_g_m"
      (( __sl_g_u )) && __sl_put "$__tc_fg_peach" " ?$__sl_g_u"
      (( __sl_g_c )) && __sl_put "$__tc_fg_red" " !$__sl_g_c"
      if (( lvl < 3 && __sl_g_add + __sl_g_del )); then
        __sl_put "$__tc_fg_gray" "  $__sl_CODE "
        __sl_put "$__tc_fg_green" "+$__sl_g_add"
        __sl_put "$__tc_fg_red" " -$__sl_g_del"
      fi
    else
      # prompt-tc's own flag string: + * ? ^N vN
      f=""
      (( __sl_g_s )) && f+="+"
      (( __sl_g_m || __sl_g_c )) && f+="*"
      (( __sl_g_u )) && f+="?"
      (( __sl_g_ah )) && f+="^$__sl_g_ah"
      (( __sl_g_be )) && f+="v$__sl_g_be"
      if [[ -n $f ]]; then
        __tc_colorize_flags "$f"
        __sl_put "" "  "
        __sl_cur+=$__tc_flags_colored __sl_curp+=$f
      fi
    fi
    __sl_seg
  fi
  __sl_side left

  (( lvl >= 4 )) && cells=5
  (( lvl >= 7 )) && cells=0
  __sl_ctx_seg "$cells" $(( lvl < 2 ))
  __sl_side right
}

# ── row 2: session name  ···  ◀ cost, time, lines ◀ rate limits ────────────────
# $1 = how much to give up: 1 reset countdowns, 2 wall time, 3 lines Claude
# wrote, 4 the session name's tail, 5 the 7-day limit, 6 the cost, 7 the rate
# limits, 8 the session name. The name goes last: in a narrow split it is
# what tells one Claude pane from the next.
__sl_row2() {
  local lvl=$1 name sep=""
  __sl_txt=() __sl_wid=()

  # Which conversation this is: the title Claude gave it, /rename or --name.
  if [[ -n $__sl_sess_long ]] && (( lvl < 8 )); then
    if (( lvl < 4 )); then name=$__sl_sess_long; else name=$__sl_sess_short; fi
    __sl_put "$__tc_fg_blue" "$__sl_SESSION  $name"
    __sl_seg
  fi
  __sl_side left

  if (( lvl < 6 )) && [[ -n $__sl_cost ]]; then
    __sl_put "$__tc_fg_sky" "\$$__sl_cost"; sep="  "
  fi
  if (( lvl < 2 )) && [[ -n $__sl_time ]]; then
    __sl_put "$__tc_fg_gray" "$sep$__tc_CLK  $__sl_time"; sep="  "
  fi
  if (( lvl < 3 && __sl_ladd + __sl_ldel )); then
    __sl_put "$__tc_fg_gray" "$sep$__sl_MAGIC "
    __sl_put "$__tc_fg_green" "+$__sl_ladd"
    __sl_put "$__tc_fg_red" " -$__sl_ldel"
  fi
  __sl_seg

  if (( lvl < 7 )) && [[ -n $__sl_rl5$__sl_rl7 ]]; then
    __sl_put "$__tc_fg_gray" "$__sl_LIMIT "
    if [[ -n $__sl_rl5 ]]; then
      __sl_level_fg "$__sl_rl5"
      __sl_put "$__tc_fg_gray" " 5h "
      __sl_put "$__sl_v" "$__sl_rl5%"
      (( lvl < 1 )) && [[ -n $__sl_rl5_in ]] && __sl_put "$__tc_fg_gray" " ($__sl_rl5_in)"
    fi
    if [[ -n $__sl_rl7 ]] && (( lvl < 5 )); then
      __sl_level_fg "$__sl_rl7"
      __sl_put "$__tc_fg_gray" " 7d "
      __sl_put "$__sl_v" "$__sl_rl7%"
      (( lvl < 1 )) && [[ -n $__sl_rl7_in ]] && __sl_put "$__tc_fg_gray" " ($__sl_rl7_in)"
    fi
    __sl_seg
  fi
  __sl_side right
}

# ── values ───────────────────────────────────────────────────────────────────
__sl_git_status
__sl_branch_long="" __sl_branch_short=""
if (( __sl_git )); then
  __sl_cut "$__sl_branch" 40; __sl_branch_long=$__sl_v
  __sl_cut "$__sl_branch" 14; __sl_branch_short=$__sl_v
fi
# Session and agent names are free text (AI titles run long): two cut
# lengths each.
__sl_sess_long="" __sl_sess_short="" __sl_agent_long="" __sl_agent_short=""
if [[ -n $j_session ]]; then
  __sl_cut "$j_session" 28; __sl_sess_long=$__sl_v
  __sl_cut "$j_session" 14; __sl_sess_short=$__sl_v
fi
if [[ -n $j_agent ]]; then
  __sl_cut "$j_agent" 20; __sl_agent_long=$__sl_v
  __sl_cut "$j_agent" 12; __sl_agent_short=$__sl_v
fi

__sl_path="" __sl_base=""
if [[ -n $j_dir ]] && cd -- "$j_dir" 2>/dev/null; then
  __sd_prompt_path_segment
  __sl_path=${__sd_prompt_path_value//$__sl_ctl/}
  if [[ $PWD == "$HOME" ]]; then __sl_base="~"; else __sl_base=${PWD##*/}; fi
  __sl_base=${__sl_base:-/}
  __sl_base=${__sl_base//$__sl_ctl/}
fi

# Context: Claude Code's own percentage (of the auto-compact window); before
# the first reply, or right after /compact, it is null — then 0, or the
# tokens over the full window if those are known.
__sl_int "$j_ctx_in"; __sl_ctx_in=$__sl_v
__sl_int "$j_ctx_size"; __sl_ctx_size=$__sl_v
if [[ -n $j_ctx_pct ]]; then
  __sl_pct "$j_ctx_pct"; __sl_ctx=$__sl_v
elif (( __sl_ctx_size )); then
  __sl_ctx=$(( __sl_ctx_in * 100 / __sl_ctx_size ))
else
  __sl_ctx=0
fi
(( __sl_ctx > 100 )) && __sl_ctx=100
__sl_ctx_tok=""
if (( __sl_ctx_size )); then
  __sl_tokens "$__sl_ctx_in"; __sl_ctx_tok=$__sl_v
  __sl_tokens "$__sl_ctx_size"; __sl_ctx_tok+="/$__sl_v"
fi

__sl_cost=""
if [[ $j_cost =~ ^[0-9.eE+-]+$ ]] && printf -v __sl_cost '%.2f' "$j_cost" 2>/dev/null; then
  [[ $__sl_cost == 0.00 ]] && __sl_cost=""
else
  __sl_cost=""
fi
__sl_int "$j_dur"; __sl_time=""
(( __sl_v >= 1000 )) && { __sl_dur $((__sl_v / 1000)); __sl_time=$__sl_v; }
__sl_int "$j_ladd"; __sl_ladd=$__sl_v
__sl_int "$j_ldel"; __sl_ldel=$__sl_v

# Rate limits, and how long until a window resets once it is past 70%.
__sl_rl5="" __sl_rl7="" __sl_rl5_in="" __sl_rl7_in=""
if [[ -n $j_rl5$j_rl7 ]]; then
  __sd_epoch
  for __sl_w in 5 7; do
    eval "__sl_p=\$j_rl$__sl_w __sl_at=\$j_rl${__sl_w}_at"
    [[ -n $__sl_p ]] || continue
    __sl_pct "$__sl_p"; __sl_p=$__sl_v
    eval "__sl_rl$__sl_w=\$__sl_p"
    __sl_int "$__sl_at"
    if (( __sl_p >= 70 && __sl_v > __sd_epoch_value )); then
      __sl_dur $((__sl_v - __sd_epoch_value))
      eval "__sl_rl${__sl_w}_in=\$__sl_v"
    fi
  done
fi

# ── draw ─────────────────────────────────────────────────────────────────────
__sl_known=0 __sl_budget=100000
if (( ${COLUMNS:-0} > 4 )); then __sl_known=1 __sl_budget=$(( COLUMNS - 4 )); fi

for __sl_lvl in 0 1 2 3 4 5 6 7 8 9; do
  __sl_row1 "$__sl_lvl"; __sl_need
  (( __sl_v <= __sl_budget )) && break
done
__sl_join; __sl_l1=$__sl_v

for __sl_lvl in 0 1 2 3 4 5 6 7 8; do
  __sl_row2 "$__sl_lvl"; __sl_need
  (( __sl_v <= __sl_budget )) && break
done
__sl_join

# A second row with nothing in it (no name yet, nothing spent, no plan
# limits) is left out rather than drawn blank.
if [[ -n $__sl_v ]]; then
  printf '%s\n%s\n' "$__sl_l1" "$__sl_v"
else
  printf '%s\n' "$__sl_l1"
fi
