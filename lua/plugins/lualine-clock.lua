-- Weekday + date + clock with seconds (LazyVim default shows only %R = HH:MM)
local thu = { "CN", "Thứ 2", "Thứ 3", "Thứ 4", "Thứ 5", "Thứ 6", "Thứ 7" }

return {
  "nvim-lualine/lualine.nvim",
  opts = function(_, opts)
    opts.sections = opts.sections or {}
    opts.sections.lualine_z = {
      function() return " " .. thu[tonumber(os.date("%w")) + 1] .. ", " .. os.date("%d/%m/%Y %H:%M:%S") end,
    }
  end,
}
