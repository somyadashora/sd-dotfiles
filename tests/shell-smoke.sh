#!/usr/bin/env bash
# End-to-end smoke test of a fresh install, in a throwaway $HOME:
#   1. install.sh, twice — links and rc blocks right, second run a no-op
#   2. interactive bash and zsh started from the rc files it wrote, login and
#      non-login, driven through tests/smoke-probe.sh (prompts × schemes,
#      cheatsheet aliases, git includes, pager fallback)
#   3. ~/.tmux.conf sourced into a private tmux server
#   4. the monitoring scripts' one-shot modes (tmux status scripts, sysmon,
#      tmux-watch, watch-ps) — the GNU/BSD-sensitive code, run for real
#   5. Claude Code's status line, run through the link install.sh made
#   6. Claude Code's themes: committed files match claude/gen-themes; the
#      herdr skills written from each program's --skill (fakes here), left
#      alone where not ours, removed with their program, unchanged on rerun;
#      the mods in claude/mods added to settings.json's
#      CLAUDE_CODE_PLUGIN_DIRS (other folders kept, a stale one of ours
#      replaced), their JSON parsing, and `claude plugin validate` + `claude
#      plugin test` on each where Claude Code is installed
#   7. Rex: init.lua parses (when a Lua is installed), its mocha theme has
#      exactly ghostty/config's colours, the generated pastel themes match
#      rex/gen-themes, and every theme the picker lists has a file
#   8. ghostty-theme: ghostty/config's optional theme.local include, and the
#      command writing, listing and removing that file for every theme
#   9. getdotfiles: a pull that leaves herdr/config.toml in conflict fails,
#      naming the file and the fix; so does one that brings a Herdr app mod
#      or theme not linked yet, finds no agent-notes block, or brings a
#      Claude Code mod settings.json does not load yet
#  10. the Herdr app: keys, mods and themes linked into its home, settings.json
#      merged, AGENTS.local.md given its block (the person's lines kept), the SD layout written from a main.json (and an older SD one
#      brought up to date, once; what is not linked yet named), keys.json and the
#      Ctrl+b table matching herdr-app/gen-keys, every JSON file parsing, and
#      the mods' JavaScript parsing (when node is installed); sd-side's
#      machine tiles run under node with stand-ins for the app (tests/herdr-app)
#  11. sd-radio against a stand-in mpv on its IPC socket: silent when idle,
#      the mpv hint, the stations file, play / now / toggle / next / stop,
#      status and volume (kept for the next player), next on a single stream
#      moving to the next station, the public stations (radio/stations, found
#      from the script, through a link too) and a machine's private ones
#      (added, in place of a public one, hiding one; an old generated file
#      rewritten; three written when there is no public list), cookies only
#      when asked for, a YouTube
#      link without yt-dlp, a killed player cleaned up; the player (sd-radio
#      ui) in a tmux pane, and the Herdr app's radio-data.js reading what
#      status and list print (when tmux and node are installed)
#  12. the nvim tour (ai/nvim-mcp): install.sh registers the MCP server with
#      stand-in claude / codex / opencode (OpenCode's own server kept), a
#      moved checkout is registered again, --remove takes it out; the server
#      over stdio against headless nvims picks the project's one and gives it
#      the quickfix list, the jumplist and the notes, and no marks (an
#      older tour's state file put back once) (when nvim 0.9+ is installed)
#  13. the server's tree-sitter tools in an nvim of their own: nvim_outline
#      of a Lua file (through a stand-in aerial query) and of a folder,
#      nvim_ts_query with a match and with an invalid node type (similar
#      names offered), nvim_ts_tree; SystemVerilog's own outline query too
#      when SD_TEST_SV_PARSER names a parser this nvim loads
# Any FAIL line, or stderr beyond the no-tty job-control notice, fails it.
#
#   tests/shell-smoke.sh                        bash + zsh from PATH
#   SMOKE_BASH=/bin/bash tests/shell-smoke.sh   a specific bash (macOS: 3.2)
#   KEEP=1 tests/shell-smoke.sh                 keep the temp HOME and logs
#
# Needs git; zsh and tmux are tested when present. Written for bash 3.2, since
# macOS CI runs it with /bin/bash — the same bash install.sh gets there.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd -P)
SMOKE_BASH=${SMOKE_BASH:-bash}
SMOKE_ZSH=${SMOKE_ZSH:-zsh}
work=$(mktemp -d "${TMPDIR:-/tmp}/sd-smoke.XXXXXX") || exit 1
work=$(cd "$work" && pwd -P)
cleanup() {
  if [ "${KEEP:-0}" = 1 ]; then echo "kept: $work"; elif [ -d "$work" ]; then rm -rf -- "$work"; fi
}
trap cleanup EXIT

fails=0
pass() { printf 'ok    %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }
# What a shell started with NO terminal prints, which never reaches a real
# one; anything else on stderr counts:
#  - the job-control notices of bash and zsh
#  - "can't change option: zle": fzf's zsh bindings restore every option when
#    they finish loading, and zle cannot be switched on without a terminal
#    (with one it is already on, so nothing changes and nothing is printed)
#  - terminal control sequences, stripped first: bash 3.2's readline writes
#    ESC[?1034h (the meta-key switch) to stderr each time it initializes
noise='job control|terminal process group|tty pgrp|Inappropriate ioctl|can.t change option: zle'
esc=$(printf '\033')
real_err() { sed "s/${esc}\[[?0-9;]*[a-zA-Z]//g" "$1" | grep -vE "$noise" | grep -v '^[[:space:]]*$'; }
show_err() { real_err "$1" | sed 's/^/      | /' | head -n 20; }

case "$(uname -s)" in Darwin) os=macos ;; *) os=linux ;; esac

export HOME="$work/home"
mkdir -p "$HOME"
unset GIT_CONFIG_GLOBAL XDG_CONFIG_HOME XDG_CACHE_HOME ZDOTDIR DOTFILES_DIR HISTFILE TMUX BAT_THEME FZF_DEFAULT_OPTS
unset CLAUDE_CONFIG_DIR SD_PROMPT_SCHEME SD_STATUSLINE_SCHEME HERDR_APP_HOME
export GIT_CONFIG_NOSYSTEM=1 TERM=xterm-256color
export USER=${USER:-$(id -un)}

# A Claude Code settings.json that already exists: install.sh must add its
# statusLine and keep what was there, and add the mods to the plugin folders
# it lists, keeping another one and replacing ours from a checkout that moved.
mkdir -p "$HOME/.claude"
printf '{\n  "theme": "dark",\n  "env": {\n    "CLAUDE_CODE_PLUGIN_DIRS": "/opt/other-mod:/old/place/claude/mods/sd-sidebar"\n  }\n}\n' \
  > "$HOME/.claude/settings.json"
# The Herdr app as it is after its first start: a settings.json with a font
# already chosen (install.sh must add the theme and keep that font) and its
# main layout, which install.sh makes the SD layout from. A cut-down main
# with the nodes sd-layout touches: the tab bar and the work column, and the
# hidden panel with Files in it.
happ="$HOME/.config/herdr-app"
mkdir -p "$happ/layouts"
printf '{\n  "zoom": 1.25,\n  "font": "Iosevka"\n}\n' > "$happ/settings.json"
cat > "$happ/layouts/main.json" <<'JSON'
{ "id": "root", "type": "row", "title": "Main", "cloned_from": "x",
  "link_handlers": ["files"], "terminal_padding": [6, 18],
  "options": { "helpers": { "kind": "choice", "label": "Helpers", "default": "show",
    "choices": [ { "value": "show", "label": "Show" }, { "value": "folded", "label": "Folded" } ] } },
  "children": [
    { "id": "sidebar", "type": "column", "size": { "px": 268 }, "children": [
      { "id": "sidebar-lists", "type": "column", "children": [
        { "id": "spaces", "type": "block", "content": { "mod": "sheet-side", "props": { "part": "spaces" } } },
        { "id": "agents", "type": "block", "content": { "mod": "sheet-side", "props": { "part": "agents" } } } ] } ] },
    { "id": "work", "type": "column", "children": [
      { "id": "tabs", "type": "block", "size": { "px": 46 }, "content": { "mod": "sheet-tabs" } },
      { "id": "sheet", "type": "row", "children": [
        { "id": "main", "type": "block", "content": { "tab": "active", "pane": { "gap": 1,
          "header": { "content": { "mod": "sheet-pane" }, "program_background": true, "height": 32 } } } },
        { "id": "panel", "type": "column", "hidden": true, "size": { "px": 368 }, "children": [
          { "id": "panel-body", "type": "stack", "active": "changes", "children": [
            { "id": "files", "type": "block", "content": { "mod": "files" } },
            { "id": "changes", "type": "block", "content": { "mod": "changes", "props": { "bare": true } } } ] } ] } ] } ] } ] }
JSON
# The person's own notes for the app's agents: install.sh appends its block
# below them.
printf '# My notes\n\nThe work machine.\n' > "$happ/AGENTS.local.md"
# Stand-ins for herdr, the Herdr app and herdr-core, each answering
# --version and --skill as the real ones do (herdr's skill has its header;
# the app's has none), so install.sh writes the three Claude Code skills.
# First on PATH for install.sh only.
fakebin="$work/fakebin"
mkdir -p "$fakebin"
fake() { # NAME VERSION SKILL-TEXT
  printf '#!/bin/sh\ncase $1 in --version) echo "%s" ;; --skill) cat <<'"'"'SKILL'"'"'\n%s\nSKILL\n;; *) exit 2 ;; esac\n' "$2" "$3" > "$fakebin/$1"
  chmod +x "$fakebin/$1"
}
fake herdr "herdr 0.9.5" "$(printf -- '---\nname: herdr\ndescription: "Control Herdr."\n---\n\n# Herdr\n\nRun herdr.')"
fake herdr-app "herdr-app 0.1.21" "$(printf '# herdr-app: drive the window\n\nRun herdr-app ls.')"
fake hc "hc 0.1.11" "$(printf '# hc\n\nRun hc ls.')"
# Stand-ins for the coding agents' CLIs, as ai/nvim-mcp/install drives
# them: claude keeps its servers in ~/.claude.json as the real one does (the
# script reads that file); codex answers `mcp get NAME --json` from a JSON
# file of its own; opencode only has to exist. An OpenCode config that
# already has a server of its own, which must stay.
cat > "$fakebin/claude" <<'EOF_CLAUDE'
#!/bin/sh
[ "$1" = mcp ] || exit 2
exec python3 -I -c '
import json, os, sys
a = sys.argv[1:]
f = os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or os.environ["HOME"], ".claude.json")
d = json.load(open(f)) if os.path.exists(f) else {}
m = d.setdefault("mcpServers", {})
if a[1] == "add":
    name = a[a.index("--") - 1]
    if name in m:
        sys.exit("MCP server %s already exists in user config" % name)
    m[name] = {"type": "stdio", "command": a[a.index("--") + 1], "args": [], "env": {}}
elif a[1] == "remove":
    if m.pop(a[-1], None) is None:
        sys.exit(1)
else:
    sys.exit(2)
json.dump(d, open(f, "w"))
' "$@"
EOF_CLAUDE
cat > "$fakebin/codex" <<'EOF_CODEX'
#!/bin/sh
[ "$1" = mcp ] || exit 2
exec python3 -I -c '
import json, os, sys
a = sys.argv[1:]
f = os.path.join(os.environ.get("CODEX_HOME") or os.path.expanduser("~/.codex"), "stand-in.json")
d = json.load(open(f)) if os.path.exists(f) else {}
if a[1] == "get":
    if a[2] not in d:
        sys.exit(1)
    print(json.dumps({"name": a[2], "transport": {"type": "stdio", "command": d[a[2]], "args": []}}))
    sys.exit(0)
if a[1] == "add":
    d[a[2]] = a[a.index("--") + 1]
elif a[1] == "remove":
    if d.pop(a[2], None) is None:
        sys.exit(1)
os.makedirs(os.path.dirname(f), exist_ok=True)
json.dump(d, open(f, "w"))
' "$@"
EOF_CODEX
printf '#!/bin/sh\nexit 0\n' > "$fakebin/opencode"
chmod +x "$fakebin/claude" "$fakebin/codex" "$fakebin/opencode"
mkdir -p "$HOME/.config/opencode"
printf '{\n  "mcp": {\n    "mine": {"type": "local", "command": ["/opt/mine"]}\n  }\n}\n' > "$HOME/.config/opencode/opencode.json"

echo "== install.sh ($("$SMOKE_BASH" -c 'echo "bash $BASH_VERSION"'), $os)"
if PATH="$fakebin:$PATH" "$SMOKE_BASH" "$repo/install.sh" >"$work/install1.log" 2>&1; then
  pass "install.sh"
else
  fail "install.sh exited non-zero"; sed 's/^/      | /' "$work/install1.log"
fi

# Every link it reported must exist and point at a real repo file. install.sh
# writes a link it made as "  + ~/TARGET → REPO-PATH" (lib/report.sh), the
# target from ~, the source from the checkout; one that took a file's or
# another link's place as "  ↻ …", with a note after it.
links=$(sed -n -e "s#^  + ~\(.*\) → \([^ ]*\)\$#$HOME\1|$repo/\2#p" \
  -e "s#^  ↻ ~\(.*\) → \([^ ]*\) (.*\$#$HOME\1|$repo/\2#p" "$work/install1.log")
for want in nvim vim/.vimrc tmux/.tmux.conf tmux/scripts lazygit/config.yml \
    ghostty/config herdr/config.toml herdr/spreader.yaml rex/init.lua claude/statusline.sh sublime; do
  line=$(printf '%s\n' "$links" | grep -F "|$repo/$want" | head -n 1)
  target=${line%%|*} source=${line#*|}
  if [ -z "$line" ]; then
    fail "no link made for $want"
  elif [ -L "$target" ] && [ "$(readlink "$target")" = "$source" ] && [ -e "$target" ]; then
    pass "link ${target#"$HOME"/} -> $want"
  else
    fail "link ${target#"$HOME"/} -> $want is missing or dangling"
  fi
done

# The Herdr app: keys.json (the macOS key set on a Mac), every sd-* mod
# directory and every theme, each linked into its home.
happ_keys=keys.json
[ "$os" = macos ] && happ_keys=keys.macos.json
if [ -L "$happ/keys.json" ] && [ "$(readlink "$happ/keys.json")" = "$repo/herdr-app/$happ_keys" ]; then
  pass "link .config/herdr-app/keys.json -> herdr-app/$happ_keys"
else
  fail "link .config/herdr-app/keys.json -> herdr-app/$happ_keys is missing or wrong"
fi
n=0 bad=""
for f in "$repo"/herdr-app/mods/sd-* "$repo"/herdr-app/themes/*.json; do
  case $f in */mods/*) t="$happ/mods/${f##*/}" ;; *) t="$happ/themes/${f##*/}" ;; esac
  if [ -L "$t" ] && [ "$(readlink "$t")" = "$f" ] && [ -e "$t" ]; then n=$((n + 1)); else bad="$bad ${f#"$repo"/herdr-app/}"; fi
done
if [ -z "$bad" ] && [ "$n" -gt 5 ]; then
  pass "$n Herdr app mods and themes linked into .config/herdr-app"
else
  fail "Herdr app mods/themes not linked:${bad:- none found}"
fi

# Every Claude Code theme in the repo is linked into ~/.claude/themes.
n=0 bad=""
for f in "$repo"/claude/themes/*.json; do
  t="$HOME/.claude/themes/${f##*/}"
  if [ -L "$t" ] && [ "$(readlink "$t")" = "$f" ]; then n=$((n + 1)); else bad="$bad ${f##*/}"; fi
done
if [ -z "$bad" ] && [ "$n" -gt 0 ]; then
  pass "$n Claude Code themes linked into .claude/themes"
else
  fail "Claude Code themes not linked:${bad:- none in claude/themes}"
fi

rcs="$HOME/.bashrc $HOME/.zshrc $HOME/.zshenv"
[ "$os" = macos ] && rcs="$rcs $HOME/.bash_profile"
for rc in $rcs; do
  n=$(grep -c '^# >>> sd-dotfiles >>>' "$rc" 2>/dev/null)
  if [ "${n:-0}" = 1 ]; then pass "one sd-dotfiles block in ${rc#"$HOME"/}"; else fail "${rc#"$HOME"/} has ${n:-0} sd-dotfiles blocks"; fi
done

# settings.json: merged with jq or python3, whichever there is.
settings="$HOME/.claude/settings.json"
if grep -q '"theme": "dark"' "$settings" && grep -q '"command": "~/.claude/statusline.sh"' "$settings"; then
  pass "statusLine added to an existing settings.json, its keys kept"
elif ! command -v jq >/dev/null 2>&1 && ! command -v python3 >/dev/null 2>&1; then
  echo "   no jq or python3: settings.json merge not tested"
else
  fail "settings.json:"; sed 's/^/      | /' "$settings"
fi

# The mods: every claude/mods folder after the other folder already listed,
# the stale path to ours gone.
want="/opt/other-mod"
for d in "$repo"/claude/mods/*/; do
  [ -f "$d.claude-plugin/plugin.json" ] && want="$want:${d%/}"
done
if command -v jq >/dev/null 2>&1; then
  got=$(jq -r '.env.CLAUDE_CODE_PLUGIN_DIRS' "$settings" 2>&1)
elif command -v python3 >/dev/null 2>&1; then
  got=$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["env"]["CLAUDE_CODE_PLUGIN_DIRS"])' "$settings" 2>&1)
else
  got=$want
  echo "   no jq or python3: CLAUDE_CODE_PLUGIN_DIRS merge not tested"
fi
if [ "$got" = "$want" ]; then
  pass "Claude Code mods added to CLAUDE_CODE_PLUGIN_DIRS, the other folder kept, the stale one replaced"
else
  fail "CLAUDE_CODE_PLUGIN_DIRS is '$got', want '$want'"
fi

# The Herdr app's settings.json: the theme added, the font already there kept.
if grep -q '"theme": "sd-catppuccin-mocha"' "$happ/settings.json" &&
  grep -q '"font": "Iosevka"' "$happ/settings.json" && grep -q '"zoom": 1.25' "$happ/settings.json"; then
  pass "Herdr app settings.json: theme added, the chosen font and zoom kept"
elif ! command -v jq >/dev/null 2>&1 && ! command -v python3 >/dev/null 2>&1; then
  echo "   no jq or python3: Herdr app settings.json merge not tested"
else
  fail "Herdr app settings.json:"; sed 's/^/      | /' "$happ/settings.json"
fi

# AGENTS.local.md: the person's lines, then one block pointing at the notes.
if grep -q '^The work machine\.$' "$happ/AGENTS.local.md" \
    && [ "$(grep -c '^<!-- >>> sd-dotfiles >>> -->$' "$happ/AGENTS.local.md")" = 1 ] \
    && grep -q '^<!-- <<< sd-dotfiles <<< -->$' "$happ/AGENTS.local.md" \
    && grep -qF "$repo/herdr-app/agent-notes.md" "$happ/AGENTS.local.md" && [ -f "$repo/herdr-app/agent-notes.md" ]; then
  pass "Herdr app AGENTS.local.md: one block pointing at herdr-app/agent-notes.md, the person's notes kept"
else
  fail "Herdr app AGENTS.local.md:"; sed 's/^/      | /' "$happ/AGENTS.local.md"
fi

# The three herdr skills, from the stand-ins' --skill: herdr's own header,
# a header added to the other two, the note saying who wrote them.
sk="$HOME/.claude/skills"
bad=""
for n in herdr herdr-app herdr-core; do
  f="$sk/$n/SKILL.md"
  [ "$(sed -n 1p "$f" 2>/dev/null)" = "---" ] && grep -q "^name: $n\$" "$f" && grep -q '^description: "' "$f" \
    && grep -q 'Written by sd-dotfiles (claude/herdr-skills)' "$f" && grep -q '^Run ' "$f" || bad="$bad $n"
done
if [ -z "$bad" ]; then
  pass "install.sh wrote the herdr, herdr-app and herdr-core skills from their --skill"
else
  fail "herdr skills wrong or missing:$bad"; grep -i skill "$work/install1.log" | sed 's/^/      | /'
fi

happ_state="$happ/settings.json $happ/layouts/sd.json $happ/AGENTS.local.md $sk/herdr/SKILL.md $sk/herdr-app/SKILL.md $sk/herdr-core/SKILL.md"
# shellcheck disable=SC2086  # $rcs is a list of space-free paths
before=$(cksum $rcs "$HOME/.gitconfig" "$settings" $happ_state 2>&1)
PATH="$fakebin:$PATH" "$SMOKE_BASH" "$repo/install.sh" >"$work/install2.log" 2>&1 || fail "install.sh second run exited non-zero"
# shellcheck disable=SC2086
after=$(cksum $rcs "$HOME/.gitconfig" "$settings" $happ_state 2>&1)
# Nothing new (+), replaced (↻) or updated (↑) — alternation, not a bracket:
# in the C locale a bracket would match the bytes of other marks — and
# nothing the helper scripts wrote.
if [ "$before" = "$after" ] && ! grep -qE '^  (\+|↻|↑) |Wrote |Updated |Removed ' "$work/install2.log" \
    && grep -q '^Done  .*already in place' "$work/install2.log"; then
  pass "second install.sh run changes nothing"
else
  fail "second install.sh run changed something"; sed 's/^/      | /' "$work/install2.log" | head -n 20
fi
# Section headers are whole ━ characters: bash 3.2 on a Mac, in a UTF-8
# locale, reads the first byte of ━ as a letter, so an unbraced "$rule━"
# named another variable and left half characters (and BSD sed, writing the
# tools installers' transcripts, died on them).
bad_hdr=$(grep -ah '^━━ ' "$work/install1.log" "$work/install2.log" | grep -avE '^━━ [^━]+ (━)+$')
if [ -z "$bad_hdr" ] && grep -q '^━━ Shell ━' "$work/install1.log"; then
  pass "install.sh section headers are whole"
else
  fail "install.sh section headers:"; printf '%s\n' "$bad_hdr" | sed 's/^/      | /'
fi

# probe LABEL SHELL ARGS... — start an interactive shell on the installed rc
# files and source the probe in it.
probe() {
  local label=$1 out err; shift
  out="$work/$label.out" err="$work/$label.err"
  (cd "$HOME" && "$@" -c ". '$here/smoke-probe.sh'") </dev/null >"$out" 2>"$err"
  echo "== $label: $*"
  if ! grep -q '^probe done$' "$out"; then
    fail "$label: probe did not finish"; sed 's/^/      | /' "$out" | tail -n 5
  fi
  grep -E '^(ok|FAIL) ' "$out"
  fails=$((fails + $(grep -c '^FAIL ' "$out")))
  if real_err "$err" | grep -q .; then
    fail "$label: stderr"; show_err "$err"
  fi
}

probe bash "$SMOKE_BASH" -i
# A macOS terminal starts a LOGIN bash: ~/.bash_profile must reach ~/.bashrc.
[ "$os" = macos ] && probe bash-login "$SMOKE_BASH" -l -i
if command -v "$SMOKE_ZSH" >/dev/null 2>&1; then
  probe zsh "$SMOKE_ZSH" -i
  probe zsh-login "$SMOKE_ZSH" -l -i
else
  echo "== zsh not found: skipped"
fi

echo "== tmux"
if command -v tmux >/dev/null 2>&1; then
  # A private server in the temp dir, started without any config, then the
  # real one sourced into it: source-file reports every parse error. The
  # plugin `run` lines are expected to fail here (no plugins in this HOME).
  export TMUX_TMPDIR="$work"
  if tmux -L smoke -f /dev/null new-session -d -s smoke 'sleep 120' 2>"$work/tmux.err"; then
    tmux -L smoke source-file "$HOME/.tmux.conf" >"$work/tmux.out" 2>&1
    if grep -v '\.tmux/plugins/' "$work/tmux.out" | grep -q .; then
      fail ".tmux.conf errors:"; grep -v '\.tmux/plugins/' "$work/tmux.out" | sed 's/^/      | /' | head -n 20
    else
      pass ".tmux.conf sources cleanly ($(tmux -V))"
    fi
    term=$(tmux -L smoke show -gv default-terminal 2>/dev/null)
    case "$term" in
      tmux-256color|screen-256color) pass "default-terminal is $term (infocmp: $(infocmp tmux-256color >/dev/null 2>&1 && echo has || echo lacks) tmux-256color)" ;;
      *) fail "default-terminal is '$term'" ;;
    esac
    tmux -L smoke kill-server 2>/dev/null
  else
    fail "could not start a tmux server"; show_err "$work/tmux.err"
  fi
else
  echo "   tmux not found: skipped"
fi

echo "== monitoring scripts"
# check NAME REGEX CMD... — one-shot output must match REGEX (an ERE over the
# whole output) and stderr must be empty.
check() {
  local name=$1 re=$2 out; shift 2
  out=$("$@" 2>"$work/check.err")
  if [ -s "$work/check.err" ]; then
    fail "$name: stderr"; sed 's/^/      | /' "$work/check.err" | head -n 10
  elif printf '%s\n' "$out" | grep -qE "$re"; then
    pass "$name: $(printf '%s\n' "$out" | grep -E "$re" | head -n 1 | cut -c1-70)"
  else
    fail "$name: output did not match /$re/"; printf '%s\n' "$out" | sed 's/^/      | /' | head -n 10
  fi
}
s="$repo/tmux/scripts"
check tmux-cpu  '^[0-9]+([.,][0-9]+)?$' "$s/tmux-cpu"
check tmux-ram  '^[0-9.]+[KMGT]i?/[0-9.]+[KMGT]i?$' "$s/tmux-ram"
check tmux-disk '^[0-9]+%$' "$s/tmux-disk"
check tmux-tz-time '[0-9]{2}:[0-9]{2}' "$s/tmux-tz-time" Asia/Kolkata
check "tmux-sysmon --vitals-report" '^RAM: .* used of ' "$s/tmux-sysmon" --vitals-report
check "tmux-sysmon --procs-report"  'PID +WHO +CPU%' "$s/tmux-sysmon" --procs-report
# A known process tree to look at: a sleep with a child sleep.
sh -c 'sleep 60 & wait' &
parent=$!
sleep 1
check "tmux-watch --tree-pids" "(^|,)$parent(,|$)" "$s/tmux-watch" --tree-pids "$parent"
check "watch-ps --frame"       "pid $parent" "$repo/bin/watch-ps" --frame "$parent"
pkill -P "$parent" sleep 2>/dev/null   # the child first: once its parent is
kill "$parent" 2>/dev/null             # gone it is re-parented out of reach
# --vitals is the live pane: it redraws until the process exits, then waits
# for Enter (stdin is /dev/null here, so it does not). A short-lived target.
sleep 3 &
short=$!
check "tmux-watch --vitals"    "pid $short" "$s/tmux-watch" --vitals "$short" </dev/null
wait 2>/dev/null

echo "== claude statusline"
# Through the ~/.claude link, as Claude Code runs it: the script has to find
# the checkout (and shell/) from there. A long git wait, so the background
# refresh is done before the temp dir is removed.
sl_json='{"session_name":"smoke session","agent":{"name":"reviewer"},
 "model":{"display_name":"Opus"},"workspace":{"current_dir":"'"$repo"'"},
 "context_window":{"used_percentage":42,"total_input_tokens":84000,"context_window_size":200000},
 "cost":{"total_cost_usd":1.5,"total_duration_ms":840000,"total_lines_added":12,"total_lines_removed":3},
 "rate_limits":{"five_hour":{"used_percentage":23}}}'
cont=$(printf '[\200-\277]')
# statusline COLUMNS — run it, ANSI stripped, into $sl_out; widest line into
# $sl_w, narrowest into $sl_n.
statusline() {
  local line n
  sl_out=$(printf '%s' "$sl_json" | COLUMNS=$1 XDG_CACHE_HOME="$work/cache" SD_STATUSLINE_GIT_WAIT=50 \
    "$SMOKE_BASH" "$HOME/.claude/statusline.sh" 2>"$work/sl.err" | sed "s/${esc}\[[0-9;]*m//g")
  sl_w=0 sl_n=100000
  while IFS= read -r line; do
    n=$(printf '%s' "$line" | LC_ALL=C sed "s/$cont//g" | LC_ALL=C wc -c)
    n=$((n + 0))
    [ "$n" -gt "$sl_w" ] && sl_w=$n
    [ "$n" -lt "$sl_n" ] && sl_n=$n
  done <<EOF
$sl_out
EOF
}
statusline 200
if [ -s "$work/sl.err" ]; then
  fail "statusline: stderr"; show_err "$work/sl.err"
elif printf '%s\n' "$sl_out" | sed -n 1p | grep -q 'reviewer.*Opus.*sd-dotfiles.*42% 84k/200k' &&
     printf '%s\n' "$sl_out" | sed -n 2p | grep -q 'smoke session.*[$]1[.]50.*5h 23%'; then
  pass "statusline: agent, model, directory, context / session, cost, limits ($(printf '%s\n' "$sl_out" | wc -l | tr -d ' ') lines)"
else
  fail "statusline: unexpected output"; printf '%s\n' "$sl_out" | sed 's/^/      | /'
fi
sl_cache=""
for f in "$work/cache/sd-statusline"/*; do
  case $f in *.stamp|*.lock|*.tmp) ;; *) [ -s "$f" ] && sl_cache=$f ;; esac
done
if [ -n "$sl_cache" ]; then
  pass "statusline: background git refresh wrote its cache"
else
  fail "statusline: no git cache in $work/cache/sd-statusline"
fi
for cols in 80 60 40; do
  statusline "$cols"
  # The session name is the last thing row 2 gives up and the context % the
  # last of row 1: both still there at 40. Both rows end on the right edge.
  if [ "$sl_w" -le $((cols - 4)) ] && [ "$sl_n" -eq $((cols - 4)) ] &&
     printf '%s\n' "$sl_out" | sed -n 1p | grep -q '42%' &&
     printf '%s\n' "$sl_out" | sed -n 2p | grep -q 'smoke session'; then
    pass "statusline: fits COLUMNS=$cols, right side on the edge, session name and context % kept"
  else
    fail "statusline: widest line $sl_w at COLUMNS=$cols"; printf '%s\n' "$sl_out" | sed 's/^/      | /'
  fi
done

echo "== claude themes"
# The committed theme files are exactly what the generator writes now, and
# every palette passes its contrast floor.
if ! command -v python3 >/dev/null 2>&1; then
  echo "   no python3: claude/gen-themes not run"
elif python3 -I "$repo/claude/gen-themes" --check >"$work/themes.log" 2>&1; then
  pass "claude/themes/*.json match claude/gen-themes"
else
  fail "claude/gen-themes --check"; sed 's/^/      | /' "$work/themes.log"
fi

echo "== claude mods"
# Each mod's manifest and hooks list parse; where Claude Code is installed,
# its own validator passes the mod (manifest, hooks module, the rules on how
# a module may use $) and the mod's tests pass under its test kit. CI has no
# Claude Code, so there only the JSON is checked.
for d in "$repo"/claude/mods/*/; do
  [ -f "$d.claude-plugin/plugin.json" ] || continue
  m=${d%/}; m=${m##*/}
  if command -v python3 >/dev/null 2>&1; then
    if python3 -I -c 'import json, sys
for f in sys.argv[1:]: json.load(open(f))' "$d.claude-plugin/plugin.json" "${d}hooks/hooks.json" 2>"$work/mod-json.err"; then
      pass "$m: plugin.json and hooks.json parse"
    else
      fail "$m: JSON"; sed 's/^/      | /' "$work/mod-json.err"
    fi
  fi
  if ! command -v claude >/dev/null 2>&1; then
    echo "   no claude: $m not validated or tested"
    continue
  fi
  if claude plugin validate "$d" >"$work/mod-validate.log" 2>&1; then
    pass "$m: claude plugin validate"
  else
    fail "$m: claude plugin validate"; sed 's/^/      | /' "$work/mod-validate.log" | tail -n 20
  fi
  if claude plugin test "$d" >"$work/mod-test.log" 2>&1; then
    pass "$m: claude plugin test ($(grep -E '^ *[0-9]+ pass' "$work/mod-test.log" | tr -s ' ' | sed 's/^ //'))"
  else
    fail "$m: claude plugin test"; sed 's/^/      | /' "$work/mod-test.log" | tail -n 30
  fi
done

echo "== herdr skills"
# claude/herdr-skills on its own, under dash where there is one (it is POSIX
# sh): a herbstluftwm `hc` is not herdr-core, which is found in
# ~/.local/bin as herdr-core instead; a skill it did not write is left
# alone; a second run with -q says nothing; a program that goes takes its
# skill with it, and a new version rewrites one.
hs="$work/hskills"
mkdir -p "$hs/bin" "$hs/home/.local/bin" "$hs/cc/skills/herdr"
cp "$fakebin/herdr-app" "$hs/bin/"
printf '#!/bin/sh\necho "herbstclient 0.9"\n' > "$hs/bin/hc"
sed 's/hc 0.1.11/hc 0.1.12/' "$fakebin/hc" > "$hs/home/.local/bin/herdr-core"
cp "$fakebin/herdr" "$hs/bin/herdr"
chmod +x "$hs/bin/"* "$hs/home/.local/bin/herdr-core"
printf -- '---\nname: herdr\n---\nMine.\n' > "$hs/cc/skills/herdr/SKILL.md"
hs_sh="sh"
command -v dash >/dev/null 2>&1 && hs_sh=dash
hs_run() { HOME="$hs/home" CLAUDE_CONFIG_DIR="$hs/cc" PATH="$hs/bin:/usr/bin:/bin" "$hs_sh" "$repo/claude/herdr-skills" "$@"; }
hs_run >"$hs/1.log" 2>&1
hs_run -q >"$hs/2.log" 2>&1
rm "$hs/bin/herdr-app"
sed -i.bak 's/hc 0.1.12/hc 0.1.13/' "$hs/home/.local/bin/herdr-core"
hs_run -q >"$hs/3.log" 2>&1
if grep -q 'left alone' "$hs/1.log" && [ "$(cat "$hs/cc/skills/herdr/SKILL.md")" = "$(printf -- '---\nname: herdr\n---\nMine.')" ] \
    && grep -q '^Wrote Claude Code skill herdr-app' "$hs/1.log" && grep -q '(from .hc --skill., hc 0.1.12)' "$hs/1.log" \
    && [ ! -s "$hs/2.log" ] \
    && grep -q '^Removed Claude Code skill herdr-app' "$hs/3.log" && [ ! -e "$hs/cc/skills/herdr-app" ] \
    && grep -q '^Updated Claude Code skill herdr-core.*hc 0.1.13' "$hs/3.log" && ! grep -q 'left alone' "$hs/3.log"; then
  pass "herdr-skills ($hs_sh): hc checked by --version, others' skills left alone, quiet rerun, removed and updated"
else
  fail "herdr-skills:"; cat "$hs/1.log" "$hs/2.log" "$hs/3.log" | sed 's/^/      | /'
fi

echo "== prismantis"
# claude/prismantis (POSIX sh, so under dash too) against a stand-in claude
# that keeps its state in files and logs each call: it installs at the pin,
# a rerun leaves it alone (and with -q says nothing), off / on call disable
# / enable, an install never turns back on one that is off, update moves a
# stale pin in settings.json, and with no claude or an old one it does
# nothing.
pm="$work/prismantis"
mkdir -p "$pm/bin" "$pm/cc"
cat > "$pm/bin/claude" <<'STUB'
#!/bin/sh
st=$PM_STATE
echo "$*" >> "$st/calls"
case $* in
  --version) echo "${PM_VERSION:-2.1.353} (Claude Code)" ;;
  "plugin list --json")
    if [ -f "$st/installed" ]; then
      printf '[\n  {\n    "id": "prismantis@prismantis",\n    "version": "0.55.0",\n    "scope": "user",\n    "enabled": %s\n  }\n]\n' "$(cat "$st/installed")"
    else echo '[]'; fi ;;
  "plugin marketplace list") echo "Configured marketplaces:"; [ -f "$st/market" ] && printf '\n  > prismantis\n' ;;
  "plugin marketplace add "*) touch "$st/market" ;;
  "plugin marketplace remove "*) rm -f "$st/market" "$st/installed" ;;
  "plugin install "*) echo true > "$st/installed" ;;
  "plugin enable "*) echo true > "$st/installed" ;;
  "plugin disable "*) echo false > "$st/installed" ;;
  "plugin uninstall "*) rm -f "$st/installed" ;;
  "plugin update "*) ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$pm/bin/claude"
pm_pin=$(sed -n 's/^PIN=//p' "$repo/claude/prismantis")
pm_sh="sh"
command -v dash >/dev/null 2>&1 && pm_sh=dash
pm_run() { PM_STATE="$pm" CLAUDE_CONFIG_DIR="$pm/cc" PATH="$pm/bin:/usr/bin:/bin" "$pm_sh" "$repo/claude/prismantis" "$@"; }
pm_ok=1
pm_run >"$pm/1.log" 2>&1
grep -qx "plugin marketplace add NahumLitvin/prismantis#$pm_pin --scope user" "$pm/calls" \
  && grep -qx 'plugin install prismantis@prismantis --scope user' "$pm/calls" \
  && grep -q 'installed and on' "$pm/1.log" || pm_ok=0
: > "$pm/calls"; pm_run -q >"$pm/2.log" 2>&1
[ ! -s "$pm/2.log" ] && ! grep -q 'install\|enable' "$pm/calls" || pm_ok=0
pm_run off >"$pm/3.log" 2>&1
[ "$(cat "$pm/installed")" = false ] || pm_ok=0
: > "$pm/calls"; pm_run >"$pm/4.log" 2>&1
grep -q ': off (claude/prismantis on' "$pm/4.log" && ! grep -q 'install\|enable' "$pm/calls" || pm_ok=0
pm_run on >"$pm/5.log" 2>&1
[ "$(cat "$pm/installed")" = true ] || pm_ok=0
printf '{\n  "extraKnownMarketplaces": {"prismantis": {"source": {"source": "github", "repo": "NahumLitvin/prismantis", "ref": "v0.1.0"}}}\n}\n' > "$pm/cc/settings.json"
pm_run status >"$pm/6.log" 2>&1
grep -q "pinned at v0.1.0; this checkout pins $pm_pin" "$pm/6.log" || pm_ok=0
: > "$pm/calls"; pm_run update >"$pm/7.log" 2>&1
grep -q "\"ref\": \"$pm_pin\"" "$pm/cc/settings.json" && grep -qx 'plugin update prismantis@prismantis --scope user' "$pm/calls" \
  && ! grep -q 'pinned at' "$pm/7.log" || pm_ok=0
rm -f "$pm/installed" "$pm/market"; : > "$pm/calls"; PM_VERSION=2.1.200 pm_run >"$pm/8.log" 2>&1
grep -q 'needs Claude Code 2.1.287' "$pm/8.log" && ! grep -q 'install\|marketplace add' "$pm/calls" || pm_ok=0
pm_shell=$(command -v "$pm_sh")
PATH="$pm/none" CLAUDE_CONFIG_DIR="$pm/cc" "$pm_shell" "$repo/claude/prismantis" >"$pm/9.log" 2>&1 \
  && grep -q 'not installed here' "$pm/9.log" || pm_ok=0
if [ "$pm_ok" = 1 ]; then
  pass "prismantis ($pm_sh): installs at $pm_pin, rerun leaves it, off/on, an off one stays off, update moves the pin, old or no claude does nothing"
else
  fail "prismantis:"; for f in "$pm"/[0-9].log; do echo "    -- $f"; sed 's/^/      | /' "$f"; done; sed 's/^/      calls | /' "$pm/calls"
fi

echo "== sd-radio"
# bin/sd-radio (POSIX sh, so under dash too) against a stand-in mpv in perl
# that records its arguments, answers JSON IPC on the socket it is given
# (logging each command), keeps the "now" lines, the state file and the
# volume file as sd-radio's Lua script would, walks the m3u it is given round
# and round, has no next entry on a single stream (mpv answers an error), and
# quits on "quit" leaving its socket behind, as mpv does.
rd="$work/radio"
mkdir -p "$rd/bin" "$rd/state" "$rd/home"
cat > "$rd/bin/mpv" <<'STUB'
#!/usr/bin/env perl
use strict; use warnings; use IO::Socket::UNIX;
my $st = $ENV{RADIO_STATE};
my ($sock, $dir) = ('', '');
open(my $args, '>', "$st/args") or die; print $args "$_\n" for @ARGV; close $args;
for (@ARGV) {
  $sock = $1 if /^--input-ipc-server=(.*)/;
  $dir = $1 if /^--script-opts-append=sdradio-dir=(.*)/;
}
my ($paused, $vol, $name, $kind, $shuffle, $at, @q) = (0, 100, '', '', 'off', 0);
for (@ARGV) {
  $name = $1 if /^--script-opts-append=sdradio-name=(.*)/;
  $kind = $1 if /^--script-opts-append=sdradio-kind=(.*)/;
  $shuffle = $1 if /^--script-opts-append=sdradio-shuffle=(.*)/;
  $vol = $1 if /^--volume=(\d+)$/;
  $at = $1 if /^--playlist-start=(\d+)$/;
  if (/^--playlist=(.*)/) { open(my $m, '<', $1) or die; @q = grep { !/^#/ } map { chomp; $_ } <$m>; close $m; }
}
@q = ($ARGV[-1]) unless @q;
my (%n, $loop); $loop = grep { $_ eq '--loop-playlist=inf' } @ARGV;
if ($kind eq 'songs' && open(my $m, '<', "$dir/queue.names")) { while (<$m>) { $n{$2} = $1 if /^(\S+) (\S+)$/ } }
sub put { my ($n, $t) = @_; open(my $h, '>', "$dir/$n.tmp") or return; print $h "$t\n"; close $h; rename "$dir/$n.tmp", "$dir/$n"; }
sub now {
  my $l = ($paused ? 'II ' : '> ') . 'Stand-in - Song #1'; put('now', $l); (my $t = $l) =~ s/#/##/g; put('now.tmux', $t);
  put('state', join("\n", 'state=' . ($paused ? 'paused' : 'playing'), 'title=Stand-in - Song #1', "station=" . ($n{$q[$at]} // $name),
    "kind=$kind", "url=$q[$at]", "volume=$vol", 'track=' . ($at + 1), 'tracks=' . @q, "shuffle=$shuffle"));
  put('volume', $vol);
}
now();
unlink $sock;
my $srv = IO::Socket::UNIX->new(Local => $sock, Listen => 5) or die "listen: $!";
while (my $c = $srv->accept) {
  while (my $line = <$c>) {
    chomp $line;
    open(my $log, '>>', "$st/ipc") or die; print $log "$line\n"; close $log;
    # The state changes before the answer, as a reader would see it.
    my $ok = 1;
    if ($line =~ /"cycle","pause"/) { $paused = !$paused; now(); }
    if ($line =~ /"set_property","volume",(-?\d+)/) { $vol = $1; now(); }
    if ($line =~ /"add","volume",(-?\d+)/) { $vol += $1; now(); }
    if ($line =~ /"sd-radio-shuffle","(\w+)"/) { $shuffle = $1; now(); }
    if ($line =~ /"playlist-(next|prev)"/) {
      if ($loop) { $at = ($at + ($1 eq 'next' ? 1 : -1)) % @q; now(); } else { $ok = 0; }
    }
    if ($line =~ /"quit"/) { unlink "$dir/now", "$dir/now.tmux", "$dir/state"; print $c qq({"request_id":0,"error":"success"}\n); exit 0; }
    print $c ($ok ? qq({"data":null,"request_id":0,"error":"success"}\n) : qq({"request_id":0,"error":"error running command"}\n));
  }
  close $c;
}
STUB
chmod +x "$rd/bin/mpv"
rd_sh="sh"
command -v dash >/dev/null 2>&1 && rd_sh=dash
rd_dir="$rd/r/sd-radio-smoke"
# The public list is a copy of the three the tests name; RD_PUBLIC (even
# empty) and RD_CFG change it and the private file's config dir for one call.
printf '%s\n' '# public' 'swiss-jazz   https://stream.srg-ssr.ch/srgssr/rsj/mp3/128' \
  'soma-sonic   https://ice1.somafm.com/sonicuniverse-128-mp3' \
  'soma-groove  https://ice1.somafm.com/groovesalad-128-mp3' > "$rd/public"
rd_run() {
  HOME="$rd/home" USER=smoke XDG_RUNTIME_DIR="$rd/r" XDG_CONFIG_HOME="${RD_CFG:-$rd/cfg}" RADIO_STATE="$rd/state" \
    XDG_CACHE_HOME="$rd/cache" SD_RADIO_YTDLP="${SD_RADIO_YTDLP:-$rd/bin/yt-dlp}" \
    SD_RADIO_PUBLIC="${RD_PUBLIC-$rd/public}" SD_RADIO_MPV="${RD_MPV:-$rd/bin/mpv}" SD_RADIO_IPC=perl \
    "$rd_sh" "$repo/bin/sd-radio" "$@"
}
rd_ok=1 rd_why=
rd_bad() { rd_ok=0; rd_why="$rd_why $1;"; }
rd_pid() { cat "$rd_dir/pid" 2>/dev/null; }
# Running and not a zombie (a container's init may reap a quit player late).
rd_live() { kill -0 "$1" 2>/dev/null && case $(ps -o stat= -p "$1" 2>/dev/null) in *Z*) false ;; esac; }
# Idle: `now` prints nothing and fails, so a status bar shows nothing.
out=$(rd_run now 2>&1) && rd_bad "now succeeded with no player"
[ -z "$out" ] || rd_bad "now printed '$out' with no player"
# No mpv: a hint, not a stack of errors.
out=$(RD_MPV="$rd/none/mpv" rd_run play 2>&1) && rd_bad "play succeeded without mpv"
case $out in *"mpv is not installed: "*) ;; *) rd_bad "no install hint: $out" ;; esac
# The public list's three; the private file is written once, quietly, with
# comments, the three headings and no stations.
rd_bare() { [ "$(grep -v '^#' "$1" | grep . | tr '\n' ' ')" = "[radio] [playlists] [songs] " ]; }
out=$(rd_run list 2>"$rd/list.err")
[ ! -s "$rd/list.err" ] && [ -f "$rd/cfg/sd-radio/stations" ] && rd_bare "$rd/cfg/sd-radio/stations" \
  && [ "$(printf '%s\n' "$out" | grep -c 'https://')" = 3 ] && ! printf '%s\n' "$out" | grep -q private \
  || rd_bad "stations: $out $(cat "$rd/list.err")"
# A machine's own, with no headings (each link sorted by what it looks like):
# one added, one in place of a public one, one hidden, one the same as the
# public one (still public).
mkdir -p "$rd/cfg2/sd-radio"
printf '%s\n' 'my-mix  https://music.youtube.com/playlist?list=PLx' 'soma-sonic https://example.org/other' \
  'swiss-jazz https://stream.srg-ssr.ch/srgssr/rsj/mp3/128' '-soma-groove  # not here' > "$rd/cfg2/sd-radio/stations"
out=$(RD_CFG="$rd/cfg2" rd_run list 2>&1)
want='[radio]
  swiss-jazz         https://stream.srg-ssr.ch/srgssr/rsj/mp3/128
  soma-sonic         https://example.org/other  private

[playlists]
  my-mix             https://music.youtube.com/playlist?list=PLx  private'
[ "$out" = "$want" ] || rd_bad "public + private: $(printf '%s' "$out" | tr '\n' '|')"
RD_CFG="$rd/cfg2" rd_run play soma-groove >/dev/null 2>&1 && rd_bad "a hidden station played"
# What an older sd-radio wrote, untouched, is written again the new way.
mkdir -p "$rd/cfg3/sd-radio"
printf '%s\n' '# sd-radio stations: one a line, NAME then URL (spaces or a tab between).' \
  '# `sd-radio play NAME` plays one, `sd-radio play` the first. # starts a' \
  '# comment. This file is per machine and never in the dotfiles repo, so' \
  '# personal YouTube Music playlists go here too, e.g.' \
  '#   my-mix  https://music.youtube.com/playlist?list=...' \
  'swiss-jazz   https://stream.srg-ssr.ch/srgssr/rsj/mp3/128' \
  'soma-sonic   https://ice1.somafm.com/sonicuniverse-128-mp3' \
  'soma-groove  https://ice1.somafm.com/groovesalad-128-mp3' > "$rd/cfg3/sd-radio/stations"
RD_CFG="$rd/cfg3" rd_run list >/dev/null 2>&1
rd_bare "$rd/cfg3/sd-radio/stations" || rd_bad "the old generated stations file was kept"
# So is the one from before there were headings; one with a line of the
# person's own is not touched.
mkdir -p "$rd/cfg6/sd-radio" "$rd/cfg7/sd-radio"
cat > "$rd/cfg6/sd-radio/stations" <<'EOF'
# sd-radio: this machine's own stations. Never in the dotfiles repo, so
# personal YouTube Music playlists go here, e.g.
#   my-mix  https://music.youtube.com/playlist?list=...
# One a line: NAME, then spaces or a tab, then URL; # starts a comment.
# They come after the public list (radio/stations in the dotfiles, on every
# machine). A NAME the public list has too plays this URL instead, and a
# line "-NAME" alone hides that public station here. `sd-radio list` shows
# them all.
EOF
{ cat "$rd/cfg6/sd-radio/stations"; echo 'mine https://example.org/mine'; } > "$rd/cfg7/sd-radio/stations"
cp "$rd/cfg7/sd-radio/stations" "$rd/cfg7/before"
for n in 6 7; do RD_CFG="$rd/cfg$n" rd_run list >/dev/null 2>&1; done
rd_bare "$rd/cfg6/sd-radio/stations" || rd_bad "a stations file with no headings and no stations was kept"
cmp -s "$rd/cfg7/before" "$rd/cfg7/sd-radio/stations" || rd_bad "a stations file someone added to was rewritten"
# No public list: the three go in the private file, said so.
out=$(RD_CFG="$rd/cfg4" RD_PUBLIC='' rd_run list 2>&1)
case $out in *"no public list: wrote 3 stations"*"soma-groove"*private*) ;; *) rd_bad "no public list: $out" ;; esac
# The real public list, found from the script's own place, through a link too.
ln -s "$repo/bin/sd-radio" "$rd/bin/radio-link"
want=$(awk '$1 != "" && $1 !~ /^[#[]/ && $2 != "" { print $1 }' "$repo/radio/stations")
[ "$(grep -c '^\[' "$repo/radio/stations")" = 3 ] && ! grep -v '^#' "$repo/radio/stations" | grep -q '[?&]si=' \
  || rd_bad "radio/stations: three headings and no share tokens expected"
for how in "$repo/bin/sd-radio" "$rd/bin/radio-link"; do
  got=$(env -u SD_RADIO_PUBLIC HOME="$rd/home" XDG_CONFIG_HOME="$rd/cfg5" XDG_RUNTIME_DIR="$rd/r" USER=smoke \
    "$how" list 2>&1 | awk '$1 != "" && $1 !~ /^\[/ { print $1 }')
  [ -n "$want" ] && [ "$got" = "$want" ] || rd_bad "the repo's radio/stations via $how: $got"
done
out=$(rd_run play nosuch 2>&1) && rd_bad "an unknown station played"
case $out in *"no station 'nosuch'"*) ;; *) rd_bad "unknown station: $out" ;; esac
out=$(rd_run play soma 2>&1) && rd_bad "an ambiguous name played"
case $out in *"matches more than one station"*) ;; *) rd_bad "ambiguous station: $out" ;; esac
# Play: mpv's arguments, the runtime dir, the "now" lines.
out=$(rd_run play soma-groove 2>&1) || rd_bad "play failed: $out"
[ "$out" = "Playing soma-groove" ] || rd_bad "play said '$out'"
grep -qx -- "--input-ipc-server=$rd_dir/sock" "$rd/state/args" \
  && grep -qx -- '--script-opts-append=sdradio-name=soma-groove' "$rd/state/args" \
  && [ "$(tail -n 2 "$rd/state/args" | tr '\n' ' ')" = "-- https://ice1.somafm.com/groovesalad-128-mp3 " ] \
  && ! grep -q cookies "$rd/state/args" || rd_bad "mpv arguments: $(tr '\n' ' ' < "$rd/state/args")"
case $(ls -ld "$rd_dir") in drwx------*) ;; *) rd_bad "runtime dir is $(ls -ld "$rd_dir")" ;; esac
if command -v luac >/dev/null 2>&1; then
  luac -p "$rd_dir/status.lua" 2>"$rd/luac.err" || rd_bad "status.lua: $(cat "$rd/luac.err")"
fi
[ "$(rd_run now)" = "> Stand-in - Song #1" ] || rd_bad "now: '$(rd_run now)'"
[ "$(rd_run now --tmux)" = "> Stand-in - Song ##1 " ] || rd_bad "now --tmux: '$(rd_run now --tmux)'"
rd_run list | grep -q '^\* soma-groove ' || rd_bad "list does not mark the station playing"
rd_run toggle >/dev/null 2>&1 || rd_bad "toggle failed"
grep -qx '{"command":\["cycle","pause"\]}' "$rd/state/ipc" || rd_bad "toggle sent no cycle pause"
[ "$(rd_run now)" = "II Stand-in - Song #1" ] || rd_bad "now after toggle: '$(rd_run now)'"
# status: the state file's lines, after the dir; volume within 0-100.
out=$(rd_run status)
case $out in "dir=$rd_dir"*state=paused*station=soma-groove*volume=100*) ;; *) rd_bad "status: $out" ;; esac
rd_run volume +5 && [ "$(rd_run volume)" = 100 ] || rd_bad "volume +5 went past 100: $(rd_run volume)"
rd_run volume -30 && [ "$(rd_run volume)" = 70 ] || rd_bad "volume -30: $(rd_run volume)"
grep -qx '{"command":\["set_property","volume",70\]}' "$rd/state/ipc" || rd_bad "volume sent no set_property"
rd_run volume loud >/dev/null 2>&1; [ $? = 2 ] || rd_bad "a bad volume did not exit 2"
# next on a single stream: mpv has no next entry, so the next station
# (round to the first), at the volume the last player had.
rd_run next >/dev/null 2>&1 || rd_bad "next failed: $(rd_run next 2>&1)"
grep -qx '{"command":\["playlist-next"\]}' "$rd/state/ipc" || rd_bad "next sent no playlist-next"
case $(rd_run status) in *state=playing*station=swiss-jazz*kind=radio*volume=70*) ;; *) rd_bad "next did not play the next station at volume 70: $(rd_run status | tr '\n' ' ')" ;; esac
grep -qx -- '--volume=70' "$rd/state/args" || rd_bad "the volume did not carry to the next player"
out=$(rd_run ui </dev/null 2>&1) && rd_bad "the player ran without a terminal"
case $out in *"needs a terminal"*) ;; *) rd_bad "the player without a terminal: $out" ;; esac
# The Herdr app's reading of status and items (radio-data.js, pure).
if command -v node >/dev/null 2>&1; then
  rd_run status > "$rd/status.out"; rd_run items > "$rd/list.out"; RD_CFG="$rd/cfg2" rd_run items > "$rd/list2.out"
  node --input-type=module - "$repo/herdr-app/mods/sd-side/radio-data.js" "$rd/status.out" "$rd/list.out" "$rd_dir" "$rd/list2.out" \
    > "$rd/node.log" 2>&1 <<'EOF' || rd_bad "radio-data.js: $(tr '\n' ' ' < "$rd/node.log")"
import { readFileSync } from "node:fs";
const m = await import(process.argv[2]);
const bad = [];
const eq = (what, a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) bad.push(`${what}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`); };
const st = m.parseStatus(readFileSync(process.argv[3], "utf8"));
eq("status", [st.dir, st.state, st.title, st.station, st.volume, st.tracks], [process.argv[5], "playing", "Stand-in - Song #1", "swiss-jazz", 70, 1]);
eq("stopped", m.parseStatus("dir=/x\nstate=stopped\n").state, "stopped");
eq("stations", m.parseItems(readFileSync(process.argv[4], "utf8")).map((s) => s.name), ["swiss-jazz", "soma-sonic", "soma-groove"]);
eq("private", m.parseItems(readFileSync(process.argv[6], "utf8")).map((s) => [s.kind, s.name, s.url, s.private]),
  [["radio", "swiss-jazz", "https://stream.srg-ssr.ch/srgssr/rsj/mp3/128", false], ["radio", "soma-sonic", "https://example.org/other", true],
    ["playlists", "my-mix", "https://music.youtube.com/playlist?list=PLx", true]]);
eq("where", [m.where("https://ice1.somafm.com/groovesalad-128-mp3"), m.where("/music/set.mp3")], ["ice1.somafm.com", "set.mp3"]);
eq("title", [m.titleOf(st), m.titleOf({ state: "paused", title: "", station: "s" }), m.titleOf({ state: "stopped" })], ["Stand-in - Song #1", "s", ""]);
if (bad.length) { console.log(bad.join("\n")); process.exit(1); }
EOF
fi
# The player in a terminal: what plays, the stations; - turns it down, q ends it.
if command -v tmux >/dev/null 2>&1; then
  rt() { tmux -L "sd-smoke-radio-$$" -f /dev/null "$@"; }
  rt new-session -d -x 64 -y 20 "env HOME='$rd/home' USER=smoke XDG_RUNTIME_DIR='$rd/r' XDG_CONFIG_HOME='$rd/cfg' RADIO_STATE='$rd/state' SD_RADIO_PUBLIC='$rd/public' SD_RADIO_MPV='$rd/bin/mpv' SD_RADIO_IPC=perl XDG_CACHE_HOME='$rd/cache' TERM=xterm-256color '$repo/bin/sd-radio' ui" 2>/dev/null
  sleep 1.2
  scr=$(rt capture-pane -p 2>/dev/null)
  case $scr in *Radio*"Stand-in - Song #1"*"swiss-jazz · volume 70%"*"Radio 3"*"Songs 0"*"● swiss-jazz"*soma-groove*"q close"*) ;;
    *) rd_bad "the player drew: $(printf '%s' "$scr" | tr -s '\n' '|')" ;; esac
  rt send-keys -- - 2>/dev/null; sleep 1.5
  [ "$(rd_run volume)" = 65 ] || rd_bad "- in the player: volume $(rd_run volume)"
  rt send-keys q 2>/dev/null; sleep 0.5
  rt has-session 2>/dev/null && rd_bad "q did not end the player"
  rt kill-server 2>/dev/null
fi
# YouTube with no yt-dlp: says so, and leaves the player that is playing.
out=$(SD_RADIO_YTDLP="$rd/none/yt-dlp" rd_run play 'https://www.youtube.com/watch?v=x' 2>&1) \
  && rd_bad "YouTube played without yt-dlp"
case $out in *"YouTube needs yt-dlp"*) ;; *) rd_bad "no yt-dlp: $out" ;; esac
rd_run now >/dev/null || rd_bad "the player stopped for a YouTube link it could not play"
# Another station replaces the player; cookies only when asked for.
old=$(rd_pid)
SD_RADIO_COOKIES_BROWSER=firefox rd_run play soma-sonic >/dev/null 2>&1 || rd_bad "second play failed"
grep -qx -- '--ytdl-raw-options-append=cookies-from-browser=firefox' "$rd/state/args" || rd_bad "no cookies argument"
grep -qx '{"command":\["quit"\]}' "$rd/state/ipc" || rd_bad "the old player was not asked to quit"
{ [ -n "$old" ] && ! rd_live "$old"; } || rd_bad "the old player ($old) is still running"
# Stop leaves nothing behind, socket included.
rd_run stop
[ ! -e "$rd_dir/sock" ] && [ ! -e "$rd_dir/pid" ] && [ ! -e "$rd_dir/now" ] || rd_bad "stop left $(ls "$rd_dir" | tr '\n' ' ')"
rd_run now >/dev/null 2>&1 && rd_bad "now succeeded after stop"
[ "$(rd_run status | sed -n 2p)" = state=stopped ] || rd_bad "status after stop: $(rd_run status | tr '\n' ' ')"
# toggle with nothing playing starts the first station; a player that is
# killed is cleaned up by the next `now`.
[ "$(rd_run toggle 2>&1)" = "Playing swiss-jazz" ] || rd_bad "toggle from idle did not start the first station"
kill -9 "$(rd_pid)" 2>/dev/null
n=0; while rd_live "$(rd_pid)" && [ "$n" -lt 20 ]; do sleep 0.1; n=$((n + 1)); done
out=$(rd_run now 2>&1) && rd_bad "now succeeded for a killed player"
[ -z "$out" ] && [ ! -e "$rd_dir/now" ] && [ ! -e "$rd_dir/sock" ] || rd_bad "a killed player left $(ls "$rd_dir" | tr '\n' ' ')"
rd_run bogus >/dev/null 2>&1; [ $? = 2 ] || rd_bad "an unknown command did not exit 2"
p=$(rd_pid); [ -n "$p" ] && kill "$p" 2>/dev/null
if [ "$rd_ok" = 1 ]; then
  pass "sd-radio ($rd_sh): silent when idle, mpv hint, stations file, play/now/toggle/next/stop over IPC, status, volume kept, next station, public + private stations, the player, radio-data.js, cookies only when set, no yt-dlp, a killed player cleaned up"
else
  fail "sd-radio:$rd_why"
fi
# The library: headings, songs as one queue, the songs inside the playlists
# and the titles of your own (a stand-in yt-dlp that logs each call), search,
# shuffle, and the tabs of both players.
rd_ok=1 rd_why=
cat > "$rd/bin/yt-dlp" <<'STUB'
#!/bin/sh
for u; do :; done
echo "$u" >> "$RADIO_STATE/ytdlp"
case $u in
  */jazz) printf '%s\t%s\n' 'Naima (Live)' https://example.org/v/1 '[Private video]' https://example.org/v/2 \
    'So What — Café' https://example.org/v/3 'Blue Train' https://example.org/one ;;
  */mine) printf '%s\n' 'Mine \n "Live" 100%' ;;
  *) echo "WARNING: noise" >&2; echo "ERROR: the playlist does not exist" >&2; exit 1 ;;
esac
STUB
chmod +x "$rd/bin/yt-dlp"
mkdir -p "$rd/lib/sd-radio"
printf '%s\n' '[radio]' 'swiss  https://example.org/r1' 'soma  https://example.org/r2' '[playlists]' \
  'jazz-list  https://example.org/jazz' 'gone-list  https://example.org/gone' '[songs]' 'one-song  https://example.org/one' \
  'two-song  https://example.org/two' > "$rd/library"
printf '%s\n' '[ Songs ]  # mine' 'my-song https://example.org/mine' '[playlist]' 'typo https://example.org/x?list=PLz' > "$rd/lib/sd-radio/stations"
lib() { RD_PUBLIC="$rd/library" RD_CFG="$rd/lib" rd_run "$@"; }
out=$(lib items 2>"$rd/lib.err" | awk -F '\t' '{ printf "%s:%s:%s ", $1, $2, $6 }')
[ "$out" = "radio:swiss:1 radio:soma:2 playlists:jazz-list: playlists:gone-list: playlists:typo: songs:one-song:1 songs:two-song:2 songs:my-song:3 " ] \
  || rd_bad "headings: $out"
grep -q '\[playlist\] in .*stations line 3: use \[radio\], \[playlists\] or \[songs\]' "$rd/lib.err" || rd_bad "a misspelled heading: $(cat "$rd/lib.err")"
# Read once: a second run finds the read one fresh and tries the others again.
out=$(lib tracks 2>&1) && rd_bad "tracks succeeded with a playlist that is gone"
case $out in *"could not read gone-list: ERROR: the playlist does not exist"*) ;; *) rd_bad "a playlist that is gone: $out" ;; esac
lib tracks >/dev/null 2>&1
[ "$(grep -c /jazz "$rd/state/ytdlp") $(grep -c /gone "$rd/state/ytdlp")" = "1 2" ] || rd_bad "yt-dlp ran for: $(tr '\n' ' ' < "$rd/state/ytdlp")"
[ ! -e "$rd/cache/sd-radio/lock" ] || rd_bad "tracks left its lock"
# Your own songs: a title is read once, a playlist's own is taken as it is,
# and one that cannot be read is named, and tried again.
case $out in *"could not read two-song: ERROR: "*) ;; *) rd_bad "a song that is gone: $out" ;; esac
[ "$(grep -c /mine "$rd/state/ytdlp") $(grep -c /two "$rd/state/ytdlp") $(grep -c /one "$rd/state/ytdlp")" = "1 2 0" ] \
  || rd_bad "yt-dlp ran for the songs: $(tr '\n' ' ' < "$rd/state/ytdlp")"
touch -t 202001010000 "$rd"/cache/sd-radio/*jazz.tracks; lib tracks >/dev/null 2>&1
[ "$(grep -c /jazz "$rd/state/ytdlp")" = 2 ] || rd_bad "a playlist read long ago was not read again"
# A lock left by a run that died does not stop the next.
sleep 0 & dead=$!; wait "$dead"
mkdir "$rd/cache/sd-radio/lock"; echo "$dead" > "$rd/cache/sd-radio/lock/pid"
lib tracks --all >/dev/null 2>&1
[ "$(grep -c /jazz "$rd/state/ytdlp")" = 3 ] && [ ! -e "$rd/cache/sd-radio/lock" ] || rd_bad "a stale lock stopped the reading"
[ "$(grep -c /mine "$rd/state/ytdlp") $(grep -c . "$rd/cache/sd-radio/songs.titles")" = "2 1" ] || rd_bad "tracks --all and the songs' titles"
out=$(lib items 2>/dev/null | awk -F '\t' '$1 == "track" || $6 == 3 || $2 == "one-song" { printf "%s:%s:%s:%s ", $1, $2, $5, $6 }')
[ "$out" = "playlists:jazz-list::3 songs:one-song:Blue Train:1 songs:my-song:Mine \\n \"Live\" 100%:3 track:jazz-list:Naima (Live):1 track:jazz-list:So What — Café:2 track:jazz-list:Blue Train:3 " ] \
  || rd_bad "the songs in the playlist: $out"
out=$(lib search 'TRAIN blue' | awk '{ $1 = $1; printf "%s|", $0 }')
[ "$out" = "one-song Blue Train|jazz-list 3 Blue Train|" ] || rd_bad "search: $out"
lib search zzz >/dev/null 2>&1 && rd_bad "search found zzz"
# A song: all the songs from there, round; the station follows.
rd_at() { lib status | awk -F = '/^(station|kind|track|tracks|shuffle)=/ { printf "%s ", $2 }'; }
[ "$(lib play two-song 2>&1)" = "Playing two-song" ] || rd_bad "play two-song"
[ "$(rd_at)" = "two-song songs 2 3 off " ] || rd_bad "a song: $(rd_at)"
lib next; lib next
[ "$(rd_at)" = "one-song songs 1 3 off " ] || rd_bad "the songs do not go round: $(rd_at)"
lib list 2>/dev/null | grep -q '^\* one-song' || rd_bad "list does not follow the song"
# A song inside a playlist, by its number or its URL: the playlist from there.
[ "$(lib play jazz-list 2 2>&1)" = "Playing So What — Café, in jazz-list" ] || rd_bad "play jazz-list 2"
[ "$(rd_at)" = "jazz-list playlists 2 3 off " ] || rd_bad "a playlist's song: $(rd_at)"
grep -qx '#EXTINF:-1,So What — Café' "$rd_dir/queue.m3u" || rd_bad "the queue: $(tr '\n' '|' < "$rd_dir/queue.m3u")"
lib play jazz-list https://example.org/v/1 >/dev/null 2>&1
[ "$(rd_at)" = "jazz-list playlists 1 3 off " ] || rd_bad "a playlist's song by its URL: $(rd_at)"
lib play jazz-list 9 >/dev/null 2>&1 && rd_bad "a track that is not there played"
lib play swiss 2 >/dev/null 2>&1 && rd_bad "a radio stream had a track"
# Shuffle: the player hears it, and the next player keeps it.
[ "$(lib shuffle)" = "Shuffle on" ] && [ "$(rd_at)" = "jazz-list playlists 1 3 on " ] || rd_bad "shuffle: $(rd_at)"
lib play jazz-list >/dev/null 2>&1
grep -qx -- '--script-opts-append=sdradio-shuffle=on' "$rd/state/args" && grep -qx -- '--loop-playlist=inf' "$rd/state/args" \
  && [ "$(tail -n 1 "$rd/state/args")" = https://example.org/jazz ] || rd_bad "a playlist: $(tr '\n' ' ' < "$rd/state/args")"
[ "$(lib shuffle off)" = "Shuffle off" ] || rd_bad "shuffle off"
# On a stream, next is the next radio station, never a playlist or a song.
lib play soma >/dev/null 2>&1; lib next >/dev/null 2>&1
[ "$(rd_at)" = "swiss radio 1 1 off " ] || rd_bad "next on a stream: $(rd_at)"
# The players: the same lines for the same words, and the tabs.
if command -v node >/dev/null 2>&1; then
  lib items 2>/dev/null > "$rd/items.out"
  for q in blue 'jazz li' 'soma' 'café' 'list naima' nothing; do printf '%s\t%s\n' "$q" "$(lib search "$q" 2>/dev/null | awk '{ $1 = $1; printf "%s|", $0 }')"; done > "$rd/search.out"
  node --input-type=module - "$repo/herdr-app/mods/sd-side/radio-data.js" "$rd/items.out" "$rd/search.out" > "$rd/node.log" 2>&1 <<'EOF' || rd_bad "search in the app: $(tr '\n' ' ' < "$rd/node.log")"
import { readFileSync } from "node:fs";
const m = await import(process.argv[2]);
const items = m.parseItems(readFileSync(process.argv[3], "utf8"));
let bad = 0;
for (const line of readFileSync(process.argv[4], "utf8").split("\n").filter(Boolean)) {
  const [q, want] = line.split("\t");
  const got = m.filterItems(items, "radio", q).map((it) => `${it.name}${it.kind === "track" ? ` ${it.n}` : ""} ${it.title || it.url}|`).join("");
  if (got !== want) { bad = 1; console.log(`'${q}': ${got} != ${want}`); }
}
process.exit(bad);
EOF
  if node -e 'process.exit(typeof require("node:module").register === "function" ? 0 : 1)' 2>/dev/null; then
    grep -v '^track' "$rd/items.out" > "$rd/items.bare"
    (cd "$repo" && node --import ./tests/herdr-app/register.mjs tests/herdr-app/sd-side-radio.mjs herdr-app/mods/sd-side "$rd/items.bare") \
      > "$rd/node.log" 2>&1 || rd_bad "the app's player: $(grep -m 3 . "$rd/node.log" | tr '\n' ' ') $(grep -o 'sd-side-radio.mjs:[0-9]*' "$rd/node.log" | head -n 1)"
  fi
fi
if command -v tmux >/dev/null 2>&1; then
  rt new-session -d -x 70 -y 20 "env HOME='$rd/home' USER=smoke XDG_RUNTIME_DIR='$rd/r' XDG_CONFIG_HOME='$rd/lib' XDG_CACHE_HOME='$rd/cache' RADIO_STATE='$rd/state' SD_RADIO_PUBLIC='$rd/library' SD_RADIO_MPV='$rd/bin/mpv' SD_RADIO_YTDLP='$rd/bin/yt-dlp' SD_RADIO_IPC=perl TERM=xterm-256color '$repo/bin/sd-radio' ui" 2>/dev/null
  sleep 1.2; rt send-keys BTab 2>/dev/null; sleep 0.5
  scr=$(rt capture-pane -p 2>/dev/null)
  case $scr in *"Radio 2"*"Playlists 3"*"Songs 6"*"1   one-song"*"Blue Train"*"3   my-song"*private*"So What — Café"*jazz-list*) ;;
    *) rd_bad "the Songs tab: $(printf '%s' "$scr" | tr -s '\n' '|')" ;; esac
  rt send-keys / 2>/dev/null; rt send-keys -l 'what so' 2>/dev/null; sleep 0.6
  scr=$(rt capture-pane -p 2>/dev/null)
  case $scr in *"/ what so"*"1 found"*"So What — Café"*) ;; *) rd_bad "the search: $(printf '%s' "$scr" | tr -s '\n' '|')" ;; esac
  rt send-keys Enter 2>/dev/null; sleep 1.5
  [ "$(rd_at)" = "jazz-list playlists 2 3 off " ] || rd_bad "Enter on what the search found: $(rd_at)"
  rt send-keys z 2>/dev/null; sleep 0.8
  [ "$(rd_at)" = "jazz-list playlists 2 3 on " ] || rd_bad "z in the player: $(rd_at)"
  rt send-keys q 2>/dev/null; sleep 0.3
  rt kill-server 2>/dev/null
fi
lib shuffle off >/dev/null; lib stop
# The real mpv, where there is one, for what the stand-in only plays at: the
# Lua script. Six files of a second as the songs: from the third on in order,
# shuffled with the one that plays kept and the others all coming, and back in
# order.
if command -v mpv >/dev/null 2>&1; then
  mkdir -p "$rd/real/mpv" "$rd/real/sd-radio"
  echo 'ao=null' > "$rd/real/mpv/mpv.conf"
  echo '[songs]' > "$rd/real/sd-radio/stations"
  for n in 1 2 3 4 5 6; do
    perl -e 'my $d = pack("s<*", map { 2000 * sin($_ / 9) } 1 .. 80000);
      print "RIFF", pack("V", 36 + length $d), "WAVEfmt ", pack("VvvVVvv", 16, 1, 1, 8000, 16000, 2, 16), "data", pack("V", length $d), $d' > "$rd/real/$n.wav"
    echo "s$n $rd/real/$n.wav" >> "$rd/real/sd-radio/stations"
  done
  real() { RD_PUBLIC='' RD_CFG="$rd/real" RD_MPV=mpv rd_run "$@"; }
  # The state once it says something else than $was (2s at most), as $was;
  # the first thing mpv tells the script may lack the song's number.
  rl_at() {
    n=0
    while now=$(real status | awk -F = '/^(station|track|shuffle)=/ { printf "%s ", $2 }'); case $now in '' | "$was" | *'  '*) ;; *) false ;; esac; do
      [ "$n" -lt 20 ] || break; n=$((n + 1)); sleep 0.1
    done
    was=$now
  }
  was=''; real play s3 >/dev/null 2>&1; rl_at; got=$was
  for n in 4 5 6 1; do real next; rl_at; got="$got$was"; done
  [ "$got" = "s3 3 off s4 4 off s5 5 off s6 6 off s1 1 off " ] || rd_bad "mpv, in order: $got"
  real shuffle on >/dev/null; rl_at; got=$was
  [ "$got" = "s1 1 on " ] || rd_bad "mpv, shuffle on: $got"
  for n in 2 3 4 5 6; do real next; rl_at; got="$got$was"; done
  [ "$(printf '%s' "$got" | tr ' ' '\n' | grep '^s' | sort | tr '\n' ' ')" = "s1 s2 s3 s4 s5 s6 " ] || rd_bad "mpv, shuffled: $got"
  at=${was%% *}
  real shuffle off >/dev/null; rl_at
  [ "$was" = "$at ${at#s} off " ] || rd_bad "mpv, shuffle off: $was after $at"
  real stop
fi
p=$(rd_pid); [ -n "$p" ] && kill "$p" 2>/dev/null
if [ "$rd_ok" = 1 ]; then
  pass "sd-radio's library: headings, songs as one queue, the songs inside playlists read once a day, a song's title once, search, shuffle, the tabs of both players"
else
  fail "sd-radio's library:$rd_why"
fi

echo "== rex"
# rex/themes/sd-catppuccin-mocha is a copy of ghostty/config's colour lines,
# so that Rex and Ghostty draw the same terminal: the two must not drift apart.
rex_colors='^(background|foreground|cursor-color|cursor-text|selection-background|selection-foreground|palette) ='
if [ "$(grep -E "$rex_colors" "$repo/ghostty/config")" = "$(grep -E "$rex_colors" "$repo/rex/themes/sd-catppuccin-mocha")" ]; then
  pass "rex/themes/sd-catppuccin-mocha has ghostty/config's colours"
else
  fail "rex/themes/sd-catppuccin-mocha and ghostty/config colours differ"
fi
# The pastel themes are generated: committed files match, contrast floors hold.
if ! command -v python3 >/dev/null 2>&1; then
  echo "   no python3: rex/gen-themes not run"
elif python3 -I "$repo/rex/gen-themes" --check >"$work/rexthemes.log" 2>&1; then
  pass "rex/themes/* and herdr-app/themes/*.json match rex/gen-themes"
else
  fail "rex/gen-themes --check"; sed 's/^/      | /' "$work/rexthemes.log"
fi
# "SD: Theme…" imports rex/themes/<id> for each id in its list; a typo there
# is an import of a file that is not there.
rex_ids=$(sed -n 's/^ *{ id = "\(sd-[a-z-]*\)".*/\1/p' "$repo/rex/init.lua")
rex_missing=""
for id in $rex_ids; do
  [ -f "$repo/rex/themes/$id" ] || rex_missing="$rex_missing $id"
done
if [ -z "$rex_ids" ]; then
  fail "rex/init.lua: no theme ids found for the picker"
elif [ -z "$rex_missing" ]; then
  pass "rex picker themes all exist ($(echo $rex_ids | wc -w | tr -d ' '))"
else
  fail "rex picker lists themes with no file:$rex_missing"
fi
# Rex runs Lua 5.1; a syntax error there loses every binding in the file. No
# Lua on the runners, so this runs where one is installed.
rex_luac=""
for c in luac5.1 luac; do command -v "$c" >/dev/null 2>&1 && { rex_luac=$c; break; }; done
if [ -z "$rex_luac" ]; then
  echo "   no luac: rex/init.lua syntax not checked"
elif "$rex_luac" -p "$repo/rex/init.lua" >"$work/rexlua.log" 2>&1; then
  pass "rex/init.lua parses ($rex_luac)"
else
  fail "rex/init.lua does not parse"; sed 's/^/      | /' "$work/rexlua.log"
fi

echo "== ghostty-theme"
# ghostty/config must include the per-machine file, optionally, and
# ghostty-theme must write a file that points at a real theme, then remove it
# for Mocha. HOME is the temp one install.sh linked ghostty/config into.
gt="$repo/bin/ghostty-theme" gt_local="$HOME/.config/ghostty/theme.local"
if grep -qxF 'config-file = ?~/.config/ghostty/theme.local' "$repo/ghostty/config"; then
  pass "ghostty/config includes ~/.config/ghostty/theme.local, optionally"
else
  fail "ghostty/config has no optional theme.local include"
fi
gt_n=$("$gt" 2>"$work/gt.err" | grep -c 'prompt-tc')
gt_files=$(ls "$repo"/rex/themes/sd-* | wc -l | tr -d ' ')
if [ -s "$work/gt.err" ] || [ "$gt_n" != "$gt_files" ] || ! "$gt" | grep -q '^\* mocha '; then
  fail "ghostty-theme list ($gt_n of $gt_files, current must be mocha)"; show_err "$work/gt.err"
else
  pass "ghostty-theme lists all $gt_n themes, mocha current"
fi
gt_bad=""
for gt_id in "$repo"/rex/themes/sd-*; do
  gt_id=${gt_id##*/}
  [ "$gt_id" = sd-catppuccin-mocha ] && continue
  "$gt" "${gt_id#sd-}" >/dev/null 2>"$work/gt.err" || gt_bad="$gt_bad $gt_id(rc)"
  [ -s "$work/gt.err" ] && gt_bad="$gt_bad $gt_id(stderr)"
  gt_inc=$(sed -n 's/^config-file = //p' "$gt_local" 2>/dev/null)
  [ "$gt_inc" = "$repo/rex/themes/$gt_id" ] && [ -f "$gt_inc" ] || gt_bad="$gt_bad $gt_id(file)"
  "$gt" | grep -q "^\* ${gt_id#sd-} " || gt_bad="$gt_bad $gt_id(current)"
done
if [ -z "$gt_bad" ]; then
  pass "ghostty-theme NAME writes an include of rex/themes/NAME, for each theme"
else
  fail "ghostty-theme NAME:$gt_bad"
fi
if "$gt" no-such-theme >/dev/null 2>&1; then
  fail "ghostty-theme accepted an unknown theme"
elif "$gt" mocha >/dev/null 2>&1 && [ ! -e "$gt_local" ]; then
  pass "ghostty-theme refuses an unknown name; mocha removes theme.local"
else
  fail "ghostty-theme mocha left $gt_local behind"
fi

echo "== herdr-app"
# The SD layout install.sh wrote from the main.json above: main's tree, plus
# the Files panel shown and turned into sd-tree, sd-bar beside the tab bar
# (after it on a Mac, before it elsewhere: there the tab bar ends with the
# window's buttons), the invisible sd-nav block in the work column and
# sd-open first among the link handlers; sd-pane as the pane header, 24 px.
# Herdr Power Tools only where its mods are installed (none here, so Herdr's
# own Changes and Spaces), checked below with stand-in mods.
if ! command -v python3 >/dev/null 2>&1; then
  echo "   no python3: herdr-app/gen-keys, sd-layout and the JSON files not checked"
else
  cat >"$work/happ-check.py" <<'PY'
import json, sys
sd = json.load(open(sys.argv[1]))
mac = sys.argv[2] == "macos"
power = len(sys.argv) > 3 and sys.argv[3] == "power"
def find(n, i):
    if n.get("id") == i:
        return n
    for c in n.get("children", []):
        hit = find(c, i)
        if hit:
            return hit
mod = lambda n: ((n or {}).get("content") or {}).get("mod")
work, panel, body = find(sd, "work"), find(sd, "panel"), find(sd, "panel-body")
row = find(sd, "sd-tab-row") or {}
ids = [c.get("id") for c in row.get("children", [])]
bar = find(sd, "sd-bar") or {}
head = (((find(sd, "main") or {}).get("content") or {}).get("pane") or {}).get("header") or {}
opts = sd.get("options") or {}
stats = find(sd, "machine-stats")
problems = [what for what, ok in [
    ("title SD", sd.get("title") == "SD"),
    ("no cloned_from", "cloned_from" not in sd),
    ("sd-open first, files kept", sd.get("link_handlers") == ["sd-open", "files"]),
    ("panel shown", "hidden" not in panel),
    ("Files active", body.get("active") == "files"),
    ("Files is sd-tree", mod(find(sd, "files")) == "sd-tree"),
    ("Changes: gone with Power Tools (the diff and git views replace it), else Herdr's after Files",
     [c.get("id") for c in body.get("children", [])] == (["files"] if power else ["files", "changes"])
     and (power or find(sd, "changes").get("content") == {"mod": "changes", "props": {"bare": True}})),
    ("Spaces: spaces-sidebar with Power Tools, else Herdr's",
     mod(find(sd, "spaces")) == ("spaces-sidebar" if power else "sheet-side")),
    ("machine-stats headless in the sidebar, and running (not hidden), only with Power Tools",
     (stats is not None and (stats.get("content") or {}).get("props") == {"headless": True}
      and not stats.get("hidden")
      and any(c is stats for c in find(sd, "sidebar")["children"])) if power else stats is None),
    ("the terminals in a stack with the agents board, and the full-size git and diff views only with Power Tools",
     [c.get("id") for c in (find(sd, "sd-work") or {}).get("children", [])]
     == ["main", "sd-board"] + (["sd-git", "sd-diff"] if power else [])
     and find(sd, "sd-work").get("active") == "main"
     and find(sd, "sd-board").get("content") == {"mod": "sd-side", "props": {"role": "board"}}
     and any(c.get("id") == "sd-work" for c in find(sd, "sheet")["children"])
     and (not power or (mod(find(sd, "sd-git")) == "git-panel"
          and find(sd, "sd-diff").get("content") == {"mod": "git-diff", "props": {"tab": "sd-diff"}}))),
    ("Agents board > off hides the board (so an unlinked sd-side leaves SD listed)",
     opts.get("board", {}).get("kind") == "switch" and opts["board"].get("default") is True
     and opts["board"].get("set") == {"off": {"sd-board": {"hidden": True}}}),
    ("sd-bar wide enough for its buttons", bar.get("size") == {"px": 404 if power else 280}),
    ("Power Tools switches only with Power Tools",
     all((k in opts) == power for k in ("machine_stats", "stats_interval", "container_discovery"))),
    ("Docker scans off by default", not power or opts["container_discovery"]["default"] is False),
    ("pane header is sd-pane, 24 px", head.get("content") == {"mod": "sd-pane"} and head.get("height") == 24),
    ("pane header option", opts.get("pane_header", {}).get("default") == "thin"
     and "helpers" in opts),
    ("terminal close under the header", sd.get("terminal_padding") == [6, 4]),
    ("Pane header > Normal puts back main's header and padding",
     (opts.get("pane_header", {}).get("set") or {}).get("normal") == {
         "main": {"content": {"pane": {"header": {"height": 32}}}},
         "root": {"terminal_padding": [6, 18]}}),
    ("sd-bar beside the tabs", ids == (["tabs", "sd-bar"] if mac else ["sd-bar", "tabs"])),
    ("tab row keeps the tabs' height", row.get("size") == {"px": 46}),
    ("sd-bar side", (bar.get("content") or {}).get("props", {}).get("side") == ("right" if mac else "left")),
    ("sd-nav in work", any(mod(c) == "sd-nav" for c in work["children"])),
    ("sd-side before Herdr's Spaces and Agents, which are hidden",
     [(c.get("id"), mod(c), bool(c.get("hidden"))) for c in find(sd, "sidebar-lists")["children"]]
     == [("sd-side", "sd-side", False), ("spaces", "spaces-sidebar" if power else "sheet-side", True),
         ("agents", "sheet-side", True)]),
    ("Sidebar > Herdr's shows Herdr's lists again",
     opts.get("sidebar", {}).get("default") == "sd"
     and [c["label"] for c in opts["sidebar"]["choices"]] == ["SD cards", "Herdr's"]
     and opts["sidebar"]["set"] == {"herdr": {"sd-side": {"hidden": True}, "spaces": {"hidden": False},
                                              "agents": {"hidden": False}}}),
] if not ok]
if problems:
    sys.exit("wrong: " + ", ".join(problems))
PY
  if python3 -I "$work/happ-check.py" "$happ/layouts/sd.json" "$os" >"$work/happ-layout.log" 2>&1; then
    pass "SD layout written from main.json (sd-tree, sd-bar, sd-nav, sd-side and its board, sd-open)"
  else
    fail "SD layout"; sed 's/^/      | /' "$work/happ-layout.log"
  fi
  # An SD layout from before sd-bar, sd-tree, sd-side and the board gains
  # them, keeps the old
  # file beside it, and is left alone the next time.
  old="$work/happ-old"
  mkdir -p "$old/layouts"
  python3 -I - "$happ/layouts/sd.json" "$old/layouts/sd.json" <<'PY'
import json, sys
sd = json.load(open(sys.argv[1]))
def strip(n):
    if (n.get("content") or {}).get("mod") == "sd-tree":
        n["content"]["mod"] = "files"
    head = ((n.get("content") or {}).get("pane") or {}).get("header")
    if head:
        head.update({"content": {"mod": "sheet-pane"}, "height": 32})
    if n.get("id") in ("spaces", "agents"):
        n.pop("hidden", None)
    kids = []
    for c in n.get("children", []):
        if c.get("id") == "sd-side":
            continue
        if c.get("id") == "sd-work":
            main = next(k for k in c["children"] if k.get("id") == "main")
            if "size" in c:
                main["size"] = c["size"]
            c = main
        if c.get("id") == "sd-tab-row":
            tabs = next(k for k in c["children"] if k.get("id") == "tabs")
            tabs["size"] = c["size"]
            c = tabs
        kids.append(strip(c))
    if "children" in n:
        n["children"] = kids
    return n
sd["options"].pop("pane_header")
sd["options"].pop("sidebar")
sd["options"].pop("board")
sd["terminal_padding"] = [6, 18]
json.dump(strip(sd), open(sys.argv[2], "w"), indent=2)
PY
  HERDR_APP_HOME="$old" python3 -I "$repo/herdr-app/sd-layout" >"$work/happ-up1.log" 2>&1
  HERDR_APP_HOME="$old" python3 -I "$repo/herdr-app/sd-layout" >"$work/happ-up2.log" 2>&1
  n_old=$(find "$old/layouts" -name 'sd.json.old-*' | wc -l | tr -d ' ')
  if grep -q 'updated the SD layout' "$work/happ-up1.log" && grep -q 'already there' "$work/happ-up2.log" \
      && [ "$n_old" -eq 1 ] \
      && python3 -I "$work/happ-check.py" "$old/layouts/sd.json" "$os" >"$work/happ-up.log" 2>&1; then
    pass "an older SD layout is brought up to date once, the old one kept"
  else
    fail "SD layout update (backups: $n_old)"
    sed 's/^/      | /' "$work/happ-up1.log" "$work/happ-up2.log" "$work/happ-up.log" 2>/dev/null
  fi
  # An SD whose sd-bar has the width it had before the agents button is
  # widened once; a width someone chose is theirs.
  narrow="$work/happ-narrow"
  mkdir -p "$narrow/layouts"
  for w in 176 333; do
    python3 -I - "$happ/layouts/sd.json" "$narrow/layouts/sd.json" "$w" <<'PY'
import json, sys
sd = json.load(open(sys.argv[1]))
def walk(n):
    if n.get("id") == "sd-bar":
        n["size"] = {"px": int(sys.argv[3])}
    for c in n.get("children", []):
        walk(c)
walk(sd)
json.dump(sd, open(sys.argv[2], "w"), indent=2)
PY
    HERDR_APP_HOME="$narrow" python3 -I "$repo/herdr-app/sd-layout" >"$work/happ-narrow-$w.log" 2>&1
    cp "$narrow/layouts/sd.json" "$work/happ-narrow-$w.json"
  done
  if grep -q 'updated the SD layout' "$work/happ-narrow-176.log" && grep -q 'already there' "$work/happ-narrow-333.log" \
      && python3 -I "$work/happ-check.py" "$work/happ-narrow-176.json" "$os" >>"$work/happ-narrow-176.log" 2>&1 \
      && grep -q '"px": 333' "$work/happ-narrow-333.json"; then
    pass "an SD from before the agents button gets a wider sd-bar; a width of your own stays"
  else
    fail "sd-bar widening"; sed 's/^/      | /' "$work"/happ-narrow-*.log
  fi
  # Herdr Power Tools (herdr-app/powertools fetches it; stand-ins here): the
  # layout takes git-panel, spaces-sidebar and machine-stats once their mods
  # are in mods/, and gives them back to Herdr's own when they are gone.
  pt="$work/happ-pt"
  mkdir -p "$pt/layouts"
  cp "$happ/layouts/sd.json" "$pt/layouts/sd.json"
  for m in git-panel git-diff spaces-sidebar machine-stats; do
    mkdir -p "$pt/mods/$m" && printf '{}\n' > "$pt/mods/$m/mod.json"
  done
  HERDR_APP_HOME="$pt" python3 -I "$repo/herdr-app/sd-layout" >"$work/happ-pt1.log" 2>&1
  HERDR_APP_HOME="$pt" python3 -I "$repo/herdr-app/sd-layout" >"$work/happ-pt2.log" 2>&1
  python3 -I "$work/happ-check.py" "$pt/layouts/sd.json" "$os" power >"$work/happ-pt3.log" 2>&1
  pt_in=$?
  mv "$pt/mods" "$pt/mods.off"
  HERDR_APP_HOME="$pt" python3 -I "$repo/herdr-app/sd-layout" >"$work/happ-pt4.log" 2>&1
  python3 -I "$work/happ-check.py" "$pt/layouts/sd.json" "$os" >>"$work/happ-pt3.log" 2>&1
  pt_out=$?
  # Without them it says what installs them; with them it says nothing.
  if grep -q 'updated the SD layout' "$work/happ-pt1.log" && grep -q 'already there' "$work/happ-pt2.log" \
      && grep -q 'updated the SD layout' "$work/happ-pt4.log" && [ "$pt_in" -eq 0 ] && [ "$pt_out" -eq 0 ] \
      && ! grep -q 'Power Tools' "$work/happ-pt1.log" "$work/happ-pt2.log" \
      && grep -q 'Power Tools are not installed.*herdr-app/powertools' "$work/happ-pt4.log"; then
    pass "SD layout takes Herdr Power Tools where installed, gives them back, and says what installs them"
  else
    fail "SD layout with Herdr Power Tools"
    sed 's/^/      | /' "$work"/happ-pt[1-4].log 2>/dev/null
  fi
  # install.sh links each mod and theme one by one, so after a pull that
  # brings one, sd-layout (which herdr-app/powertools also runs) names what
  # is not linked and the install.sh that links it; the linked home is quiet.
  # (An unlinked sd-side only greys out Settings > Sidebar > SD cards, but a
  # theme is just absent from the list, which says nothing.)
  if grep -q 'not linked yet: .*mods/sd-side.*themes/sd-pastel.json.*install.sh' "$work/happ-up1.log" \
      && HERDR_APP_HOME="$happ" python3 -I "$repo/herdr-app/sd-layout" >"$work/happ-nl.log" 2>&1 \
      && ! grep -q 'not linked yet' "$work/happ-nl.log"; then
    pass "sd-layout names the Herdr app mods and themes not linked yet, and install.sh"
  else
    fail "sd-layout's not-linked hint"; sed 's/^/      | /' "$work/happ-up1.log" "$work/happ-nl.log" 2>/dev/null
  fi
  if command -v git >/dev/null 2>&1 && git -C "$repo" apply --stat "$repo/herdr-app/powertools.patch" >/dev/null 2>&1; then
    pass "herdr-app/powertools.patch is a readable patch"
  elif command -v git >/dev/null 2>&1; then
    fail "herdr-app/powertools.patch does not parse"
  fi
  # keys.json, keys.macos.json, the Ctrl+b table and the cheatsheet are all
  # generated from one table; a hand edit to any of them is lost on the next
  # run, so the committed files must be what the generator writes now.
  if python3 -I "$repo/herdr-app/gen-keys" --check >"$work/happ-keys.log" 2>&1; then
    pass "herdr-app keys, table.js and cheatsheet match herdr-app/gen-keys"
  else
    fail "herdr-app/gen-keys --check"; sed 's/^/      | /' "$work/happ-keys.log"
  fi
  # Herdr refuses a JSON file that does not parse, and falls back without
  # much of a word: keys.json to its defaults, a mod to not loading at all.
  happ_bad=""
  for f in "$repo"/herdr-app/*.json "$repo"/herdr-app/themes/*.json "$repo"/herdr-app/mods/*/mod.json; do
    python3 -I -m json.tool "$f" >/dev/null 2>&1 || happ_bad="$happ_bad ${f#"$repo"/}"
  done
  if [ -z "$happ_bad" ]; then pass "herdr-app JSON files parse"; else fail "herdr-app JSON does not parse:$happ_bad"; fi
fi
# The mods are ES modules Herdr runs in its own JavaScript engine; node is
# only a syntax check of them, where it is installed.
if ! command -v node >/dev/null 2>&1; then
  echo "   no node: herdr-app mods' JavaScript not checked"
else
  happ_bad=""
  for f in "$repo"/herdr-app/mods/*/*.js; do
    # From stdin as a module: node before 22 reads a bare .js as CommonJS.
    node --input-type=module --check <"$f" >"$work/happ-js.log" 2>&1 || happ_bad="$happ_bad ${f#"$repo"/}"
  done
  if [ -z "$happ_bad" ]; then pass "herdr-app mods' JavaScript parses"; else fail "herdr-app mods do not parse:$happ_bad"; fi
  # sd-side's task lists (task-data.js, pure): its script against a Claude
  # Code config dir — an old finished list (1-2), then the one being worked
  # (3-5), a session found through the parent's pid, an unchanged list, no
  # session — and the rules for where a list starts and what a task shows.
  cc="$work/claude-cc"
  mkdir -p "$cc/sessions" "$cc/tasks/sess-a"
  printf '{"pid":4242,"sessionId":"sess-a"}\n' > "$cc/sessions/4242.json"
  cct() { # id status minute blockedBy
    printf '{\n  "id": "%s",\n  "subject": "Task %s",\n  "activeForm": "Doing %s",\n  "status": "%s",\n  "blockedBy": [%s]\n}\n' \
      "$1" "$1" "$1" "$2" "$4" > "$cc/tasks/sess-a/$1.json"
    touch -t "2001010${3}00" "$cc/tasks/sess-a/$1.json"
  }
  cct 1 completed 1 ""; cct 2 completed 2 ""; cct 3 completed 6 ""; cct 4 in_progress 7 ""; cct 5 pending 5 '"4"'
  if CLAUDE_CONFIG_DIR="$cc" node --input-type=module - "$repo/herdr-app/mods/sd-side/task-data.js" "$$" >"$work/tasks.log" 2>&1 <<'EOF'
import { execFileSync } from "node:child_process";
const m = await import(process.argv[2]);
const bad = [];
const eq = (what, a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) bad.push(`${what}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`); };
const run = (...args) => m.readOutput(execFileSync("/bin/sh", ["-c", m.SCRIPT, "sd-side", ...args], { encoding: "utf8" }));
const r = run("4242", "-", "999999", "-").get("4242");
eq("session", r.sid, "sess-a");
eq("files", r.files.length, 5);
const e = m.nextEntry(null, r);
eq("the list being worked", e.tasks.map((t) => `${t.id}:${t.status}`), ["3:done", "4:active", "5:pending"]);
const byId = new Map(e.tasks.map((t) => [t.id, t]));
eq("states", e.tasks.map((t) => m.stateOf(t, byId, "working")), ["done", "active", "waiting"]);
eq("states, agent waiting", e.tasks.map((t) => m.stateOf(t, byId, "waiting")), ["done", "blocked", "waiting"]);
eq("progress", [m.progress(e.tasks).done, m.progress(e.tasks).current.id], [1, "4"]);
eq("unchanged", run("4242", r.stamp).get("4242").same, true);
eq("no session", run("999999", "-").get("999999").none, true);
// This shell's own pid has no session; one of its children (the sh that
// runs the script) does not either: N, not an error.
eq("a pid with no session", run(process.argv[3], "-").get(process.argv[3]).none, true);
// Where a list starts. t(id, status, mtime).
const t = (id, status, mtime, blockedBy = []) => ({ id: String(id), subject: `Task ${id}`, status, mtime, blockedBy });
const old = [t(1, "done", 10), t(2, "done", 20)];
eq("pending made after all done", m.listStart([...old, t(3, "active", 40), t(4, "pending", 30)]), "3");
eq("one done in the new list", m.listStart([...old, t(3, "done", 50), t(4, "active", 60), t(5, "pending", 30)]), "3");
eq("no pending: the start found before", m.listStart([...old, t(3, "done", 50), t(4, "active", 60)], "3"), "3");
eq("no pending, nothing before: the whole file", m.listStart([...old, t(3, "done", 50), t(4, "active", 60)]), null);
eq("a new list after all done", m.listStart([...old, t(3, "done", 50), t(4, "pending", 70)], "3"), "4");
eq("a task added mid-list starts none", m.listStart([...old, t(3, "done", 50), t(4, "active", 60), t(5, "pending", 80)], "3"), "3");
// Claude Code clearing a finished list: kept, every task done.
const gone = m.nextEntry(e, { sid: "sess-a", stamp: "sess-a.none", files: [] });
eq("cleared list kept as done", gone.tasks.map((x) => x.status), ["done", "done", "done"]);
eq("another session starts afresh", m.nextEntry(e, { sid: "sess-b", stamp: "sess-b.none", files: [] }).tasks, []);
// A new list after a clear, in the same session, numbered from 1 again: the
// old start (3) must not cut it. f(id, status, minute, subject).
const f = (id, status, min, subject = `New ${id}`) => ({ name: `${id}.json`, mtime: min, json: JSON.stringify({ id: String(id), subject, status, blockedBy: [] }) });
const anew = [f(1, "completed", 1), f(2, "completed", 1), f(3, "in_progress", 1), ...[4, 5, 6, 7].map((i) => f(i, "pending", 1))];
const after = m.nextEntry(gone, { sid: "sess-a", stamp: "sess-a.x", files: anew });
eq("a new list after a clear: the whole list", [after.start, m.progress(after.tasks).done, after.tasks.length], [null, 2, 7]);
eq("cleared between two reads: a different task at the start", m.nextEntry(e, { sid: "sess-a", stamp: "sess-a.y", files: anew }).tasks.length, 7);
const more = [f(1, "completed", 1, "Task 1"), f(2, "completed", 2, "Task 2"), f(3, "completed", 6, "Task 3"), f(4, "completed", 8, "Task 4"), f(5, "in_progress", 9, "Task 5")];
eq("the same list moving on keeps its start", m.nextEntry(e, { sid: "sess-a", stamp: "sess-a.z", files: more }).start, "3");
const w = m.windowed(Array.from({ length: 20 }, (_, i) => t(i + 1, i < 12 ? "done" : i === 12 ? "active" : "pending", 1)));
eq("folded past 8", [w.earlier, w.shown.length, w.more], [9, 6, 5]);
if (bad.length) { console.log(bad.join("\n")); process.exit(1); }
EOF
  then
    pass "sd-side task lists: the script finds and reads them, and where a list starts"
  else
    fail "sd-side task lists"; sed 's/^/      | /' "$work/tasks.log"
  fi
  # sd-side's machine tiles, the mod itself run under node with stand-ins
  # for the app's modules (tests/herdr-app; node's module hooks, 20.6+).
  if ! node -e 'process.exit(typeof require("node:module").register === "function" ? 0 : 1)' 2>/dev/null; then
    echo "   node too old for module hooks: sd-side's tiles not checked"
  elif (cd "$repo" && node --import ./tests/herdr-app/register.mjs tests/herdr-app/sd-side-tiles.mjs herdr-app/mods/sd-side) \
    >"$work/tiles.log" 2>&1; then
    pass "sd-side machine tiles: a machine's tile goes to its last space, All only filters"
  else
    fail "sd-side machine tiles"; sed 's/^/      | /' "$work/tiles.log"
  fi
fi

echo "== getdotfiles"
# herdr writes its theme pick into herdr/config.toml, which is the repo's; an
# update to the same lines then leaves conflict markers after --autostash.
# getdotfiles must exit non-zero and name the file and the fix. Played out on
# a throwaway upstream + clone carrying a copy of the script, since it finds
# the repo from its own location.
gd="$work/gd"
mkdir -p "$gd/up/bin" "$gd/up/herdr"
cp "$repo/bin/getdotfiles" "$gd/up/bin/"
printf '[theme]\nname = "catppuccin"\n' > "$gd/up/herdr/config.toml"
gdgit() { git -c user.name=smoke -c user.email=smoke@example.invalid "$@"; }
if gdgit -C "$gd/up" init -q && gdgit -C "$gd/up" add . && gdgit -C "$gd/up" commit -qm a &&
  git clone -q "$gd/up" "$gd/down" && "$gd/down/bin/getdotfiles" >"$gd/clean.log" 2>&1; then
  pass "getdotfiles: a clean pull exits 0"
else
  fail "getdotfiles: a clean pull"; sed 's/^/      | /' "$gd/clean.log"
fi
sed 's/catppuccin/tokyo-night/' "$gd/down/herdr/config.toml" > "$gd/t" && cat "$gd/t" > "$gd/down/herdr/config.toml"
sed 's/catppuccin/terminal/' "$gd/up/herdr/config.toml" > "$gd/t" && cat "$gd/t" > "$gd/up/herdr/config.toml"
gdgit -C "$gd/up" commit -qam b
if (cd "$gd/down" && gdgit config user.name smoke && gdgit config user.email smoke@example.invalid &&
  bin/getdotfiles) >"$gd/conflict.log" 2>&1; then
  fail "getdotfiles exited 0 with herdr/config.toml in conflict"
elif grep -q 'checkout HEAD -- "herdr/config.toml"' "$gd/conflict.log"; then
  pass "getdotfiles: a conflicted herdr/config.toml fails, with the fix printed"
else
  fail "getdotfiles: no fix printed for the conflict"; sed 's/^/      | /' "$gd/conflict.log"
fi
# The Herdr app's mods and themes are linked one by one, so a pull that
# brings a new one must say so (the app greys out what needs a missing mod,
# or drops the layout; a theme is just not listed): only where the app's
# keys.json links into this checkout.
mkdir -p "$gd/up/herdr-app/mods/sd-a" "$gd/up/herdr-app/mods/sd-b" "$gd/up/herdr-app/themes"
printf '{}\n' > "$gd/up/herdr-app/keys.json"
printf '{}\n' > "$gd/up/herdr-app/mods/sd-a/mod.json"
printf '{}\n' > "$gd/up/herdr-app/mods/sd-b/mod.json"
printf '{}\n' > "$gd/up/herdr-app/themes/sd-t.json"
gdgit -C "$gd/up" add . && gdgit -C "$gd/up" commit -qm c
git clone -q "$gd/up" "$gd/app-down"
mkdir -p "$gd/app/mods"
ln -s "$gd/app-down/herdr-app/keys.json" "$gd/app/keys.json"
ln -s "$gd/app-down/herdr-app/mods/sd-a" "$gd/app/mods/sd-a"
if HERDR_APP_HOME="$gd/app" "$gd/app-down/bin/getdotfiles" >"$gd/app.log" 2>&1; then
  fail "getdotfiles exited 0 with a Herdr app mod not linked"; sed 's/^/      | /' "$gd/app.log"
elif grep -q '^    mods/sd-b$' "$gd/app.log" && grep -q '^    themes/sd-t.json$' "$gd/app.log" \
    && grep -q '^    AGENTS.local.md$' "$gd/app.log" \
    && ! grep -q 'mods/sd-a' "$gd/app.log" && grep -q 'install.sh' "$gd/app.log"; then
  ln -s "$gd/app-down/herdr-app/mods/sd-b" "$gd/app/mods/sd-b"
  printf 'read herdr-app/agent-notes.md\n' > "$gd/app/AGENTS.local.md"
  mkdir -p "$gd/app/themes" && ln -s "$gd/app-down/herdr-app/themes/sd-t.json" "$gd/app/themes/sd-t.json"
  if HERDR_APP_HOME="$gd/app" "$gd/app-down/bin/getdotfiles" >"$gd/app2.log" 2>&1; then
    pass "getdotfiles: names Herdr app mods, themes and the notes block not set up yet, quiet once they are"
  else
    fail "getdotfiles: still failing with every Herdr app file linked"; sed 's/^/      | /' "$gd/app2.log"
  fi
else
  fail "getdotfiles: unlinked Herdr app files not named"; sed 's/^/      | /' "$gd/app.log"
fi
# Claude Code loads the repo's mods from settings.json's
# CLAUDE_CODE_PLUGIN_DIRS, so a pull that brings a new mod must say so: only
# where install.sh set Claude Code up for this checkout (statusline.sh links
# here) and the list names a mod at all.
mkdir -p "$gd/up/claude/mods/sd-a/.claude-plugin" "$gd/up/claude/mods/sd-b/.claude-plugin"
printf '#!/bin/sh\n' > "$gd/up/claude/statusline.sh"
printf '{}\n' > "$gd/up/claude/mods/sd-a/.claude-plugin/plugin.json"
printf '{}\n' > "$gd/up/claude/mods/sd-b/.claude-plugin/plugin.json"
gdgit -C "$gd/up" add . && gdgit -C "$gd/up" commit -qm d
git clone -q "$gd/up" "$gd/cc-down"
mkdir -p "$gd/cc"
ln -s "$gd/cc-down/claude/statusline.sh" "$gd/cc/statusline.sh"
printf '{ "env": { "CLAUDE_CODE_PLUGIN_DIRS": "/x:%s/claude/mods/sd-a" } }\n' "$gd/cc-down" > "$gd/cc/settings.json"
if CLAUDE_CONFIG_DIR="$gd/cc" "$gd/cc-down/bin/getdotfiles" >"$gd/cc.log" 2>&1; then
  fail "getdotfiles exited 0 with a Claude Code mod not loaded"; sed 's/^/      | /' "$gd/cc.log"
elif grep -q '^    claude/mods/sd-b$' "$gd/cc.log" && ! grep -q 'claude/mods/sd-a$' "$gd/cc.log" \
    && grep -q 'install.sh' "$gd/cc.log"; then
  printf '{ "env": { "CLAUDE_CODE_PLUGIN_DIRS": "~/x/claude/mods/sd-a:/y/claude/mods/sd-b" } }\n' > "$gd/cc/settings.json"
  if CLAUDE_CONFIG_DIR="$gd/cc" "$gd/cc-down/bin/getdotfiles" >"$gd/cc2.log" 2>&1; then
    pass "getdotfiles: names a Claude Code mod settings.json does not load, quiet once it does"
  else
    fail "getdotfiles: still failing with every Claude Code mod listed"; sed 's/^/      | /' "$gd/cc2.log"
  fi
else
  fail "getdotfiles: unloaded Claude Code mod not named"; sed 's/^/      | /' "$gd/cc.log"
fi

echo "== nvim tour"
# ai/nvim-mcp: install.sh registered the server with the three stand-in
# agents (and kept OpenCode's own server); --remove takes it out of all
# three; a checkout that moved is registered again.
mcp="$repo/ai/nvim-mcp/sd-nvim-mcp"
nt_ok=1
for a in "Claude Code" Codex OpenCode; do
  grep -q "^  + Wrote MCP server sd-nvim for $a" "$work/install1.log" || nt_ok=0
done
python3 -I -c '
import json, sys
home, mcp = sys.argv[1], sys.argv[2]
assert json.load(open(home + "/.claude.json"))["mcpServers"]["sd-nvim"]["command"] == mcp
assert json.load(open(home + "/.codex/stand-in.json"))["sd-nvim"] == mcp
oc = json.load(open(home + "/.config/opencode/opencode.json"))["mcp"]
assert oc["sd-nvim"] == {"type": "local", "command": [mcp], "enabled": True}, oc
assert oc["mine"]["command"] == ["/opt/mine"]
' "$HOME" "$mcp" || nt_ok=0
if [ "$nt_ok" = 1 ]; then
  pass "nvim tour: install.sh registered the MCP server with Claude Code, Codex and OpenCode (theirs kept)"
else
  fail "nvim tour: MCP server not registered as expected"; grep -i 'mcp' "$work/install1.log" | sed 's/^/      | /'
fi
python3 -I -c '
import json, sys
f = sys.argv[1]
d = json.load(open(f))
d["mcpServers"]["sd-nvim"]["command"] = "/old/sd-nvim-mcp"
json.dump(d, open(f, "w"))
' "$HOME/.claude.json"
PATH="$fakebin:$PATH" "$repo/ai/nvim-mcp/install" >"$work/mcp-moved.log" 2>&1
PATH="$fakebin:$PATH" "$repo/ai/nvim-mcp/install" --remove >"$work/mcp-rm.log" 2>&1
if grep -q '^Updated MCP server sd-nvim for Claude Code (was /old/sd-nvim-mcp)' "$work/mcp-moved.log" \
    && grep -q 'for Codex: up to date' "$work/mcp-moved.log" \
    && [ "$(grep -c '^Removed MCP server sd-nvim from' "$work/mcp-rm.log")" = 3 ] \
    && python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1]))["mcp"]; sys.exit(0 if list(d) == ["mine"] else 1)' \
      "$HOME/.config/opencode/opencode.json"; then
  pass "nvim tour: a moved checkout is registered again; --remove takes it out of all three"
else
  fail "nvim tour: re-register / remove"; cat "$work/mcp-moved.log" "$work/mcp-rm.log" | sed 's/^/      | /'
fi

# The server, over stdio, against headless nvims with the repo's tour.lua:
# it picks the one open on the changed files' project, which gets the
# quickfix list, the jumplist laid out with the cursor on change 1 and a
# note per change, and no marks (the person's A / B / C as they were); a
# project with no nvim is refused, with the reason. Before that, the state
# file an older tour left (it set marks and kept the person's) is used up
# once at start: B put back, the tour's A taken away, C (set since, in
# another file) kept.
nv=$(nvim --version 2>/dev/null | sed -n 's/^NVIM v\([0-9]*\)\.\([0-9]*\).*/\1 \2/p')
nv_major=${nv% *} nv_minor=${nv#* }
if [ -z "$nv" ] || { [ "$nv_major" = 0 ] && [ "$nv_minor" -lt 9 ]; }; then
  echo "   no nvim 0.9+: the tour server not checked against nvim"
else
  nt="$work/tour"
  mkdir -p "$nt/proj/rtl" "$nt/other" "$nt/cache"
  printf 'module a;\n  logic x;\n  assign x = 1;\nendmodule\n' > "$nt/proj/rtl/a.sv"
  printf 'module b;\n  logic y;\n  // end\nendmodule\n' > "$nt/proj/rtl/b.sv"
  git -C "$nt/proj" init -q
  mkdir -p "$nt/state/proj/nvim"
  printf '{"id":"1","global":{"A":false,"B":{"file":"%s","row":4,"col":0},"C":{"file":"%s","row":1,"col":0}},"local":{},"ours":{"A":"%s","B":"%s","C":"%s"}}\n' \
    "$nt/proj/rtl/b.sv" "$nt/proj/rtl/b.sv" "$nt/proj/rtl/a.sv" "$nt/proj/rtl/a.sv" "$nt/proj/rtl/a.sv" > "$nt/state/proj/nvim/sd-tour.json"
  nt_nvim() { # DIR SOCKET [EX-COMMAND]
    (cd "$1" && XDG_CACHE_HOME="$nt/cache" XDG_STATE_HOME="$nt/state/${1##*/}" nvim --headless --clean --listen "$2" \
      -c "set rtp^=$repo/nvim" -c 'lua require("somya.core.tour").setup(); require("somya.core.tour").register(true)' \
      ${3:+-c "$3"} </dev/null >/dev/null 2>&1 &)
  }
  nt_nvim "$nt/other" "$nt/o.sock"
  nt_nvim "$nt/proj" "$nt/p.sock" "edit $nt/proj/rtl/a.sv | 2 | mark A | edit $nt/proj/rtl/b.sv | 3 | mark C | 4"
  i=0
  # Up to 10 s: on a loaded machine one nvim once took over 5.
  while [ "$i" -lt 100 ] && [ "$(ls "$nt/cache/sd-nvim" 2>/dev/null | wc -l)" -lt 2 ]; do sleep 0.1; i=$((i + 1)); done
  q() { nvim --server "$nt/$1.sock" --remote-expr "$2" 2>/dev/null; }
  (cd "$nt/proj/rtl" && printf '%s\n' \
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}' \
    '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
    '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"nvim_tour","arguments":{"title":"drive x","changes":[{"file":"a.sv","text":"assign x = 1;","note":"x is driven"},{"file":"b.sv","text":"logic y","line":9,"note":"new y"}]}}}' \
    | XDG_CACHE_HOME="$nt/cache" "$mcp" >"$nt/out.json" 2>"$nt/err.log")
  sleep 0.5
  st=$(q p 'json_encode([getqflist({"title":1}).title, map(getqflist(), {_,v -> v.lnum . " " . v.text}), getpos("'"'"'A")[1], getpos("'"'"'B")[1], getpos("'"'"'C")[1], fnamemodify(bufname(), ":t"), line("."), getjumplist()[1] + 1 < len(getjumplist()[0])])')
  # <leader>il's Trouble mode (plugins/trouble.lua) on the rows the tour wrote:
  # sort key, step and note for each, and no file groups.
  steps=$(q p 'luaeval('"'"'(function(m) local o = {tostring(m.groups)} for _, it in ipairs(vim.fn.getqflist()) do local c = {item = {text = it.text}} o[#o + 1] = m.sort[1]({text = it.text}) .. "|" .. m.formatters.sd_step(c).text .. "|" .. m.formatters.sd_note(c).text end return table.concat(o, ";") end)(dofile(_A).opts.modes.agent_tour)'"'"', "'"$repo"'/nvim/lua/somya/plugins/trouble.lua")')
  (cd "$nt/proj" && printf '%s\n' '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"nvim_tour_clear","arguments":{}}}' \
    | XDG_CACHE_HOME="$nt/cache" "$mcp" >"$nt/clear.json" 2>>"$nt/err.log")
  back=$(q p 'json_encode([getpos("'"'"'A")[1], getpos("'"'"'B")[1], getpos("'"'"'C")[1]])')
  [ -e "$nt/state/proj/nvim/sd-tour.json" ] && back="state file left: $back"
  # An nvim running older tour code (started before a pull) answers with a
  # lower version: the agent is told to have the user restart it.
  q p 'execute("lua require(\"somya.core.tour\").version = 1")' >/dev/null
  (cd "$nt/proj" && printf '%s\n' '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"nvim_tour","arguments":{"open":false,"changes":[{"file":"rtl/a.sv","line":1,"note":"x"}]}}}' \
    | XDG_CACHE_HOME="$nt/cache" "$mcp" >"$nt/stale.json" 2>>"$nt/err.log")
  (cd "$nt" && printf '%s\n' '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"nvim_tour","arguments":{"changes":[{"file":"/etc/hosts","line":1,"note":"x"}]}}}' \
    | XDG_CACHE_HOME="$nt/cache" "$mcp" >"$nt/refused.json" 2>>"$nt/err.log")
  other=$(q o 'getqflist({"title":1}).title')
  for s in o p; do nvim --server "$nt/$s.sock" --remote-send '<Esc>:qa!<CR>' >/dev/null 2>&1; done
  if python3 -I -c '
import json, sys
by = {}
for l in open(sys.argv[1]):
    m = json.loads(l)
    by[m["id"]] = m
assert by[1]["result"]["serverInfo"]["name"] == "sd-nvim" and "nvim_tour" in by[1]["result"]["instructions"]
assert [t["name"] for t in by[2]["result"]["tools"]] == ["nvim_tour", "nvim_tour_clear", "nvim_outline", "nvim_ts_query", "nvim_ts_tree"]
r = by[3]["result"]
text = r["content"][0]["text"]
assert not r["isError"] and "2 changes" in text and "1. rtl/a.sv:3\n" in text and "mark" not in text, r
assert "restart" not in text, "a current nvim was called outdated: " + text
o = json.loads(open(sys.argv[8]).read())["result"]
assert not o["isError"] and "tell the user to restart nvim" in o["content"][0]["text"], o
title, qf, mark_a, mark_b, mark_c, buf, line, more = json.loads(sys.argv[2])
assert title == "Agent: drive x", title
assert qf == ["3 1/2  x is driven", "2 2/2  new y"], qf
assert (mark_a, mark_b, mark_c) == (0, 4, 3), "marks during the tour: %r" % ((mark_a, mark_b, mark_c),)
assert (buf, line, more) == ("a.sv", 3, True), (buf, line, more)
assert sys.argv[3][:1] == "[" and json.loads(sys.argv[3]) == [0, 4, 3], "marks after clear: " + sys.argv[3]
c = json.loads(open(sys.argv[4]).read())["result"]
assert c["content"][0]["text"] == "Tour cleared.", c
f = json.loads(open(sys.argv[5]).read())["result"]
assert f["isError"] and "No Neovim is open on this project" in f["content"][0]["text"], f
assert sys.argv[6] == "", "the other nvim got a list: " + sys.argv[6]
assert sys.argv[7] == "false;1|1/2|x is driven;2|2/2|new y", "the agent_tour Trouble mode: " + sys.argv[7]
' "$nt/out.json" "$st" "$back" "$nt/clear.json" "$nt/refused.json" "$other" "$steps" "$nt/stale.json" >"$nt/check.log" 2>&1; then
    pass "nvim tour: the server picks the project's nvim; quickfix (in step order in Trouble), jumplist, notes, no marks (an old tour's put back); an outdated nvim named"
  else
    fail "nvim tour: the server against nvim"; cat "$nt/check.log" "$nt/err.log" | sed 's/^/      | /'
  fi
fi

# The tree-sitter tools: no nvim open, an nvim of their own per call with
# the parsers of stdpath("data") (here a temp one) and aerial's queries (a
# stand-in for Lua, whose parser nvim ships). SystemVerilog has a query of
# our own; it is checked where SD_TEST_SV_PARSER names a parser (.so) this
# nvim can load (nvim-treesitter builds one; the grammar's ABI 15 needs nvim
# 0.11+).
if [ -n "$nv" ] && { [ "$nv_major" != 0 ] || [ "$nv_minor" -ge 9 ]; }; then
  ts="$work/ts"
  mkdir -p "$ts/data/nvim/lazy/aerial.nvim/queries/lua" "$ts/data/nvim/site/parser" "$ts/proj/lib" "$ts/proj/rtl"
  printf '(function_declaration name: (_) @name (#set! "kind" "Function")) @symbol\n' \
    > "$ts/data/nvim/lazy/aerial.nvim/queries/lua/aerial.scm"
  printf 'local M = {}\n\nfunction M.go(x)\n  return x + 1\nend\n\nlocal function helper() end\n\nreturn M\n' > "$ts/proj/lib/m.lua"
  printf 'plain words\n' > "$ts/proj/notes.txt"
  printf 'module top #(parameter int W = 8) (\n  input logic clk,\n  output logic [W-1:0] q\n);\n  ram u_ram (.clk(clk));\n  always_ff @(posedge clk) begin : seq\n    q <= q + 1;\n  end\n  for (genvar i = 0; i < 2; i++) begin : g_x\n  end\nendmodule\n' > "$ts/proj/rtl/top.sv"
  git -C "$ts/proj" init -q
  sv=0
  if [ -n "${SD_TEST_SV_PARSER:-}" ] && [ -f "$SD_TEST_SV_PARSER" ]; then
    cp "$SD_TEST_SV_PARSER" "$ts/data/nvim/site/parser/systemverilog.so" && sv=1
  fi
  (cd "$ts/proj" && printf '%s\n' \
    '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"nvim_outline","arguments":{"paths":["lib/m.lua"]}}}' \
    '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"nvim_outline","arguments":{"paths":["."],"depth":0}}}' \
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"nvim_ts_query","arguments":{"query":"(function_declaration name: (_) @n) @fn","lang":"lua"}}}' \
    '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"nvim_ts_query","arguments":{"query":"(funktion_declaration) @fn","lang":"lua"}}}' \
    '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"nvim_ts_tree","arguments":{"file":"lib/m.lua","line":3}}}' \
    '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"nvim_outline","arguments":{"paths":["rtl/top.sv"]}}}' \
    | XDG_DATA_HOME="$ts/data" XDG_CACHE_HOME="$ts/cache" "$mcp" >"$ts/out.json" 2>"$ts/err.log")
  if python3 -I -c '
import json, sys
by = {}
for l in open(sys.argv[1]):
    m = json.loads(l)
    by[m["id"]] = m["result"]
def ok(i):
    r = by[i]
    assert not r["isError"], (i, r)
    return r["content"][0]["text"]
t = ok(1)
assert t.splitlines() == ["lib/m.lua (lua, 9 lines)", "L3-5 function M.go  | function M.go(x)", "L7 function helper  | local function helper() end"], t
t = ok(2)
assert "lib/m.lua (lua, 9 lines)" in t and "L3-5 function M.go" in t and "notes.txt" not in t, t
assert "Not outlined:" in t and "not source code" in t, t
t = ok(3)
assert t.startswith("2 matches in 1 file (1 searched, lua):\nlib/m.lua\n  L3-5 @fn function_declaration  function M.go(x)"), t
assert "    L3 @n dot_index_expression  M.go" in t and "L7 @fn function_declaration  local function helper() end" in t, t
r = by[4]
t = r["content"][0]["text"]
assert r["isError"] and "Invalid node type `funktion_declaration` for lua" in t and "function_declaration" in t.split("similar names:")[1], t
t = ok(5)
lines = t.splitlines()
assert lines[0] == "lib/m.lua L3 (lua), inside chunk", lines[0]
assert lines[1] == "function_declaration L3-5" and "  name: dot_index_expression L3" in lines and \
    "    table: identifier L3 \"M\"" in lines and "  \"function\"" in lines, t
r = by[6]
t = r["content"][0]["text"]
if sys.argv[2] == "1":
    assert not r["isError"], t
    want = ["rtl/top.sv (systemverilog, 11 lines)", "L1-11 module top  | module top #(parameter int W = 8) (",
            "  L1 parameter W  | module top #(parameter int W = 8) (", "  L2 port clk  | input logic clk,",
            "  L3 port q  | output logic [W-1:0] q", "  L5 instance u_ram  | ram u_ram (.clk(clk));",
            "  L6-8 always_ff seq  | always_ff @(posedge clk) begin : seq",
            "  L9-10 generate g_x  | for (genvar i = 0; i < 2; i++) begin : g_x"]
    assert t.splitlines() == want, t
else:
    assert t.startswith("rtl/top.sv: No tree-sitter parser for systemverilog is installed."), t
' "$ts/out.json" "$sv" >"$ts/check.log" 2>&1; then
    [ "$sv" = 1 ] && what="Lua and SystemVerilog" || what="Lua (no SystemVerilog parser given)"
    pass "nvim outline / query / tree: an nvim of their own, $what; a bad node type answered with similar names"
  else
    fail "nvim outline / query / tree"; cat "$ts/check.log" "$ts/err.log" | sed 's/^/      | /'
  fi
fi

echo
if [ "$fails" = 0 ]; then
  echo "shell-smoke: all checks passed"
else
  echo "shell-smoke: $fails check(s) failed"
fi
[ "$fails" = 0 ]
