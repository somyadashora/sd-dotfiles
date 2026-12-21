# shellcheck shell=dash
# ──────────────────────────────────────────────────────────────────────────────
#  zsh plugins, shared by every tool installer
#
#  Sourced by install-linux-tools.sh (bash), install-macos-tools.sh (macOS's
#  /bin/bash 3.2) and install-termux-tools.sh (sh — dash on Termux), so this
#  file is POSIX sh plus `local`, which all three have. Assignments after
#  `local` are quoted: dash word-splits them. The caller provides log / ok /
#  warn (lib/report.sh), have, FORCE, OPT_DIR and latest_commit (each installer
#  already has them for its own steps).
#
#  Everything lands in $OPT_DIR (~/.somyadashora/sd-tools), which is the first
#  place zsh/.zshrc looks. A missing plugin only costs its feature: .zshrc
#  sources each one if it is there and carries on if it is not.
# ──────────────────────────────────────────────────────────────────────────────

# Release tags, pinned here once for every platform, the same rule as the
# herdr plugins: a clone of the default branch is whatever it holds today.
# Bump a tag here and every installer follows.
SD_ZSH_AUTOSUGGESTIONS_REF=v0.7.1
SD_ZSH_SYNTAX_HIGHLIGHTING_REF=0.8.0

# zsh-abbrev-alias: the abbrev-alias entries in shell/aliases.sh expand in
# place on space (the zsh original that bash-abbrev-alias ports). Two files —
# the plugin puts src/ on fpath and autoloads src/abbrev-alias — fetched raw at
# the newest commit and recorded in a marker, exactly like bash-abbrev-alias
# and fzf-git.sh. Both are downloaded before either is moved into place, so a
# failed download never leaves a plugin that sources a missing function.
sd_install_zsh_abbrev_alias() {
  local sha sha7 marker dir tmp f
  sha=$(latest_commit momo-lab/zsh-abbrev-alias master)
  [ -n "$sha" ] || { warn "Could not resolve zsh-abbrev-alias commit; skipping."; return 0; }
  sha7=$(printf '%.7s' "$sha")
  dir="$OPT_DIR/zsh-abbrev-alias"
  marker="$OPT_DIR/.versions/zsh-abbrev-alias"
  if [ "$FORCE" != 1 ] && [ -f "$marker" ] && [ "$(cat "$marker")" = "$sha" ] \
      && [ -f "$dir/abbrev-alias.plugin.zsh" ] && [ -f "$dir/src/abbrev-alias" ]; then
    ok "zsh-abbrev-alias is current (${sha7})."
    return 0
  fi
  log "Installing zsh-abbrev-alias (${sha7})"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/sd-zsh-abbrev.XXXXXX") || return 1
  mkdir -p "$tmp/src"
  for f in abbrev-alias.plugin.zsh src/abbrev-alias; do
    if ! curl -fsSL -o "$tmp/$f" "https://raw.githubusercontent.com/momo-lab/zsh-abbrev-alias/${sha}/$f"; then
      warn "Download failed for zsh-abbrev-alias ($f); skipping."
      rm -rf "$tmp"
      return 0
    fi
  done
  mkdir -p "$dir/src" "$OPT_DIR/.versions"
  mv "$tmp/src/abbrev-alias" "$dir/src/abbrev-alias"
  mv "$tmp/abbrev-alias.plugin.zsh" "$dir/abbrev-alias.plugin.zsh"
  rm -rf "$tmp"
  # The version replaced, for lib/report.sh's "(was …)".
  # shellcheck disable=SC2034  # read by ok (lib/report.sh)
  [ -f "$marker" ] && RP_WAS=$(cut -c1-7 "$marker")
  printf '%s\n' "$sha" > "$marker"
  ok "Installed zsh-abbrev-alias (${sha7})."
}

# sd_install_zsh_plugin REPO REF NAME — shallow clone of REPO at tag REF into
# $OPT_DIR/NAME, which must then hold NAME.zsh (the file .zshrc sources). A
# clone, not raw files, because zsh-syntax-highlighting loads a whole tree
# (highlighters/*) beside its entry file. Cloned into a temp dir first, so a
# failed clone keeps whatever version was there.
sd_install_zsh_plugin() {
  local repo="$1" ref="$2" name="$3" dest marker tmp
  dest="$OPT_DIR/$name"
  marker="$OPT_DIR/.versions/$name"
  if [ "$FORCE" != 1 ] && [ -f "$marker" ] && [ "$(cat "$marker")" = "$ref" ] \
      && [ -f "$dest/$name.zsh" ]; then
    ok "${name} is current (${ref})."
    return 0
  fi
  have git || { warn "git not found; skipping ${name}."; return 0; }
  log "Installing ${name} (${ref})"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/sd-zsh-plugin.XXXXXX") || return 1
  if ! git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$ref" \
      "https://github.com/${repo}" "$tmp/$name" </dev/null; then
    warn "Could not clone ${repo} at ${ref}; skipping ${name}."
    rm -rf "$tmp"
    return 0
  fi
  if [ ! -f "$tmp/$name/$name.zsh" ]; then
    warn "${repo} at ${ref} has no ${name}.zsh; skipping ${name}."
    rm -rf "$tmp"
    return 0
  fi
  mkdir -p "$OPT_DIR/.versions"
  rm -rf "$dest"
  mv "$tmp/$name" "$dest"
  rm -rf "$tmp"
  # shellcheck disable=SC2034  # read by ok (lib/report.sh)
  [ -f "$marker" ] && RP_WAS=$(cat "$marker")
  printf '%s\n' "$ref" > "$marker"
  ok "Installed ${name} (${ref})."
}

# sd_install_zsh_plugins --all | --abbrev-only — the whole set, or only
# abbrev-alias: macOS passes --abbrev-only, because Homebrew provides the other
# two (installers/Brewfile) and .zshrc finds them under $HOMEBREW_PREFIX/share.
sd_install_zsh_plugins() {
  sd_install_zsh_abbrev_alias
  [ "${1:-}" = --abbrev-only ] && return 0
  sd_install_zsh_plugin zsh-users/zsh-autosuggestions \
    "$SD_ZSH_AUTOSUGGESTIONS_REF" zsh-autosuggestions
  sd_install_zsh_plugin zsh-users/zsh-syntax-highlighting \
    "$SD_ZSH_SYNTAX_HIGHLIGHTING_REF" zsh-syntax-highlighting
}
