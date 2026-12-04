-- return {
--   {
--     "AlexvZyl/nordic.nvim",
--     lazy = false,
--     priority = 1000,
--     config = function()
--       require("nordic").setup({
--         bold_keywords = true,
--         italic_comments = true,
--
--         transparent = {
--           bg = true,
--           float = true,
--         },
--
--         reduced_blue = true,
--         bright_border = true,
--
--         cursorline = {
--           theme = "dark",
--           bold = true,
--           bold_number = true,
--           blend = 0.85,
--         },
--
--         telescope = {
--           style = "flat",
--         },
--       })
--
--       vim.cmd.colorscheme("nordic")
--     end,
--   },
-- }

return {
  {
    "rebelot/kanagawa.nvim",
    lazy = false,
    priority = 1000,
    config = function()
      require("kanagawa").setup({
        compile = false,
        transparent = false,

        dimInactive = false,
        terminalColors = true,

        commentStyle = {
          italic = true,
        },

        keywordStyle = {
          bold = true,
        },

        functionStyle = {},
        statementStyle = {},
        typeStyle = {},

        overrides = function(colors)
          return {}
        end,
      })

      vim.cmd.colorscheme("kanagawa-dragon")
    end,
  },
}

