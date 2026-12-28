-- sd-nvim-ts.lua: the tree-sitter half of sd-nvim-mcp (nvim_outline,
-- nvim_ts_query, nvim_ts_tree). The server runs, for each call,
--
--   nvim --clean -l sd-nvim-ts.lua  < request.json  > answer.json
--
-- an nvim of its own, not one the user has open, so these tools work with
-- no nvim open and never touch the user's buffers. It reads the files from
-- disk (the agent has just written them). On its runtimepath: this folder
-- (queries/<lang>/sd_outline.scm), the parsers nvim-treesitter installed
-- (stdpath("data")/site, as plugins/treesitter.lua sets install_dir; the
-- plugin's own folder for its older master branch) and aerial.nvim, whose
-- queries/<lang>/aerial.scm outline the languages we have no query for.
--
-- Requests (JSON on stdin; the answer is JSON on stdout):
--   {op = "outline", files = {...}, depth = N}
--   {op = "query", query = "...", files = {...}, lang = "...", max = N}
--   {op = "tree", file = "...", line = N, end_line = N, max = N}
-- nvim 0.9 is the floor (-l), so it copes with both shapes of what
-- vim.treesitter returns across 0.9 - 0.13.

local here = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
local repo = vim.fn.fnamemodify(here, ":h:h")
local data = vim.fn.stdpath("data")
local lazy = data .. "/lazy"

for _, dir in ipairs({ lazy .. "/aerial.nvim", lazy .. "/nvim-treesitter", data .. "/site", here }) do
  if vim.fn.isdirectory(dir) == 1 then
    vim.opt.rtp:prepend(dir)
  end
end

-- filetype -> language: what nvim-treesitter registers (verilog and sh have
-- no parser of their own), then this config's extensions (.sdc, .do, ...).
-- A .v file is Verilog here: nvim would weigh it against V and Coq.
pcall(vim.treesitter.language.register, "systemverilog", { "verilog" })
pcall(vim.treesitter.language.register, "bash", { "sh" })
for _, f in ipairs({ lazy .. "/nvim-treesitter/plugin/filetypes.lua", repo .. "/nvim/lua/somya/core/filetypes.lua" }) do
  if vim.fn.filereadable(f) == 1 then
    pcall(dofile, f)
  end
end
vim.filetype.add({ extension = { v = "verilog" } })

local MAX_BYTES = 8 * 1024 * 1024
-- 0.10 hands back one node per capture unless asked for all; 0.9 and 0.11+
-- take no such option (0.9: one node, 0.11+: always a list).
local MATCH_OPTS = (vim.fn.has("nvim-0.10") == 1 and vim.fn.has("nvim-0.11") == 0) and { all = true } or nil

local function read(path)
  local fd = io.open(path, "rb")
  if not fd then
    return nil, "cannot read"
  end
  local size = fd:seek("end")
  if size and size > MAX_BYTES then
    fd:close()
    return nil, string.format("too big (%d MB)", math.floor(size / 1048576))
  end
  fd:seek("set")
  local src = fd:read("*a") or ""
  fd:close()
  if src:sub(1, 8000):find("\0", 1, true) then
    return nil, "binary"
  end
  return src
end

local function lang_of(path, src)
  local head = vim.split(src:sub(1, 4000), "\n", { plain = true })
  local ok, ft = pcall(vim.filetype.match, { filename = path, contents = head })
  if not ok or not ft or ft == "" or ft == "text" then
    return nil
  end
  return vim.treesitter.language.get_lang(ft) or ft
end

local has, why_not = {}, {}
local function has_parser(lang)
  if has[lang] == nil then
    -- 0.9 raises for a missing parser and returns nothing when it loads;
    -- 0.10+ returns nil, message for a missing one.
    local ok, r, err = pcall(vim.treesitter.language.add, lang)
    has[lang] = ok and not (r == nil and err ~= nil)
    if not has[lang] and #vim.api.nvim_get_runtime_file("parser/" .. lang .. ".*", false) > 0 then
      -- There is one, built for another nvim (a newer grammar ABI, say).
      why_not[lang] = tostring(ok and err or r):gsub("^.-language%.lua:%d+: ", ""):sub(1, 200)
    end
  end
  return has[lang]
end

local function no_parser(lang)
  return why_not[lang] and string.format("The %s parser installed does not load in nvim %s: %s", lang,
    tostring(vim.version().major) .. "." .. tostring(vim.version().minor), why_not[lang])
    or ("No tree-sitter parser for " .. lang .. " is installed.")
end

local function root_of(src, lang)
  local parser = vim.treesitter.get_string_parser(src, lang)
  return parser:parse()[1]:root()
end

local function text(node, src)
  return vim.treesitter.get_node_text(node, src) or ""
end

local function first_line(s, width)
  local line, more = s:match("^([^\n]*)(\n?)")
  line = line:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if vim.fn.strchars(line) > width then
    line = vim.fn.strcharpart(line, 0, width - 1) .. "…"
  elseif more ~= "" then
    line = line .. " …"
  end
  return line
end

-- An iterator over a query's matches: capture name -> list of nodes, the
-- match's metadata, the pattern's index.
local function matches(query, root, src)
  local iter = query:iter_matches(root, src, nil, nil, MATCH_OPTS)
  return function()
    local pattern, match, metadata = iter()
    if not pattern then
      return nil
    end
    local caps = {}
    for id, nodes in pairs(match) do
      if type(nodes) ~= "table" then
        nodes = { nodes }
      end
      caps[query.captures[id]] = nodes
    end
    return caps, metadata or {}, pattern
  end
end

-- ── query errors an agent can act on ───────────────────────────────────────

local function grammar_names(lang, what)
  local ok, info = pcall(vim.treesitter.language.inspect, lang)
  local out, seen = {}, {}
  if not ok or type(info) ~= "table" then
    return out
  end
  local function add(name)
    if type(name) == "string" and name:match("^[%w_]+$") and not seen[name] then
      seen[name] = true
      out[#out + 1] = name
    end
  end
  if what == "fields" then
    for _, f in ipairs(info.fields or {}) do
      add(f)
    end
  else
    for k, v in pairs(info.symbols or {}) do
      if type(k) == "number" and type(v) == "table" then
        if v[2] then -- 0.9: {name, named}
          add(v[1])
        end
      elseif v then -- 0.10+: name -> named
        add(k)
      end
    end
  end
  table.sort(out)
  return out
end

local function like(bad, names)
  local words = {}
  for w in bad:gmatch("[^_]+") do
    if #w >= 3 then
      words[#words + 1] = w
    end
  end
  local scored = {}
  for _, n in ipairs(names) do
    local s = 0
    for _, w in ipairs(words) do
      if n:find(w, 1, true) then
        s = s + 1
      end
    end
    if s > 0 then
      scored[#scored + 1] = { n, s }
    end
  end
  table.sort(scored, function(a, b)
    if a[2] ~= b[2] then
      return a[2] > b[2]
    end
    return #a[1] < #b[1]
  end)
  local out = {}
  for i = 1, math.min(15, #scored) do
    out[i] = scored[i][1]
  end
  return out
end

local function explain(lang, query_text, err)
  err = tostring(err):gsub("^.-query%.lua:%d+: ", "")
  -- Where: 0.10+ says "Query error at ROW:COL." (1-based), 0.9 "at position
  -- N" (0-based offset). Both name the same character.
  local at
  local row, col = err:match("at (%d+):(%d+)")
  if row then
    local lines = vim.split(query_text, "\n", { plain = true })
    at = 0
    for i = 1, tonumber(row) - 1 do
      at = at + #(lines[i] or "") + 1
    end
    at = at + tonumber(col)
  else
    local pos = err:match("at position (%d+)")
    at = pos and tonumber(pos) + 1
  end
  local token = at and query_text:match("^[%w_]+", at)
  if token and err:lower():find("node type", 1, true) then
    local s = like(token, grammar_names(lang, "symbols"))
    return string.format("Invalid node type `%s` for %s.%s Call nvim_ts_tree on a few lines of a file to see "
      .. "the node types there.", token, lang, #s > 0 and (" Node types with similar names: " .. table.concat(s, ", ") .. ".") or "")
  elseif token and err:lower():find("field", 1, true) then
    return string.format("Invalid field `%s` for %s. Its fields: %s.", token, lang, table.concat(grammar_names(lang, "fields"), ", "))
  end
  return #err > 600 and (err:sub(1, 600) .. "…") or err
end

-- ── outline ────────────────────────────────────────────────────────────────

local function read_query_file(lang)
  local path = here .. "/queries/" .. lang .. "/sd_outline.scm"
  if vim.fn.filereadable(path) == 1 then
    return table.concat(vim.fn.readfile(path), "\n")
  end
end

local outline_queries = {}
local function outline_query(lang)
  if outline_queries[lang] ~= nil then
    return unpack(outline_queries[lang])
  end
  local found = { false }
  local own = read_query_file(lang)
  if own then
    local ok, q = pcall(vim.treesitter.query.parse, lang, own)
    if ok then
      found = { q, "sd", 0 }
    else
      -- A grammar newer than the query renamed something: keep each block
      -- (patterns are blank-line separated) that still compiles.
      local keep, bad = {}, 0
      for block in (own .. "\n\n"):gmatch("(.-)\n%s*\n") do
        local code = block:gsub(";[^\n]*", "")
        if code:match("%S") then
          if pcall(vim.treesitter.query.parse, lang, code) then
            keep[#keep + 1] = code
          else
            bad = bad + 1
          end
        end
      end
      local ok2, q2 = pcall(vim.treesitter.query.parse, lang, table.concat(keep, "\n"))
      if #keep > 0 and ok2 then
        found = { q2, "sd", bad }
      end
    end
  end
  if not found[1] then
    local ok, q = pcall(vim.treesitter.query.get, lang, "aerial")
    if ok and q then
      found = { q, "aerial", 0 }
    end
  end
  outline_queries[lang] = found
  return unpack(found)
end

-- always_ff ... begin : label  ->  the label (statement wrappers walked).
local WRAPPERS = { statement = true, statement_item = true, statement_or_null = true, procedural_timing_control_statement = true }
local function block_label(node, src)
  local n = node
  for _ = 1, 12 do
    local nxt
    for c in n:iter_children() do
      if c:named() then
        local t = c:type()
        if t == "seq_block" or t == "par_block" then
          for cc in c:iter_children() do
            if cc:named() then
              local ct = cc:type()
              return (ct == "simple_identifier" or ct == "escaped_identifier") and text(cc, src) or nil
            end
          end
          return nil
        elseif WRAPPERS[t] then
          nxt = c
        end
      end
    end
    if not nxt then
      return nil
    end
    n = nxt
  end
end

local function sv_item(item, node, src)
  local t = node:type()
  if t == "always_construct" then
    for c in node:iter_children() do
      if c:type() == "always_keyword" then
        item.k = text(c, src)
        break
      end
    end
    item.n = block_label(node, src) or ""
  elseif t == "initial_construct" or t == "final_construct" then
    item.n = block_label(node, src) or ""
  end
end

-- The line an item starts on, unless it says nothing the kind and name don't.
local function detail(lines, row, kind, name)
  local line = first_line(lines[row + 1] or "", 120)
  local rest = line
  if name ~= "" then
    rest = rest:gsub(vim.pesc(name), "", 1)
  end
  rest = rest:gsub(vim.pesc(kind), "", 1):gsub("[%s%p]", "")
  return rest ~= "" and line or nil
end

local function outline_file(path, depth)
  local src, err = read(path)
  if not src then
    return { file = path, skip = err }
  end
  local lang = lang_of(path, src)
  if not lang then
    return { file = path, skip = "nolang" }
  end
  if not has_parser(lang) then
    return { file = path, lang = lang, skip = "noparser", why = no_parser(lang) }
  end
  local query, from, bad = outline_query(lang)
  if not query then
    return { file = path, lang = lang, skip = "noquery" }
  end
  local root = root_of(src, lang)
  local lines = vim.split(src, "\n", { plain = true })
  if lines[#lines] == "" then
    lines[#lines] = nil
  end
  local items, by_node, n = {}, {}, 0
  for caps, md in matches(query, root, src) do
    local sym = caps.symbol or caps.type
    sym = sym and sym[#sym]
    if sym and md.kind then
      local name_node = caps.name and caps.name[#caps.name]
      local name = name_node and first_line(text(name_node, src), 80) or ""
      local id = sym:id()
      local same = by_node[id] or {}
      local dup = false
      for _, it in ipairs(same) do
        if it.n == name or name == "" then
          dup = true
        elseif it.n == "" then
          it.drop = true
        end
      end
      if not dup then
        local first = caps.start and caps.start[#caps.start] or sym
        local last = caps["end"] and caps["end"][#caps["end"]] or first
        local sr, _, sb = first:start()
        local er, ec, eb = last:end_()
        if ec == 0 and er > sr then
          er = er - 1
        end
        local kind = md.kind:match("^%u") and md.kind:lower() or md.kind
        if lang == "markdown" and kind == "interface" then
          kind = "heading" -- aerial's markdown query calls headings Interface
        end
        n = n + 1
        local it = { k = kind, n = name, l = sr + 1, e = er + 1, sb = sb, eb = eb, id = id, i = n }
        if lang == "systemverilog" then
          sv_item(it, sym, src)
        end
        same[#same + 1] = it
        by_node[id] = same
        items[#items + 1] = it
      end
    end
  end
  table.sort(items, function(a, b)
    if a.sb ~= b.sb then
      return a.sb < b.sb
    end
    if a.eb ~= b.eb then
      return a.eb > b.eb
    end
    return a.i < b.i
  end)
  -- Nesting from the ranges: an item is inside the last open one that holds
  -- it (two names on one declaration are siblings, not parent and child).
  local out, stack = {}, {}
  for _, it in ipairs(items) do
    if not it.drop then
      while #stack > 0 do
        local top = stack[#stack]
        if top.id ~= it.id and top.sb <= it.sb and it.eb <= top.eb then
          break
        end
        stack[#stack] = nil
      end
      local d = #stack
      stack[#stack + 1] = it
      if not depth or d <= depth then
        out[#out + 1] = { d = d, k = it.k, n = it.n, l = it.l, e = it.e, t = detail(lines, it.l - 1, it.k, it.n) }
      end
    end
  end
  return { file = path, lang = lang, lines = #lines, items = out, from = from, bad = bad > 0 and bad or nil,
    errors = root:has_error() or nil }
end

local function op_outline(req)
  local depth = tonumber(req.depth)
  local files = {}
  for _, path in ipairs(req.files or {}) do
    files[#files + 1] = outline_file(path, depth)
  end
  return { files = files }
end

-- ── query ──────────────────────────────────────────────────────────────────

local function op_query(req)
  local max = tonumber(req.max) or 200
  local want = type(req.lang) == "string" and req.lang ~= "" and req.lang or nil
  if want and not has_parser(want) then
    return { error = no_parser(want) }
  end
  local out = { files = {}, errors = {}, scanned = 0, count = 0, nolang = 0, noparser = {}, langs = {} }
  local searched = {}
  local compiled = {}
  for _, path in ipairs(req.files or {}) do
    if out.count >= max then
      out.truncated = true
      break
    end
    local src = read(path)
    local lang = src and lang_of(path, src)
    if src and not lang then
      out.nolang = out.nolang + 1
    elseif lang and (not want or lang == want) then
      if not has_parser(lang) then
        out.noparser[lang] = no_parser(lang)
      else
        if compiled[lang] == nil then
          local ok, q = pcall(vim.treesitter.query.parse, lang, req.query)
          compiled[lang] = ok and q or false
          if not ok then
            out.errors[lang] = explain(lang, req.query, q)
          end
        end
        local query = compiled[lang]
        if query then
          out.scanned = out.scanned + 1
          if not searched[lang] then
            searched[lang] = true
            out.langs[#out.langs + 1] = lang
          end
          local found = {}
          for caps in matches(query, root_of(src, lang), src) do
            if out.count >= max then
              out.truncated = true
              break
            end
            local list = {}
            for name, nodes in pairs(caps) do
              if name:sub(1, 1) ~= "_" then
                for _, node in ipairs(nodes) do
                  local sr, _, sb = node:start()
                  local er, ec = node:end_()
                  if ec == 0 and er > sr then
                    er = er - 1
                  end
                  list[#list + 1] = { c = name, t = node:type(), l = sr + 1, e = er + 1, x = first_line(text(node, src), 100), sb = sb }
                end
              end
            end
            if #list > 0 then
              table.sort(list, function(a, b)
                return a.sb ~= b.sb and a.sb < b.sb or a.c < b.c
              end)
              for _, c in ipairs(list) do
                c.sb = nil
              end
              found[#found + 1] = list
              out.count = out.count + 1
            end
          end
          if #found > 0 then
            out.files[#out.files + 1] = { file = path, lang = lang, matches = found }
          end
        end
      end
    end
  end
  return out
end

-- ── syntax tree of some lines ──────────────────────────────────────────────

local function op_tree(req)
  local path = req.file
  local src, err = read(path or "")
  if not src then
    return { error = string.format("%s: %s", tostring(path), err) }
  end
  local lang = (type(req.lang) == "string" and req.lang ~= "" and req.lang) or lang_of(path, src)
  if not lang then
    return { error = "No language known for " .. path .. ": pass `lang`." }
  end
  if not has_parser(lang) then
    return { error = no_parser(lang) }
  end
  local root = root_of(src, lang)
  local lines = vim.split(src, "\n", { plain = true })
  local count = #lines
  local l1 = math.max(1, math.min(count, tonumber(req.line) or 1))
  local l2 = math.max(l1, math.min(count, tonumber(req.end_line) or l1))
  local c1 = (lines[l1]:find("%S") or 1) - 1
  local c2 = #(lines[l2]:gsub("%s+$", ""))
  local top = root:named_descendant_for_range(l1 - 1, c1, l2 - 1, math.max(c2, c1)) or root
  local path_up = {}
  local p = top:parent()
  while p do
    table.insert(path_up, 1, p:type())
    p = p:parent()
  end
  local max = tonumber(req.max) or 200
  local out, cut = {}, false
  local function emit(s)
    if #out < max then
      out[#out + 1] = s
    else
      cut = true
    end
  end
  local function show(node, ind, field)
    if cut then
      return
    end
    local sr, _, er, ec = node:range()
    if ec == 0 and er > sr then
      er = er - 1
    end
    if er < l1 - 1 or sr > l2 - 1 then
      return
    end
    local lead = string.rep("  ", ind) .. (field and (field .. ": ") or "")
    if node:named() then
      local at = sr == er and ("L" .. (sr + 1)) or ("L" .. (sr + 1) .. "-" .. (er + 1))
      if node:named_child_count() == 0 then -- a leaf: its text, not its tokens
        emit(lead .. (node:missing() and "MISSING " or "") .. node:type() .. " " .. at .. " " .. vim.json.encode(first_line(text(node, src), 40)))
        return
      end
      emit(lead .. node:type() .. " " .. at)
      for child, f in node:iter_children() do
        show(child, ind + 1, f)
      end
    else
      -- Keywords are anonymous nodes a query can name ("initial"); punctuation is left out.
      local t = text(node, src)
      if t:match("^[%a_$`][%w_$]*$") then
        emit(lead .. vim.json.encode(t))
      end
    end
  end
  show(top, 0, nil)
  return { file = path, lang = lang, line = l1, end_line = l2, path = path_up, tree = out, cut = cut or nil,
    errors = root:has_error() or nil }
end

-- ── main ───────────────────────────────────────────────────────────────────

local ok, answer = pcall(function()
  local req = vim.json.decode(io.read("*a"))
  local fn = ({ outline = op_outline, query = op_query, tree = op_tree })[req.op]
  if not fn then
    error("unknown op: " .. tostring(req.op))
  end
  return fn(req)
end)
if not ok then
  answer = { error = tostring(answer) }
end
local v = vim.version()
answer.nvim = string.format("%d.%d.%d", v.major, v.minor, v.patch)
io.write(vim.json.encode(answer))
