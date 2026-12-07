-- Weekday + date + clock with seconds (LazyVim default shows only %R = HH:MM),
-- plus the Windows input language (ENG/VIE, as on the taskbar) from a small background watcher.
-- UniKey is not covered: it keeps its V/E mode in memory only (its registry value changes on exit).
local lang = ""
if vim.fn.has("win32") == 1 then
  local script = vim.fn.stdpath("config") .. "/tools/inputlang.ps1"
  vim.fn.jobstart({ "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, tostring(vim.fn.getpid()) }, {
    on_stdout = function(_, data)
      for i = #data, 1, -1 do
        local id = data[i]:match("^%s*(%x%x%x%x)")
        if id then
          lang = ({ ["042A"] = "VIE", ["0409"] = "ENG", ["0809"] = "ENG" })[id:upper()] or id
          return
        end
      end
    end,
  })
end

local thu = { "CN", "Thứ 2", "Thứ 3", "Thứ 4", "Thứ 5", "Thứ 6", "Thứ 7" }

return {
  "nvim-lualine/lualine.nvim",
  opts = function(_, opts)
    opts.sections = opts.sections or {}
    opts.sections.lualine_z = {
      { function() return "󰌌 " .. lang end, cond = function() return lang ~= "" end },
      function() return " " .. thu[tonumber(os.date("%w")) + 1] .. ", " .. os.date("%d/%m/%Y %H:%M:%S") end,
    }
  end,
}
