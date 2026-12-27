-- The agent's change tour: a coding agent (Claude Code, Codex, OpenCode)
-- makes its edits, then lists them here in the order to read them, each
-- with a one-line note. This nvim then holds them as
--
--   a quickfix list    "Agent: <title>", the note on each line; <leader>il
--                      shows it in Trouble
--   the jumplist       one entry per change, in order: you land on the first,
--                      <C-i> / <C-o> walk forward / back, and <C-o> from the
--                      first goes back to where you were
--   marks              A, B, C… across files (default), or a, b, c… in each
--                      file; the marks they replace are kept and put back by
--                      <leader>ic, even after a restart
--   the gutter         the change's number, and its note at the end of the
--                      line; both move with the text as you edit
--
-- and ]a / [a step through them with "Step 3 of 9  <note>".
--
-- The agent reaches this nvim through the MCP server in ai/nvim-mcp
-- (sd-nvim-mcp), which picks it from the registry below and calls M.rpc
-- through `nvim --server <socket> --remote-expr`.
--
-- Registry: every nvim with a UI writes ${XDG_CACHE_HOME:-~/.cache}/sd-nvim/
-- <pid>.json — its socket (v:servername), folder and when it was last used —
-- and removes it when it quits. The server takes the nvim open on the
-- agent's project that was used last. A headless nvim (scripts, herdr-nvim's
-- sidebar) has no UI and is not listed.
local M = {}

local uv = vim.uv or vim.loop
local NS = vim.api.nvim_create_namespace("sd_tour")
local LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

-- ── registry ───────────────────────────────────────────────────────────────

local function cache_dir()
  local base = vim.env.XDG_CACHE_HOME
  if not base or base == "" then
    base = vim.fn.expand("~/.cache")
  end
  return base .. "/sd-nvim"
end

local function entry_path()
  return cache_dir() .. "/" .. vim.fn.getpid() .. ".json"
end

local function now_ms()
  local s, us = uv.gettimeofday()
  return s * 1000 + math.floor(us / 1000)
end

local last_write = 0
function M.register(force)
  local server = vim.v.servername
  if not server or server == "" then
    return
  end
  local t = now_ms()
  if not force and t - last_write < 2000 then
    return
  end
  last_write = t
  vim.fn.mkdir(cache_dir(), "p")
  local data = vim.json.encode({ server = server, cwd = vim.fn.getcwd(-1, -1), pid = vim.fn.getpid(), used = t })
  local tmp = entry_path() .. ".tmp"
  local f = io.open(tmp, "w")
  if not f then
    return
  end
  f:write(data, "\n")
  f:close()
  os.rename(tmp, entry_path())
end

function M.unregister()
  pcall(os.remove, entry_path())
end

-- ── state ──────────────────────────────────────────────────────────────────

-- M.tour = { id, title, items = { { buf, file, ext, note } }, idx, marks }
M.tour = nil

local function state_file()
  return vim.fn.stdpath("state") .. "/sd-tour.json"
end

-- The marks a tour replaced, on disk, so <leader>ic can put them back after
-- a restart too.
local function read_saved()
  local f = io.open(state_file(), "r")
  if not f then
    return nil
  end
  local ok, data = pcall(vim.json.decode, f:read("*a"))
  f:close()
  return ok and type(data) == "table" and data or nil
end

local function write_saved(saved)
  vim.fn.mkdir(vim.fn.fnamemodify(state_file(), ":h"), "p")
  local f = io.open(state_file(), "w")
  if f then
    f:write(vim.json.encode(saved))
    f:close()
  end
end

local function file_buf(file)
  local buf = vim.fn.bufadd(file)
  if not vim.api.nvim_buf_is_loaded(buf) then
    vim.fn.bufload(buf)
  end
  vim.bo[buf].buflisted = true
  return buf
end

-- Where a change is now: its extmark moves with the text.
local function pos(it)
  if not vim.api.nvim_buf_is_valid(it.buf) then
    return nil
  end
  local p = vim.api.nvim_buf_get_extmark_by_id(it.buf, NS, it.ext, {})
  if not p or not p[1] then
    return nil
  end
  local line = vim.api.nvim_buf_get_lines(it.buf, p[1], p[1] + 1, false)[1] or ""
  return p[1] + 1, (line:find("%S") or 1) - 1
end

-- ── marks ──────────────────────────────────────────────────────────────────

local function mark_at(name, buf)
  if name:match("%u") then
    local m = vim.api.nvim_get_mark(name, {})
    if m[1] == 0 then
      return false
    end
    local file = m[4] ~= "" and vim.fn.fnamemodify(m[4], ":p") or nil
    return file and { file = file, row = m[1], col = m[2] } or false
  end
  local m = vim.api.nvim_buf_get_mark(buf, name)
  return m[1] ~= 0 and { row = m[1], col = m[2] } or false
end

local function set_marks(t)
  -- ours: the file each tour mark went into, to tell it from one you set
  -- yourself later.
  local saved = { id = t.id, global = {}, ["local"] = {}, ours = {} }
  if t.marks == "global" then
    for i, it in ipairs(t.items) do
      if i > #LETTERS then
        break
      end
      local name = LETTERS:sub(i, i)
      saved.global[name] = mark_at(name)
      local row, col = pos(it)
      if row then
        pcall(vim.api.nvim_buf_set_mark, it.buf, name, row, col, {})
        it.mark = name
        saved.ours[name] = it.file
      end
    end
  elseif t.marks == "local" then
    local next_letter = {}
    for _, it in ipairs(t.items) do
      local n = (next_letter[it.buf] or 0) + 1
      if n <= 26 then
        next_letter[it.buf] = n
        local name = LETTERS:sub(n, n):lower()
        saved["local"][it.file] = saved["local"][it.file] or {}
        saved["local"][it.file][name] = mark_at(name, it.buf)
        local row, col = pos(it)
        if row then
          pcall(vim.api.nvim_buf_set_mark, it.buf, name, row, col, {})
          it.mark = name
        end
      end
    end
  end
  if next(saved.global) or next(saved["local"]) then
    write_saved(saved)
  end
end

-- Put back what the tour replaced. A mark you set yourself since then (it no
-- longer points into the tour's file) is left as it is.
local function restore_marks()
  local saved = read_saved()
  if not saved then
    return
  end
  local ours = type(saved.ours) == "table" and saved.ours or {}
  for name, old in pairs(saved.global or {}) do
    local cur = mark_at(name)
    if cur == false or (cur and cur.file == ours[name]) then
      if old then
        local ok, buf = pcall(file_buf, old.file)
        if ok then
          pcall(vim.api.nvim_buf_set_mark, buf, name, old.row, old.col, {})
        end
      else
        pcall(vim.api.nvim_del_mark, name)
      end
    end
  end
  for file, marks in pairs(saved["local"] or {}) do
    if vim.fn.filereadable(file) == 1 then
      local buf = file_buf(file)
      for name, old in pairs(marks) do
        if old then
          pcall(vim.api.nvim_buf_set_mark, buf, name, old.row, old.col, {})
        else
          pcall(vim.api.nvim_buf_del_mark, buf, name)
        end
      end
    end
  end
  pcall(os.remove, state_file())
end

-- ── quickfix ───────────────────────────────────────────────────────────────

local function qf_items(t)
  local items = {}
  for i, it in ipairs(t.items) do
    local row, col = pos(it)
    if row then
      local tag = it.mark and ("'" .. it.mark .. " ") or ""
      items[#items + 1] = { bufnr = it.buf, lnum = row, col = col + 1,
        text = ("%d/%d  %s%s"):format(i, #t.items, tag, it.note) }
    end
  end
  return items
end

-- The tour's list, up to date: replaced in place when it is the current
-- quickfix list, else added as the newest.
local function set_qf(t)
  local what = { title = "Agent: " .. t.title, items = qf_items(t), context = { sd_tour = t.id } }
  local cur = vim.fn.getqflist({ context = 0, id = 0 })
  if type(cur.context) == "table" and cur.context.sd_tour == t.id then
    what.id = cur.id
    vim.fn.setqflist({}, "r", what)
  else
    vim.fn.setqflist({}, " ", what)
  end
end

-- ── showing it ─────────────────────────────────────────────────────────────

local function echo(i)
  local t = M.tour
  local nav = package.loaded["somya.core.navmsg"] or select(2, pcall(require, "somya.core.navmsg"))
  if type(nav) == "table" and nav.enabled and not nav.enabled() then
    return
  end
  local note = t.items[i].note
  local room = vim.o.columns - 24
  if #note > room then
    note = note:sub(1, math.max(room, 10)) .. "…"
  end
  vim.api.nvim_echo({ { ("Step %d of %d"):format(i, #t.items), "SdTourSign" }, { "  " .. note, "SdTourNote" } }, false, {})
end

-- A window to show a change in: the current one when it holds a normal
-- file, else the first such window in this tab.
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
  return nil
end

local function show(it)
  local row, col = pos(it)
  if not row then
    return false
  end
  if vim.api.nvim_get_current_buf() ~= it.buf then
    if not pcall(vim.cmd, "buffer " .. it.buf) then
      return false
    end
  end
  vim.api.nvim_win_set_cursor(0, { row, col })
  vim.cmd("normal! zv")
  return true
end

function M.go(i)
  local t = M.tour
  if not t or #t.items == 0 then
    vim.notify("No agent tour: an agent makes one with the nvim_tour tool", vim.log.levels.INFO)
    return
  end
  local win = target_win()
  if not win then
    return
  end
  vim.api.nvim_set_current_win(win)
  i = ((i - 1) % #t.items) + 1
  vim.cmd("normal! m'")
  if show(t.items[i]) then
    t.idx = i
    vim.cmd("normal! zz")
    echo(i)
  end
end

-- ]a from nowhere starts at the first change, [a at the last; both wrap.
function M.next(dir)
  local t = M.tour
  if (not t or #t.items == 0) and vim.fn.argc() > 1 then
    -- No tour: ]a / [a stay nvim's own (0.11+), the argument list.
    local ok, err = pcall(vim.cmd, vim.v.count1 .. (dir > 0 and "next" or "previous"))
    if not ok then
      err = tostring(err)
      vim.notify(err:match("E%d+:.*") or err, vim.log.levels.WARN)
    end
    return
  end
  if not t or t.idx == 0 then
    return M.go(dir > 0 and 1 or (t and #t.items or 1))
  end
  M.go(t.idx + dir * vim.v.count1)
end

-- Lay the changes into the jumplist in order, then stand on the first: <C-i>
-- walks forward through them, <C-o> back, and <C-o> from the first returns
-- to where you were.
local function start()
  local t = M.tour
  local win = target_win()
  if not t or not win then
    return
  end
  vim.api.nvim_set_current_win(win)
  vim.cmd("normal! m'")
  local n = 0
  for _, it in ipairs(t.items) do
    if show(it) then
      vim.cmd("normal! m'")
      n = n + 1
    end
  end
  if n > 1 then
    vim.cmd(("normal! %d\15"):format(n - 1))
  end
  t.idx = 1
  vim.cmd("normal! zz")
  echo(1)
end

function M.note()
  local t = M.tour
  if not t then
    return M.go(1)
  end
  local buf, row = vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1]
  local i = t.idx > 0 and t.idx or 1
  for j, it in ipairs(t.items) do
    if it.buf == buf and pos(it) == row then
      i = j
      break
    end
  end
  local it = t.items[i]
  local r = pos(it) or 0
  local lines = { ("**Step %d of %d** · `%s:%d`%s"):format(i, #t.items, vim.fn.fnamemodify(it.file, ":~:."), r,
    it.mark and ("  · mark `" .. it.mark .. "`") or ""), "", it.note }
  vim.lsp.util.open_floating_preview(lines, "markdown", { border = "rounded", focus_id = "sd_tour_note", max_width = 80 })
end

function M.list()
  local t = M.tour
  if not t then
    return M.go(1)
  end
  set_qf(t)
  if not pcall(vim.cmd, "Trouble qflist open") then
    vim.cmd("copen")
  end
end

function M.clear(quiet)
  restore_marks()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
    end
  end
  local had = M.tour ~= nil
  M.tour = nil
  if not quiet then
    vim.notify(had and "Agent tour cleared; your marks are back" or "No agent tour", vim.log.levels.INFO)
  end
end

-- ── the agent's side ───────────────────────────────────────────────────────

-- A change's line: `text` (a line of the change, as it is in the file now)
-- found nearest to `line`, else after the previous change in the same file,
-- else first; then `line` alone.
local function resolve(buf, change, after)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local hint = tonumber(change.line)
  local text = type(change.text) == "string" and vim.trim(change.text) or ""
  if text ~= "" then
    local hits = {}
    for n, l in ipairs(lines) do
      if l:find(text, 1, true) then
        hits[#hits + 1] = n
      end
    end
    if #hits > 0 then
      if hint then
        table.sort(hits, function(a, b) return math.abs(a - hint) < math.abs(b - hint) end)
        return hits[1]
      end
      for _, n in ipairs(hits) do
        if n > (after or 0) then
          return n
        end
      end
      return hits[1]
    end
    if not hint then
      return nil, "text not found"
    end
  end
  if not hint then
    return nil, "no line or text"
  end
  return math.max(1, math.min(hint, #lines))
end

local function make_tour(args)
  local changes = type(args.changes) == "table" and args.changes or {}
  if #changes == 0 then
    return nil, "no changes given"
  end
  M.clear(true)
  local marks = type(args.marks) == "string" and args.marks or vim.g.sd_tour_marks or "global"
  if marks ~= "global" and marks ~= "local" and marks ~= "none" then
    marks = "global"
  end
  local title = type(args.title) == "string" and args.title ~= "" and args.title or "changes"
  local t = { id = tostring(now_ms()), title = title, items = {}, idx = 0, marks = marks }
  local problems, last = {}, {}
  for i, c in ipairs(changes) do
    local file = type(c.file) == "string" and c.file or ""
    if file == "" or vim.fn.filereadable(file) ~= 1 then
      problems[#problems + 1] = ("%d: no such file %s"):format(i, file)
    else
      file = vim.fn.fnamemodify(file, ":p")
      local buf = file_buf(file)
      local row, why = resolve(buf, c, last[buf])
      if not row then
        problems[#problems + 1] = ("%d: %s in %s"):format(i, why, vim.fn.fnamemodify(file, ":~:."))
      else
        last[buf] = row
        local note = (type(c.note) == "string" and c.note ~= "") and c.note:gsub("%s+", " ") or "(no note)"
        local n = #t.items + 1
        local ext = vim.api.nvim_buf_set_extmark(buf, NS, row - 1, 0, {
          sign_text = n < 100 and tostring(n) or "··",
          sign_hl_group = "SdTourSign",
          virt_text = { { "▸ " .. n .. "  " .. note, "SdTourNote" } },
          virt_text_pos = "eol",
          priority = 30,
        })
        t.items[n] = { buf = buf, file = file, ext = ext, note = note }
      end
    end
  end
  if #t.items == 0 then
    return nil, table.concat(problems, "; ")
  end
  M.tour = t
  set_marks(t)
  set_qf(t)
  return t, problems
end

-- Called through --remote-expr with a JSON string; answers a JSON string.
--   {op = "tour", title, changes = {{file, line?, text?, note}}, marks?, open?}
--   {op = "clear"}
function M.rpc(json)
  local ok, args = pcall(vim.json.decode, json or "")
  if not ok or type(args) ~= "table" then
    return vim.json.encode({ error = "bad request" })
  end
  if args.op == "clear" then
    local had = M.tour ~= nil
    M.clear(true)
    return vim.json.encode({ cleared = had })
  end
  if args.op ~= "tour" then
    return vim.json.encode({ error = "unknown op" })
  end
  local okc, t, problems = pcall(make_tour, args)
  if not okc then
    return vim.json.encode({ error = tostring(t) })
  end
  if not t then
    return vim.json.encode({ error = problems })
  end
  local out = {}
  for i, it in ipairs(t.items) do
    out[i] = { file = it.file, line = (pos(it)), mark = it.mark }
  end
  -- Out of the RPC call. Only from normal mode: in the middle of typing, or
  -- in a terminal, nothing moves; ]a starts the tour.
  local mode = vim.api.nvim_get_mode().mode
  local moved = false
  if args.open ~= false and mode == "n" and target_win() then
    moved = true
    vim.schedule(start)
  else
    vim.schedule(function()
      vim.notify(("Agent tour ready: %d changes. ]a to start, <leader>il for the list"):format(#t.items), vim.log.levels.INFO)
    end)
  end
  return vim.json.encode({ changes = out, problems = problems, marks = t.marks, moved = moved, cwd = vim.fn.getcwd(-1, -1) })
end

-- ── setup ──────────────────────────────────────────────────────────────────

local function colors()
  vim.api.nvim_set_hl(0, "SdTourSign", { fg = "#fab387", bold = true })
  vim.api.nvim_set_hl(0, "SdTourNote", { fg = "#a6adc8" })
end

function M.setup()
  colors()
  local g = vim.api.nvim_create_augroup("SdTour", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", { group = g, callback = colors })
  vim.api.nvim_create_autocmd("UIEnter", { group = g, callback = function() M.register(true) end })
  vim.api.nvim_create_autocmd({ "FocusGained", "DirChanged", "BufEnter" }, { group = g, callback = function(ev)
    if #vim.api.nvim_list_uis() > 0 then
      M.register(ev.event ~= "BufEnter")
    end
  end })
  vim.api.nvim_create_autocmd("VimLeavePre", { group = g, callback = M.unregister })

  local map = vim.keymap.set
  map("n", "]a", function() M.next(1) end, { desc = "Agent tour: next change" })
  map("n", "[a", function() M.next(-1) end, { desc = "Agent tour: previous change" })
  map("n", "<leader>il", M.list, { desc = "Agent tour: list (Trouble)" })
  map("n", "<leader>in", M.note, { desc = "Agent tour: this change's note" })
  map("n", "<leader>ic", function() M.clear() end, { desc = "Agent tour: clear (marks put back)" })
  vim.api.nvim_create_user_command("AgentTour", M.list, { desc = "The agent's change tour in Trouble" })
  vim.api.nvim_create_user_command("AgentTourClear", function() M.clear() end, { desc = "Clear the agent's change tour" })
end

return M
