-- ============================================================================
-- REX CHEATSHEET (prefix = Ctrl+Space or Ctrl+b -- both work everywhere)
-- ============================================================================
-- Rex is the terminal + multiplexer (tabs, splits, sessions in Rex's own
-- server). Same keys as tmux and herdr wherever Rex has the concept, so there
-- is one muscle memory. Rex's own Cmd shortcuts (Cmd+T, Cmd+D, ...) all stay.
-- Like tmux, Rex owns both prefixes: Ctrl+b Ctrl+b sends a literal Ctrl+b
-- (a tmux or herdr running INSIDE a Rex pane, readline's back-one-char) and
-- Ctrl+b Ctrl+Space sends Ctrl+Space (nvim-cmp's manual completion).
-- After a prefix Rex pops up a pill of the keys that can follow: that is the
-- "prefix is waiting" sign (tmux turns its session pill red instead). Esc
-- cancels the prefix. The pill is a Rex setting that "SD: Apply dotfiles
-- settings" turns on (HELP / CONFIG below).
--
-- TABS (tmux windows):
--   Ctrl+b + c              - New tab
--   Ctrl+b + n / p          - Next / previous tab
--   Ctrl+b + j / k          - Next / previous tab (tmux muscle memory)
--   Ctrl+b + [1-9]          - Jump to tab N
--   Ctrl+b + ,              - Rename tab
--   Ctrl+b + &              - Close tab (Ctrl+b + Shift+x does the same)
--
-- PANES (splits):
--   Ctrl+b + |              - Split side by side
--   Ctrl+b + -              - Split stacked
--   Alt + h/j/k/l           - Focus pane left/down/up/right (no prefix). In an
--                             nvim pane, moves between nvim's splits first and
--                             crosses into the next Rex pane at nvim's edge
--   Ctrl+b + arrows         - Focus pane, never into nvim (tmux's own default)
--   Ctrl+b + Tab            - Next pane (Ctrl+b + Shift+Tab backwards)
--   Ctrl+b + ;              - Back to the pane you were in before (tmux's
--                             last-pane). Crosses tabs and sessions; press
--                             again to keep going back
--   Ctrl+b + Shift+h/j/k/l  - Move the focused pane in that direction
--   Ctrl+b + !              - Break the pane out into a tab of its own
--   Ctrl+b + x              - Close pane
--   Ctrl+b + z              - Zoom / unzoom pane
--   Ctrl+b + Shift+r        - Resize mode: arrows or h/j/k/l resize (with
--                             Shift: bigger steps), = evens them out,
--                             Enter / q / Esc leave
--   Ctrl+b + Shift+p        - Rename pane
--
-- SESSIONS (Rex's sessions are herdr's workspaces: a project holding tabs):
--   Ctrl+b + w              - Session picker
--   Ctrl+b + f              - fzf over this session's tabs, with a live
--                             preview of each; Enter goes there (tmux-fzf /
--                             herdr-navigator). Ctrl+/ hides the preview
--   Cmd+P                   - Go to anything: one fuzzy list of every
--                             session, tab, pane and agent (Rex's own)
--   Ctrl+b + Alt+b          - Jump back to where you were (same as ;)
--   Ctrl+b + ( / )          - Previous / next session
--   Ctrl+b + Shift+n        - New session
--   Ctrl+b + $              - Rename session (Ctrl+b + Shift+w does the same)
--   Ctrl+b + Shift+d        - Close session
--   No detach key: Rex's server keeps every session, so quitting and
--   reopening the app brings them all back as they were.
--   rex ls                  - List sessions from the shell
--
-- AGENTS (Rex shows each agent's state, like herdr's sidebar):
--   Ctrl+b + a              - Show Activity (Cmd+. too): every agent and
--                             program, and whether it is working, blocked,
--                             done or failed. Lists only programs that
--                             report their status to Rex
--   Ctrl+b + b              - Toggle the sidebar (Ctrl+b + Shift+s too,
--                             mirroring tmux's status-line toggle)
--
-- SCROLLBACK / COPY:
--   Ctrl+b + [              - Copy mode (vi keys, Rex's own)
--     v / V / Ctrl+v        -   start selecting (V: lines, Ctrl+v: block)
--     hjkl w b e 0 $ g G    -   move (Ctrl+u / Ctrl+d: half page)
--     y / Enter             -   copy and leave;  q / Esc: leave, no copy
--   Ctrl+b + ]              - Paste the clipboard
--   Ctrl+b + e              - Open this pane's scrollback in $EDITOR
--   Cmd+F                   - Find in the scrollback
--
-- POPUPS (float over the layout, close on exit):
--   Ctrl+b + Shift+t        - Scratch shell (tmux's Ctrl+b + T)
--   Ctrl+b + Alt+g          - lazygit
--   Ctrl+b + Alt+d          - getdotfiles (also tmux's Ctrl+b + g + d + f)
--   Ctrl+b + Alt+c          - This cheatsheet (rex-cs in the shell)
--
-- HELP / CONFIG:
--   Ctrl+b + ?              - This cheatsheet (same as Ctrl+b + Alt+c); the
--                             pill after a bare prefix lists the keys too
--   Ctrl+b + :              - Command palette (every action; Cmd+Shift+P too)
--   Ctrl+b + s              - Settings
--   Ctrl+b + r              - Reload this file (rex config reload does the same)
--   rex config check        - Check this file for mistakes
--   rex keymap              - What Rex actually loaded, key by key
--   Ctrl+b + Alt+t          - Theme: Catppuccin Mocha (Ghostty's colours), or
--                             a pastel one on a near-black background: Crust
--                             (catppuccin), Midnight (tokyonight), Deep Ocean
--                             (material), Dragon (kanagawa, the softest)
--   Palette > "SD: Apply dotfiles settings" - one time, on a new Mac: Option
--                             as Alt (Alt+hjkl needs it), the key-hint popup
--                             after a prefix, the MesloLGS Nerd Font and the
--                             same Catppuccin Mocha colours as Ghostty (run
--                             again, it puts Mocha back over a picked theme)
--
-- NO REX EQUIVALENT (stay in tmux or herdr for these):
--   synchronize-panes, tmux-pad (Ctrl+b + P), tmux-watch (Ctrl+b + W),
--   tmux-sysmon (Ctrl+b + M), the paste-buffer pickers (Ctrl+b + =), tmux's
--   status bar and clock, open-file-under-cursor (Ctrl+b + g + f) and the
--   herdr plugins (herdr-nvim, reviewr, spreader).
-- ============================================================================

-- install.sh links this file to ${XDG_CONFIG_HOME:-~/.config}/rex/init.lua.
-- Rex for Mac reads it in its bundled server and runs every action here on the
-- Mac, even for a session on a remote host. Rex does not watch the file:
-- reload with Ctrl+b r, or `rex config reload`.
--
-- Two load-time rules shape the file. rex.client.* / rex.session.* /
-- rex.block.* fail while the file loads and only work later, inside an action
-- or a key function. And Rex settings (Option as Alt, theme, font) cannot be
-- set from here at all, only by a client action, hence the one-time
-- "SD: Apply dotfiles settings" action at the bottom.

local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

-- Both prefixes, as tmux has them: Ctrl+Space is the one the Sofle makes with
-- both Space thumbs; Ctrl+b is what herdr, the cheatsheets and the muscle
-- memory are written in. Every prefix key below is bound behind each of them.
-- macOS's "Select the previous input source" shortcut is Ctrl+Space too and
-- wins before Rex sees it: turn it off in System Settings > Keyboard >
-- Keyboard Shortcuts > Input Sources (the same note as ghostty/config).
local PREFIXES = { "ctrl+space", "ctrl+b" }

-- Rex reports a problem with any of these bindings at the rex.bind line
-- inside pbind, not at the pbind call, and once per prefix ("2 problems"):
-- grep this file for the action it names.
local function pbind(key, action, args)
  for _, p in ipairs(PREFIXES) do
    rex.bind(p .. ">" .. key, action, args)
  end
end

-- Keys are written unshifted (Rex matches on the unshifted key), so | is
-- shift+\, & is shift+7, and so on. | and ? use the physical key names, since
-- a bare / is also what separates a mode from its key.

-- ----------------------------------------------------------------------------
-- Tabs (tmux windows)
-- ----------------------------------------------------------------------------
pbind("c", "client.tab.new")
pbind("n", "client.tab.next")
pbind("p", "client.tab.previous")
-- tmux binds j/k to next/previous window on top of n/p, and herdr follows.
pbind("j", "client.tab.next")
pbind("k", "client.tab.previous")
-- tmux's base-index is 1, and Rex counts tabs from 1, so the digits agree.
for i = 1, 9 do
  pbind(tostring(i), "client.tab.goto", { index = i })
end
pbind(",", "client.tab.rename")
pbind("shift+7", "client.tab.close") -- &
pbind("shift+x", "client.tab.close") -- herdr's second close key

-- ----------------------------------------------------------------------------
-- Panes
-- ----------------------------------------------------------------------------
-- tmux: | is side by side, - is stacked.
pbind("shift+[Backslash]", "pane.split", { direction = "right" }) -- |
pbind("-", "pane.split", { direction = "down" })
pbind("x", "pane.close")
pbind("z", "pane.zoom")
pbind("shift+1", "pane.move_to_new_tab") -- tmux's ! (break-pane)
pbind("shift+p", "pane.rename")
pbind("tab", "pane.focus_next")
pbind("shift+tab", "pane.focus_previous")
-- tmux's last-pane. Rex's history crosses tabs and sessions, which is what
-- herdr's last_pane does too, so it is also the way back after any jump.
pbind(";", "client.navigate.back")

local DIRS = {
  { key = "h", arrow = "left", dir = "left" },
  { key = "j", arrow = "down", dir = "down" },
  { key = "k", arrow = "up", dir = "up" },
  { key = "l", arrow = "right", dir = "right" },
}
for _, d in ipairs(DIRS) do
  -- tmux's own default pane keys: always a Rex pane, never into nvim.
  pbind(d.arrow, "pane.focus", { direction = d.dir })
  -- herdr's swap keys.
  pbind("shift+" .. d.key, "pane.move", { direction = d.dir })
end

-- Resize mode, herdr's prefix+R. Exclusive, so a key it does not bind does
-- nothing instead of typing into the pane while you think you are resizing.
rex.mode("resize", { exclusive = true })
pbind("shift+r", "client.mode.enter", { name = "resize" })
for _, d in ipairs(DIRS) do
  for _, k in ipairs({ d.key, d.arrow }) do
    rex.bind("resize/" .. k, "pane.resize", { direction = d.dir })
    rex.bind("resize/shift+" .. k, "pane.resize", { direction = d.dir, amount = 15 })
  end
end
rex.bind("resize/=", "pane.balance")
rex.bind("resize/enter", "client.mode.exit")
rex.bind("resize/q", "client.mode.exit")

-- ----------------------------------------------------------------------------
-- Alt+hjkl: the seamless navigator tmux, herdr and nvim already share
-- ----------------------------------------------------------------------------
-- tmux decides with is_vim, herdr with herdr/scripts/herdr-nav; Rex asks the
-- focused terminal what is in its foreground. nvim there: return false, which
-- hands the key on to the terminal, and nvim moves between its own splits —
-- at its edge split nvim/lua/somya/core/navigate.lua runs `rex focus`, so the
-- walk crosses into the next Rex pane. Anything else: focus the Rex pane.
--
-- nvim only, like the other two: vim/.vimrc is zero-plugin and would swallow a
-- forwarded Alt+h with nothing to handle it. A tmux or herdr in the pane gets
-- Rex pane focus, never the key — the outer multiplexer owns Alt+hjkl, as when
-- herdr runs inside tmux. If the question cannot be asked, the key focuses a
-- pane, so it never goes dead.
--
-- `name` is the file the process runs (a full path on macOS) and `argv0` its
-- first argument, which some programs rewrite into a whole command line; both
-- are cut down to the program's own name.
local function program(s)
  s = (s or ""):match("^%S*")
  return s:match("([^/]+)$") or ""
end

local function nvim_in_front()
  local ok, r = pcall(rex.block.call, TERMINAL, "process", {})
  local fg = ok and type(r) == "table" and r.foreground
  if type(fg) ~= "table" then
    return false
  end
  local name, argv0 = program(fg.name), program(fg.argv0)
  return name == "nvim" or argv0 == "nvim" or argv0 == "nvimdiff"
end

for _, d in ipairs(DIRS) do
  rex.bind("alt+" .. d.key, function(ctx, ev)
    if nvim_in_front() then
      return false
    end
    rex.client.perform({ action = "pane.focus", args = { direction = d.dir } })
    return true
  end)
end

-- ----------------------------------------------------------------------------
-- Sessions and agents
-- ----------------------------------------------------------------------------
pbind("w", "session.switch")
pbind("alt+b", "client.navigate.back")
pbind("shift+9", "session.previous") -- (
pbind("shift+0", "session.next") -- )
pbind("shift+n", "session.new")
pbind("shift+4", "session.rename") -- $
pbind("shift+w", "session.rename")
pbind("shift+d", "session.close")
-- What Cmd+. runs: "Show Activity" in the installed Rex's palette (2026-12),
-- "Toggle Activity" in the docs. The docs' pane.view_activity ("View
-- Activity...") is not in that palette and did nothing on this key.
pbind("a", "client.sidebar.activity.toggle")
pbind("b", "client.sidebar.toggle")
pbind("shift+s", "client.sidebar.toggle")

-- ----------------------------------------------------------------------------
-- Scrollback, copy, paste
-- ----------------------------------------------------------------------------
-- Copy mode's own keys are Rex's defaults (vi: v V y o / n), the same as
-- tmux's copy-mode-vi table here, so none are bound.
pbind("[", "pane.copy_mode.enter")
pbind("]", "pane.paste")

-- ----------------------------------------------------------------------------
-- Help, palette, config
-- ----------------------------------------------------------------------------
pbind("shift+;", "client.palette.toggle") -- :
pbind("s", "client.settings")
pbind("r", "client.config.reload")

-- The prefix itself, sent through to the program in the pane.
pbind("ctrl+b", "pane.send_key", { key = "ctrl+b" })
pbind("ctrl+space", "pane.send_key", { key = "ctrl+space" })

-- ----------------------------------------------------------------------------
-- Popups
-- ----------------------------------------------------------------------------
-- A floating layer over the window, running one command; it closes when the
-- command exits, like a tmux display-popup or a herdr popup. The command runs
-- on the machine of the focused session.

-- This file's own path: REX_CONFIG when set, else where Rex loaded it from,
-- else the default location.
local function config_file()
  local env = os.getenv("REX_CONFIG")
  if env and env ~= "" then
    return env
  end
  local info = debug and debug.getinfo and debug.getinfo(1, "S")
  local src = info and info.source or ""
  if src:sub(1, 2) == "@/" then
    return src:sub(2)
  end
  local xdg = os.getenv("XDG_CONFIG_HOME")
  if not xdg or xdg == "" then
    xdg = (os.getenv("HOME") or "") .. "/.config"
  end
  return xdg .. "/rex/init.lua"
end

-- The repo's rex/ directory: this file's link (install.sh makes an absolute
-- one) followed with plain readlink, or the file's own directory when Rex was
-- pointed straight at the repo. rex.exec, since io.popen raises in Rex.
local function rex_dir()
  local cfg = config_file()
  local r = rex.exec({ "readlink", cfg })
  local target = r and r.ok and r.stdout:gsub("%s+$", "") or cfg
  return target:match("^(/.*)/[^/]*$")
end

local function popup(argv, w, h)
  local _, err = rex.session.new_layer({
    bounds = { (1 - w) / 2, (1 - h) / 2, w, h },
    focus = true,
    layout = rex.layout.block({ flavor = SHELL, options = { command = argv } }),
  })
  if err ~= nil then
    error(err, 0)
  end
end

-- `sh -c SCRIPT sh ARG`: the argument arrives as $1, so no path is ever
-- spliced into the script text.
local function sh_popup(script, arg, w, h)
  popup({ "sh", "-c", script, "sh", arg or "" }, w, h)
end

rex.action({
  name = "sd_lazygit",
  title = "SD: lazygit",
  category = "SD dotfiles",
  run = function(ctx, args)
    popup({ "lazygit" }, 0.9, 0.9)
  end,
})

-- readlink on this file's link lands in the repo, the way herdr's getdotfiles
-- finds it (or the path itself, when Rex was pointed straight at the repo).
-- Plain readlink: install.sh makes an absolute link.
rex.action({
  name = "sd_getdotfiles",
  title = "SD: getdotfiles (pull the dotfiles repo)",
  category = "SD dotfiles",
  run = function(ctx, args)
    sh_popup([[d=$(readlink "$1") || d=$1
cd "${d%/*}/.." && git pull --rebase --autostash
printf '\npress enter to close '; read -r _]], config_file(), 0.8, 0.6)
  end,
})

-- The same block rex-cs prints. The ^ anchor matters: unanchored, the pattern
-- would also match this line and restart the range.
rex.action({
  name = "sd_cheatsheet",
  title = "SD: Rex cheatsheet",
  category = "SD dotfiles",
  run = function(ctx, args)
    sh_popup([[sed -n '/^-- REX CHEATSHEET/,/^$/p' "$1" | sed -E 's/^-- ?//' | ${PAGER:-less} -R]],
      config_file(), 0.9, 0.9)
  end,
})

-- herdr's prefix+e: the focused pane's scrollback, captured to a file and
-- opened in $EDITOR. Rex puts its `rex` CLI on PATH in its own terminals.
rex.action({
  name = "sd_scrollback",
  title = "SD: Open scrollback in $EDITOR",
  category = "SD dotfiles",
  run = function(ctx, args)
    if not ctx.block_id then
      error("no focused pane", 0)
    end
    sh_popup([[f=$(mktemp "${TMPDIR:-/tmp}/rex-scrollback.XXXXXX") || exit
rex block capture -b "$1" --trim --unwrap >"$f" && ${EDITOR:-vi} "$f"
rm -f "$f"]], ctx.block_id, 0.9, 0.9)
  end,
})

-- prefix+f: fzf over this session's tabs (rex/scripts/rex-tabs), in a popup.
-- The tab list comes from rex.session.view, whose per-window fields Rex does
-- not document beyond `windows` and `label`, so they are read defensively: a
-- window's id is `window_id`, else `id`, else any "window:…" string in it,
-- and the current tab is the one whose subtree holds the focused block's id.
-- Anything it cannot read, it hands to Rex's own Go to Anything (Cmd+P)
-- instead, so the key never goes dead.
local function holds(t, needle, depth)
  if depth > 16 then
    return false
  end
  for _, v in pairs(t) do
    if v == needle or (type(v) == "table" and holds(v, needle, depth + 1)) then
      return true
    end
  end
  return false
end

local function window_id(w)
  for _, k in ipairs({ "window_id", "id" }) do
    if type(w[k]) == "string" and w[k] ~= "" then
      return w[k]
    end
  end
  for _, v in pairs(w) do
    if type(v) == "string" and v:match("^window:") then
      return v
    end
  end
end

-- One line per tab for rex-tabs: window id, preview kind, preview target,
-- and what fzf shows. nil when the view cannot be read.
local function tab_lines(view, focused)
  local windows = type(view) == "table" and view.windows
  if type(windows) ~= "table" or #windows == 0 then
    return nil
  end
  local lines = {}
  for i, w in ipairs(windows) do
    local id = type(w) == "table" and window_id(w)
    if not id or id:find("[%c]") then
      return nil
    end
    local label = type(w.label) == "string" and w.label:gsub("%c", " ") or ""
    if label == "" then
      label = "tab " .. i
    end
    local here = focused and holds(w, focused, 0)
    lines[#lines + 1] = table.concat({
      id,
      here and "b" or "w",
      here and focused or id,
      ("%d  %s%s"):format(i, label, here and "  ●" or ""),
    }, "\t")
  end
  return table.concat(lines, "\n")
end

rex.action({
  name = "sd_tabs",
  title = "SD: Tabs (fzf)",
  description = "fzf over this session's tabs with a live preview; Enter goes there",
  category = "SD dotfiles",
  run = function(ctx, args)
    local view = rex.session.view({})
    local list = tab_lines(view, ctx.block_id)
    local dir = rex_dir()
    local script = dir and dir .. "/scripts/rex-tabs"
    local f = script and io.open(script, "r")
    if f then
      f:close()
    end
    if not (list and f and ctx.session_id) then
      rex.client.queue("pane.go_to")
      return
    end
    popup({ "sh", script, ctx.session_id, list }, 0.9, 0.85)
  end,
})

pbind("shift+t", "pane.new_floating")
pbind("alt+g", "sd_lazygit")
pbind("alt+d", "sd_getdotfiles")
pbind("g>d>f", "sd_getdotfiles")
pbind("alt+c", "sd_cheatsheet")
-- tmux's prefix+? lists the keys. Not Rex's client.key_hints.show: the docs
-- list it, the app on the Mac (2026-12) calls it an unknown action.
pbind("shift+[Slash]", "sd_cheatsheet") -- ?
pbind("e", "sd_scrollback")
pbind("f", "sd_tabs")

-- ----------------------------------------------------------------------------
-- One-time settings
-- ----------------------------------------------------------------------------
-- What ghostty/config sets, as Rex settings. Run once from the command palette
-- ("SD: Apply dotfiles settings"); the app keeps them. Not from `rex do`: the
-- CLI is a client of its own, so the settings would have no app to land on.
--   - Option sends Alt: Alt+hjkl, fzf's Alt+C and Alt+. need a real Alt
--     (Ghostty's macos-option-as-alt). Costs typing ø, ˙ and friends.
--   - The key-hint popup after a prefix, which-key style.
--   - MesloLGS Nerd Font at 14pt, the font the Brewfile installs.
--   - rex/themes/sd-catppuccin-mocha: the colours of ghostty/config, nvim's
--     yellow cursor included (tests/shell-smoke.sh keeps the two in step).
--     Found through this file's link; without it, Rex's own Catppuccin Mocha.
--     Running it again puts Mocha back over a theme "SD: Theme…" picked.
rex.action({
  name = "sd_setup",
  title = "SD: Apply dotfiles settings",
  description = "Option as Alt, key hints, MesloLGS Nerd Font 14, Catppuccin Mocha",
  category = "SD dotfiles",
  run = function(ctx, args)
    rex.client.queue("client.setting.terminal.keyboard.option", { value = "sends_alt" })
    rex.client.queue("client.setting.terminal.keyboard.sequence_hints", { value = true })
    rex.client.queue("client.setting.terminal.typography.font", { value = "MesloLGS Nerd Font" })
    rex.client.queue("client.setting.terminal.typography.size", { value = 14 })
    local dir = rex_dir()
    local theme = dir and dir .. "/themes/sd-catppuccin-mocha"
    local f = theme and io.open(theme, "r")
    if f then
      f:close()
      rex.client.queue("client.theme.import", { path = theme })
    else
      rex.client.queue("client.theme.change", { name = "Catppuccin Mocha" })
    end
  end,
})

-- ----------------------------------------------------------------------------
-- Themes
-- ----------------------------------------------------------------------------
-- rex/themes/ holds Ghostty theme files, which Rex imports and selects in one
-- step (client.theme.import). sd-catppuccin-mocha is ghostty/config's own
-- colours; the other four are the repo's palettes on each scheme's darkest
-- background, pastels on near-black, written by rex/gen-themes (edit the
-- palettes there). An imported theme also joins Rex's own list (Settings >
-- Themes, or the palette's "Change Theme…").
local THEMES = {
  { id = "sd-catppuccin-mocha", title = "SD Catppuccin Mocha",
    subtitle = "ghostty/config's colours on #1e1e2e" },
  { id = "sd-crust", title = "SD Crust",
    subtitle = "catppuccin mocha pastels on crust #11111b" },
  { id = "sd-midnight", title = "SD Midnight",
    subtitle = "tokyonight on night's darkest #0c0e14" },
  { id = "sd-deep-ocean", title = "SD Deep Ocean",
    subtitle = "material pastels on deep ocean #0f111a" },
  { id = "sd-dragon", title = "SD Dragon",
    subtitle = "kanagawa dragon's soft muted pastels on #0d0c0c" },
}

-- With name= (a key binding's args, or `rex do sd_theme name=sd-crust` with
-- Remote Control on) it applies that theme; without, it asks in the palette.
rex.action({
  name = "sd_theme",
  title = "SD: Theme…",
  description = "Catppuccin Mocha, or a pastel theme on a near-black background",
  category = "SD dotfiles",
  args = { name = "string?" },
  run = function(ctx, args)
    local id = args.name
    if id == nil or id == "" then
      id = rex.ui.pick({
        title = "SD theme",
        placeholder = "Filter themes",
        confirm = "Use theme",
        items = THEMES,
      })
      if id == nil then
        return
      end
    end
    local known = false
    for _, t in ipairs(THEMES) do
      known = known or t.id == id
    end
    if not known then
      error("no SD theme named " .. id, 0)
    end
    local dir = rex_dir()
    local path = dir and dir .. "/themes/" .. id
    local f = path and io.open(path, "r")
    if not f then
      error("theme file not found: " .. tostring(path), 0)
    end
    f:close()
    rex.client.queue("client.theme.import", { path = path })
  end,
})

pbind("alt+t", "sd_theme")
