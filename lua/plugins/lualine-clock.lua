-- Clock with seconds (LazyVim default shows only %R = HH:MM)
return {
  "nvim-lualine/lualine.nvim",
  opts = function(_, opts)
    opts.sections = opts.sections or {}
    opts.sections.lualine_z = { function() return " " .. os.date("%H:%M:%S") end }
  end,
}
