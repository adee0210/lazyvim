-- Run SQL with vim-dadbod: per-buffer connection picker + run keymaps + taller result window.
-- Connections come from DBUI's connections.json (outside this repo) and vim.g.dbs.

-- dadbod-ui table helpers for DB2 (adapter: autoload/db/adapter/db2.vim)
vim.g.db_ui_table_helpers = vim.tbl_extend("force", vim.g.db_ui_table_helpers or {}, {
  db2 = {
    List = "SELECT * FROM {table} FETCH FIRST 200 ROWS ONLY",
    Count = "SELECT COUNT(*) FROM {table}",
    Columns = "SELECT COLNO, COLNAME, TYPENAME, LENGTH, SCALE, NULLS FROM SYSCAT.COLUMNS"
      .. " WHERE TABSCHEMA || '.' || TABNAME = '{table}' ORDER BY COLNO",
  },
})

local function connections()
  local list = {}
  local dir = vim.g.db_ui_save_location or (vim.fn.stdpath("data") .. "/dadbod_ui")
  local file = vim.fn.expand(dir .. "/connections.json")
  if vim.fn.filereadable(file) == 1 then
    local ok, data = pcall(vim.json.decode, table.concat(vim.fn.readfile(file), ""))
    if ok then vim.list_extend(list, data) end
  end
  local dbs = vim.g.dbs or {}
  if vim.islist(dbs) then
    vim.list_extend(list, dbs)
  else
    for name, url in pairs(dbs) do table.insert(list, { name = name, url = url }) end
  end
  return list
end

-- Pick a connection for the current buffer (b:db); cb runs after a choice.
local function pick(cb)
  local list = connections()
  if #list == 0 then
    return vim.notify("Chưa có kết nối nào (:DBUIAddConnection)", vim.log.levels.WARN)
  end
  local buf = vim.api.nvim_get_current_buf()
  -- The picker takes a moment to open and accept input: say so first, then open it.
  vim.notify("Đang mở danh sách kết nối, chờ chút...")
  vim.cmd("redraw")
  vim.schedule(function() vim.ui.select(list, { prompt = "Kết nối cho buffer này", format_item = function(c) return c.name end }, function(c)
    if not c then return end
    vim.b[buf].db = c.url
    vim.b[buf].db_name = c.name
    vim.notify(cb and ("Đang kết nối " .. c.name .. " và chạy query...") or ("SQL buffer -> " .. c.name))
    -- Let the picker close and the message paint before the query starts.
    if cb then vim.schedule(function() vim.cmd("redraw") cb() end) end
  end) end)
end

local function with_db(run)
  return function()
    if vim.b.db and vim.b.db ~= "" then run() else pick(run) end
  end
end

-- Statement under the cursor: after the previous line ending in ';' up to the next one.
local function statement_range()
  local pat = [[;\s*\(--.*\)\=$]]
  local s = vim.fn.search(pat, "bnW") + 1
  local e = vim.fn.search(pat, "cnW")
  if e == 0 then e = vim.fn.line("$") end
  while s < e and vim.fn.getline(s):match("^%s*$") do s = s + 1 end
  return s, e
end

vim.api.nvim_create_autocmd("FileType", {
  pattern = { "sql", "mysql", "plsql" },
  callback = function(ev)
    local function map(mode, lhs, fn, desc) vim.keymap.set(mode, lhs, fn, { buffer = ev.buf, desc = desc }) end
    map("n", "<leader>r", with_db(function()
      local s, e = statement_range()
      vim.cmd(s .. "," .. e .. "DB")
    end), "SQL: chạy câu tại con trỏ")
    map("x", "<leader>r", function()
      local s, e = vim.fn.line("v"), vim.fn.line(".")
      if s > e then s, e = e, s end
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
      with_db(function() vim.cmd(s .. "," .. e .. "DB") end)()
    end, "SQL: chạy đoạn chọn")
    map("n", "<leader>R", with_db(function() vim.cmd("%DB") end), "SQL: chạy cả file")
    map("n", "<localleader>c", function() pick() end, "SQL: chọn kết nối")
  end,
})

vim.api.nvim_create_user_command("DBSelect", function() pick() end, { desc = "Chọn kết nối DB cho buffer hiện tại" })

-- Wide query results are not "big files": a higher-priority pattern beats snacks.bigfile's catch-all ".*".
vim.filetype.add({ pattern = { [".*%.dbout"] = { "dbout", { priority = 100 } } } })

-- Result window: 40% of the screen instead of the small preview height.
vim.api.nvim_create_autocmd("BufWinEnter", {
  pattern = "*.dbout",
  callback = function(ev)
    vim.schedule(function()
      for _, w in ipairs(vim.fn.win_findbuf(ev.buf)) do
        vim.api.nvim_win_set_height(w, math.max(15, math.floor(vim.o.lines * 0.4)))
      end
    end)
  end,
})

-- Sticky column header: the result's first line stays in the winbar and follows horizontal scroll.
local function sticky_header(win)
  if not vim.api.nvim_win_is_valid(win) then return end
  local buf = vim.api.nvim_win_get_buf(win)
  if not vim.api.nvim_buf_get_name(buf):match("%.dbout$") then return end
  local header = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
  local info = vim.fn.getwininfo(win)[1]
  local leftcol = vim.api.nvim_win_call(win, vim.fn.winsaveview).leftcol
  local text = vim.fn.strcharpart(header, leftcol):gsub("%%", "%%%%")
  vim.wo[win].winbar = string.rep(" ", info.textoff) .. "%#Title#" .. text
end

vim.api.nvim_create_autocmd({ "BufWinEnter", "BufReadPost", "TextChanged" }, {
  pattern = "*.dbout",
  callback = function(ev)
    vim.schedule(function()
      for _, w in ipairs(vim.fn.win_findbuf(ev.buf)) do sticky_header(w) end
    end)
  end,
})

vim.api.nvim_create_autocmd("WinScrolled", {
  callback = function()
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do sticky_header(w) end
  end,
})
