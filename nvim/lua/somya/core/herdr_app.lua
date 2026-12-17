-- The Herdr app (the desktop app, herdrdev/herdr-app; not the herdr TUI):
-- let it open files in THIS nvim.
--
-- Herdr's terminals carry $HC_TERMINAL_ID (the terminal's address, "t7") and
-- TERM_PROGRAM=herdr. In one, this nvim listens on
-- ~/.cache/sd-herdr-app/nvim-<address>.sock, and the sd-open mod
-- (herdr-app/mods/sd-open) calls M.open through it when you Ctrl/Cmd-click a
-- path in another pane of the same tab, or pick one with Ctrl+b Alt+o: the
-- file opens here, at its line, instead of in a new nvim. The big nvim the
-- tab bar's nvim button shows (herdr-app/mods/sd-bar) is one of these too:
-- the explorer (sd-tree) opens files in it and asks M.current() which file
-- to highlight.
--
-- Not started in an nvim inside nvim's own :terminal ($NVIM is set there): it
-- inherits the outer one's address and would take its socket.
local M = {}

local function set(v)
  return v ~= nil and v ~= ""
end

function M.socket()
  local id = (vim.env.HC_TERMINAL_ID or ""):gsub(".*/", ""):gsub("[^%w_-]", "_")
  return vim.fn.expand("~/.cache/sd-herdr-app/nvim-" .. id .. ".sock")
end

function M.setup()
  if not set(vim.env.HC_TERMINAL_ID) or vim.env.TERM_PROGRAM ~= "herdr" or set(vim.env.NVIM) then
    return
  end
  local sock = M.socket()
  vim.fn.mkdir(vim.fn.fnamemodify(sock, ":h"), "p")
  -- A terminal's address is its own; a socket left at it is a dead nvim's.
  pcall(os.remove, sock)
  if not pcall(vim.fn.serverstart, sock) then
    return
  end
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("SdHerdrApp", { clear = true }),
    callback = function()
      pcall(os.remove, sock)
    end,
  })
end

-- A window to open a file in: the current one when it holds a normal file
-- buffer, else the first such window in this tab (not the file tree, a
-- terminal, quickfix or a float), else the current one.
local function target_win()
  local function ok(win)
    local buf = vim.api.nvim_win_get_buf(win)
    return vim.bo[buf].buftype == "" and vim.api.nvim_win_get_config(win).relative == ""
      and vim.bo[buf].filetype ~= "NvimTree"
  end
  local cur = vim.api.nvim_get_current_win()
  if ok(cur) then
    return cur
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if ok(win) then
      return win
    end
  end
  return cur
end

-- Called over RPC (--remote-expr): answer at once, do the work on the next
-- tick, out of the RPC call. line / col are 1-based, 0 for none. how: ""
-- (this window, or the window already showing it), "vsplit", "split" or
-- "tab" (the explorer's Ctrl+v / Ctrl+x / Ctrl+t, as in nvim-tree).
local OPEN = { vsplit = "vsplit", split = "split", tab = "tab drop" }

function M.open(path, line, col, how)
  vim.schedule(function()
    if vim.fn.mode() ~= "n" then
      vim.cmd("stopinsert")
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-\\><C-n>", true, false, true), "n", false)
    end
    vim.api.nvim_set_current_win(target_win())
    local ok, err = pcall(vim.cmd, (OPEN[how] or "drop") .. " " .. vim.fn.fnameescape(path))
    if not ok then
      vim.notify("herdr: " .. tostring(err), vim.log.levels.WARN)
      return
    end
    line, col = tonumber(line) or 0, tonumber(col) or 0
    if line > 0 then
      line = math.min(line, vim.api.nvim_buf_line_count(0))
      pcall(vim.api.nvim_win_set_cursor, 0, { line, math.max(col - 1, 0) })
      vim.cmd("normal! zz")
    end
  end)
  return "ok"
end

-- The file this nvim is showing, for the sd-tree explorer to highlight (""
-- when it shows none): the current window's, or, from the file tree or a
-- terminal, the window a file would open in.
function M.current()
  local buf = vim.api.nvim_win_get_buf(target_win())
  if vim.bo[buf].buftype ~= "" then
    return ""
  end
  return vim.api.nvim_buf_get_name(buf)
end

return M
