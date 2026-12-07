-- Date + clock with seconds (LazyVim default shows only %R = HH:MM),
-- plus UniKey's Vietnamese/English mode (the V/E tray icon), read from its registry value once a second.
local ime = ""
local function poll_unikey()
  vim.system({ "reg", "query", [[HKCU\Software\PkLong\UniKey]], "/v", "Vietnamese" }, { text = true }, function(r)
    local v = r.code == 0 and r.stdout:match("Vietnamese%s+REG_DWORD%s+0x(%x+)")
    ime = v and (tonumber(v, 16) == 1 and "VI" or "EN") or ""
  end)
end
if vim.fn.has("win32") == 1 then
  poll_unikey()
  vim.uv.new_timer():start(1000, 1000, vim.schedule_wrap(poll_unikey))
end

return {
  "nvim-lualine/lualine.nvim",
  opts = function(_, opts)
    opts.sections = opts.sections or {}
    opts.sections.lualine_z = {
      { function() return "󰌌 " .. ime end, cond = function() return ime ~= "" end },
      function() return " " .. os.date("%d/%m/%Y %H:%M:%S") end,
    }
  end,
}
