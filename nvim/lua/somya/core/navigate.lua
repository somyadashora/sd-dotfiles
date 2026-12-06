-- Alt+hjkl, the one navigator: move to the nvim split in that direction, and
-- at the edge split cross into the multiplexer pane next door instead of
-- stopping. Called by the Alt maps in plugins/vim-tmux-navigator.lua and by
-- toggleterm's terminal-mode maps, so a terminal buffer behaves the same.
--
-- Two multiplexers can sit around nvim, and each has its own half of the deal:
--   tmux  -- .tmux.conf's is_vim forwards Alt+hjkl into nvim; at the edge,
--            vim-tmux-navigator runs `tmux select-pane`.
--   herdr -- herdr/scripts/herdr-nav forwards Alt+hjkl into nvim (herdr has no
--            is_vim of its own); at the edge, this module runs
--            `herdr pane focus --direction … --current`. herdr gives every
--            pane HERDR_PANE_ID and HERDR_BIN_PATH, which is all that needs.
--
-- $TMUX decides between them. When the two are nested, the OUTER one owns
-- Alt+hjkl outright (its pane's foreground program is the inner multiplexer,
-- not nvim), so this module only ever runs for the multiplexer directly
-- around nvim — and if that is tmux, $TMUX is set.
local M = {}

local tmux_cmd = {
  h = "TmuxNavigateLeft",
  j = "TmuxNavigateDown",
  k = "TmuxNavigateUp",
  l = "TmuxNavigateRight",
}
local herdr_dir = { h = "left", j = "down", k = "up", l = "right" }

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
  if vim.api.nvim_get_current_win() ~= win or not set(vim.env.HERDR_PANE_ID) then
    return
  end
  -- The edge split, inside a herdr pane. Fire and forget: herdr answers in a
  -- few ms, and a herdr that is gone just leaves focus where it is.
  local herdr = set(vim.env.HERDR_BIN_PATH) and vim.env.HERDR_BIN_PATH or "herdr"
  pcall(vim.fn.jobstart, { herdr, "pane", "focus", "--direction", herdr_dir[dir], "--current" })
end

return M
