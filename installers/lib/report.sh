# shellcheck shell=dash
# installers/lib/report.sh — how install.sh and the tool installers speak.
#
# Sourced by install.sh and install-macos-tools.sh (both bash 3.2 on a Mac),
# install-linux-tools.sh and install-termux-tools.sh (dash), so it is POSIX sh
# plus `local`, with quoted `local` assignments (dash word-splits unquoted
# ones), as lib/zsh-plugins.sh is.
#
# Every line a step prints is a mark and its words:
#   new        +  installed, linked or added for the first time      green
#   updated    ↑  a newer version took an older one's place (was X)  peach
#   replaced   ↻  a link put where a file or another link was        peach
#   current    ·  already there and up to date                       dim
#   warn/todo  !  something to know, or to do by hand                yellow
#   failed     ✗  a step that did not finish                         red
#   log        ›  what is happening now: a download, a build         blue
# under section headers, and report_summary counts them:
#   Done  3 new · 1 updated · 24 up to date · 1 failed
#
# Colour only when stdout is a terminal, NO_COLOR is unset and TERM is not
# dumb, decided once, when this file is sourced: BEFORE a transcript turns
# stdout into a pipe to tee. Catppuccin mocha in truecolour where
# COLORTERM says so, the nearest 256-colour entries elsewhere. The marks are
# there either way, so a log file or a CI run reads the same, uncoloured.
#
# The tool installers run each step in a subshell (run_step), where a
# variable does not outlive the step, so they keep the counts in a file
# (report_file FILE); install.sh calls everything in its own shell and keeps
# them in variables.
#
# ok MSG sorts a message by its words, so the installers' many `ok` calls need
# no kind of their own: "... is current" / "already ..." is current,
# "Installed ..." / "Upgraded ..." is new, or updated when needs_update said
# a step was replacing an older version (it sets RP_WAS), and anything else is
# a plain ✓ that is not counted.

# report_init — colours, and counts at zero. Sourcing this file runs it, so
# a `die` before anything else still prints; report_file then moves the
# counts to a file.
report_init() {
  RP_FILE=''
  # shellcheck disable=SC2034  # read through eval, in report_summary
  RP_N_new=0 RP_N_updated=0 RP_N_replaced=0 RP_N_current=0 RP_N_already=0 RP_N_todo=0 RP_N_failed=0
  RP_FOLDED=0
  RP_WAS=''
  RP_ESC=$(printf '\033')
  RP_C_TITLE='' RP_C_RULE='' RP_C_NEW='' RP_C_UPD='' RP_C_WARN='' RP_C_FAIL=''
  RP_C_LOG='' RP_C_DIM='' RP_C_OFF=''
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    case ${COLORTERM:-} in truecolor | 24bit) RP_TRUE=1 ;; *) RP_TRUE=0 ;; esac
    RP_C_TITLE=$(rp_sgr '1;' 203 166 247 183) # mauve, bold
    RP_C_RULE=$(rp_sgr '' 88 91 112 240)      # surface2
    RP_C_NEW=$(rp_sgr '1;' 166 227 161 151)   # green
    RP_C_UPD=$(rp_sgr '1;' 250 179 135 216)   # peach
    RP_C_WARN=$(rp_sgr '1;' 249 226 175 223)  # yellow
    RP_C_FAIL=$(rp_sgr '1;' 243 139 168 211)  # red
    RP_C_LOG=$(rp_sgr '' 137 180 250 111)     # blue
    RP_C_DIM=$(rp_sgr '' 127 132 156 245)     # overlay1
    RP_C_OFF="${RP_ESC}[0m"
  fi
}

# report_file FILE — keep the counts in FILE (emptied now) from here on.
report_file() {
  RP_FILE=$1
  [ -z "$RP_FILE" ] || : >"$RP_FILE" 2>/dev/null || RP_FILE=''
}

# rp_sgr BOLD R G B INDEX — the escape for one colour, truecolour or 256.
rp_sgr() {
  if [ "$RP_TRUE" = 1 ]; then
    printf '%s[%s38;2;%s;%s;%sm' "$RP_ESC" "$1" "$2" "$3" "$4"
  else
    printf '%s[%s38;5;%sm' "$RP_ESC" "$1" "$5"
  fi
}

# rp_tilde PATH — PATH with $HOME spelled ~, as the prompts show it.
# shellcheck disable=SC2088  # a literal ~ is the point: it is shown, not run
rp_tilde() {
  case $1 in
    "$HOME") printf '~' ;;
    "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# report KIND WORDS... — one marked line, counted for the summary.
#   new updated replaced current already todo failed   counted
#   warn error log plain                                not counted
# `already` is current in install.sh's words; with RP_FOLD=1 (and RP_VERBOSE
# not 1) those lines are not printed but folded into one count a section.
report() {
  local kind="$1" g c t=''
  shift
  case $kind in
    new) g='+' c=$RP_C_NEW ;;
    updated) g='↑' c=$RP_C_UPD ;;
    replaced) g='↻' c=$RP_C_UPD ;;
    current | already) g='·' c=$RP_C_DIM t=$RP_C_DIM ;;
    todo | warn) g='!' c=$RP_C_WARN ;;
    failed | error) g='✗' c=$RP_C_FAIL ;;
    log) g='›' c=$RP_C_LOG t=$RP_C_DIM ;;
    *) g='✓' c=$RP_C_NEW ;;
  esac
  case $kind in
    new | updated | replaced | current | already | todo | failed)
      if [ -n "$RP_FILE" ]; then
        printf '%s\n' "$kind" >>"$RP_FILE"
      else
        eval "RP_N_$kind=\$((RP_N_$kind + 1))"
      fi
      ;;
  esac
  if [ "$kind" = already ] && [ "${RP_FOLD:-0}" = 1 ] && [ "${RP_VERBOSE:-0}" != 1 ]; then
    RP_FOLDED=$((RP_FOLDED + 1))
    return 0
  fi
  printf '  %s%s%s %s%s%s\n' "$c" "$g" "$RP_C_OFF" "$t" "$*" "$RP_C_OFF"
}

# report_more WORDS... — a second line for the mark above it (a hint, the
# line to add by hand), indented under its words.
report_more() { printf '    %s%s%s\n' "$RP_C_DIM" "$*" "$RP_C_OFF"; }

# report_lines — what another program printed, as log lines of this section.
report_lines() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -n "$line" ]; then report log "$line"; fi
  done
}

# rp_flush — the folded `already` lines of the section that is ending.
rp_flush() {
  [ "${RP_FOLDED:-0}" -gt 0 ] || return 0
  printf '  %s·%s %s%s already in place%s\n' "$RP_C_DIM" "$RP_C_OFF" "$RP_C_DIM" "$RP_FOLDED" "$RP_C_OFF"
  RP_FOLDED=0
}

# section TITLE — a header for the steps that follow.
section() {
  local rule='' n
  rp_flush
  n=$((52 - ${#1}))
  while [ "$n" -gt 0 ]; do
    rule="${rule}━"
    n=$((n - 1))
  done
  printf '\n%s━━ %s%s%s %s%s\n' "$RP_C_RULE" "$RP_C_OFF$RP_C_TITLE" "$1" "$RP_C_OFF$RP_C_RULE" "$rule" "$RP_C_OFF"
}

# report_summary — "Done  3 new · 1 updated · …", from every step's marks.
report_summary() {
  local kind n line='' word c
  rp_flush
  if [ -n "$RP_FILE" ] && [ -f "$RP_FILE" ]; then
    while IFS= read -r kind; do
      case $kind in
        new | updated | replaced | current | already | todo | failed)
          eval "RP_N_$kind=\$((RP_N_$kind + 1))" ;;
      esac
    done <"$RP_FILE"
    rm -f "$RP_FILE"
  fi
  for kind in new updated replaced current already todo failed; do
    eval "n=\$RP_N_$kind"
    [ "$n" -gt 0 ] || continue
    case $kind in
      new) word=new c=$RP_C_NEW ;;
      updated) word=updated c=$RP_C_UPD ;;
      replaced) word=replaced c=$RP_C_UPD ;;
      current) word='up to date' c=$RP_C_DIM ;;
      already) word='already in place' c=$RP_C_DIM ;;
      todo) word='to do' c=$RP_C_WARN ;;
      failed) word=failed c=$RP_C_FAIL ;;
    esac
    line="$line${line:+ · }$c$n $word$RP_C_OFF"
  done
  printf '\n%sDone%s  %s\n' "$RP_C_TITLE" "$RP_C_OFF" "${line:-nothing to do}"
}

# The tool installers' four words, on top of report. They were each script's
# own; install.sh calls report itself.
log() { report log "$*"; }
warn() { report warn "$*" >&2; }
die() {
  report error "$*" >&2
  exit 1
}
ok() {
  local m="$*"
  case $m in
    *" is current"* | *"already "* | *" up to date"*) report current "$*" ;;
    "Installed "* | "Upgraded "*)
      if [ -n "${RP_WAS:-}" ]; then
        report updated "${m%.} (was $RP_WAS)."
        RP_WAS=''
      else
        report new "$*"
      fi
      ;;
    *) report plain "$*" ;;
  esac
}

report_init
