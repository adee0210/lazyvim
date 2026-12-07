-- Weekday + date + clock with seconds (LazyVim default shows only %R = HH:MM),
-- plus the typing mode from a small background watcher (tools/inputlang.ps1):
-- UniKey V/E when UniKey runs, else the Windows input language (ENG/VIE, as on the taskbar).
local lang = ""
if vim.fn.has("win32") == 1 then
  local script = vim.fn.stdpath("config") .. "/tools/inputlang.ps1"
  vim.fn.jobstart({ "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, tostring(vim.fn.getpid()) }, {
    on_stdout = function(_, data)
      local before = lang
      vim.schedule(function()
        if lang ~= before then pcall(function() require("lualine").refresh() end) end  -- show it now, not at the next tick
      end)
      for i = #data, 1, -1 do
        local kind, v = data[i]:match("^%s*(%u%u):(%x+)")
        if kind == "UK" then
          lang = v == "1" and "VIE" or "ENG"
          return
        elseif kind == "WL" then
          lang = ({ ["042A"] = "VIE", ["0409"] = "ENG", ["0809"] = "ENG" })[v:upper()] or v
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
