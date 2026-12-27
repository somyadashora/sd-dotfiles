require("somya.core.options")
require("somya.core.filetypes")
require("somya.core.keymaps")
require("somya.core.autocmds")
require("somya.core.abbreviations")
require("somya.core.herdr_app").setup() -- open-in-this-nvim for the Herdr app (a no-op elsewhere)
require("somya.core.tour").setup() -- the agent's change tour (ai/nvim-mcp): ]a [a <leader>i
require("somya.cheatsheet")
require("somya.version") -- registers :SDVersion (version + build id for reports)
