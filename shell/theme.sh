# shellcheck shell=bash disable=SC2154  # roles + tokens are set by the sourcing shell
# ──────────────────────────────────────────────────────────────────────────────
#  Prompt color schemes — shared by bash and zsh
#
#  Sourced by bash/.bash_prompt and zsh/.zsh_prompt (interactive shells only).
#  Holds DATA and shell-neutral logic only: the seven palettes for the sd /
#  minimal prompts and for the tc prompt, the TypeCraft glyphs, and the two
#  helpers that make bat and fzf follow the active scheme. Nothing here knows
#  how a prompt escapes a color — each shell's prompt file defines one
#  function, __sd_color_escape, and the wrappers at the bottom do the rest, so
#  a palette is written once and both shells draw byte-identical colors
#  (tests/render-prompts.*).
#
#  Written to the subset bash and zsh share: no arrays, no `local path`
#  (zsh ties it to PATH), substring offsets spelled ${v:$i:1}.
# ──────────────────────────────────────────────────────────────────────────────

# Follow the prompt scheme in bat too (BAT_THEME) — syntax colors in bat,
# the fzf Ctrl+T / fzf-git previews, and delta (which falls back to
# BAT_THEME) track whichever scheme is active. The named schemes map to
# matching .tmTheme files installed by install-linux-tools.sh
# (install_bat_themes) into bat's config dir; if a file is missing — or for
# `default` — we use `ansi`, the bat built-in that follows the terminal
# palette. monokai-pro has no free tmTheme port (Monokai Pro is
# proprietary), so it maps to the built-in "Monokai Extended".
# Called from __sd_set_scheme and __tc_set_scheme, so all three prompts
# (sd / tc / minimal) keep BAT_THEME in step, in bash and zsh alike.
__sd_apply_bat_theme() {
  local dir="${BAT_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/bat}/themes" theme=""
  case "$1" in
    catppuccin)  theme="Catppuccin Mocha" ;;
    monokai-pro) export BAT_THEME="Monokai Extended"; return ;;
    tokyonight)  theme="tokyonight_storm" ;;
    material)    theme="base16-material-palenight" ;;
    kanagawa)    theme="Kanagawa" ;;
    cyberdream)  theme="cyberdream" ;;
    *)           export BAT_THEME="ansi"; return ;;
  esac
  if [[ -f "$dir/$theme.tmTheme" ]]; then
    export BAT_THEME="$theme"
  else
    export BAT_THEME="ansi"
  fi
}

# Follow the prompt scheme in fzf's chrome too: recompose FZF_DEFAULT_OPTS
# from the layout half defined in fzf/fzf.sh plus a per-scheme color
# block (bg/selection-pill from the scheme's editor bg, its purple as the
# prompt/pointer/label accent, orange match highlight, green marker — the
# same role mapping as the mocha block in fzf.sh). Fallbacks: if
# fzf.sh wasn't sourced there is no layout half, so FZF_DEFAULT_OPTS is
# left exactly as-is; default/catppuccin/unknown schemes reuse fzf.sh's
# mocha block. Costs nothing per prompt — this runs only on scheme switch,
# and fzf reads the env var at launch.
__sd_apply_fzf_colors() {
  [[ -n "${__sd_fzf_layout_opts:-}" && -n "${__sd_fzf_colors_default:-}" ]] || return 0
  local colors
  case "$1" in
    monokai-pro) colors="
  --color=bg:#2d2a2e,bg+:#403e41,gutter:#2d2a2e
  --color=fg:#fcfcfa,fg+:#fcfcfa,hl:#fc9867,hl+:#fc9867
  --color=prompt:#ab9df2,pointer:#ab9df2,marker:#a9dc76
  --color=info:#939293,spinner:#ff6188,header:#78dce8
  --color=border:#5b595c,label:#ab9df2
" ;;
    tokyonight) colors="
  --color=bg:#24283b,bg+:#292e42,gutter:#24283b
  --color=fg:#c0caf5,fg+:#c0caf5,hl:#ff9e64,hl+:#ff9e64
  --color=prompt:#bb9af7,pointer:#bb9af7,marker:#9ece6a
  --color=info:#565f89,spinner:#f7768e,header:#7dcfff
  --color=border:#3b4261,label:#bb9af7
" ;;
    material) colors="
  --color=bg:#0f111a,bg+:#232637,gutter:#0f111a
  --color=fg:#8f93a2,fg+:#eeffff,hl:#f78c6c,hl+:#f78c6c
  --color=prompt:#c792ea,pointer:#c792ea,marker:#c3e88d
  --color=info:#717cb4,spinner:#89ddff,header:#89ddff
  --color=border:#3b3f51,label:#c792ea
" ;;
    kanagawa) colors="
  --color=bg:#1f1f28,bg+:#2a2a37,gutter:#1f1f28
  --color=fg:#dcd7ba,fg+:#dcd7ba,hl:#ffa066,hl+:#ffa066
  --color=prompt:#957fb8,pointer:#957fb8,marker:#98bb6c
  --color=info:#727169,spinner:#d27e99,header:#7aa89f
  --color=border:#54546d,label:#957fb8
" ;;
    cyberdream) colors="
  --color=bg:#16181a,bg+:#3c4048,gutter:#16181a
  --color=fg:#ffffff,fg+:#ffffff,hl:#ffbd5e,hl+:#ffbd5e
  --color=prompt:#bd5eff,pointer:#bd5eff,marker:#5eff6c
  --color=info:#7b8496,spinner:#ff5ea0,header:#5ef1ff
  --color=border:#3c4048,label:#bd5eff
" ;;
    *) colors=$__sd_fzf_colors_default ;;
  esac
  export FZF_DEFAULT_OPTS="${__sd_fzf_layout_opts}
${colors}"
}

# prompt-sd / prompt-minimal palette. Select a scheme; returns 1 (colors
# untouched) on unknown names. `default` uses 256-color codes for maximum terminal compatibility;
# the named schemes mirror the nvim colorschemes in truecolor (same palettes
# as prompt-tc, minus the pills — this prompt is plain text). Roles:
#   user host path · clean dirty (git base) · staged+ mod* untr? ahead^
#   behindv · ok/err prompt marker.
# Colors are stored as bare SGR parameters (__sd_sgr_*, e.g. "38;2;R;G;B");
# __sd_wrap_colors (bottom of this file) turns them into the shell's escape
# form (__sd_c_*: \[\e[…m\] in bash, %{…%} in zsh).
__sd_set_scheme() {
  local rgb=""
  case "$1" in
    default)
      __sd_sgr_user='38;5;39'   __sd_sgr_host='38;5;75'
      __sd_sgr_path='38;5;141'  __sd_sgr_clean='38;5;82'
      __sd_sgr_dirty='38;5;73'  __sd_sgr_staged='38;5;76'
      __sd_sgr_mod='38;5;196'   __sd_sgr_untr='38;5;215'
      __sd_sgr_ahead='38;5;45'  __sd_sgr_behind='38;5;201'
      __sd_sgr_ok='38;5;70'     __sd_sgr_err='38;5;196'
      ;;
    # order: user host path clean dirty staged mod untr ahead behind
    catppuccin)  rgb="203;166;247 137;180;250 166;227;161 245;194;231 148;226;213 166;227;161 243;139;168 250;179;135 137;220;235 203;166;247" ;;
    monokai-pro) rgb="171;157;242 120;220;232 169;220;118 255;216;102 98;167;176 169;220;118 255;97;136 252;152;103 255;216;102 171;157;242" ;;
    tokyonight)  rgb="187;154;247 122;162;247 158;206;106 115;218;202 86;95;137 158;206;106 247;118;142 255;158;100 125;207;255 187;154;247" ;;
    material)    rgb="199;146;234 130;170;255 195;232;141 137;221;255 94;147;145 195;232;141 240;113;120 247;140;108 137;221;255 199;146;234" ;;
    kanagawa)    rgb="149;127;184 127;180;202 152;187;108 230;195;132 122;168;159 152;187;108 255;93;98 255;160;102 126;156;216 149;127;184" ;;
    cyberdream)  rgb="189;94;255 94;161;255 94;255;108 255;94;160 72;176;186 94;255;108 255;110;94 255;189;94 94;241;255 189;94;255" ;;
    *)
      return 1
      ;;
  esac
  if [[ -n "$rgb" ]]; then
    # read, not an array: `a=($rgb)` does not word-split in zsh, and zsh
    # arrays start at 1 — read splits identically in both shells.
    local u h p c d s m n ah be
    read -r u h p c d s m n ah be <<< "$rgb"
    __sd_sgr_user="38;2;$u"    __sd_sgr_host="38;2;$h"
    __sd_sgr_path="38;2;$p"    __sd_sgr_clean="38;2;$c"
    __sd_sgr_dirty="38;2;$d"   __sd_sgr_staged="38;2;$s"
    __sd_sgr_mod="38;2;$m"     __sd_sgr_untr="38;2;$n"
    __sd_sgr_ahead="38;2;$ah"  __sd_sgr_behind="38;2;$be"
    __sd_sgr_ok=$__sd_sgr_staged  __sd_sgr_err=$__sd_sgr_mod
  fi
  __sd_scheme=$1
  # Exported for programs started from this shell that draw in the same
  # palettes: Claude Code's status line (claude/statusline.sh).
  export SD_PROMPT_SCHEME=$1
  __sd_wrap_colors            # per shell: SGR params -> prompt escapes
  __sd_apply_bat_theme "$1"
  __sd_apply_fzf_colors "$1"
}

# Color roles (names come from the catppuccin-flavored default; other schemes
# fill the same roles with their own hues):
#   bg_s0/fg_s0  first pill  (user + time)      bg_s1/fg_s1  second pill (dir + git)
#   mauve  user text + v behind      blue   host text
#   green  dir + staged + ok ❯       pink   git clean text
#   teal   git dirty base            sky    ^ ahead flag + history number
#   peach  ? untracked flag          red    * modified + err ❯
#   gray   time text + the @ in user@host
#
# NOTE: every comment MUST have a space before # — the shells parse
#       VAR='val'#word as setting VAR to 'val'# and then running `word`.

# prompt-tc palette. Select a scheme; returns 1 (leaving colors untouched) on
# unknown names. Stored as bare SGR parameters (__tc_sgr_*); __tc_wrap_colors
# (bottom of this file) makes the escaped __tc_bg_*/__tc_fg_* forms.
__tc_set_scheme() {
  case "$1" in
    default)
      # Near-black mocha pills (crust/mantle) + pastel accents dimmed ~70%
      # toward base so nothing glows. Color is a whisper.
      __tc_sgr_bg_s0='48;2;17;17;27'         # crust  #11111b
      __tc_sgr_bg_s1='48;2;24;24;37'         # mantle #181825
      __tc_sgr_fg_s0='38;2;17;17;27'
      __tc_sgr_fg_s1='38;2;24;24;37'
      __tc_sgr_fg_mauve='38;2;151;125;187'   # dim mauve #977dbb
      __tc_sgr_fg_blue='38;2;105;135;189'    # dim blue  #6987bd
      __tc_sgr_fg_green='38;2;125;168;126'   # dim green #7da87e
      __tc_sgr_fg_pink='38;2;180;145;176'    # dim pink  #b491b0
      __tc_sgr_fg_teal='38;2;113;167;163'    # dim teal  #71a7a3
      __tc_sgr_fg_sky='38;2;105;163;178'     # dim sky   #69a3b2
      __tc_sgr_fg_peach='38;2;184;134;108'   # dim peach #b8866c
      __tc_sgr_fg_red='38;2;179;106;132'     # dim red   #b36a84
      __tc_sgr_fg_gray='38;2;127;132;156'    # overlay1  #7f849c
      ;;
    catppuccin)
      # Full catppuccin mocha, as in nvim's catppuccin colorscheme: surface
      # pills with the undimmed pastel accents. Brighter than default.
      __tc_sgr_bg_s0='48;2;49;50;68'         # surface0 #313244
      __tc_sgr_bg_s1='48;2;69;71;90'         # surface1 #45475a
      __tc_sgr_fg_s0='38;2;49;50;68'
      __tc_sgr_fg_s1='38;2;69;71;90'
      __tc_sgr_fg_mauve='38;2;203;166;247'   # mauve #cba6f7
      __tc_sgr_fg_blue='38;2;137;180;250'    # blue  #89b4fa
      __tc_sgr_fg_green='38;2;166;227;161'   # green #a6e3a1
      __tc_sgr_fg_pink='38;2;245;194;231'    # pink  #f5c2e7
      __tc_sgr_fg_teal='38;2;148;226;213'    # teal  #94e2d5
      __tc_sgr_fg_sky='38;2;137;220;235'     # sky   #89dceb
      __tc_sgr_fg_peach='38;2;250;179;135'   # peach #fab387
      __tc_sgr_fg_red='38;2;243;139;168'     # red   #f38ba8
      __tc_sgr_fg_gray='38;2;166;173;200'    # subtext0 #a6adc8
      ;;
    monokai-pro)
      # Monokai Pro (classic filter), as in nvim's monokai-pro colorscheme:
      # charcoal pills, purple/blue identity, yellow clean, orange untracked.
      __tc_sgr_bg_s0='48;2;34;31;34'         # #221f22
      __tc_sgr_bg_s1='48;2;45;42;46'         # #2d2a2e
      __tc_sgr_fg_s0='38;2;34;31;34'
      __tc_sgr_fg_s1='38;2;45;42;46'
      __tc_sgr_fg_mauve='38;2;171;157;242'   # purple #ab9df2 — user + v behind
      __tc_sgr_fg_blue='38;2;120;220;232'    # blue   #78dce8 — host
      __tc_sgr_fg_green='38;2;169;220;118'   # green  #a9dc76 — dir/staged/ok ❯
      __tc_sgr_fg_pink='38;2;255;216;102'    # yellow #ffd866 — git clean
      __tc_sgr_fg_teal='38;2;98;167;176'     # dim blue #62a7b0 — git dirty base
                                                 # (blue dimmed 70% toward bg, so
                                                 # branch ≠ bright host blue)
      __tc_sgr_fg_sky='38;2;255;216;102'     # yellow #ffd866 — ^ ahead
      __tc_sgr_fg_peach='38;2;252;152;103'   # orange #fc9867 — ? untracked
      __tc_sgr_fg_red='38;2;255;97;136'      # red    #ff6188 — * modified/err ❯
      __tc_sgr_fg_gray='38;2;147;146;147'    # gray   #939293 — time + @
      ;;
    tokyonight)
      # Tokyonight (storm/night), as in nvim's tokyonight colorscheme: navy
      # pills, the classic blue/cyan family, comment-blue-gray dirty base.
      __tc_sgr_bg_s0='48;2;22;22;30'         # bg_dark #16161e
      __tc_sgr_bg_s1='48;2;36;40;59'         # storm bg #24283b
      __tc_sgr_fg_s0='38;2;22;22;30'
      __tc_sgr_fg_s1='38;2;36;40;59'
      __tc_sgr_fg_mauve='38;2;187;154;247'   # purple #bb9af7 — user + v behind
      __tc_sgr_fg_blue='38;2;122;162;247'    # blue   #7aa2f7 — host
      __tc_sgr_fg_green='38;2;158;206;106'   # green  #9ece6a — dir/staged/ok ❯
      __tc_sgr_fg_pink='38;2;115;218;202'    # teal   #73daca — git clean
      __tc_sgr_fg_teal='38;2;86;95;137'      # comment #565f89 — git dirty base
      __tc_sgr_fg_sky='38;2;125;207;255'     # cyan   #7dcfff — ^ ahead
      __tc_sgr_fg_peach='38;2;255;158;100'   # orange #ff9e64 — ? untracked
      __tc_sgr_fg_red='38;2;247;118;142'     # red    #f7768e — * modified/err ❯
      __tc_sgr_fg_gray='38;2;115;122;162'    # fg_gutter-ish #737aa2 — time + @
      ;;
    material)
      # Material (deep ocean), as in nvim's material colorscheme: blue-black
      # pills, the material accent set, dimmed material-teal dirty base.
      __tc_sgr_bg_s0='48;2;9;11;16'          # darker #090b10
      __tc_sgr_bg_s1='48;2;26;28;37'         # panel  #1a1c25
      __tc_sgr_fg_s0='38;2;9;11;16'
      __tc_sgr_fg_s1='38;2;26;28;37'
      __tc_sgr_fg_mauve='38;2;199;146;234'   # purple #c792ea — user + v behind
      __tc_sgr_fg_blue='38;2;130;170;255'    # blue   #82aaff — host
      __tc_sgr_fg_green='38;2;195;232;141'   # green  #c3e88d — dir/staged/ok ❯
      __tc_sgr_fg_pink='38;2;137;221;255'    # cyan   #89ddff — git clean
      __tc_sgr_fg_teal='38;2;94;147;145'     # dim teal #5e9391 — git dirty base
      __tc_sgr_fg_sky='38;2;137;221;255'     # cyan   #89ddff — ^ ahead
      __tc_sgr_fg_peach='38;2;247;140;108'   # orange #f78c6c — ? untracked
      __tc_sgr_fg_red='38;2;240;113;120'     # red    #f07178 — * modified/err ❯
      __tc_sgr_fg_gray='38;2;113;124;180'    # gray   #717cb4 — time + @
      ;;
    kanagawa)
      # Kanagawa (wave), as in nvim's kanagawa colorscheme: sumi-ink pills,
      # muted zen accents — the calmest of the bright schemes.
      __tc_sgr_bg_s0='48;2;22;22;29'         # sumiInk0 #16161d
      __tc_sgr_bg_s1='48;2;42;42;55'         # sumiInk4 #2a2a37
      __tc_sgr_fg_s0='38;2;22;22;29'
      __tc_sgr_fg_s1='38;2;42;42;55'
      __tc_sgr_fg_mauve='38;2;149;127;184'   # oniViolet #957fb8 — user + v behind
      __tc_sgr_fg_blue='38;2;127;180;202'    # springBlue #7fb4ca — host
      __tc_sgr_fg_green='38;2;152;187;108'   # springGreen #98bb6c — dir/staged/ok
      __tc_sgr_fg_pink='38;2;230;195;132'    # carpYellow #e6c384 — git clean
      __tc_sgr_fg_teal='38;2;122;168;159'    # waveAqua2 #7aa89f — git dirty base
      __tc_sgr_fg_sky='38;2;126;156;216'     # crystalBlue #7e9cd8 — ^ ahead
      __tc_sgr_fg_peach='38;2;255;160;102'   # surimiOrange #ffa066 — ? untracked
      __tc_sgr_fg_red='38;2;255;93;98'       # peachRed #ff5d62 — * modified/err ❯
      __tc_sgr_fg_gray='38;2;114;113;105'    # fujiGray #727169 — time + @
      ;;
    cyberdream)
      # Cyberdream, as in nvim's cyberdream colorscheme: neon accents on
      # near-black — the loud one, for when you want the prompt to glow.
      __tc_sgr_bg_s0='48;2;22;24;26'         # bg #16181a
      __tc_sgr_bg_s1='48;2;30;33;36'         # bg_alt #1e2124
      __tc_sgr_fg_s0='38;2;22;24;26'
      __tc_sgr_fg_s1='38;2;30;33;36'
      __tc_sgr_fg_mauve='38;2;189;94;255'    # purple #bd5eff — user + v behind
      __tc_sgr_fg_blue='38;2;94;161;255'     # blue   #5ea1ff — host
      __tc_sgr_fg_green='38;2;94;255;108'    # green  #5eff6c — dir/staged/ok ❯
      __tc_sgr_fg_pink='38;2;255;94;160'     # pink   #ff5ea0 — git clean
      __tc_sgr_fg_teal='38;2;72;176;186'     # dim cyan #48b0ba — git dirty base
      __tc_sgr_fg_sky='38;2;94;241;255'      # cyan   #5ef1ff — ^ ahead
      __tc_sgr_fg_peach='38;2;255;189;94'    # orange #ffbd5e — ? untracked
      __tc_sgr_fg_red='38;2;255;110;94'      # red    #ff6e5e — * modified/err ❯
      __tc_sgr_fg_gray='38;2;123;132;150'    # grey   #7b8496 — time + @
      ;;
    *)
      return 1
      ;;
  esac
  __tc_scheme=$1
  export SD_PROMPT_SCHEME=$1  # see __sd_set_scheme
  __tc_wrap_colors            # per shell: SGR params -> prompt escapes
  # Keep bat/delta syntax colors and the fzf chrome in step with the scheme.
  __sd_apply_bat_theme "$1"
  __sd_apply_fzf_colors "$1"
}

# Nerd Font glyphs — stored via $'\uNNNN' so they survive file encoding
#   U+E0B6  rounded left cap  — opens each line's capsule
#   U+E0B0  filled right arrow — inner segment separator
#   U+E0B4  rounded right cap  — closes the capsule
#   U+E0A0  git branch icon · U+F007 user · U+F07B folder · U+F017 clock
#   U+F1DA  history (clock with back-arrow) · U+F120 terminal (the shell's name)
__tc_ARR=$''
__tc_CAP_R=$''
__tc_GIT=$''
__tc_CAP_L=$''
__tc_USR=$''
__tc_DIR=$''
__tc_CLK=$''
__tc_HIS=$''
__tc_SH=$''
# prompt-maximus adds (fa-*: Font Awesome 4, nf-linux-*: Font Logos — both in
# every Nerd Font since v2, so no v3-only glyph can draw as a box):
#   U+F2DB  fa-microchip (arch) · U+F013 fa-cog (kernel)
#   U+F302 apple · U+F31A tux (any other Linux) · U+F31B ubuntu · U+F306 debian
#   U+F30A fedora · U+F304 centos · U+F316 redhat (also Rocky / Alma) · U+F314
#   opensuse (also SLES) · U+F303 arch · U+F300 alpine · U+F30E mint · U+F30D
#   gentoo · U+F312 manjaro · U+F313 nixos · U+F315 raspberry pi · U+F30C
#   freebsd · U+F17B fa-android (Termux)
__tc_CHIP=$''
__tc_COG=$''
__tc_OS_APPLE=$''
__tc_OS_TUX=$''
__tc_OS_UBUNTU=$''
__tc_OS_DEBIAN=$''
__tc_OS_FEDORA=$''
__tc_OS_CENTOS=$''
__tc_OS_REDHAT=$''
__tc_OS_SUSE=$''
__tc_OS_ARCH=$''
__tc_OS_ALPINE=$''
__tc_OS_MINT=$''
__tc_OS_GENTOO=$''
__tc_OS_MANJARO=$''
__tc_OS_NIXOS=$''
__tc_OS_RPI=$''
__tc_OS_FREEBSD=$''
__tc_OS_ANDROID=$''

# ── escaping the palettes for a prompt ───────────────────────────────────────
# The shell's prompt file defines __sd_color_escape: given SGR parameters in
# $1 it leaves that shell's zero-width prompt form in __sd_color_escape_value
# (bash: \[\e[…m\], zsh: %{<ESC>[…m%}). Everything below is built from it, so
# the palettes above are the only place a color is written down.
__sd_wrap_roles() {  # <from-prefix> <to-prefix> <role>...
  local from=$1 to=$2 r v
  shift 2
  for r in "$@"; do
    eval "v=\${${from}${r}}"
    __sd_color_escape "$v"
    eval "${to}${r}=\$__sd_color_escape_value"
  done
}

__sd_wrap_colors() {
  __sd_wrap_roles __sd_sgr_ __sd_c_ \
    user host path clean dirty staged mod untr ahead behind ok err
}

__tc_wrap_colors() {
  __sd_wrap_roles __tc_sgr_ __tc_ \
    bg_s0 bg_s1 fg_s0 fg_s1 fg_mauve fg_blue fg_green fg_pink fg_teal \
    fg_sky fg_peach fg_red fg_gray
}

# Reset / bold, the two fixed attributes the layouts use.
__sd_init_fixed_colors() {
  __sd_color_escape 0; __sd_c_reset=$__sd_color_escape_value __tc_R=$__sd_color_escape_value
  __sd_color_escape 1; __tc_B=$__sd_color_escape_value
}
