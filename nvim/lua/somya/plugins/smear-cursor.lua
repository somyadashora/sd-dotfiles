-- smear-cursor.nvim – animated cursor movement
-- Five profiles cycled with <leader>cs, or jumped to with <leader>c1–c5
--
-- Profiles:
--   1  default   – stock smear (stiffness 0.6, trailing 0.45)
--   2  fast      – snappier smear (stiffness 0.8, trailing 0.65, damping 0.95)
--   3  smooth    – single-block glide, no comet trail (max_length 1)
--   4  comet     – long tail + fast head (stiffness 0.9, max_length 40)
--   5  ember     – particles + orange cursor, elastic feel

return {
  "sphamba/smear-cursor.nvim",
  event = "VeryLazy",
  config = function()
    local smear = require("smear_cursor")

    -- ─── Profile definitions ──────────────────────────────────────────────
    local profiles = {
      {
        id    = "default",
        label = "Default smear",
        stiffness                    = 0.6,
        trailing_stiffness           = 0.45,
        damping                      = 0.85,
        trailing_exponent            = 3,
        max_length                   = 25,
        distance_stop_animating      = 0.1,
        cursor_color                 = "auto",
        particles_enabled            = false,
        smear_between_buffers        = true,
        smear_between_neighbor_lines = true,
      },
      {
        id    = "fast",
        label = "Fast smear",
        stiffness                    = 0.8,
        trailing_stiffness           = 0.65,
        damping                      = 0.95,
        trailing_exponent            = 3,
        max_length                   = 12,
        distance_stop_animating      = 0.1,
        cursor_color                 = "auto",
        particles_enabled            = false,
        smear_between_buffers        = true,
        smear_between_neighbor_lines = true,
      },
      {
        id    = "smooth",
        label = "Smooth (no smear)",
        -- max_length=1 collapses the trail; cursor glides as a single block
        stiffness                    = 0.5,
        trailing_stiffness           = 0.5,
        damping                      = 0.9,
        trailing_exponent            = 1,
        max_length                   = 1,
        distance_stop_animating      = 0.05,
        cursor_color                 = "auto",
        particles_enabled            = false,
        smear_between_buffers        = true,
        smear_between_neighbor_lines = false,
      },
      {
        id    = "comet",
        label = "Comet (long tail, fast)",
        -- High head stiffness for snap; low trailing stiffness lets the tail stretch far
        stiffness                    = 0.9,
        trailing_stiffness           = 0.2,
        damping                      = 0.85,
        trailing_exponent            = 5,
        max_length                   = 40,
        distance_stop_animating      = 0.1,
        cursor_color                 = "auto",
        particles_enabled            = false,
        smear_between_buffers        = true,
        smear_between_neighbor_lines = true,
      },
      {
        id                           = "ember",
        label                        = "Ember (particles, light blue)",
        stiffness                    = 0.8,
        trailing_stiffness           = 0.6,
        stiffness_insert_mode        = 0.7,
        damping                      = 0.85,
        time_interval                = 7,
        cursor_color                 = "#00d4ff",
        particles_enabled            = true,
        particle_count               = 1,
        smear_between_buffers        = true,
        smear_between_neighbor_lines = true,
      },
    }

    -- ─── Cursor colour palette (bright, visible over all highlights) ──────
    local cursor_colors = {
      { name = "Cyan",    color = "#00d4ff" },
      { name = "Magenta", color = "#ff79c6" },
      { name = "Red",     color = "#ff5555" },
      { name = "White",   color = "#f8f8f2" },
      { name = "Purple",  color = "#bd93f9" },
      { name = "Yellow",  color = "#ffd866" }, -- monokai accent3, matches theme
    }
    local current_color_idx = 6 -- default: yellow (matches the monokai-pro theme)

    -- ─── Apply a profile by index ─────────────────────────────────────────
    local current_idx = 1

    local function apply(idx)
      local p = profiles[idx]
      local cfg = {}
      for k, v in pairs(p) do
        if k ~= "id" and k ~= "label" then
          cfg[k] = v
        end
      end
      local color = cursor_colors[current_color_idx].color
      cfg.cursor_color = color
      -- Publish the active cursor colour so the lualine mode pill can match it
      -- (lualine_a reads vim.g.cursor_color; see plugins/lualine.lua).
      vim.g.cursor_color = color
      smear.setup(cfg)
      current_idx = idx
    end

    -- Start with comet profile
    apply(4)

    -- ─── The resting cursor: our colour, our blink ────────────────────────
    -- The real cursor is coloured by OUR group, SdCursor: guicursor's shape
    -- entries (core/options.lua) are pointed at it here, so the colour is the
    -- palette pick above on every colorscheme, and `:colorscheme` cannot
    -- recolour it (a scheme's own `Cursor` would). blend = 100 on it hides the
    -- cursor, which is how the manual blink below works.
    --
    -- smear-cursor hides the real cursor while it animates and shows it again
    -- after. We WRAP those two functions and never replace them: since
    -- smear-cursor 948a336 (2026-09) hiding appends "a:SmearCursorHide" to
    -- guicursor and only its own unhide takes that back out, so a replaced
    -- unhide left the cursor hidden for good after the first motion. Before
    -- that commit, smear-cursor appended "a:SmearCursorHideable" permanently
    -- and toggled that group's blend, which overrides SdCursor — so while an
    -- older smear-cursor is installed (no lockfile: each machine has the
    -- version it last updated to), that group gets our colour too.
    -- animation.lua calls both through the module table, so wrapping the
    -- fields reaches every call site.
    local smear_color  = require("smear_cursor.color")
    local CURSOR_GROUP = "SdCursor"
    local LEGACY_GROUP = "SmearCursorHideable"
    local is_animating = false
    local blink_on     = false
    local blink_visible = true
    local BLINK_WAIT = 700
    local BLINK_ON   = 800
    local BLINK_OFF  = 500

    vim.o.guicursor = vim.o.guicursor:gsub("%-Cursor/", "-" .. CURSOR_GROUP .. "/")

    local function legacy_smear()
      return vim.o.guicursor:find("a:" .. LEGACY_GROUP, 1, true) ~= nil
    end

    local function show_cursor()
      local hl = { bg = cursor_colors[current_color_idx].color, blend = 0 }
      vim.api.nvim_set_hl(0, CURSOR_GROUP, hl)
      if legacy_smear() then vim.api.nvim_set_hl(0, LEGACY_GROUP, hl) end
    end

    local function hide_cursor()
      vim.api.nvim_set_hl(0, CURSOR_GROUP, { fg = "white", blend = 100 })
      if legacy_smear() then
        vim.api.nvim_set_hl(0, LEGACY_GROUP, { fg = "white", blend = 100 })
      end
    end

    show_cursor()
    -- `:colorscheme` starts with `hi clear`, which wipes SdCursor too. Mid-
    -- animation the unhide below repaints it; showing it then would, with an
    -- older smear-cursor, bring the real cursor back under the smear.
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = vim.api.nvim_create_augroup("SdSmearCursorColor", { clear = true }),
      callback = function()
        if not is_animating then show_cursor() end
      end,
    })

    -- Generation counter: each new cycle gets a unique token. Stale deferred
    -- calls from previous cycles see a mismatched token and exit, preventing
    -- accumulation when cursor moves rapidly (e.g. holding l).
    local blink_gen = 0

    local function blink_cycle(gen)
      if not blink_on or is_animating or gen ~= blink_gen then return end
      blink_visible = not blink_visible
      if blink_visible then
        show_cursor()
        vim.defer_fn(function() blink_cycle(gen) end, BLINK_ON)
      else
        hide_cursor()
        vim.defer_fn(function() blink_cycle(gen) end, BLINK_OFF)
      end
    end

    local orig_hide = smear_color.hide_real_cursor
    smear_color.hide_real_cursor = function()
      is_animating = true
      orig_hide()
    end

    local orig_unhide = smear_color.unhide_real_cursor
    smear_color.unhide_real_cursor = function()
      orig_unhide()
      is_animating = false
      blink_visible = true
      show_cursor()
      if blink_on then
        blink_gen = blink_gen + 1
        local gen = blink_gen
        vim.defer_fn(function() blink_cycle(gen) end, BLINK_ON)
      end
    end

    -- ─── Keybindings ──────────────────────────────────────────────────────
    -- Cycle through all profiles
    vim.keymap.set("n", "<leader>cs", function()
      apply((current_idx % #profiles) + 1)
    end, { desc = "Cursor: cycle style" })

    -- Jump directly to a profile
    vim.keymap.set("n", "<leader>c1", function() apply(1) end,
      { desc = "Cursor: default smear" })
    vim.keymap.set("n", "<leader>c2", function() apply(2) end,
      { desc = "Cursor: fast smear" })
    vim.keymap.set("n", "<leader>c3", function() apply(3) end,
      { desc = "Cursor: smooth (no smear)" })
    vim.keymap.set("n", "<leader>c4", function() apply(4) end,
      { desc = "Cursor: comet (long tail, fast)" })
    vim.keymap.set("n", "<leader>c5", function() apply(5) end,
      { desc = "Cursor: ember (particles, orange)" })

    -- Cycle cursor colour through palette
    vim.keymap.set("n", "<leader>cC", function()
      current_color_idx = (current_color_idx % #cursor_colors) + 1
      apply(current_idx)
      show_cursor() -- the resting cursor too, not only the next smear
      -- apply() republished vim.g.cursor_color; redraw the lualine pill now so it
      -- recolors immediately instead of on the next render.
      pcall(function() require("lualine").refresh() end)
      vim.notify(cursor_colors[current_color_idx].name, vim.log.levels.INFO, { title = "cursor colour" })
    end, { desc = "Cursor: cycle colour" })

    -- Toggle cursor blink. The REAL cursor blink is driven by 'guicursor'
    -- (blinkwaitN-blinkoffN-blinkonN, set in core/options.lua) — NOT by smear,
    -- despite the old assumption. On terminals that honour guicursor blink, the
    -- cursor keeps blinking no matter what smear's overlay timer does. So flip
    -- both: rewrite guicursor to blinkon0 (no native blink) AND stop the manual
    -- timer; reverse to re-enable. saved_gc holds the blinking form while off,
    -- so we restore exactly what was there (incl. smear's own guicursor bits).
    local saved_gc = nil
    vim.keymap.set("n", "<leader>cb", function()
      blink_gen = blink_gen + 1  -- invalidate any running cycle
      if saved_gc then
        -- re-enable blink
        vim.opt.guicursor = saved_gc
        saved_gc = nil
        blink_on = true
        blink_visible = true
        local gen = blink_gen
        vim.defer_fn(function() blink_cycle(gen) end, BLINK_WAIT)
      else
        -- disable blink: kill native guicursor blink + the manual timer.
        -- Saved without smear-cursor's mid-animation "a:SmearCursorHide"
        -- entry, which restoring would otherwise bring back as a hidden cursor.
        local kept = {}
        for entry in vim.o.guicursor:gmatch("[^,]+") do
          if entry ~= "a:SmearCursorHide" then kept[#kept + 1] = entry end
        end
        saved_gc = table.concat(kept, ",")
        vim.opt.guicursor = saved_gc:gsub("blinkwait%d+%-blinkoff%d+%-blinkon%d+", "blinkon0")
        blink_on = false
        show_cursor()
      end
      vim.notify(saved_gc and "off" or "on", vim.log.levels.INFO, { title = "cursor blink" })
    end, { desc = "Cursor: toggle blink" })
  end,
}
