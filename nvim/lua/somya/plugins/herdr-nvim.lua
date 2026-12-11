-- herdr-nvim, the nvim half: annotate code, then hand the notes to the coding
-- agent running in this herdr tab. The herdr half (the Ctrl+b Alt+n sidebar
-- and the Ctrl+b Alt+o file picker) is a herdr plugin the tool installers set
-- up; this is only the annotations. Keep `tag` equal to the installers' pin.
--
-- Inside herdr only. herdr gives every pane HERDR_TAB_ID, and the plugin needs
-- that (plus the `herdr` CLI) to find the agent, so outside herdr it is not
-- loaded at all. Nothing here is ssh-specific: over ssh it works the same in a
-- herdr running on the remote box.
--
-- Eager (lazy = false) and keymaps = false are one decision, not two. The
-- sidebar is a headless nvim running THIS config, which calls
-- require("herdr-nvim").setup() again on VimEnter, and setup() warns once per
-- map it finds already taken. Loaded at startup, our setup() runs first, and
-- the second call inherits keymaps = false and only re-registers :Herdr. With
-- the maps the plugin's own, or the plugin lazy-loaded on a key, the sidebar
-- would open with five "not overriding existing map" warnings. The cost is a
-- few small modules, paid only in nvims started inside herdr.
local function hn()
	return require("herdr-nvim")
end

return {
	"ChmaraX/herdr-nvim",
	tag = "v1.0.0",
	lazy = false,
	cond = function()
		return vim.env.HERDR_TAB_ID ~= nil and vim.fn.has("nvim-0.10") == 1
	end,
	opts = { keymaps = false },
	keys = {
		{ "<leader>ac", function() hn().comment_line() end, desc = "Agent: comment line" },
		{ "<leader>ac", function() hn().comment_selection() end, mode = "x", desc = "Agent: comment selection" },
		{ "<leader>al", function() hn().list_comments() end, desc = "Agent: list comments" },
		{ "<leader>as", function() hn().send_all({ submit = false }) end, desc = "Agent: paste comments to agent" },
		{ "<leader>aS", function() hn().send_all({ submit = true }) end, desc = "Agent: send comments and submit" },
	},
}
