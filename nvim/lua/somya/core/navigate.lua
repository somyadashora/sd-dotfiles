-- Alt+hjkl, the one navigator: move to the nvim split in that direction, and
-- at the edge split cross into the multiplexer pane next door instead of
-- stopping. Called by the Alt maps in plugins/vim-tmux-navigator.lua and by
-- toggleterm's terminal-mode maps, so a terminal buffer behaves the same.
--
-- Three multiplexers can sit around nvim, and each has its own half of the deal:
--   tmux  -- .tmux.conf's is_vim forwards Alt+hjkl into nvim; at the edge,
--            vim-tmux-navigator runs `tmux select-pane`.
--   herdr -- herdr/scripts/herdr-nav forwards Alt+hjkl into nvim (herdr has no
--            is_vim of its own); at the edge, this module runs
--            `herdr pane focus --direction … --current`. herdr gives every
--            pane HERDR_PANE_ID and HERDR_BIN_PATH, which is all that needs.
--   Herdr app -- the desktop app (herdr-app/): its sd-nav mod forwards
--            Alt+hjkl into nvim (in the SD layout); at the edge, this module
--            runs `herdr-app do pane.go --direction …`. The app's terminals
--            carry HC_TERMINAL_ID and TERM_PROGRAM=herdr; its CLI is
--            herdr-app, which the Mac app links into ~/.local/bin.
--   Rex   -- rex/init.lua's Alt+hjkl hands the key on when nvim is in front;
--            at the edge, this module runs `rex focus <direction> --wrap`
--            (wrapping, as tmux's select-pane and Rex's own pane.focus do).
--            Rex gives every terminal REX_BLOCK, and REX_BIN_DIR for its CLI.
--
-- The innermost one decides: $TMUX first, then herdr, then the Herdr app,
-- then Rex. When they are
-- nested, the OUTER one owns Alt+hjkl outright (its pane's foreground program
-- is the inner multiplexer, not nvim), so this module only ever runs for the
-- multiplexer directly around nvim — and an inner tmux or herdr sets its own
-- variable, while the outer Rex's REX_BLOCK is merely inherited.
local M = {}

local tmux_cmd = {
  h = "TmuxNavigateLeft",
  j = "TmuxNavigateDown",
  k = "TmuxNavigateUp",
  l = "TmuxNavigateRight",
}
local direction = { h = "left", j = "down", k = "up", l = "right" }

local function set(v)
  return v ~= nil and v ~= ""
end

---@param dir "h"|"j"|"k"|"l"
function M.go(dir)
  if set(vim.env.TMUX) then
    vim.cmd(tmux_cmd[dir]) -- lazy.nvim loads vim-tmux-navigator on first use
    return
  end
  local win = vim.api.nvim_get_current_win()
  vim.cmd("wincmd " .. dir)
  if vim.api.nvim_get_current_win() ~= win then
    return
  end
  -- The edge split. Fire and forget: the multiplexer answers in a few ms, and
  -- one that is gone just leaves focus where it is.
  if set(vim.env.HERDR_PANE_ID) then
    local herdr = set(vim.env.HERDR_BIN_PATH) and vim.env.HERDR_BIN_PATH or "herdr"
    pcall(vim.fn.jobstart, { herdr, "pane", "focus", "--direction", direction[dir], "--current" })
  elseif set(vim.env.HC_TERMINAL_ID) and vim.env.TERM_PROGRAM == "herdr" then
    local app = vim.fn.exepath("herdr-app")
    if app == "" then
      app = vim.fn.expand("~/.local/bin/herdr-app")
    end
    pcall(vim.fn.jobstart, { app, "do", "pane.go", "--direction", direction[dir] })
  elseif set(vim.env.REX_BLOCK) then
    local rex = set(vim.env.REX_BIN_DIR) and (vim.env.REX_BIN_DIR .. "/rex") or "rex"
    pcall(vim.fn.jobstart, { rex, "focus", direction[dir], "--wrap" })
  end
end

return M
